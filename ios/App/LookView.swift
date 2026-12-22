import PhotosUI
import SwiftUI

/// 実物と同じ部品で描くプレビュー。触った所の色を選べる
struct KeyboardPreview: UIViewRepresentable {
    let s: Settings; let pick: (String) -> Void
    final class Host: NSObject, KeysHost {
        var pick: (String) -> Void = { _ in }
        func keyDown(_ k: Key) {}
        func key(_ k: Key, _ dir: Int, repeated: Bool) {}
        func longPress(_ k: Key) -> Bool { false }
        func cursorDrag(_ steps: Int) {}
        func label(_ k: Key) -> String { k.t }
        func active(_ k: Key) -> Bool { false }
        func showGuide(_ k: Key, _ r: CGRect, _ dir: Int) {}
        func hideGuide() {}
        @objc func tap(_ g: UITapGestureRecognizer) { if let v = g.view as? Frame { pick(v.root.part(at: g.location(in: v.root))) } }
    }
    /// 高いキーボードでも設定の欄が隠れないように、縮めて見せる枠
    final class Frame: UIView {
        let root: KeyboardRoot
        init(_ r: KeyboardRoot) { root = r; super.init(frame: .zero); clipsToBounds = true; root.isUserInteractionEnabled = false; root.accessibilityElementsHidden = true; addSubview(root) }
        required init?(coder: NSCoder) { fatalError() }
        func height(_ w: CGFloat) -> CGFloat { if root.bounds.width != w { root.bounds.size.width = w }; return min(root.preferredHeight, UIScreen.main.bounds.height * 0.4) }
        override func layoutSubviews() {
            super.layoutSubviews()
            root.transform = .identity; root.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: root.preferredHeight)
            let k = min(1, bounds.height / max(root.preferredHeight, 1)); root.transform = CGAffineTransform(scaleX: k, y: k); root.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
    func makeCoordinator() -> Host { Host() }
    func makeUIView(context: Context) -> Frame {
        let v = Frame(KeyboardRoot(host: context.coordinator, onCandidate: { _ in }, onHold: { _ in }, onExpand: {}, onClose: {}))
        v.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Host.tap)))
        v.isAccessibilityElement = true; v.accessibilityLabel = "キーボードの見本。色を変えたい所を押すと、その部分の色を選べます"; v.accessibilityIdentifier = "preview"
        return v
    }
    func updateUIView(_ v: Frame, context: Context) {
        context.coordinator.pick = pick
        v.root.keys.setLayout("ja_" + s.jaLayout); v.root.apply(s)
        v.root.strip.set([Item(text: "心筋梗塞", marked: true), Item(text: "心筋梗塞後症候群", marked: true), Item(text: "新金庫")], selected: 0); v.setNeedsLayout()
    }
    func sizeThatFits(_ p: ProposedViewSize, uiView: Frame, context: Context) -> CGSize? { let w = p.width ?? 320; return CGSize(width: w, height: uiView.height(w)) }
}

struct Slide: View {
    let title: String; @Binding var value: Double; let range: ClosedRange<Double>; var percent = true, digits = 1, step = 0.01
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title); Spacer(); Text(percent ? "\(Int((value * 100).rounded()))%" : String(format: "%.\(digits)f", value)).foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: $value, in: range, step: step) { Text(title) }
        }
    }
}

/// 色を選べる部分と、その中の項目
private struct Part: Identifiable {
    let id: String, name: String, items: [(name: String, keys: [WritableKeyPath<Theme, String>])]
    static let all = [
        Part(id: "key", name: "文字キー", items: [("キー", [\.key]), ("文字", [\.text]), ("小さい文字", [\.hint])]), Part(id: "keySpecial", name: "機能キー", items: [("キー", [\.keySpecial]), ("文字", [\.textSpecial])]),
        Part(id: "accent", name: "目立つキー", items: [("キー", [\.accent]), ("文字", [\.textAccent])]), Part(id: "bg", name: "背景", items: [("全体", [\.bg, \.bg2]), ("上だけ", [\.bg]), ("下だけ", [\.bg2])]),
        Part(id: "borderColor", name: "枠線", items: [("枠線", [\.borderColor])])]
}
private struct Shape: Identifiable { let id: String; let radius, gap, border: Double; let shadow: Bool }

private let hues: [Double] = [0, 25, 45, 80, 140, 175, 200, 225, 270, 330]
/// 見本の色: 無彩色の段と、10の色あい × 5つの明るさ
private let swatches: [String] = (0..<10).map { Colors.hsl(0, 0, 1 - Double($0) / 9) } + [(0.93, 0.7), (0.82, 0.65), (0.62, 0.65), (0.42, 0.7), (0.2, 0.55)].flatMap { l, s in hues.map { Colors.hsl($0, s, l) } }
private let gradients = [("#FFE3EC", "#D9E7FF"), ("#FFF1C9", "#FFC9B5"), ("#D5F5E3", "#BFE3F2"), ("#E4DBFF", "#FFD9EC"), ("#1B2A49", "#5B3A6E"), ("#0F3D3E", "#14181A"), ("#3A1C40", "#C4573A"), ("#0B1B33", "#1E5A7A")]
private let shapes = [Shape(id: "標準", radius: 8, gap: 3, border: 0, shadow: true), Shape(id: "丸い", radius: 24, gap: 3.5, border: 0, shadow: true), Shape(id: "四角", radius: 0, gap: 1.5, border: 0, shadow: false),
                      Shape(id: "すき間なし", radius: 0, gap: 0, border: 0.5, shadow: false), Shape(id: "ふちどり", radius: 10, gap: 3, border: 1.5, shadow: false)]
private func ui(_ c: String) -> Color { Color(UIColor(hex: c)) }

/// テーマの色で描いた小さなキーボード
private struct ThemeCard: View {
    let t: Theme, on: Bool, pick: () -> Void; var remove: (() -> Void)?
    var body: some View {
        VStack(spacing: 2) {
            Button(action: pick) {
                Canvas { c, z in
                    c.fill(Path(CGRect(origin: .zero, size: z)), with: .linearGradient(Gradient(colors: [ui(t.bg), ui(t.bg2)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: z.height)))
                    let m = 7.0, w = (z.width - m * 2) / 5, h = (z.height - m * 2) / 3
                    for y in 0..<3 { for x in 0..<5 {
                        let ac = x == 4 && y == 2, sp = x == 0 || x == 4, r = CGRect(x: m + Double(x) * w, y: m + Double(y) * h, width: w, height: h).insetBy(dx: 1.5, dy: 1.5)
                        c.fill(Path(roundedRect: r, cornerRadius: min(t.radius * 0.45, r.height / 2)), with: .color(ui(ac ? t.accent : sp ? t.keySpecial : t.key).opacity(t.keyOpacity)))
                        c.fill(Path(ellipseIn: CGRect(x: r.midX - 1.6, y: r.midY - 1.6, width: 3.2, height: 3.2)), with: .color(ui(ac ? t.textAccent : sp ? t.textSpecial : t.text)))
                    } }
                }
                .frame(height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Color.accentColor : .gray.opacity(0.35), lineWidth: on ? 3 : 1))
            }.buttonStyle(.plain).accessibilityLabel(t.name).accessibilityAddTraits(on ? .isSelected : [])
            HStack(spacing: 6) { Text(t.name).font(.caption2).lineLimit(1); if let remove { Button("削除", role: .destructive, action: remove).font(.caption2).buttonStyle(.borderless) } }
        }
    }
}

struct LookView: View {
    @EnvironmentObject var m: Model
    @State private var tab = 0
    @State private var part = "key"
    @State private var item = 0
    @State private var kind: String?          // 背景の種類。未選択なら今のテーマから決める
    @State private var end = 0
    @State private var photo: PhotosPickerItem?
    @State private var message = ""
    @State private var naming = false
    @State private var name = ""
    // 直前の状態に戻すための記録。一続きの動きは1回と数える
    @State private var past: [Settings] = []
    @State private var lastKey = ""
    @State private var lastAt = Date.distantPast

    private var t: Theme { m.s.theme }
    private func edit(_ k: String, _ f: (inout Settings) -> Void) {
        if k != lastKey || Date().timeIntervalSince(lastAt) > 1.2 { past.append(m.s); if past.count > 50 { past.removeFirst() } }
        lastKey = k; lastAt = Date(); var n = m.s; f(&n); m.s = n
    }
    private func set(_ k: String, _ n: Theme) { edit(k) { $0.theme = n } }
    private func bind<V>(_ k: String, _ p: WritableKeyPath<Theme, V>) -> Binding<V> { Binding(get: { m.s.theme[keyPath: p] }, set: { v in edit(k) { $0.theme[keyPath: p] = v } }) }
    private func place<V>(_ k: String, _ p: WritableKeyPath<Settings, V>) -> Binding<V> { Binding(get: { m.s[keyPath: p] }, set: { v in edit(k) { $0[keyPath: p] = v; $0.placeAt = Date().timeIntervalSince1970 } }) }

    var body: some View {
        VStack(spacing: 0) {
            KeyboardPreview(s: m.s) { p in tab = 2; part = p; item = 0 }
            Picker("設定の種類", selection: $tab) { ForEach(Array(["テーマ", "背景", "色", "形", "高さ"].enumerated()), id: \.offset) { Text($1).tag($0) } }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).padding(.vertical, 8)
            Form {
                switch tab { case 0: themes; case 1: background; case 2: colors; case 3: shape; default: placement }
            }.id(tab)
        }
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("元に戻す") { if let p = past.popLast() { m.s = p }; lastKey = "" }.disabled(past.isEmpty) } }
        .onChange(of: photo) { p in
            Task { @MainActor in if let d = try? await p?.loadTransferable(type: Data.self), let n = Store.importImage(d) { edit("image") { $0.theme.image = n } } }
        }
        .alert("テーマの名前", isPresented: $naming) {
            TextField("名前", text: $name); Button("キャンセル", role: .cancel) {}
            Button("保存") {
                let n = name.trimmingCharacters(in: .whitespaces); if n.isEmpty { return }
                var x = t; x.name = n; x.image = ""; m.s.myThemes = m.s.myThemes.filter { $0.name != n } + [x]; m.s.theme.name = n
            }
        }
    }

    // ---- テーマ ----
    /// 背景画像は、テーマを替えても残す
    private func use(_ n: Theme) { var x = n; x.image = t.image; x.imageOpacity = t.imageOpacity; x.imageBlur = t.imageBlur; set("theme", x) }
    private func same(_ a: Theme) -> Bool { a.name == t.name && [a.bg, a.key, a.keySpecial, a.accent, a.text] == [t.bg, t.key, t.keySpecial, t.accent, t.text] }
    private let three = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    @ViewBuilder private var themes: some View {
        Section("テーマを選ぶ") { LazyVGrid(columns: three, spacing: 10) { ForEach(Store.themes, id: \.name) { x in ThemeCard(t: x, on: same(x), pick: { use(x) }) } }.padding(.vertical, 6) }
        Section {
            Picker("明るさ", selection: Binding(get: { t.dark }, set: { set("auto", Colors.theme(t.accent, dark: $0, t)) })) { Text("明るい").tag(false); Text("暗い").tag(true) }.pickerStyle(.segmented)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
                ForEach(hues.map { Colors.hsl($0, 0.65, 0.5) } + [Colors.hsl(0, 0, 0.4), Colors.hsl(20, 0.35, 0.35)], id: \.self) { c in
                    Button { set("auto", Colors.theme(c, dark: t.dark, t)) } label: { Circle().fill(ui(c)).frame(width: 38, height: 38) }.buttonStyle(.plain).accessibilityLabel("この色で作る \(c)")
                }
            }.padding(.vertical, 4)
        } header: { Text("好きな1色から作る") } footer: { Text("色を1つ選ぶと、読みやすい組み合わせに自動でそろえます。") }
        Section {
            if !m.s.myThemes.isEmpty {
                LazyVGrid(columns: three, spacing: 10) { ForEach(m.s.myThemes, id: \.name) { x in ThemeCard(t: x, on: same(x), pick: { use(x) }, remove: { m.s.myThemes.removeAll { $0.name == x.name } }) } }.padding(.vertical, 6)
            }
            Button("今の見た目を保存") { name = "テーマ\(m.s.myThemes.count + 1)"; naming = true }
            Button("コピー") { var x = t; x.image = ""; UIPasteboard.general.string = (try? JSONEncoder().encode(x)).flatMap { String(data: $0, encoding: .utf8) }; message = "コピーしました" }
            Button("貼り付け") { if let d = UIPasteboard.general.string?.data(using: .utf8), let x = Store.decode(Theme.self, d) { use(x); message = "読み込みました" } else { message = "コピーした内容はテーマではありません" } }
        } header: { Text("自分のテーマ") } footer: { Text(message.isEmpty ? "コピーと貼り付けで、別の端末やAndroid版に配色を渡せます。保存とコピーに背景画像は含みません。" : message) }
    }

    // ---- 背景 ----
    private var shownKind: String { kind ?? (!t.image.isEmpty ? "image" : t.bg != t.bg2 ? "gradient" : "plain") }
    private func choose(_ k: String) {
        kind = k; var n = t
        if k != "image" { n.image = "" }; if k == "plain" { n.bg2 = n.bg }
        if n != t { set("kind", n) }
    }
    @ViewBuilder private var background: some View {
        Section("背景の種類") {
            Picker("背景の種類", selection: Binding(get: { shownKind }, set: choose)) { Text("1色").tag("plain"); Text("2色").tag("gradient"); Text("写真").tag("image") }.pickerStyle(.segmented).labelsHidden()
            switch shownKind {
            case "plain": palette([\.bg, \.bg2])
            case "gradient":
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(gradients, id: \.0) { g in
                        Button { var n = t; n.bg = g.0; n.bg2 = g.1; n.name = ""; set("bg", n) } label: { RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [ui(g.0), ui(g.1)], startPoint: .top, endPoint: .bottom)).frame(height: 44) }.buttonStyle(.plain).accessibilityLabel("上 \(g.0) 下 \(g.1)")
                    }
                }.padding(.vertical, 4)
                Picker("自分で選ぶ", selection: $end) { Text("上の色").tag(0); Text("下の色").tag(1) }.pickerStyle(.segmented)
                palette([end == 0 ? \.bg : \.bg2])
            default:
                PhotosPicker(t.image.isEmpty ? "写真を選ぶ" : "写真を変える", selection: $photo, matching: .images)
                if !t.image.isEmpty {
                    Button("色を写真に合わせる") { if let i = Store.image(t.image), let c = Colors.from(i) { var n = Colors.theme(c.seed, dark: c.dark, t); n.keyOpacity = 0.75; set("fit", n) } }
                    Slide(title: "写真の濃さ", value: bind("imageOpacity", \.imageOpacity), range: 0...1); Slide(title: "ぼかし", value: bind("imageBlur", \.imageBlur), range: 0...12, percent: false, digits: 0, step: 1)
                    Button("写真を外す", role: .destructive) { kind = nil; edit("image") { $0.theme.image = "" } }
                }
            }
        }
        Section { Slide(title: "キーの濃さ", value: bind("keyOpacity", \.keyOpacity), range: 0...1); Slide(title: "背景の濃さ", value: bind("bgOpacity", \.bgOpacity), range: 0...1) } header: { Text("透け具合") } footer: { Text("左へ動かすほど透明になります。") }
    }

    // ---- 色 ----
    private func paint(_ keys: [WritableKeyPath<Theme, String>], _ c: String) { var n = t; for k in keys { n = Colors.change(n, k, c) }; set("color\(keys[0].hashValue)", n) }
    @ViewBuilder private func palette(_ keys: [WritableKeyPath<Theme, String>]) -> some View {
        let now = t[keyPath: keys[0]]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 5) {
            ForEach(Array(swatches.enumerated()), id: \.offset) { _, c in
                Button { paint(keys, c) } label: { Circle().fill(ui(c)).overlay(Circle().stroke(c == now ? Color.accentColor : .gray.opacity(0.4), lineWidth: c == now ? 3 : 1)).aspectRatio(1, contentMode: .fit).frame(maxWidth: 40) }
                    .buttonStyle(.plain).accessibilityLabel(c).accessibilityIdentifier("color-" + c).accessibilityAddTraits(c == now ? .isSelected : [])
            }
        }.padding(.vertical, 4)
        ColorPicker("ほかの色を作る", selection: Binding(get: { ui(now) }, set: { paint(keys, UIColor($0).hex) }), supportsOpacity: false)
    }
    @ViewBuilder private var colors: some View {
        let p = Part.all.first { $0.id == part }!, n = min(item, p.items.count - 1)
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Part.all) { x in
                        Button(x.name) { part = x.id; item = 0 }.buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(x.id == part ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill), in: Capsule()).accessibilityAddTraits(x.id == part ? .isSelected : [])
                    }
                }
            }
            if p.items.count > 1 { Picker(p.name, selection: $item) { ForEach(p.items.indices, id: \.self) { Text(p.items[$0].name).tag($0) } }.pickerStyle(.segmented).labelsHidden() }
            palette(p.items[n].keys)
        } header: { Text("上の見本で、色を変えたい所を押してください") } footer: { Text("キーの色を変えて文字が読みにくくなるときは、文字の色も自動で変わります。") }
    }

    // ---- 形 ----
    @ViewBuilder private var shape: some View {
        Section("形を選ぶ") {
            LazyVGrid(columns: three, spacing: 10) {
                ForEach(shapes) { x in
                    let on = t.radius == x.radius && t.gap == x.gap && t.border == x.border
                    Button { var n = t; n.radius = x.radius; n.gap = x.gap; n.border = x.border; n.shadow = x.shadow; set("shape", n) } label: {
                        Text(x.id).font(.subheadline).lineLimit(1).frame(maxWidth: .infinity, minHeight: 40).overlay(RoundedRectangle(cornerRadius: min(x.radius * 0.8, 20)).stroke(on ? Color.accentColor : .gray, lineWidth: on ? 3 : 1)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.vertical, 6)
        }
        Section("細かく調節") {
            Slide(title: "キーの丸み", value: bind("radius", \.radius), range: 0...28, percent: false, digits: 0, step: 1); Slide(title: "キーの間隔", value: bind("gap", \.gap), range: 0...8, percent: false, step: 0.5)
            Slide(title: "枠線の太さ", value: bind("border", \.border), range: 0...3, percent: false, step: 0.5); Slide(title: "文字の大きさ", value: bind("fontScale", \.fontScale), range: 0.7...1.5, step: 0.05)
            Toggle("太字", isOn: bind("bold", \.bold)); Toggle("キーの影", isOn: bind("shadow", \.shadow))
        }
    }

    // ---- 位置と高さ ----
    @ViewBuilder private var placement: some View {
        Section {
            Slide(title: "縦画面", value: place("bottomGap", \.bottomGap), range: 0...160, percent: false, digits: 0, step: 4); Slide(title: "横画面", value: place("bottomGapLandscape", \.bottomGapLandscape), range: 0...160, percent: false, digits: 0, step: 4)
        } header: { Text("画面の下からの高さ") } footer: { Text("画面の下のバーなどと重なって押しにくいときに、キーボード全体を持ち上げます。キーボードの「位置・高さ」ボタンでも変えられます。") }
        Section("キーボードの高さ") { Slide(title: "縦画面", value: place("height", \.height), range: 0.7...1.4, step: 0.05); Slide(title: "横画面", value: place("heightLandscape", \.heightLandscape), range: 0.7...1.4, step: 0.05) }
        Section {
            Slide(title: "候補の文字の大きさ", value: place("candidateSize", \.candidateSize), range: 0.8...1.5, step: 0.05)
            Picker("片手モード", selection: place("oneHanded", \.oneHanded)) { Text("左寄せ").tag("left"); Text("オフ").tag("off"); Text("右寄せ").tag("right") }
        } header: { Text("候補と片手モード") } footer: { Text("iPadのフリック入力では、片手モードがキーの置き場所になります。") }
    }
}
