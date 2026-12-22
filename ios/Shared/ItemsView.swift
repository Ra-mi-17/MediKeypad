import UIKit

struct Item { var text: String; var note = "", marked = false, chip = false }

/// 候補・絵文字・一覧を描く軽量ビュー。見えている範囲だけを描くので、件数が多くてもメモリを使わない
final class ItemsView: UIScrollView, UIScrollViewDelegate {
    enum Mode { case strip, flow, list }
    private final class Canvas: UIView { weak var owner: ItemsView?; override func draw(_ r: CGRect) { owner?.paint() } }

    private let mode: Mode, canvas = Canvas()
    var onPick: (Int) -> Void, onHold: (Int) -> Void
    private(set) var items: [Item] = []
    private(set) var selected = -1
    private var boxes: [CGRect] = [], palette = Palette(Theme()), laidOut = CGSize.zero
    var minCell: CGFloat = 0, rowHeight: CGFloat = 44, textSize: CGFloat = 18

    init(_ mode: Mode, onPick: @escaping (Int) -> Void, onHold: @escaping (Int) -> Void = { _ in }) {
        self.mode = mode; self.onPick = onPick; self.onHold = onHold
        super.init(frame: .zero)
        backgroundColor = .clear; showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = mode != .strip
        contentInsetAdjustmentBehavior = .never; delaysContentTouches = false; delegate = self
        canvas.owner = self; canvas.isOpaque = false; canvas.backgroundColor = .clear; canvas.contentMode = .redraw; canvas.isUserInteractionEnabled = false
        addSubview(canvas)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(long)))
    }
    required init?(coder: NSCoder) { fatalError() }

    func style(_ p: Palette) { palette = p; relayout() }
    func set(_ list: [Item], selected: Int = -1, keepOffset: Bool = false) {
        items = list; self.selected = selected
        if !keepOffset { setContentOffset(.zero, animated: false) }
        relayout()
        if boxes.indices.contains(selected) { scrollRectToVisible(boxes[selected], animated: false) }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if laidOut != bounds.size { laidOut = bounds.size; relayout() }
        canvas.frame = CGRect(origin: contentOffset, size: bounds.size)
    }
    func scrollViewDidScroll(_ s: UIScrollView) { canvas.frame = CGRect(origin: contentOffset, size: bounds.size); canvas.setNeedsDisplay() }

    private var font: UIFont { palette.font(textSize) }
    private let noteFont = UIFont.systemFont(ofSize: 10)
    private func width(_ s: String, _ f: UIFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }

    private func relayout() {
        boxes = []; elements = nil
        let W = bounds.width; guard W > 0 else { return }
        let f = font
        func natural(_ i: Item) -> CGFloat { max(width(i.text, f) + (i.note.isEmpty ? 0 : width(i.note, noteFont) + 5) + (minCell > 0 ? 8 : 24), max(minCell, 38)) }
        var x: CGFloat = 0, y: CGFloat = 0
        switch mode {
        case .strip: for i in items { let w = natural(i); boxes.append(CGRect(x: x, y: 0, width: w, height: bounds.height)); x += w }; contentSize = CGSize(width: x, height: bounds.height)
        case .list: for _ in items { boxes.append(CGRect(x: 0, y: y, width: W, height: rowHeight)); y += rowHeight }; contentSize = CGSize(width: W, height: y)
        case .flow:
            let cell = minCell > 0 ? W / max(1, floor(W / minCell)) : 0  // 固定幅のときは端数を配って右端をそろえる
            for i in items {
                let n = natural(i), w = min(W, cell > 0 ? cell * (n <= cell * 1.02 ? 1 : ceil((n - 0.5) / cell)) : n)
                if x + w > W + 0.5 { x = 0; y += rowHeight }
                boxes.append(CGRect(x: x, y: y, width: w, height: rowHeight)); x += w
            }
            contentSize = CGSize(width: W, height: items.isEmpty ? 0 : y + rowHeight)
        }
        canvas.setNeedsDisplay()
    }

    private func paint() {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let f = font, p = palette, visible = CGRect(origin: contentOffset, size: bounds.size)
        c.translateBy(x: -contentOffset.x, y: -contentOffset.y)
        for (n, b) in boxes.enumerated() where b.intersects(visible) {
            let i = items[n], on = n == selected
            if on || i.chip { (on ? p.accent : p.keySpecial).setFill(); UIBezierPath(roundedRect: b.insetBy(dx: 2, dy: 4), cornerRadius: 8).fill() }
            let noteW = i.note.isEmpty ? 0 : width(i.note, noteFont) + 5
            let tw = min(width(i.text, f), b.width - 8 - noteW), x = mode == .list ? b.minX + 14 : b.midX - (tw + noteW) / 2
            let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
            (i.text as NSString).draw(with: CGRect(x: x, y: b.midY - f.lineHeight / 2, width: (mode == .list ? b.width - 28 : tw) + 1, height: f.lineHeight + 1), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: f, .foregroundColor: on ? p.textAccent : i.chip ? p.textSpecial : p.barText, .paragraphStyle: style], context: nil)
            if noteW > 0 { (i.note as NSString).draw(at: CGPoint(x: x + tw + 5, y: b.midY - noteFont.lineHeight / 2), withAttributes: [.font: noteFont, .foregroundColor: on ? p.textAccent : p.barHint]) }
            if i.marked { (on ? p.textAccent : p.accent).setFill(); UIBezierPath(roundedRect: CGRect(x: x, y: b.maxY - 8, width: tw, height: 2), cornerRadius: 1).fill() }  // 医学用語の印
        }
    }

    private func hit(_ g: UIGestureRecognizer) -> Int? { let p = g.location(in: self); return boxes.firstIndex { $0.contains(p) } }
    @objc private func tap(_ g: UIGestureRecognizer) { if let i = hit(g) { onPick(i) } }
    @objc private func long(_ g: UIGestureRecognizer) { if g.state == .began, let i = hit(g) { onHold(i) } }

    private final class ItemElement: UIAccessibilityElement { var act: () -> Void = {}; override func accessibilityActivate() -> Bool { act(); return true } }
    private var elements: [ItemElement]?
    override var accessibilityElements: [Any]? {
        get {
            if elements == nil {
                elements = zip(items, boxes).enumerated().map { n, v in
                    let e = ItemElement(accessibilityContainer: self)
                    e.accessibilityLabel = v.0.marked ? v.0.text + "、医学用語" : ["▾": "候補を広げる", "▴": "候補を閉じる"][v.0.text] ?? v.0.text; e.accessibilityIdentifier = "mk-item-" + v.0.text
                    e.accessibilityTraits = .button; e.accessibilityFrameInContainerSpace = v.1; e.act = { [weak self] in self?.onPick(n) }
                    return e
                }
            }
            return elements
        }
        set {}
    }
}
