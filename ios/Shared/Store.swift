import UIKit

extension UIColor {
    convenience init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        self.init(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

/// 配色。項目名は Android 版と共通の JSON（shared/data/themes.json）
struct Theme: Codable, Equatable {
    var name = "", dark = false
    var bg = "#DCE6EA", bg2 = "#DCE6EA", key = "#FFFFFF", keySpecial = "#BCCDD4", accent = "#0F7C8A"
    var text = "#12262B", textSpecial = "#1E3A41", textAccent = "#FFFFFF", hint = "#6B8188", borderColor = "#BCCDD4"
    var bgOpacity = 1.0, keyOpacity = 1.0, image = "", imageOpacity = 1.0, imageBlur = 0.0
    var radius = 8.0, gap = 3.0, border = 0.0, shadow = true, fontScale = 1.0, bold = false
}
struct Snippet: Codable, Equatable { var title: String; var text: String }
struct AiAction: Codable, Equatable { var name: String; var prompt: String }

struct Settings: Codable, Equatable {
    var jaLayout = "flick", enLayout = "qwerty", numberRow = false, height = 1.0, heightLandscape = 1.0, bottomGap = 0.0, bottomGapLandscape = 0.0, oneHanded = "off", flickSensitivity = 1.0
    var toggleInput = false, flickGuide = true, haptic = 1, sound = false, medicalLevel = 1, fuzzy = true, learn = true, predict = true, autoCap = true
    var doubleSpace = true, clipboard = true, candidateSize = 1.0, aiModel = "claude-opus-5-6"
    var ai: [AiAction] = [], snippets: [Snippet] = [], theme = Theme(), myThemes: [Theme] = []
    var placeAt: Double?   // アプリで位置や高さを変えた時刻。キーボード側で調節した値より新しければ、こちらを使う
}

/// 設定・ユーザー辞書・背景画像の置き場。アプリが書き、キーボードが読む（App Group）
enum Store {
    /// AltStore などで再署名すると App Group 名が変わるので、書き換え後の名前も探す
    private static let container: URL? = {
        let names = (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []) + [Bundle.main.object(forInfoDictionaryKey: "MKGroup") as? String].compactMap { $0 }
        for n in names { if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: n) { return u } }
        return nil
    }()
    static var shared: Bool { container != nil }
    static let dir: URL = {
        let u = (container ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]).appendingPathComponent("MediKeypad")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static var settingsURL: URL { dir.appendingPathComponent("settings.json") }
    static var wordsURL: URL { dir.appendingPathComponent("user_words.tsv") }
    static var addonURL: URL { dir.appendingPathComponent("addon_dmime.tsv") }
    static var eraseURL: URL { dir.appendingPathComponent("erase_learning") }

    static func resource(_ name: String, _ ext: String = "json") -> Data { Bundle.main.url(forResource: name, withExtension: ext).flatMap { try? Data(contentsOf: $0) } ?? Data() }
    static let themes: [Theme] = decode([Theme].self, resource("themes")) ?? [Theme()]

    /// 足りない項目は初期値で補って読む
    static func load() -> Settings {
        var base = (try? JSONSerialization.jsonObject(with: resource("defaults"))) as? [String: Any] ?? [:]
        if let d = try? Data(contentsOf: settingsURL), let u = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in u { if k == "theme", var t = base["theme"] as? [String: Any], let ut = v as? [String: Any] { t.merge(ut) { _, n in n }; base[k] = t } else { base[k] = v } }
        }
        return (try? JSONSerialization.data(withJSONObject: base)).flatMap { decode(Settings.self, $0) } ?? decode(Settings.self, resource("defaults")) ?? Settings()
    }
    static func save(_ s: Settings) { if let d = try? JSONEncoder().encode(s) { try? d.write(to: settingsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } }
    static func decode<T: Decodable>(_ t: T.Type, _ d: Data) -> T? { try? JSONDecoder().decode(t, from: d) }
    static func stamp(_ u: URL) -> Date { (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast }

    // ユーザー辞書（読み<TAB>表記<TAB>品詞）
    static func words() -> [[String]] {
        ((try? String(contentsOf: wordsURL, encoding: .utf8)) ?? "").split(separator: "\n").map { $0.components(separatedBy: "\t") }.filter { $0.count >= 2 && !$0[0].hasPrefix("#") }
    }
    static func save(words: [[String]]) {
        var seen = Set<String>()
        let clean = { (s: String) in s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
        let l = words.map { $0.map(clean) }.filter { !$0[0].isEmpty && !$0[1].isEmpty && seen.insert($0[0] + "\t" + $0[1]).inserted }
        try? l.map { "\($0[0])\t\($0[1])\t\($0.count > 2 ? $0[2] : "名詞")\n" }.joined().write(to: wordsURL, atomically: true, encoding: .utf8)
    }

    // 背景画像: 拡張機能のメモリ上限が小さいため、取り込み時に縮小しておく
    static func image(_ name: String) -> UIImage? { name.isEmpty ? nil : UIImage(contentsOfFile: dir.appendingPathComponent(name).path) }
    static func importImage(_ data: Data) -> String? {
        guard let src = UIImage(data: data) else { return nil }
        let k = min(1, 1200 / max(src.size.width, src.size.height)), size = CGSize(width: src.size.width * k, height: src.size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: f).image { _ in src.draw(in: CGRect(origin: .zero, size: size)) }
        let name = "bg_\(Int(Date().timeIntervalSince1970)).jpg"
        let now = load().theme.image   // 直前の画像は「元に戻す」用に残す
        for old in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where old.hasPrefix("bg_") && old != now { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)) }
        guard let d = img.jpegData(compressionQuality: 0.85), (try? d.write(to: dir.appendingPathComponent(name))) != nil else { return nil }
        return name
    }

    // APIキー: 再署名して配る場合は共有キーチェーンが使えないため、端末ロック中は読めない保護ファイルに置く（バックアップ対象外）
    private static var keyURL: URL { dir.appendingPathComponent("api_key") }
    static var apiKey: String {
        get { ((try? String(contentsOf: keyURL, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set {
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { try? FileManager.default.removeItem(at: keyURL); return }
            try? Data(v.utf8).write(to: keyURL, options: [.atomic, .completeFileProtection])
            var u = keyURL; var r = URLResourceValues(); r.isExcludedFromBackup = true; try? u.setResourceValues(r)
        }
    }

    // 最近使った絵文字・記号（拡張機能側に保存）
    static func recent(_ k: String) -> [String] { UserDefaults.standard.stringArray(forKey: "recent_" + k) ?? [] }
    static func addRecent(_ k: String, _ s: String) { UserDefaults.standard.set(Array(([s] + recent(k).filter { $0 != s }).prefix(40)), forKey: "recent_" + k) }
}
