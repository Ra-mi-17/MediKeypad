import UIKit

/// キーを押した音（playInputClick）を鳴らすには、inputView がこれに準拠している必要がある
extension UIInputView: @retroactive UIInputViewAudioFeedback { public var enableInputClicksWhenVisible: Bool { true } }

final class KeyboardViewController: UIInputViewController, KeysHost {
    private var engine: Engine?
    private var root: KeyboardRoot!
    private var heightC: NSLayoutConstraint?
    private var settings = Settings(), app = Settings()   // app: アプリで決めた値。settings: キーボード側の調節を重ねた値
    private var state = EngineState()
    private var selected = -1            // 変換キーで選択中の候補
    private var japanese = true
    private var page = "main"            // main / num / sym / sym2
    private var shift = 0                // 0:小文字 1:次の1文字だけ大文字 2:大文字固定
    private var direct = false           // パスワード・メールアドレス・数字など、変換せず直接入力する欄
    private var url = false              // URL の欄。検索欄を兼ねることがあるので候補は出すが、自動の大文字とピリオドは使わない
    private var kept: Bool?              // 英字だけの欄に入る前の言語（true: 日本語）
    private var adjusting = false        // 位置と高さを調節中
    private var dismissed = false        // 次の語の予測をたたんで、メニューを出している
    private var marked = false           // 入力欄に未確定文字列を出しているか
    private var shown = "", contextAtStart = ""
    private var seen = false, seenText = false   // 未確定の文字が入力欄に入ったのを、キーボードから確かめられたか
    private var rechecking = false
    private var settling = false         // unmarkText が入力欄に反映されるのを待っている
    private var edits: [(settle: Bool, run: () -> Void)] = []
    private var stamps: [Date] = []
    private var lastEdit = Date.distantPast, lastSpace = Date.distantPast, shiftAt = Date.distantPast
    private var lastTap: (key: Key, at: Date)?, tapIndex = 0
    private var task: Task<Void, Never>?
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private var proxy: UITextDocumentProxy { textDocumentProxy }
    private var local: UserDefaults { .standard }

    // ---- ライフサイクル ----

    override func viewDidLoad() {
        super.viewDidLoad()
        engine = Engine()
        root = KeyboardRoot(host: self, onCandidate: { [unowned self] in pick($0) }, onHold: { [unowned self] in hold($0) }, onExpand: { [unowned self] in toggleExpanded() }, onClose: { [unowned self] in dismissKeyboard() })
        // root を inputView にすると高さの指定が効かない（OSの既定の高さのままになる）ので、標準の view に貼り付ける
        root.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: view.leadingAnchor), root.trailingAnchor.constraint(equalTo: view.trailingAnchor), root.topAnchor.constraint(equalTo: view.topAnchor), root.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        root.globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        let c = root.heightAnchor.constraint(equalToConstant: 260); c.priority = UILayoutPriority(999); c.isActive = true; heightC = c
        reload(force: true)
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload(force: false); startInput() }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 画面の端のキーで、OSのジェスチャー判定待ちによる遅れが出ないようにする
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); task?.cancel(); finishComposing(); drain(); root.keys.cancelAll(); engine?.save() }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); updateSize() }
    override func didReceiveMemoryWarning() { super.didReceiveMemoryWarning(); engine?.save() }

    private func reload(force: Bool) {
        let now = [Store.settingsURL, Store.wordsURL, Store.addonURL, Store.eraseURL].map(Store.stamp)
        if !force && now == stamps { return }
        let old = stamps; stamps = now; app = Store.load(); tune()
        if let e = engine {
            e.set(Engine.medical, settings.medicalLevel); e.set(Engine.fuzzy, settings.fuzzy ? 1 : 0); e.set(Engine.learn, settings.learn ? 1 : 0); e.set(Engine.predict, settings.predict ? 1 : 0)
            if force || old[1] != now[1] { e.load(0, Store.wordsURL) }
            if force || old[2] != now[2] { e.load(1, Store.addonURL) }
            // アプリの「学習内容を消す」は印のファイルで伝わる
            if now[3] > .distantPast, now[3].timeIntervalSince1970 > local.double(forKey: "erased") { e.clearHistory(); local.set(now[3].timeIntervalSince1970, forKey: "erased") }
        }
        updateLayout()
    }

    /// 片手モードと位置・高さは、キーボード側でも変えられる。
    /// 「フルアクセス」なしではアプリの設定を書き換えられないので、キーボード側に保存して重ねる
    private func tune() {
        if (app.placeAt ?? 0) > local.double(forKey: "tuneAt") { local.removeObject(forKey: "tune") }   // アプリで設定し直したらそちらを優先する
        let t = local.dictionary(forKey: "tune") ?? [:]
        settings = app
        if let v = t["oneHanded"] as? String { settings.oneHanded = v }
        for (k, p) in Self.sizes { if let v = t[k] as? Double { settings[keyPath: p] = v } }
        root.apply(settings)
    }
    private static let sizes: [String: WritableKeyPath<Settings, Double>] = ["height": \.height, "heightLandscape": \.heightLandscape, "bottomGap": \.bottomGap, "bottomGapLandscape": \.bottomGapLandscape]
    private func tune(_ k: String, _ v: Any) {
        var t = local.dictionary(forKey: "tune") ?? [:]; t[k] = v
        local.set(t, forKey: "tune"); local.set(Date().timeIntervalSince1970, forKey: "tuneAt"); tune(); updateSize()
    }
    private func adjust(gap: Double = 0, height: Double = 0) {
        let side = root.landscape ? "Landscape" : ""
        if gap != 0 { tune("bottomGap" + side, min(max(settings[keyPath: Self.sizes["bottomGap" + side]!] + gap, 0), 160)) }
        if height != 0 { tune("height" + side, min(max(((settings[keyPath: Self.sizes["height" + side]!] + height) * 100).rounded() / 100, 0.7), 1.4)) }
    }

    private func startInput() {
        let types: [UIKeyboardType] = [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad]
        let type = proxy.keyboardType ?? .default, numeric = types.contains(type)
        url = type == .URL; direct = numeric || type == .emailAddress || proxy.isSecureTextEntry == true
        if !direct && type != .asciiCapable { japanese = kept ?? japanese; kept = nil } else if !numeric && kept == nil { kept = japanese; japanese = false }
        page = numeric ? "num" : "main"; shift = 0; selected = -1; adjusting = false; dismissed = false; marked = false
        engine?.clear(); engine?.resetContext(); closePanel()
        root.globe.isHidden = !needsInputModeSwitchKey
        updateLayout(); autoCapitalize(); refresh()
    }

    private func updateSize() {
        let s = view.window?.screen.bounds ?? UIScreen.main.bounds
        root.landscape = s.width > s.height
        let h = root.preferredHeight
        if heightC?.constant != h { heightC?.constant = h; root.setNeedsLayout() }
    }

    private func updateLayout() {
        let lang = japanese ? "ja" : "en", style = japanese ? settings.jaLayout : settings.enLayout
        root.keys.setLayout(page == "num" ? "num_flick" : page == "sym" || page == "sym2" ? "\(lang)_\(page)" : "\(lang)_\(style)" + (style == "qwerty" && settings.numberRow ? "_num" : ""))
        engine?.mode(!japanese ? .english : style == "qwerty" && page != "num" ? .romaji : .kana)
        root.globe.isHidden = !needsInputModeSwitchKey || !root.keys.layout.keys.contains { $0.action == "undo" }
        root.setNeedsLayout(); updateSize()
    }

    // ---- 表示の更新 ----

    private typealias Entry = (name: String, act: (KeyboardViewController) -> Void)
    private static let menu: [Entry] = [
        ("絵文字", { $0.openPalette(true) }), ("記号", { $0.openPalette(false) }), ("定型文", { $0.openSnippets() }), ("AI", { $0.openAi() }), ("コピー履歴", { $0.openClips() }),
        ("片手", { $0.cycleHand() }), ("位置・高さ", { $0.adjusting = true; $0.root.toast("上へ・下へ: キーボードの位置\n縮める・広げる: キーの高さ") }), ("取り消し", { $0.undo() }), ("次のキーボード", { $0.advanceToNextInputMode() }), ("設定", { $0.root.toast("MediKeypadアプリを開いて設定してください") })]
    private static let adjustments: [Entry] = [
        ("完了", { $0.adjusting = false; $0.refresh() }), ("上へ", { $0.adjust(gap: 8) }), ("下へ", { $0.adjust(gap: -8) }), ("縮める", { $0.adjust(height: -0.05) }), ("広げる", { $0.adjust(height: 0.05) })]
    /// 候補欄にメニューを出しているか
    private var menu: Bool { dismissed || state.candidates.isEmpty }

    private var composing: Bool { engine?.composing ?? false }
    private func refresh() {
        state = direct ? EngineState() : engine?.state ?? EngineState()
        if root.panelTag == "candidates" && !composing { closePanel() }
        if composing { adjusting = false; dismissed = false }
        if adjusting { root.strip.set(Self.adjustments.map { Item(text: $0.name, chip: true) }); root.showExpand(false) }
        else if menu { root.strip.set(Self.menu.map { Item(text: $0.name, chip: true) }); root.showExpand(false) }
        else if !composing { root.strip.set([Item(text: "メニュー", chip: true)] + state.candidates.map(item)); root.showExpand(false) }   // 次の語の予測
        else {
            let l = state.candidates.map(item)
            root.strip.set(l, selected: selected); root.showExpand(true)
            if root.panelTag == "candidates" { (root.panel as? ItemsView)?.set(l, selected: selected) }
        }
        root.keys.setNeedsDisplay()
    }
    private func item(_ c: Candidate) -> Item { Item(text: c.text.replacingOccurrences(of: "\n", with: " "), note: c.note, marked: c.medical) }

    /// 入力欄への操作を順番に行う。
    /// unmarkText と次の操作を同時に送ると順番が入れ替わることがあるため、unmarkText のあとは少し待つ
    private func edit(settle: Bool = false, _ run: @escaping () -> Void) {
        lastEdit = Date()
        if settling { edits.append((settle, run)); return }
        run()
        if settle { settling = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.settled() } }
    }
    private func settled() {
        settling = false
        while !settling, !edits.isEmpty { let e = edits.removeFirst(); edit(settle: e.settle, e.run) }
    }
    private func drain() { let l = edits; edits = []; l.forEach { $0.run() } }

    /// 未確定文字列を入力欄に反映する
    private func showComposing() {
        guard let e = engine else { return }
        if marked { observe() } else { contextAtStart = proxy.documentContextBeforeInput ?? ""; seen = false; seenText = false }
        lastEdit = Date(); state = e.state
        let pick = state.candidates.indices.contains(selected) ? state.candidates[selected] : nil
        let raw = state.text as NSString
        shown = pick.map { $0.text + raw.substring(from: min($0.consumed, raw.length)) } ?? state.text
        let head = pick.map { ($0.text as NSString).length } ?? (state.range < raw.length ? state.range : 0), len = (shown as NSString).length
        let text = shown, range = head > 0 && head < len ? NSRange(location: 0, length: head) : NSRange(location: len, length: 0)
        marked = !text.isEmpty
        edit(settle: text.isEmpty) { [unowned self] in proxy.setMarkedText(text, selectedRange: range); if text.isEmpty { proxy.unmarkText() } }
        refresh()
    }
    private func commit(_ s: String) {
        // 未確定文字列があれば、insertText がそれを置き換えて確定する。
        // （setMarkedText + unmarkText で確定すると、続けて打った未確定文字が画面に出ないことがある）
        marked = false
        edit { [unowned self] in proxy.insertText(s) }
    }
    private func finishComposing() { if marked { marked = false; edit(settle: true) { [unowned self] in proxy.unmarkText() } }; engine?.clear(); selected = -1 }

    private func pick(_ i: Int) {
        if adjusting { Self.adjustments[i].act(self); return }
        if dropIfErased() { return }
        if menu { Self.menu[i].act(self); refresh(); return }
        if composing { feedback(); choose(i) } else if i == 0 { dismissed = true; refresh() } else { feedback(); choose(i - 1) }
    }
    private func choose(_ i: Int) {
        guard let e = engine else { return }
        commit(e.select(i)); selected = -1
        if composing { showComposing() } else { refresh() }
        autoCapitalize()
    }
    private func hold(_ i: Int) {
        let i = composing ? i : i - 1   // 予測の前には「メニュー」が並ぶ
        guard !adjusting, !menu, state.candidates.indices.contains(i) else { return }
        let c = state.candidates[i]
        if engine?.forget(i) == true { root.toast("「\(c.text)」を学習から削除しました"); refresh() } else { root.toast(c.medical ? "医学用語辞書の語です" : "標準辞書の語です") }
    }
    /// 選択中の候補、または未確定文字列を確定する
    private func flush() { if composing { commit(take()); refresh() } }
    /// 確定する文字列を取り出す（続く空白や記号と1回で入力するため、入力欄にはまだ送らない）
    private func take() -> String {
        guard let e = engine, composing else { return "" }
        var s = selected >= 0 ? e.select(selected) : ""
        if composing { s += e.commitRaw() }
        selected = -1; return s
    }

    // ---- キー操作 ----

    func keyDown(_ k: Key) { feedback() }
    private func feedback() {
        if settings.sound { UIDevice.current.playInputClick() }
        if settings.haptic > 0 && hasFullAccess { haptic.impactOccurred(intensity: [0, 0.4, 0.7, 1][min(settings.haptic, 3)]) }
    }

    func label(_ k: Key) -> String {
        switch k.action {
        case "space": return composing && japanese ? "変換" : japanese ? "空白" : "space"
        case "enter":
            if composing && japanese { return "確定" }
            switch proxy.returnKeyType ?? .default {
            case .search, .google, .yahoo: return "検索"
            case .send: return "送信"
            case .go: return "実行"
            case .next: return "次へ"
            case .done: return "完了"
            default: return "改行"
            }
        case "mode": return japanese ? "あ/A" : "A/あ"
        case "shift": return shift == 2 ? "⇪" : "⇧"
        case "undo": return needsInputModeSwitchKey ? "🌐" : k.t
        case "": return shift > 0 && isLower(k.text(0)) ? k.text(0).uppercased() : k.t
        default: return k.t
        }
    }
    private func isLower(_ s: String) -> Bool { s.utf8.count == 1 && (97...122).contains(s.utf8.first!) }
    func active(_ k: Key) -> Bool { k.action == "shift" && shift > 0 }
    func showGuide(_ k: Key, _ r: CGRect, _ dir: Int) { root.guide(k, r, dir) }
    func hideGuide() { root?.hideGuide() }

    func longPress(_ k: Key) -> Bool {
        switch k.action {
        case "mode": advanceToNextInputMode(); return true
        case "shift": shift = 2; root.keys.setNeedsDisplay(); return true
        case "num": openPalette(false); return true
        default: return false
        }
    }
    func cursorDrag(_ steps: Int) { flush(); moveCursor(steps) }
    private func moveCursor(_ n: Int) { edit { [unowned self] in proxy.adjustTextPosition(byCharacterOffset: n) }; if !settling { lastEdit = .distantPast } }

    func key(_ k: Key, _ dir: Int, repeated: Bool) {
        dismissed = false; dropIfErased()
        switch k.action {
        case "": character(k, dir); return
        case "backspace": if dir == 1 { deleteLine() } else { backspace() }
        case "space": space()
        case "enter": enter()
        case "modify": if composing, selected < 0, engine?.modifyLast() == true { showComposing() } else if !japanese { shift = shift == 0 ? 1 : 0; refresh() }
        case "undo": undo()
        case "left", "right": let d = k.action == "left" ? -1 : 1; if composing, japanese, state.text.contains(where: { $0.isLetter || $0.isNumber }) { selected = -1; engine?.moveRange(d); showComposing() } else { flush(); moveCursor(d) }   // 「（）」の後の ← などは、確定してカーソルを動かす
        case "shift": shift = shift == 2 ? 0 : shift == 1 ? (Date().timeIntervalSince(shiftAt) < 0.35 ? 2 : 0) : 1; shiftAt = Date(); refresh()
        case "mode": flush(); japanese.toggle(); page = "main"; shift = 0; updateLayout(); autoCapitalize(); refresh()
        case "num", "sym", "sym2", "main": page = k.action; updateLayout(); refresh()
        default: break
        }
        lastTap = nil
    }

    private func character(_ k: Key, _ dir: Int) {
        var s = k.text(dir); if s.isEmpty { return }
        // トグル入力（同じキーの連打で あ→い→う）
        if settings.toggleInput, dir == 0, !k.cycle.isEmpty, !direct {
            if let p = lastTap, p.key === k, Date().timeIntervalSince(p.at) < 1, composing {
                tapIndex = (tapIndex + 1) % k.cycle.count; lastTap = (k, Date()); engine?.replaceLast(String(k.cycle[tapIndex])); showComposing(); return
            }
            tapIndex = 0; lastTap = (k, Date())
        } else { lastTap = nil }
        if shift > 0 && isLower(s) { s = s.uppercased(); if shift == 1 { shift = 0 } }
        var head = selected >= 0 ? take() : ""   // 変換中に続きを打つと、選んだ候補で確定する
        guard !direct, let e = engine else { commit(head + s); refresh(); return }
        // 数字も記号も入力中にする。語と記号の切れ目では、先に前の分を確定する
        if composing && !e.continues(s) { head += take() }
        if !head.isEmpty { commit(head) }
        if !e.composing, let c = s.first, c.isASCII, c.isNumber { e.setBefore(String((proxy.documentContextBeforeInput ?? "").suffix(40))) }   // 「体重」の後なら kg を出す
        e.input(s); showComposing()
    }

    private func backspace() {
        if selected >= 0 { selected = -1; showComposing() } else if composing { engine?.backspace(); showComposing() }
        else { engine?.resetContext(); erase(1); refresh(); autoCapitalize() }
    }
    /// 削除キーの左フリック: 未確定文字、または行頭までをまとめて消す
    private func deleteLine() {
        if composing { engine?.clear(); selected = -1; showComposing(); return }
        let before = proxy.documentContextBeforeInput ?? "", line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        engine?.resetContext(); erase(max(1, line.count)); refresh()
    }
    private func erase(_ n: Int) { edit { [unowned self] in for _ in 0..<n { proxy.deleteBackward() } } }
    private func space() {
        if composing && japanese { if !state.candidates.isEmpty { selected = (selected + 1) % state.candidates.count; showComposing() }; return }
        if composing { commit(take() + " "); lastSpace = Date(); engine?.resetContext(); refresh(); autoCapitalize(); return }
        let tail = Array((proxy.documentContextBeforeInput ?? "").suffix(2))
        if !japanese, settings.doubleSpace, !direct, !url, Date().timeIntervalSince(lastSpace) < 0.6, tail.count == 2, tail[0].isLetter || tail[0].isNumber, tail[1] == " " { erase(1); commit(". "); lastSpace = .distantPast }
        else { commit(japanese && !direct ? "　" : " "); lastSpace = Date() }
        engine?.resetContext(); refresh(); autoCapitalize()
    }
    private func enter() { if composing && japanese { flush(); return }; let head = take(); engine?.resetContext(); commit(head + "\n"); refresh(); autoCapitalize() }

    /// 直前の確定を取り消して未確定に戻す
    private func undo() {
        guard let e = engine else { return }
        if selected >= 0 { selected = -1; showComposing(); return }
        let had = composing, text = e.undo()
        if text.isEmpty { return }
        if had { marked = false; edit(settle: true) { [unowned self] in proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0)); proxy.unmarkText() } }
        if (proxy.documentContextBeforeInput ?? "").hasSuffix(text) || had { erase(text.count); showComposing() } else { e.clear(); refresh() }
    }

    private func autoCapitalize() {
        guard !japanese, !direct, !url, settings.autoCap, shift != 2, !composing else { return }
        let before = proxy.documentContextBeforeInput ?? "", end = before.last(where: { $0 != " " })
        let start = before.isEmpty || before.hasSuffix("\n") || (before.hasSuffix(" ") && (end.map { ".!?".contains($0) } ?? true))
        let v = (proxy.autocapitalizationType ?? .sentences) != .none && start ? 1 : 0
        if shift != v { shift = v; root.keys.setNeedsDisplay() }
    }

    override func textDidChange(_ t: UITextInput?) { super.textDidChange(t); moved() }
    override func selectionDidChange(_ t: UITextInput?) { super.selectionDidChange(t); moved() }
    private func moved() {
        guard root != nil else { return }
        observe()
        guard Date().timeIntervalSince(lastEdit) > 0.4 else {
            // 自分の入力による変化と見分けられないので、少し後で確かめる（打ってすぐ送信ボタンを押したとき）
            if composing && !rechecking { rechecking = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.rechecking = false; self?.dropIfErased() } }
            return
        }
        if composing {
            // 利用者がカーソルを動かした、またはアプリが文字を消した
            let b = proxy.documentContextBeforeInput ?? ""
            if !b.hasSuffix(shown) && b != contextAtStart || erased { drop() }
        } else { engine?.resetContext(); refresh(); autoCapitalize() }
    }
    private func observe() {
        guard marked, !shown.isEmpty else { return }
        let b = proxy.documentContextBeforeInput ?? ""
        if b != contextAtStart && b.hasSuffix(shown) { seen = true }
        if proxy.hasText { seenText = true }
    }
    /// 送信ボタンなどで、アプリが未確定の文字ごと入力欄を空にしたか。
    /// 未確定の文字をキーボードに見せない入力欄もあるので、一度は見えたものがなくなったときだけ、消えたとみなす
    private var erased: Bool {
        let b = proxy.documentContextBeforeInput ?? ""
        return seen && !b.hasSuffix(shown) && (b.isEmpty || b == contextAtStart) || seenText && !proxy.hasText
    }
    /// 消えた文字を忘れる（忘れないと、次に打った文字の前に入ってしまう）
    private func drop() { finishComposing(); engine?.resetContext(); refresh() }
    @discardableResult private func dropIfErased() -> Bool {
        guard composing, marked, !settling, Date().timeIntervalSince(lastEdit) > 0.4, erased else { return false }
        drop(); return true
    }

    // ---- パネル ----

    private var palette: Palette { Palette(settings.theme) }
    private func closePanel() { task?.cancel(); root.setExpanded(false); root.show(panel: nil) }
    private func toggleExpanded() {
        if root.panel != nil { closePanel(); return }
        let v = ItemsView(.flow, onPick: { [unowned self] in choose($0) }, onHold: { [unowned self] in hold($0) }); v.style(palette)
        root.show(panel: v, tag: "candidates"); root.setExpanded(true); v.set(state.candidates.map(item), selected: selected)
    }
    private func insert(_ s: String) { commit(take() + s); engine?.resetContext() }
    private var back: Panel.Button { .init(label: "戻る") { [unowned self] in closePanel() } }

    private func openPalette(_ emoji: Bool) {
        flush(); root.show(panel: Panel.palette(palette, emoji: emoji, text: { [unowned self] in feedback(); insert($0) }, back: { [unowned self] in closePanel() }, delete: { [unowned self] in backspace() }))
    }
    private func openSnippets() {
        let s = settings.snippets
        root.show(panel: Panel.list(palette, "定型文（MediKeypadアプリで編集できます）", s.map(\.title), pick: { [unowned self] in insert(s[$0].text); closePanel() }, back))
    }

    /// iOS では裏でコピーを監視できないため、この画面を開いたときに今の内容を取り込む
    private func openClips() {
        guard hasFullAccess else { root.toast("設定 > 一般 > キーボードで「フルアクセスを許可」をオンにすると使えます"); return }
        struct Clip: Codable { let text: String, at: Date }
        var l = (local.data(forKey: "clips").flatMap { Store.decode([Clip].self, $0) } ?? []).filter { $0.at.timeIntervalSinceNow > -86400 }
        if let s = UIPasteboard.general.string, !s.isEmpty { l = Array(([Clip(text: String(s.prefix(5000)), at: Date())] + l.filter { $0.text != s }).prefix(30)) }
        local.set(settings.clipboard ? try? JSONEncoder().encode(l) : nil, forKey: "clips")
        root.show(panel: Panel.list(palette, l.isEmpty ? "コピーした文字はありません" : "コピー履歴（24時間で消えます）", l.map(\.text), pick: { [unowned self] in insert(l[$0].text); closePanel() }, back,
            .init(label: "すべて消去") { [unowned self] in local.removeObject(forKey: "clips"); closePanel() }))
    }

    /// AIの対象: 選択範囲 → なければカーソル前の文章
    private func openAi() {
        flush()
        guard hasFullAccess else { root.toast("設定 > 一般 > キーボードで「フルアクセスを許可」をオンにすると使えます"); return }
        if Store.apiKey.isEmpty { root.toast("MediKeypadアプリの「AI」でAPIキーを登録してください"); return }
        let sel = proxy.selectedText ?? "", before = proxy.documentContextBeforeInput ?? ""
        let target = sel.isEmpty ? (before.components(separatedBy: "\n\n").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : sel
        if target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { root.toast("文章を選ぶか入力してから使ってください"); return }
        root.show(panel: Panel.list(palette, "対象: \(target.replacingOccurrences(of: "\n", with: " "))\n※Claudeに送信されます。患者さんを特定できる情報は含めないでください", settings.ai.map(\.name), pick: { [unowned self] in runAi($0, target, !sel.isEmpty) }, back))
    }
    private func runAi(_ i: Int, _ target: String, _ selection: Bool) {
        let a = settings.ai[i], model = settings.aiModel
        root.show(panel: Panel(palette).title(a.name).body("処理しています…").bar(.init(label: "中止") { [unowned self] in closePanel() }))
        task = Task { @MainActor [weak self] in
            let r: Result<String, Error>
            do { r = .success(try await Claude.run(a.prompt, target, model: model)) } catch { r = .failure(error) }
            if !Task.isCancelled { self?.showAi(r, i, target, selection) }
        }
    }
    private func showAi(_ r: Result<String, Error>, _ i: Int, _ target: String, _ selection: Bool) {
        let name = settings.ai[i].name
        switch r {
        case .success(let text):
            root.show(panel: Panel(palette).title(name).body(text).bar(back,
                .init(label: "コピー") { [unowned self] in UIPasteboard.general.string = text; closePanel() },
                .init(label: "追記") { [unowned self] in if selection { moveCursor(1) }; insert(text); closePanel() },
                .init(label: "置き換え", accent: true) { [unowned self] in replace(text, target, selection) }))
        case .failure(let e):
            root.show(panel: Panel(palette).title(name).body(e.localizedDescription).bar(back, .init(label: "やり直す", accent: true) { [unowned self] in runAi(i, target, selection) }))
        }
    }
    private func replace(_ text: String, _ target: String, _ selection: Bool) {
        if selection { if proxy.selectedText != target { root.toast("選択範囲が変わったため置き換えできません"); return } }
        else {
            let before = proxy.documentContextBeforeInput ?? ""
            guard let r = before.range(of: target, options: .backwards), before[r.upperBound...].allSatisfy(\.isWhitespace) else { root.toast("文章が変わったため置き換えできません"); return }
            erase(before[r.lowerBound...].count)
        }
        insert(text); closePanel(); refresh()
    }

    private func cycleHand() {
        let now = settings.oneHanded, n = now == "off" ? "right" : now == "right" ? "left" : "off"
        tune("oneHanded", n)
    }
}
