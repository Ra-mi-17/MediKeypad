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

    private func enableKeyboard(_ app: XCUIApplication) {
        let open = app.buttons["設定を開く"]
        guard open.waitForExistence(timeout: 5) else { return }   // すでに有効
        open.tap()
        let row = settings.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Keyboards", "キーボード"])).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), settings.debugDescription); row.tap()
        let sw = settings.switches["MediKeypad"].firstMatch
        XCTAssertTrue(sw.waitForExistence(timeout: 10), settings.debugDescription)
        // 行全体が1つの要素なので、右端のつまみを押す
        if sw.value as? String != "1" { sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        sleep(1); shot("settings"); app.activate()
    }
    private func focus(_ app: XCUIApplication, key: String) {
        let f = app.descendants(matching: .any)["trial"].firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 10)); f.tap()
        let k = app.descendants(matching: .any)[key].firstMatch
        for _ in 0..<5 {
            if k.waitForExistence(timeout: 4) { return }
            // 初回だけ出るキーボードの説明を閉じ、次のキーボードへ切り替える
            for b in ["Continue", "続ける"] where app.buttons[b].exists { app.buttons[b].tap() }
            for b in ["Next keyboard", "次のキーボード", "Next Keyboard"] where app.buttons[b].exists { app.buttons[b].tap(); break }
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
        tap(app, "mode"); tap(app, "f", "e", "v", "e", "r"); shot("english"); tap(app, "space"); XCTAssertTrue(value(app).hasSuffix("fever "), value(app))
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
    func test4Settings() {
        let app = launch(); app.staticTexts["見た目"].tap(); sleep(1); shot("look")
        app.navigationBars.buttons.firstMatch.tap(); app.staticTexts["辞書と学習"].tap(); sleep(1); shot("words")
    }
}
