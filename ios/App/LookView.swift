import PhotosUI
import SwiftUI

/// 実物と同じ部品で描くプレビュー
struct KeyboardPreview: UIViewRepresentable {
    let s: Settings
    final class Host: KeysHost {
        func keyDown(_ k: Key) {}
        func key(_ k: Key, _ dir: Int, repeated: Bool) {}
        func longPress(_ k: Key) -> Bool { false }
        func cursorDrag(_ steps: Int) {}
        func label(_ k: Key) -> String { k.t }
        func active(_ k: Key) -> Bool { false }
        func showGuide(_ k: Key, _ r: CGRect, _ dir: Int) {}
        func hideGuide() {}
    }
    func makeCoordinator() -> Host { Host() }
    func makeUIView(context: Context) -> KeyboardRoot { let v = KeyboardRoot(host: context.coordinator, onCandidate: { _ in }, onHold: { _ in }, onMenu: {}, onExpand: {}); v.isUserInteractionEnabled = false; v.accessibilityElementsHidden = true; return v }
    func updateUIView(_ v: KeyboardRoot, context: Context) {
        v.keys.setLayout("ja_" + s.jaLayout); v.apply(s)
        v.strip.set([Item(text: "心筋梗塞", marked: true), Item(text: "心筋梗塞後症候群", marked: true), Item(text: "新金庫")], selected: 0)
    }
    func sizeThatFits(_ p: ProposedViewSize, uiView: KeyboardRoot, context: Context) -> CGSize? { CGSize(width: p.width ?? 320, height: uiView.preferredHeight) }
}

struct Slide: View {
    let title: String; @Binding var value: Double; let range: ClosedRange<Double>; var percent = true
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title); Spacer(); Text(percent ? "\(Int((value * 100).rounded()))%" : String(format: "%.1f", value)).foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: $value, in: range) { Text(title) }
        }
    }
}

struct LookView: View {
    @EnvironmentObject var m: Model
    @State private var photo: PhotosPickerItem?
    @State private var message = ""

    private func color(_ t: String, _ k: WritableKeyPath<Theme, String>) -> some View {
        ColorPicker(t, selection: Binding(get: { Color(UIColor(hex: m.s.theme[keyPath: k])) }, set: { m.s.theme[keyPath: k] = UIColor($0).hex }), supportsOpacity: false)
    }

    var body: some View {
        VStack(spacing: 0) {
            KeyboardPreview(s: m.s)
            Form {
                Section("テーマ") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Store.themes, id: \.name) { t in
                                Button { var n = t; n.image = m.s.theme.image; n.imageOpacity = m.s.theme.imageOpacity; n.imageBlur = m.s.theme.imageBlur; m.s.theme = n } label: {
                                    VStack(spacing: 4) {
                                        HStack(spacing: 4) { ForEach([t.key, t.keySpecial, t.accent], id: \.self) { RoundedRectangle(cornerRadius: 4).fill(Color(UIColor(hex: $0))).frame(width: 18, height: 24) } }
                                            .padding(10).background(Color(UIColor(hex: t.bg)), in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(t.name == m.s.theme.name ? Color.accentColor : .gray.opacity(0.4), lineWidth: t.name == m.s.theme.name ? 3 : 1))
                                        Text(t.name).font(.caption2).foregroundStyle(.primary)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                Section("背景画像") {
                    PhotosPicker(m.s.theme.image.isEmpty ? "画像を選ぶ" : "画像を変える", selection: $photo, matching: .images)
                    if !m.s.theme.image.isEmpty {
                        Slide(title: "画像の濃さ", value: $m.s.theme.imageOpacity, range: 0...1); Slide(title: "ぼかし", value: $m.s.theme.imageBlur, range: 0...12, percent: false)
                        Button("画像を外す", role: .destructive) { m.s.theme.image = "" }
                    }
                }
                Section("透明度") { Slide(title: "キーの不透明度", value: $m.s.theme.keyOpacity, range: 0...1); Slide(title: "背景の不透明度", value: $m.s.theme.bgOpacity, range: 0...1) }
                Section("形と文字") {
                    Slide(title: "キーの丸み", value: $m.s.theme.radius, range: 0...28, percent: false); Slide(title: "キーの間隔", value: $m.s.theme.gap, range: 0...8, percent: false)
                    Slide(title: "枠線の太さ", value: $m.s.theme.border, range: 0...3, percent: false); Slide(title: "文字の大きさ", value: $m.s.theme.fontScale, range: 0.7...1.5)
                    Toggle("太字", isOn: $m.s.theme.bold); Toggle("キーの影", isOn: $m.s.theme.shadow)
                }
                Section { 
                    Slide(title: "高さ（縦画面）", value: $m.s.height, range: 0.7...1.4); Slide(title: "高さ（横画面）", value: $m.s.heightLandscape, range: 0.7...1.4); Slide(title: "候補の文字の大きさ", value: $m.s.candidateSize, range: 0.8...1.5)
                    Picker("片手モード", selection: $m.s.oneHanded) { Text("左寄せ").tag("left"); Text("オフ").tag("off"); Text("右寄せ").tag("right") }
                } header: { Text("大きさと位置") } footer: { Text("iPadのフリック入力では、片手モードがキーの置き場所になります。") }
                Section("色") {
                    color("背景（上）", \.bg); color("背景（下）", \.bg2); color("文字キー", \.key); color("機能キー", \.keySpecial); color("強調色", \.accent)
                    color("文字", \.text); color("機能キーの文字", \.textSpecial); color("強調色の上の文字", \.textAccent); color("補助の文字", \.hint); color("枠線", \.borderColor)
                }
                Section {
                    Button("テーマをコピー") { var t = m.s.theme; t.image = ""; UIPasteboard.general.string = (try? JSONEncoder().encode(t)).flatMap { String(data: $0, encoding: .utf8) }; message = "コピーしました" }
                    Button("テーマを貼り付け") {
                        if let d = UIPasteboard.general.string?.data(using: .utf8), var t = Store.decode(Theme.self, d) { t.image = m.s.theme.image; m.s.theme = t; message = "読み込みました" } else { message = "コピーした内容はテーマではありません" }
                    }
                } header: { Text("テーマの受け渡し") } footer: { Text(message.isEmpty ? "配色をテキストでコピーして、別の端末やAndroid版に貼り付けられます。背景画像は含みません。" : message) }
            }
        }
        .onChange(of: photo) { p in
            Task { @MainActor in if let d = try? await p?.loadTransferable(type: Data.self), let n = Store.importImage(d) { m.s.theme.image = n } }
        }
    }
}
