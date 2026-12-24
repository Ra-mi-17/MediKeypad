import UIKit

/// 背景 → 候補欄 → キー面／パネル → フリックガイド、の順に重ねるキーボード全体
final class KeyboardRoot: UIInputView {
    private final class Guide: UIView { var paint: () -> Void = {}; override func draw(_ r: CGRect) { paint() } }

    let keys: KeysView, strip: ItemsView, globe = UIButton(type: .custom), close = UIButton(type: .system)
    private let expand: ItemsView, guideView = Guide(), toast = UILabel()
    private(set) var panel: UIView?
    var panelTag = ""
    private var settings = Settings(), palette = Palette(Theme()), image: UIImage?, imageKey = ""
    private var guideKey: Key?, guideRect = CGRect.zero, guideDir = 0
    var landscape = false

    init(host: KeysHost, onCandidate: @escaping (Int) -> Void, onHold: @escaping (Int) -> Void, onExpand: @escaping () -> Void, onClose: @escaping () -> Void) {
        keys = KeysView(host: host); strip = ItemsView(.strip, onPick: onCandidate, onHold: onHold)
        expand = ItemsView(.strip, onPick: { _ in onExpand() })
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 260), inputViewStyle: .keyboard)
        allowsSelfSizing = true; isOpaque = false; backgroundColor = .clear; contentMode = .redraw
        guideView.isUserInteractionEnabled = false; guideView.isOpaque = false; guideView.backgroundColor = .clear; guideView.contentMode = .redraw
        guideView.paint = { [weak self] in self?.paintGuide() }
        toast.isHidden = true; toast.textAlignment = .center; toast.numberOfLines = 2; toast.font = .systemFont(ofSize: 14); toast.layer.cornerRadius = 10; toast.clipsToBounds = true
        [keys, globe, strip, expand, close, guideView, toast].forEach(addSubview)
        expand.textSize = 22; expand.isHidden = true; expand.set([Item(text: "▾")])
        close.setImage(UIImage(systemName: "keyboard.chevron.compact.down"), for: .normal); close.accessibilityLabel = "キーボードを閉じる"; close.accessibilityIdentifier = "mk-close"
        close.addAction(UIAction { _ in onClose() }, for: .touchUpInside)
        globe.isHidden = true; globe.accessibilityLabel = "次のキーボード"
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ s: Settings) {
        settings = s; palette = Palette(s.theme)
        keys.palette = palette; keys.sensitivity = min(max(s.flickSensitivity, 0.5), 2)
        strip.textSize = 18 * s.candidateSize; [strip, expand].forEach { $0.style(palette) }; close.tintColor = palette.barText
        toast.backgroundColor = palette.barText; toast.textColor = palette.bg
        loadImage(); setNeedsLayout(); setNeedsDisplay()
    }
    func setExpanded(_ on: Bool) { expand.set([Item(text: on ? "▴" : "▾")]) }
    func showExpand(_ on: Bool) { if expand.isHidden == on { expand.isHidden = !on; setNeedsLayout() } }
    func show(panel v: UIView?, tag: String = "") {
        panel?.removeFromSuperview(); panel = v; panelTag = tag
        if let v { insertSubview(v, belowSubview: guideView) }
        keys.isHidden = v != nil; setNeedsLayout(); layoutIfNeeded(); setNeedsDisplay()
    }
    func toast(_ s: String) {
        toast.text = s; toast.isHidden = false; UIAccessibility.post(notification: .announcement, argument: s)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideToast), object: nil); perform(#selector(hideToast), with: nil, afterDelay: 2.4)
    }
    @objc private func hideToast() { toast.isHidden = true }

    private func loadImage() {
        let t = settings.theme, key = "\(t.image)/\(t.imageBlur)"
        if key == imageKey { return }
        imageKey = key; image = Store.image(t.image)
        // ぼかしは縮小→拡大で表現する（Android 版と同じ見た目になる）
        if t.imageBlur > 0, let b = image {
            let k = 1 + t.imageBlur * 1.5, f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
            let s = CGSize(width: max(2, b.size.width / k), height: max(2, b.size.height / k))
            image = UIGraphicsImageRenderer(size: s, format: f).image { _ in b.draw(in: CGRect(origin: .zero, size: s)) }
        }
    }

    // ---- 寸法 ----
    private var tablet: Bool { traitCollection.userInterfaceIdiom == .pad && bounds.width >= 600 }
    private var bar: CGFloat { 44 * min(max(settings.candidateSize, 0.8), 1.5) }
    private var rowHeight: CGFloat { landscape && !tablet ? 38 * settings.heightLandscape : (tablet ? 62 : 52) * (landscape ? settings.heightLandscape : settings.height) }
    private var keysHeight: CGFloat { rowHeight * 4 + (keys.layout.rows > 4 ? rowHeight * 0.8 : 0) }
    /// ホームバーなどと重ならないように、利用者が決めた分だけ持ち上げる
    private var gap: CGFloat { min(max(landscape ? settings.bottomGapLandscape : settings.bottomGap, 0), 160) }
    var preferredHeight: CGFloat { (bar + keysHeight + 4 + gap).rounded() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x0 = safeAreaInsets.left, W = bounds.width - x0 - safeAreaInsets.right, side: CGFloat = 44, kh = max(0, bounds.height - bar - 4 - gap)
        strip.frame = CGRect(x: x0, y: 0, width: max(0, W - side * (expand.isHidden ? 1 : 2)), height: bar)
        expand.frame = CGRect(x: x0 + W - side * 2, y: 0, width: side, height: bar); close.frame = CGRect(x: x0 + W - side, y: 0, width: side, height: bar)
        // 片手モードとタブレットのフリック面では、キー面を狭めて寄せる
        let h = settings.oneHanded, wide = tablet || landscape
        let narrow = keys.layout.flick ? (wide ? min(W, 460) : h != "off" ? W * 0.8 : W) : h != "off" ? (wide ? min(W * 0.6, 520) : W * 0.86) : W
        let x = h == "left" ? 0 : h == "right" ? W - narrow : (W - narrow) / 2
        keys.frame = CGRect(x: x0 + x, y: bar, width: narrow, height: kh)
        panel?.frame = CGRect(x: x0, y: bar, width: W, height: kh); guideView.frame = bounds
        toast.frame = CGRect(x: x0 + 24, y: bar + 8, width: W - 48, height: 44)
        if let k = keys.layout.keys.first(where: { $0.action == "undo" }) { globe.frame = keys.bounds(of: k).offsetBy(dx: keys.frame.minX, dy: keys.frame.minY) }
    }

    /// その場所の色を決めている部分（見た目の設定で、触った所の色を選ぶため）
    func part(at p: CGPoint) -> String {
        if p.y < bar { return p.x < 110 ? "accent" : "bg" }
        guard keys.frame.contains(p) else { return "bg" }
        switch keys.key(at: CGPoint(x: p.x - keys.frame.minX, y: p.y - keys.frame.minY))?.k { case "sp": return "keySpecial"; case "ac": return "accent"; default: return "key" }
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let t = settings.theme
        c.saveGState(); c.setAlpha(t.bgOpacity)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [palette.bg.cgColor, palette.bg2.cgColor] as CFArray, locations: [0, 1]) { c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: []) }
        c.restoreGState()
        if let i = image {
            let s = max(bounds.width / i.size.width, bounds.height / i.size.height), w = i.size.width * s, h = i.size.height * s
            c.interpolationQuality = .high
            i.draw(in: CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h), blendMode: .normal, alpha: t.imageOpacity)
        }
        // 候補の文字が画像に埋もれないように下地を敷く。広げた候補などのパネルにも、候補欄から続けて同じ色を敷く
        let base = panel?.frame.maxY ?? (image != nil ? bar : 0)
        if base > 0 { palette.bg.withAlphaComponent(0.75).setFill(); UIRectFillUsingBlendMode(CGRect(x: 0, y: 0, width: bounds.width, height: base), .normal) }
    }

    // ---- 押している間に出る拡大表示とフリックの十字ガイド ----
    func guide(_ k: Key, _ r: CGRect, _ dir: Int) { guideKey = k; guideRect = r.offsetBy(dx: keys.frame.minX, dy: keys.frame.minY); guideDir = dir; guideView.setNeedsDisplay() }
    func hideGuide() { if guideKey != nil { guideKey = nil; guideView.setNeedsDisplay() } }
    private func paintGuide() {
        guard let k = guideKey, let c = UIGraphicsGetCurrentContext() else { return }
        let r = guideRect, w = r.width * 0.92, h = r.height * 0.92, p = palette
        func cell(_ s: String, _ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ on: Bool) {
            if s.isEmpty { return }
            let x = min(max(cx, w / 2), bounds.width - w / 2), y = max(cy, h / 2)
            c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 1), blur: 4, color: UIColor(white: 0, alpha: 0.28).cgColor)
            (on ? p.accent : p.key).setFill(); UIBezierPath(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: min(p.t.radius, h / 2)).fill(); c.restoreGState()
            s.draw(center: CGPoint(x: x, y: y), room: w - 6, font: p.font(h * 0.5), color: on ? p.textAccent : p.text)
        }
        if !keys.layout.flick { cell(k.text(guideDir), r.midX, r.minY - h * 0.55, max(w, 40), guideDir != 0); return }
        if guideDir == 0 {
            guard settings.flickGuide else { return }
            cell(k.text(1), r.midX - r.width, r.midY, w, false); cell(k.text(3), r.midX + r.width, r.midY, w, false)
            cell(k.text(2), r.midX, r.midY - r.height, w, false); cell(k.text(4), r.midX, r.midY + r.height, w, false); cell(k.text(0), r.midX, r.midY, w, true)
        } else {
            let dx: CGFloat = guideDir == 1 ? -1 : guideDir == 3 ? 1 : 0, dy: CGFloat = guideDir == 2 ? -1 : guideDir == 4 ? 1 : 0
            cell(k.text(guideDir), r.midX + dx * r.width, r.midY + dy * r.height, w, true)
        }
    }
}
