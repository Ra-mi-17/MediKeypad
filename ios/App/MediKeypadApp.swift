import SwiftUI
#if DEBUG
import WebKit

/// 自動テスト用: Webページの入力欄
struct WebField: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { let v = WKWebView(); v.loadHTMLString("<meta name=viewport content='width=device-width'><textarea aria-label=web rows=4 style='width:90%;font-size:24px'></textarea><input type=url aria-label=url style='width:90%;font-size:24px'>", baseURL: nil); return v }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// 自動テスト用: 送信すると入力欄を空にする、チャットのような画面。空にする方法で、キーボードへの伝わり方が変わる
struct ChatTest: View {
    let mode: String
    @State private var text = ""
    @State private var sent = ""
    @State private var field: UIView?
    var body: some View {
        VStack(spacing: 20) {
            if mode == "web" { ChatWeb() } else {
                if mode == "swiftui" { TextField("本文", text: $text, axis: .vertical).textFieldStyle(.roundedBorder).accessibilityIdentifier("chat") }
                else { ChatField(multiline: mode == "textview", made: { v in DispatchQueue.main.async { field = v } }).frame(height: 60).border(.gray) }
                Button("送信") {
                    if let v = field as? UITextView { sent = v.text; v.text = "" } else if let v = field as? UITextField { sent = v.text ?? ""; v.text = "" } else { sent = text; text = "" }
                }
                Text("済:" + sent).accessibilityIdentifier("sent")
                Spacer()
            }
        }.padding()
    }
}
struct ChatField: UIViewRepresentable {
    let multiline: Bool, made: (UIView) -> Void
    func makeUIView(context: Context) -> UIView {
        let v: UIView = multiline ? UITextView() : UITextField()
        (v as? UITextView)?.font = .systemFont(ofSize: 24); v.accessibilityIdentifier = "chat"; made(v); return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}
struct ChatWeb: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { let v = WKWebView(); v.loadHTMLString("<meta name=viewport content='width=device-width'><textarea id=f aria-label=chat rows=2 style='width:90%;font-size:24px'></textarea><p><button style='font-size:24px' onclick='s.textContent=\"済:\"+f.value;f.value=\"\"'>送信</button><p id=s style='font-size:24px'>済:", baseURL: nil); return v }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
#endif

/// 設定の変更を保存し、画面に反映する
final class Model: ObservableObject {
    @Published var s: Settings { didSet { if s != oldValue { Store.save(s) } } }
    init() {
        s = Store.load()
        #if DEBUG
        // 自動テスト用: 引数で見た目を切り替える
        let a = ProcessInfo.processInfo.arguments
        if a.contains("-mkReset") { try? FileManager.default.removeItem(at: Store.settingsURL); try? FileManager.default.removeItem(at: Store.wordsURL); s = Store.load() }
        if let i = a.firstIndex(of: "-mkLayout"), a.indices.contains(i + 1) { s.jaLayout = a[i + 1]; Store.save(s) }
        if let i = a.firstIndex(of: "-mkTheme"), a.indices.contains(i + 1), let t = Store.themes.first(where: { $0.name == a[i + 1] }) { s.theme = t; Store.save(s) }
        if a.contains("-mkPhoto"), let d = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 60)).image(actions: { c in UIColor(red: 1, green: 0, blue: 0.8, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 60, height: 60)) }).jpegData(compressionQuality: 1), let n = Store.importImage(d) { s.theme.image = n; Store.save(s) }
        #endif
    }
}

@main
struct MediKeypadApp: App {
    @StateObject private var m = Model()
    var body: some Scene { WindowGroup { HomeView().environmentObject(m).tint(Color(red: 0.06, green: 0.49, blue: 0.54)) } }
}

struct HomeView: View {
    @EnvironmentObject var m: Model
    @Environment(\.scenePhase) var phase
    @State private var trial = ""
    @State private var enabled = Self.isEnabled()
    /// 有効なキーボードの一覧に自分の拡張機能があるか
    static func isEnabled() -> Bool { (UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? []).contains { $0.hasPrefix((Bundle.main.bundleIdentifier ?? "-") + ".") } }

    var body: some View {
        NavigationStack {
            #if DEBUG
            let a = ProcessInfo.processInfo.arguments
            if a.contains("-mkWeb") { WebField() } else if let i = a.firstIndex(of: "-mkChat"), a.indices.contains(i + 1) { ChatTest(mode: a[i + 1]) } else { list }
            #else
            list
            #endif
        }
    }
    private var list: some View {
        List {
                if !enabled {
                    Section("はじめに") {
                        Text("1. 下のボタンで設定を開き、「キーボード」をタップ\n2. 「MediKeypad」をオン\n3. AI・振動・コピー履歴を使うときは「フルアクセスを許可」もオン\n4. 文字を打つ画面で🌐を長押しし、MediKeypadを選択\n\n「キーボード」が見当たらないときは、設定の「一般 → キーボード → キーボード → 新しいキーボードを追加」から選べます。")
                        Button("設定を開く") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    }
                }
                Section("ためし打ち") { TextField("例: しんきんこうそく", text: $trial, axis: .vertical).lineLimit(2...6).accessibilityIdentifier("trial") }
                Section {
                    link("見た目", "テーマ・背景・色・形・キーボードの高さ") { LookView() }
                    link("入力", "フリック／ローマ字、変換、音と振動") { InputView() }
                    link("辞書と学習", "単語登録、追加辞書、AIで用語集を作る") { WordsView() }
                    link("定型文", "SOAP、所見、紹介状などのひな形") { SnippetsView() }
                    link("AI", "Claudeによる校正・翻訳・要約") { AiView() }
                    link("このアプリについて", "プライバシーとライセンス") { AboutView() }
                }
                if !Store.shared { Section { Text("この入れ方では、アプリの設定をキーボードに渡せません（App Groupが使えない署名です）。READMEの手順で入れ直すと使えるようになります。").foregroundStyle(.red) } }
            }
            .navigationTitle("MediKeypad")
            .onChange(of: phase) { _ in enabled = Self.isEnabled() }
    }
    private func link<V: View>(_ t: String, _ sub: String, @ViewBuilder _ v: @escaping () -> V) -> some View {
        NavigationLink { v().navigationTitle(t).navigationBarTitleDisplayMode(.inline) } label: { VStack(alignment: .leading, spacing: 2) { Text(t); Text(sub).font(.caption).foregroundStyle(.secondary) } }
    }
}

struct AboutView: View {
    private let notices = String(data: Store.resource("THIRD_PARTY_NOTICES", "md"), encoding: .utf8) ?? ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("MediKeypad \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(.headline)
                Text("プライバシー").font(.headline)
                Text("変換と学習は端末の中だけで行い、入力内容を外部に送りません。通信するのは、AI機能を実行したときと、追加辞書をダウンロードしたときだけです。AI機能では対象の文章がAnthropicのAPIに送信されます。患者さんを特定できる情報は送らないでください。")
                Text("変換結果や薬剤名、AIの出力が正しいことは保証できません。診療に使う前に必ず確認してください。")
                Text("使用しているデータとライセンス").font(.headline)
                Text(notices).font(.caption).textSelection(.enabled)
            }.padding()
        }
    }
}
