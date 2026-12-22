import SwiftUI
import UniformTypeIdentifiers

struct InputView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        Form {
            Section("キー配列") {
                Picker("日本語", selection: $m.s.jaLayout) { Text("フリック").tag("flick"); Text("ローマ字").tag("qwerty") }
                Picker("英語", selection: $m.s.enLayout) { Text("QWERTY").tag("qwerty"); Text("フリック").tag("flick") }
                Toggle("QWERTYに数字の段を付ける", isOn: $m.s.numberRow)
            }
            Section("フリック") {
                Toggle("フリックの十字ガイドを出す", isOn: $m.s.flickGuide); Toggle("連打でも入力する（あ→い→う）", isOn: $m.s.toggleInput)
                Slide(title: "フリックの感度", value: $m.s.flickSensitivity, range: 0.5...2)
            }
            Section {
                Picker("医学用語の優先度", selection: $m.s.medicalLevel) { Text("低い").tag(0); Text("標準").tag(1); Text("高い").tag(2) }
                Toggle("予測候補を出す", isOn: $m.s.predict); Toggle("濁点・小文字の省略を補う", isOn: $m.s.fuzzy); Toggle("選んだ候補を学習する", isOn: $m.s.learn)
            } header: { Text("変換") } footer: { Text("省略を補うと、「たいちようえん」でも「大腸炎」を出します。") }
            Section("英語") { Toggle("文の先頭を大文字にする", isOn: $m.s.autoCap); Toggle("空白2回でピリオド", isOn: $m.s.doubleSpace) }
            Section {
                Picker("振動", selection: $m.s.haptic) { Text("なし").tag(0); Text("弱").tag(1); Text("中").tag(2); Text("強").tag(3) }
                Toggle("キー操作音", isOn: $m.s.sound); Toggle("コピー履歴を残す", isOn: $m.s.clipboard)
            } header: { Text("音・振動・履歴") } footer: { Text("振動とコピー履歴には「フルアクセスを許可」が必要です。履歴は端末内だけに保存し、24時間で消えます。") }
        }
    }
}

struct WordsView: View {
    @EnvironmentObject var m: Model
    private struct Found: Identifiable { let id = UUID(); let word: [String]; var on = true }
    @State private var words = Store.words()
    @State private var reading = ""
    @State private var surface = ""
    @State private var topic = ""
    @State private var message = ""
    @State private var busy = ""
    @State private var found: [Found] = []
    @State private var addon = FileManager.default.fileExists(atPath: Store.addonURL.path)
    @State private var importing = false
    @State private var confirm = false
    @State private var review = false
    private func save(_ w: [[String]]) { Store.save(words: w); words = Store.words() }
    private var exportText: String { words.map { $0.joined(separator: "\t") }.joined(separator: "\n") }

    var body: some View {
        Form {
            if !message.isEmpty { Section { Text(message) } }
            Section {
                TextField("読み（ひらがな・英数字）", text: $reading).autocorrectionDisabled().textInputAutocapitalization(.never); TextField("変換後の文字", text: $surface)
                Button("登録する") { save([[reading, surface, "名詞"]] + words); reading = ""; surface = "" }.disabled(reading.isEmpty || surface.isEmpty)
                Button("ファイルから読み込む") { importing = true }
                if !words.isEmpty { ShareLink("書き出す", item: exportText) }
            } header: { Text("単語を登録") } footer: { Text("Google日本語入力・Microsoft IME・ATOKの単語一覧（タブ区切り）を読み込めます。") }
            Section {
                TextField("例: 不整脈のカテーテルアブレーション", text: $topic, axis: .vertical)
                Button(busy == "ai" ? "作成中…" : "用語を作る") {
                    busy = "ai"; message = ""
                    Task { @MainActor in
                        do { found = try await Claude.words(topic, model: m.s.aiModel).map { Found(word: $0) }; review = !found.isEmpty; if found.isEmpty { message = "登録できる用語がありませんでした" } } catch { message = error.localizedDescription }
                        busy = ""
                    }
                }.disabled(topic.isEmpty || !busy.isEmpty)
            } header: { Text("AIで用語集を作る") } footer: { Text("分野名や用語の一覧を入れると、Claudeが読み付きの用語を作ります。確認してから登録できます。") }
            Section {
                if addon { Button("DMiME 医学医療用語変換辞書を削除", role: .destructive) { try? FileManager.default.removeItem(at: Store.addonURL); addon = false } }
                else { Button(busy == "dl" ? "取得中…" : "DMiME 医学医療用語変換辞書を追加") { busy = "dl"; Task { @MainActor in do { let n = try await Dmime.download(); addon = true; message = "\(n)語を追加しました" } catch { message = error.localizedDescription }; busy = "" } }.disabled(!busy.isEmpty) }
            } header: { Text("追加辞書") } footer: { Text("約4万語・2.6MB。GPL-2.0のため同梱せず、GitHubの配布元から直接取得します。") }
            Section { Button("学習した内容をすべて消す", role: .destructive) { confirm = true } } footer: { Text("1語だけ消すときは、キーボードの候補を長押しします。") }
            Section("登録した単語（\(words.count)）") {
                ForEach(words, id: \.self) { w in VStack(alignment: .leading) { Text(w[1]); Text(w[0]).font(.caption).foregroundStyle(.secondary) } }.onDelete { var w = words; w.remove(atOffsets: $0); save(w) }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.text, .plainText, .tabSeparatedText, .commaSeparatedText, .data]) { r in
            guard case .success(let u) = r else { return }
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: u), let text = d.starts(with: [0xFF, 0xFE]) ? String(data: d, encoding: .utf16) : String(data: d, encoding: .utf8) ?? String(data: d, encoding: .shiftJIS) else { message = "読み込めませんでした"; return }
            let add = text.replacingOccurrences(of: "\u{feff}", with: "").components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("!") }
                .map { $0.components(separatedBy: CharacterSet(charactersIn: "\t,")) }.filter { $0.count >= 2 }.map { [$0[0], $0[1], $0.count > 2 ? $0[2] : "名詞"] }
            save(add + words); message = "\(add.count)語を読み込みました"
        }
        .alert("学習内容を消しますか？", isPresented: $confirm) {
            Button("消す", role: .destructive) { try? Data().write(to: Store.eraseURL); message = "次にキーボードを開いたときに消去します" }; Button("キャンセル", role: .cancel) {}
        } message: { Text("元に戻せません。登録した単語は残ります。") }
        .sheet(isPresented: $review) {
            NavigationStack {
                List($found) { $f in Toggle(isOn: $f.on) { VStack(alignment: .leading) { Text(f.word[1]); Text(f.word[0]).font(.caption).foregroundStyle(.secondary) } } }
                    .navigationTitle("\(found.count)語できました").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("やめる") { review = false } }; ToolbarItem(placement: .confirmationAction) { Button("登録する") { save(found.filter(\.on).map(\.word) + words); review = false } } }
            }
        }
    }
}

struct SnippetsView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        List {
            ForEach(m.s.snippets.indices, id: \.self) { i in NavigationLink(m.s.snippets[i].title) { EditPair(name: "名前", body2: "ひな形", a: m.s.snippets[i].title, b: m.s.snippets[i].text) { m.s.snippets[i] = Snippet(title: $0, text: $1) } } }
                .onDelete { m.s.snippets.remove(atOffsets: $0) }.onMove { m.s.snippets.move(fromOffsets: $0, toOffset: $1) }
            NavigationLink("追加する") { EditPair(name: "名前", body2: "ひな形", a: "", b: "") { m.s.snippets.append(Snippet(title: $0, text: $1)) } }
        }.toolbar { EditButton() }
    }
}

struct EditPair: View {
    let name: String, body2: String; @State var a: String; @State var b: String; let save: (String, String) -> Void
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Form { Section(name) { TextField(name, text: $a) }; Section(body2) { TextEditor(text: $b).frame(minHeight: 180) } }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("保存") { save(a, b); dismiss() }.disabled(a.isEmpty || b.isEmpty) } }
    }
}

struct AiView: View {
    @EnvironmentObject var m: Model
    @State private var key = ""
    @State private var has = !Store.apiKey.isEmpty
    var body: some View {
        List {
            Section {
                if has { HStack { Text("APIキー: 登録済み"); Spacer(); Button("削除", role: .destructive) { Store.apiKey = ""; has = false } } }
                else { SecureField("APIキー", text: $key); Button("保存する") { Store.apiKey = key; key = ""; has = !Store.apiKey.isEmpty }.disabled(key.isEmpty) }
            } footer: { Text("Claude ConsoleのAPIキーを登録すると使えます。料金はAnthropicからご自身に請求されます。キーはこの端末の保護された領域に保存します。\n\n対象の文章はAnthropicのAPIに送信されます。患者さんを特定できる情報は送らず、所属施設の規程に従ってください。") }
            Section("モデル") { Picker("モデル", selection: $m.s.aiModel) { ForEach(Claude.models, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline).labelsHidden() }
            Section("メニューと指示文") {
                ForEach(m.s.ai.indices, id: \.self) { i in NavigationLink(m.s.ai[i].name) { EditPair(name: "名前", body2: "Claudeへの指示", a: m.s.ai[i].name, b: m.s.ai[i].prompt) { m.s.ai[i] = AiAction(name: $0, prompt: $1) } } }
                    .onDelete { m.s.ai.remove(atOffsets: $0) }.onMove { m.s.ai.move(fromOffsets: $0, toOffset: $1) }
                NavigationLink("追加する") { EditPair(name: "名前", body2: "Claudeへの指示", a: "", b: "") { m.s.ai.append(AiAction(name: $0, prompt: $1)) } }
            }
        }.toolbar { EditButton() }
    }
}
