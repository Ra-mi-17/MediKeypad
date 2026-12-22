import UIKit

protocol KeysHost: AnyObject {
    func keyDown(_ k: Key)
    func key(_ k: Key, _ dir: Int, repeated: Bool)
    func longPress(_ k: Key) -> Bool
    func cursorDrag(_ steps: Int)
    func label(_ k: Key) -> String
    func active(_ k: Key) -> Bool
    func showGuide(_ k: Key, _ r: CGRect, _ dir: Int)
    func hideGuide()
}

/// キー面の描画とタッチ処理。複数の指（転がし打ち）に対応する
final class KeysView: UIView {
    private final class Press {
        let key: Key, start: CGPoint; var dir = 0, fired = false, dragging = false, dragX: CGFloat, timer: Timer?
        init(_ k: Key, _ p: CGPoint) { key = k; start = p; dragX = p.x }
    }
    private final class KeyElement: UIAccessibilityElement {
        var act: () -> Void = {}
        override func accessibilityActivate() -> Bool { act(); return true }
    }

    weak var host: KeysHost?
    private(set) var name = "ja_flick"
    private(set) var layout: KeyLayout
    var palette = Palette(Theme()) { didSet { setNeedsDisplay() } }
    var sensitivity: CGFloat = 1
    private var presses: [ObjectIdentifier: Press] = [:]
    private var order: [ObjectIdentifier] = []

    init(host: KeysHost?) {
        self.host = host; layout = KeyLayout.all["ja_flick"]!
        super.init(frame: .zero)
        isMultipleTouchEnabled = true; isOpaque = false; backgroundColor = .clear; contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    func setLayout(_ n: String) { guard n != name, let l = KeyLayout.all[n] else { return }; cancelAll(); name = n; layout = l; elements = nil; setNeedsDisplay(); UIAccessibility.post(notification: .layoutChanged, argument: nil) }
    func bounds(of k: Key) -> CGRect {
        let cw = bounds.width / layout.cols, rh = bounds.height / CGFloat(layout.rows)
        return CGRect(x: k.x * cw, y: k.y * rh, width: k.w * cw, height: k.h * rh)
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), let host else { return }
        let p = palette, t = p.t, rowH = bounds.height / CGFloat(layout.rows)
        for k in layout.keys {
            let b = bounds(of: k).insetBy(dx: t.gap * (layout.flick ? 1 : 0.9), dy: t.gap * 1.2)
            let pressed = presses.values.contains { $0.key === k && !$0.fired }
            let special = k.k == "sp", accent = k.k == "ac" || host.active(k)
            let path = UIBezierPath(roundedRect: b, cornerRadius: min(t.radius, min(b.width, b.height) / 2))
            if t.shadow { c.saveGState(); c.translateBy(x: 0, y: 1.2); UIColor.black.withAlphaComponent(0.16 * t.keyOpacity).setFill(); path.fill(); c.restoreGState() }
            (accent ? p.accent : special ? p.keySpecial : p.key).withAlphaComponent(t.keyOpacity).setFill(); path.fill()
            if pressed { (accent ? p.textAccent : p.accent).withAlphaComponent(0.28).setFill(); path.fill() }
            if t.border > 0 { p.borderColor.setStroke(); path.lineWidth = t.border; path.stroke() }

            let label = host.label(k), multi = label.count > 1
            let color = accent ? p.textAccent : special ? p.textSpecial : p.text
            let base: CGFloat = special || k.a != nil ? (multi ? 14 : 21) : multi ? 16 : layout.flick ? 24 : 22
            label.draw(center: CGPoint(x: b.midX, y: b.midY), room: b.width - 4, font: p.font(min(base * t.fontScale, rowH * 0.5)), color: color)

            // 添え字: 数字面は四方向の単位、QWERTY は上フリックの記号
            if name == "num_flick", let f = k.f, f.count == 4 {
                let font = p.font(min(9.5 * t.fontScale, rowH * 0.19)), w = b.width / 3
                f[0].draw(center: CGPoint(x: b.minX + w / 2, y: b.midY), room: w - 4, font: font, color: p.hint)
                f[1].draw(center: CGPoint(x: b.midX, y: b.minY + 8), room: b.width - 8, font: font, color: p.hint)
                f[2].draw(center: CGPoint(x: b.maxX - w / 2, y: b.midY), room: w - 4, font: font, color: p.hint)
                f[3].draw(center: CGPoint(x: b.midX, y: b.maxY - 8), room: b.width - 8, font: font, color: p.hint)
            } else if !k.hint.isEmpty {
                k.hint.draw(center: CGPoint(x: b.maxX - 7, y: b.minY + 8), room: 14, font: p.font(min(10, rowH * 0.22)), color: p.hint)
            }
        }
    }

    private func key(at p: CGPoint) -> Key? {
        let gx = min(max(p.x / (bounds.width / layout.cols), 0), layout.cols - 0.001), gy = min(max(p.y / (bounds.height / CGFloat(layout.rows)), 0), CGFloat(layout.rows) - 0.001)
        // すき間を押しても、同じ段の一番近いキーに割り当てる
        func gap(_ k: Key) -> CGFloat { gx < k.x ? k.x - gx : gx > k.x + k.w ? gx - k.x - k.w : 0 }
        return layout.keys.filter { gy >= $0.y && gy < $0.y + $0.h }.min { gap($0) < gap($1) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with e: UIEvent?) {
        for t in touches {
            for id in order { if let q = presses[id], !q.fired, q.key.action != "shift" { release(q) } }
            let pt = t.location(in: self)
            guard let k = key(at: pt) else { continue }
            let p = Press(k, pt), id = ObjectIdentifier(t)
            presses[id] = p; order.append(id)
            host?.keyDown(k); startTimer(p); guide(p)
        }
        setNeedsDisplay()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with e: UIEvent?) { for t in touches { if let p = presses[ObjectIdentifier(t)] { move(p, t.location(in: self)) } } }
    override func touchesEnded(_ touches: Set<UITouch>, with e: UIEvent?) {
        for t in touches { let id = ObjectIdentifier(t); order.removeAll { $0 == id }; if let p = presses.removeValue(forKey: id) { move(p, t.location(in: self)); release(p) } }
        if presses.isEmpty { host?.hideGuide() }
        setNeedsDisplay()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with e: UIEvent?) { cancelAll() }

    private func startTimer(_ p: Press) {
        let repeats = ["backspace", "left", "right"].contains(p.key.action)
        p.timer = .scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self, weak p] _ in
            guard let self, let p, !p.fired else { return }
            if repeats {
                p.fired = true
                p.timer = .scheduledTimer(withTimeInterval: 0.055, repeats: true) { [weak self, weak p] _ in if let self, let p { self.host?.key(p.key, 0, repeated: true) } }
            } else if p.dir == 0 && !p.dragging {
                if self.host?.longPress(p.key) == true { p.fired = true; self.host?.hideGuide() }
                else if !p.key.hint.isEmpty { p.dir = 2; self.guide(p) }
            }
        }
    }

    private func move(_ p: Press, _ pt: CGPoint) {
        if p.fired { return }
        let dx = pt.x - p.start.x, dy = pt.y - p.start.y
        if p.key.action == "space" {  // 空白キーを左右になぞるとカーソル移動
            if !p.dragging && abs(dx) > 18 { p.dragging = true; p.dragX = pt.x }
            if p.dragging { let s = Int((pt.x - p.dragX) / 11); if s != 0 { p.dragX += CGFloat(s) * 11; host?.cursorDrag(s) } }
            return
        }
        if p.key.f == nil && p.key.action != "backspace" { return }
        let dir = hypot(dx, dy) < (layout.flick ? 20 : 26) / sensitivity ? 0 : abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4)
        let valid = p.key.action == "backspace" ? (dir == 1 ? 1 : 0) : dir == 0 || !p.key.text(dir).isEmpty ? dir : 0
        if valid != p.dir { p.dir = valid; if valid != 0 { p.timer?.invalidate() }; guide(p); setNeedsDisplay() }
    }

    private func guide(_ p: Press) { if p.key.a == nil { host?.showGuide(p.key, bounds(of: p.key), p.dir) } }
    private func release(_ p: Press) {
        p.timer?.invalidate()
        if !p.fired && !p.dragging { p.fired = true; host?.key(p.key, p.dir, repeated: false) }
        p.fired = true
    }
    func cancelAll() { presses.values.forEach { $0.timer?.invalidate(); $0.fired = true }; presses = [:]; order = []; host?.hideGuide(); setNeedsDisplay() }

    // VoiceOver（と自動テスト）からも各キーを押せるようにする
    private var elements: [KeyElement]?
    override var accessibilityElements: [Any]? {
        get {
            if elements == nil {
                elements = layout.keys.map { k in
                    let e = KeyElement(accessibilityContainer: self)
                    e.accessibilityIdentifier = "mk-" + (k.a ?? k.t); e.accessibilityTraits = .keyboardKey
                    e.act = { [weak self] in self?.host?.key(k, 0, repeated: false) }
                    return e
                }
            }
            let names = ["backspace": "削除", "left": "左へ", "right": "右へ", "undo": "確定を取り消す", "modify": "濁点・小文字", "shift": "シフト", "mode": "日本語と英語の切り替え", "num": "数字", "sym": "記号", "sym2": "ほかの記号", "main": "文字"]
            for (e, k) in zip(elements!, layout.keys) { e.accessibilityLabel = names[k.action] ?? host?.label(k) ?? k.t; e.accessibilityFrameInContainerSpace = bounds(of: k) }
            return elements
        }
        set {}
    }
}
