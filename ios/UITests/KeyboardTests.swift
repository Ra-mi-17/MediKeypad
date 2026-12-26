import XCTest

/// 設定アプリでキーボードを有効にし、実際にキーを押して変換結果を確かめる
final class KeyboardTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let d = ProcessInfo.processInfo.environment["SHOT_DIR"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: d).appendingPathComponent(name + ".png")) }
    }
    private func launch(_ args: String...) -> XCUIApplication { let a = XCUIApplication(); a.launchArguments = ["-mkReset"] + args; a.launch(); return a }

    /// 設定アプリの行を探して押す（見えるまで右側の一覧を送る）
    @discardableResult private func open(_ labels: String..., tries: Int = 6) -> Bool {
        let p = NSCompoundPredicate(orPredicateWithSubpredicates: labels.map { NSPredicate(format: "label ==[c] %@ OR label BEGINSWITH[c] %@ OR identifier == %@", $0, $0 + ",", $0) })
        for _ in 0..<tries {
            for q in [settings.buttons, settings.cells, settings.staticTexts] {
                let e = q.matching(p).firstMatch
                if e.exists && e.isHittable { e.tap(); sleep(1); return true }
            }
            settings.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.75)).press(forDuration: 0.05, thenDragTo: settings.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.45))); sleep(1)
        }
        return false
    }
    private func enableKeyboard(_ app: XCUIApplication) {
        guard app.buttons["設定を開く"].waitForExistence(timeout: 5) else { return }   // すでに有効
        settings.terminate(); settings.launch(); sleep(2)
        XCTAssertTrue(open("com.apple.settings.general", "General"), settings.debugDescription)
        XCTAssertTrue(open("Keyboard"), settings.debugDescription)
        XCTAssertTrue(open("Keyboards"), settings.debugDescription)
        if !settings.staticTexts["MediKeypad"].exists {
            XCTAssertTrue(open("AddNewKeyboard", "Add New Keyboard...", "Add New Keyboard…"), settings.debugDescription)
            XCTAssertTrue(open("MediKeypad"), settings.debugDescription)
        }
        shot("settings"); app.activate()
    }
    private func focus(_ app: XCUIApplication, key: String, _ field: XCUIElement? = nil) {
        let f = field ?? app.descendants(matching: .any)["trial"].firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 10)); f.tap()
        let k = app.descendants(matching: .any)[key].firstMatch
        for _ in 0..<5 {
            if k.waitForExistence(timeout: 8) { return }
            // 初回だけ出るキーボードの説明を閉じ、次のキーボードへ切り替える
            for b in ["Continue", "続ける"] where app.buttons[b].exists { app.buttons[b].firstMatch.tap() }
            for b in ["次のキーボード", "Next keyboard", "Next Keyboard"] where app.buttons[b].exists { app.buttons[b].firstMatch.tap(); break }   // 標準キーボードの切り替えキー
        }
        shot("no_keyboard"); XCTFail("キーボードが出ません\n" + app.debugDescription)
    }
    private func tap(_ app: XCUIApplication, _ keys: String...) { for k in keys { app.descendants(matching: .any)["mk-" + k].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() } }
    private func flick(_ app: XCUIApplication, _ key: String, _ dx: CGFloat, _ dy: CGFloat) {
        let c = app.descendants(matching: .any)["mk-" + key].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.02, thenDragTo: c.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .fast, thenHoldForDuration: 0)
    }
    private func value(_ app: XCUIApplication) -> String { sleep(1); return app.descendants(matching: .any)["trial"].firstMatch.value as? String ?? "" }

    func test1Flick() {
        let app = launch(); enableKeyboard(app); focus(app, key: "mk-あ"); shot("flick")
        flick(app, "さ", -60, 0); flick(app, "わ", 0, -60); flick(app, "か", -60, 0); flick(app, "わ", 0, -60); flick(app, "か", 0, 60); flick(app, "あ", 0, -60); flick(app, "さ", 0, 60); flick(app, "か", 0, -60)
        XCTAssertEqual(value(app), "しんきんこうそく"); shot("flick_candidates")
        tap(app, "space"); shot("flick_convert"); tap(app, "enter"); XCTAssertEqual(value(app), "心筋梗塞")
        tap(app, "backspace"); XCTAssertEqual(value(app), "心筋梗")
        // 英語
        tap(app, "mode"); tap(app, "f", "e", "v", "e", "r"); shot("english"); tap(app, "space"); XCTAssertTrue(value(app).hasSuffix("心筋梗fever "), value(app))
    }
    /// iPadなど🌐を出す機種では「↶」キーが🌐になるので、メニューの「取り消し」を使う
    private func undo(_ app: XCUIApplication) {
        let m = app.descendants(matching: .any)["mk-item-取り消し"].firstMatch
        if !m.exists { app.descendants(matching: .any)["mk-item-メニュー"].firstMatch.tap(); sleep(1) }
        if m.exists { m.tap() } else { tap(app, "undo") }
    }
    /// Webページの入力欄（電子カルテなど）
    func test1Web() {
        enableKeyboard(launch())
        let app = launch("-mkWeb"), f = app.webViews.textViews.firstMatch; focus(app, key: "mk-あ", f)
        func text() -> String { sleep(1); return f.value as? String ?? "" }
        tap(app, "あ", "space"); var want = text(); XCTAssertFalse(want.isEmpty); tap(app, "か"); want += "か"; XCTAssertEqual(text(), want); shot("web")
        tap(app, "enter"); XCTAssertEqual(text(), want); tap(app, "backspace"); want.removeLast(); XCTAssertEqual(text(), want)
        tap(app, "mode", "a", "space"); XCTAssertEqual(text().replacingOccurrences(of: "\u{a0}", with: " ").lowercased(), want + "a ")
        // URLの欄: 言語はそのままで、候補を出す
        tap(app, "mode"); let u = app.webViews.textFields.firstMatch; focus(app, key: "mk-あ", u); tap(app, "あ"); sleep(1); shot("url")
        XCTAssertFalse(app.descendants(matching: .any)["mk-item-絵文字"].exists)
        tap(app, "space", "enter"); sleep(1); let v = u.value as? String ?? ""; XCTAssertFalse(v.isEmpty); tap(app, "mode", "a"); sleep(1); XCTAssertEqual(u.value as? String, v + "a")
    }
    /// 確定と次の操作が続けて起こる場面で、文字の順番が保たれるか
    func test1Order() {
        let app = launch(); enableKeyboard(app); focus(app, key: "mk-あ")
        tap(app, "あ", "space"); var want = value(app); tap(app, "、。?!"); want += "、"; XCTAssertEqual(value(app), want)         // 変換中に句読点
        tap(app, "か", "space"); want = value(app); tap(app, "さ"); want += "さ"; XCTAssertEqual(value(app), want); shot("order_next")   // 変換中に次の文字
        tap(app, "enter"); XCTAssertEqual(value(app), want)
        tap(app, "た", "enter"); undo(app); want += "た"; XCTAssertEqual(value(app), want); tap(app, "enter"); XCTAssertEqual(value(app), want)   // 取り消して入れ直す
        flick(app, "さ", -60, 0); flick(app, "わ", 0, -60); flick(app, "か", -60, 0); flick(app, "わ", 0, -60); flick(app, "か", 0, 60); flick(app, "あ", 0, -60); flick(app, "さ", 0, 60); flick(app, "か", 0, -60)
        app.descendants(matching: .any)["mk-item-心"].firstMatch.tap(); want += "心きんこうそく"; XCTAssertEqual(value(app), want)          // 一部だけ確定
        tap(app, "enter"); XCTAssertEqual(value(app), want)
        shot("order")
    }
    /// 記号と数字も入力中になり、候補が出るか
    func test1Symbols() {
        let app = launch(); enableKeyboard(app); focus(app, key: "mk-あ")
        func item(_ s: String) -> XCUIElement { app.descendants(matching: .any)["mk-item-" + s].firstMatch }
        flick(app, "や", -60, 0); sleep(1); shot("symbol_ja"); XCTAssertTrue(item("「」").exists); item("「」").tap(); XCTAssertEqual(value(app), "「」")
        tap(app, "left", "あ", "enter"); XCTAssertEqual(value(app), "「あ」"); tap(app, "right")
        tap(app, "、。?!", "あ", "enter"); XCTAssertEqual(value(app), "「あ」、あ")
        tap(app, "mode"); tap(app, "o", "k", ","); sleep(1); shot("symbol_en"); XCTAssertFalse(item("絵文字").exists)
        flick(app, "q", 0, -60); flick(app, "w", 0, -60); sleep(1); shot("digit_en"); XCTAssertFalse(item("絵文字").exists)
        tap(app, "enter"); XCTAssertEqual(value(app).lowercased(), "「あ」、あok,12\n")   // 英語は、確定と改行を1回で行う
    }
    /// 数字の前の項目名に合う単位が候補に出るか（英字と空白の後なので、入力欄から項目名を読み取れているかも分かる）
    func test1Units() {
        let app = launch(); enableKeyboard(app); focus(app, key: "mk-あ")
        func item(_ s: String) -> XCUIElement { app.descendants(matching: .any)["mk-item-" + s].firstMatch }
        tap(app, "mode"); tap(app, "h", "r", "space"); flick(app, "u", 0, -60); flick(app, "w", 0, -60); sleep(1); shot("unit_hr")
        XCTAssertTrue(item("72/min").exists); item("72/min").tap(); XCTAssertEqual(value(app).lowercased(), "hr 72/min")
    }
    /// 背景画像があっても、広げた候補や絵文字の下地が候補欄と同じ色になるか（1色の画像を背景にして、画面の色を比べる）
    func test3Expand() {
        let app = launch("-mkPhoto"); enableKeyboard(app); focus(app, key: "mk-あ")
        func e(_ s: String) -> XCUIElement { app.descendants(matching: .any)[s].firstMatch }
        func colors(_ ys: [CGFloat]) -> [[Int]] {
            let i = XCUIScreen.main.screenshot().image.cgImage!, k = CGFloat(i.width) / app.frame.width
            return ys.map { y in
                var b = [UInt8](repeating: 0, count: 4)
                let c = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.draw(i.cropping(to: CGRect(x: ((app.frame.width - 2) * k).rounded(), y: (y * k).rounded(), width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return b.prefix(3).map(Int.init)
            }
        }
        func distance(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.max()! }
        flick(app, "さ", -60, 0); sleep(1)
        let bar = e("mk-close").frame, ys = [bar.midY, bar.maxY + 30, bar.maxY + 150], closed = colors(ys); shot("photo")
        XCTAssertGreaterThan(distance(closed[0], closed[1]), 60, "\(closed)")   // キー面は画像のまま
        e("mk-item-▾").tap(); sleep(1); let open = colors(ys); shot("photo_expanded")
        for c in open { XCTAssertLessThan(distance(c, closed[0]), 8, "\(open) \(closed)") }
        e("mk-item-▴").tap(); sleep(1); XCTAssertLessThan(distance(colors(ys)[1], closed[1]), 8)
        tap(app, "enter"); if e("mk-item-メニュー").exists { e("mk-item-メニュー").tap(); sleep(1) }
        e("mk-item-絵文字").tap(); sleep(1); XCTAssertLessThan(distance(colors([bar.maxY + 100])[0], closed[0]), 8); shot("photo_emoji")
    }
    /// 未確定のまま送信して入力欄が空になったとき、前の文字が次の入力に混ざらないか
    private func chat(_ mode: String) {
        enableKeyboard(launch())
        let app = launch("-mkChat", mode), f = app.descendants(matching: .any)["chat"].firstMatch; focus(app, key: "mk-あ", f)
        func text() -> String { sleep(1); let v = f.value as? String ?? ""; return v == "本文" ? "" : v }
        func send(_ want: String) { app.buttons["送信"].firstMatch.tap(); sleep(1); XCTAssertTrue(app.staticTexts["済:" + want].exists, "\(mode) 送信した文: \(want)\n" + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " / ")) }
        tap(app, "か", "さ"); XCTAssertEqual(text(), "かさ", mode); send("かさ"); shot("chat_" + mode); XCTAssertEqual(text(), "", mode)
        tap(app, "た"); XCTAssertEqual(text(), "た", mode); tap(app, "な"); XCTAssertEqual(text(), "たな", mode)
        tap(app, "space"); send(text()); tap(app, "は"); XCTAssertEqual(text(), "は", mode)              // 変換中に送信
        tap(app, "enter", "ま", "enter"); XCTAssertEqual(text(), "はま", mode); tap(app, "や"); send("はまや"); tap(app, "ら"); XCTAssertEqual(text(), "ら", mode)   // 確定した文に続く未確定
        tap(app, "ら"); app.buttons["送信"].firstMatch.tap(); sleep(1); tap(app, "か", "enter"); XCTAssertEqual(text(), "か", mode)   // 打ってすぐ送信
        shot("chat_done_" + mode)
    }
    func test3ChatSwiftUI() { chat("swiftui") }
    func test3ChatTextView() { chat("textview") }
    func test3ChatTextField() { chat("textfield") }
    /// Webページ: 送信ボタンを押すとキーボードが閉じる。欄を押し直して入力する。
    /// （キーボードを開いたまま欄を空にするページでは、iOSがキーボードに何も知らせず、その後の入力も欄に入らないため、ここでは試せない）
    func test3ChatWeb() {
        enableKeyboard(launch())
        let app = launch("-mkChat", "web"), f = app.webViews.textViews.firstMatch
        func text() -> String { sleep(1); return f.value as? String ?? "" }
        for (keys, want) in [(["か", "さ"], "かさ"), (["た", "な"], "たな")] {
            focus(app, key: "mk-あ", f); for k in keys { tap(app, k) }
            XCTAssertEqual(text(), want); app.buttons["送信"].firstMatch.tap(); sleep(2); XCTAssertTrue(app.staticTexts["済:" + want].exists); XCTAssertEqual(text(), "")
        }
        focus(app, key: "mk-あ", f); tap(app, "は"); XCTAssertEqual(text(), "は"); tap(app, "enter"); XCTAssertEqual(text(), "は"); shot("chat_done_web")
    }
    func test2Romaji() {
        let app = launch("-mkLayout", "qwerty"); enableKeyboard(app); focus(app, key: "mk-q")
        for c in "kouketuatu" { tap(app, String(c)) }
        XCTAssertEqual(value(app), "こうけつあつ"); tap(app, "space"); shot("qwerty"); tap(app, "enter"); XCTAssertEqual(value(app), "高血圧")
    }
    func test3Panels() {
        let app = launch("-mkTheme", "夜勤"); enableKeyboard(app); focus(app, key: "mk-あ"); shot("dark")
        app.descendants(matching: .any)["mk-item-絵文字"].firstMatch.tap(); sleep(1); shot("emoji")
        app.buttons["戻る"].firstMatch.tap(); app.descendants(matching: .any)["mk-item-定型文"].firstMatch.tap(); sleep(1); shot("snippets")
        app.buttons["戻る"].firstMatch.tap(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); shot("landscape")
    }
    /// 閉じるボタンと、位置・高さの調節
    func test3Place() {
        let app = launch(); enableKeyboard(app); focus(app, key: "mk-あ")
        func e(_ s: String) -> XCUIElement { app.descendants(matching: .any)[s].firstMatch }
        let before = e("mk-あ").frame.minY
        e("mk-item-位置・高さ").tap(); sleep(1); shot("adjust")
        for _ in 0..<4 { e("mk-item-上へ").tap() }
        sleep(1); shot("raised"); XCTAssertEqual(e("mk-あ").frame.minY, before - 32, accuracy: 2)
        tap(app, "あ", "enter"); XCTAssertEqual(value(app), "あ"); shot("predictions")
        if e("mk-item-メニュー").exists { e("mk-item-メニュー").tap(); sleep(1); XCTAssertTrue(e("mk-item-絵文字").exists) }
        e("mk-close").tap(); sleep(2); XCTAssertFalse(e("mk-あ").exists); shot("closed")
        focus(app, key: "mk-あ"); XCTAssertEqual(e("mk-あ").frame.minY, before - 32, accuracy: 2)   // 開き直しても残る
        // アプリで設定し直すと、そちらに戻る
        e("mk-close").tap(); sleep(1); app.staticTexts["見た目"].tap(); sleep(1); app.buttons["高さ"].tap(); sleep(1); shot("look_place")
        app.sliders.element(boundBy: 0).adjust(toNormalizedSliderPosition: 0.3); app.sliders.element(boundBy: 0).adjust(toNormalizedSliderPosition: 0)
        app.navigationBars.buttons.firstMatch.tap(); sleep(1); focus(app, key: "mk-あ"); sleep(1); XCTAssertEqual(e("mk-あ").frame.minY, before, accuracy: 12); shot("reset")
    }
    func test4Settings() {
        let app = launch(); app.staticTexts["見た目"].tap(); sleep(1); shot("look")
        app.descendants(matching: .any)["preview"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap(); sleep(1); shot("look_color")
        XCTAssertTrue(app.buttons["文字キー"].isSelected)
        let red = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'color-'")).element(boundBy: 21); red.tap(); sleep(1); XCTAssertTrue(red.isSelected); shot("look_painted")
        app.buttons["元に戻す"].tap(); sleep(1); XCTAssertFalse(red.isSelected)
        for (n, i) in [("背景", "look_bg"), ("形", "look_shape"), ("高さ", "look_height"), ("テーマ", "look")] { app.segmentedControls.buttons[n].firstMatch.tap(); sleep(1); shot(i) }
        app.navigationBars.buttons.firstMatch.tap(); app.staticTexts["辞書と学習"].tap(); sleep(1); shot("words")
    }
}
