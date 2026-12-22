import UIKit

/// 見出し＋一覧（または本文）＋下段ボタン、という共通のパネル
final class Panel: UIView {
    struct Button { let label: String; var accent = false, weight: CGFloat = 1; let act: () -> Void }
    private let p: Palette, stack = UIStackView()
    init(_ p: Palette) {
        self.p = p; super.init(frame: .zero)
        stack.axis = .vertical; stack.translatesAutoresizingMaskIntoConstraints = false; addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor), stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult func title(_ s: String) -> Panel {
        let l = UILabel(); l.text = s; l.font = .systemFont(ofSize: 12); l.textColor = p.barHint; l.numberOfLines = 2; l.setContentHuggingPriority(.required, for: .vertical); l.setContentCompressionResistancePriority(.required, for: .vertical)
        let v = UIStackView(arrangedSubviews: [l]); v.isLayoutMarginsRelativeArrangement = true; v.layoutMargins = UIEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
        stack.addArrangedSubview(v); return self
    }
    @discardableResult func body(_ s: String) -> Panel {
        let t = UITextView(); t.text = s; t.isEditable = false; t.font = .systemFont(ofSize: 17); t.textColor = p.barText; t.backgroundColor = .clear; t.textContainerInset = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        stack.addArrangedSubview(t); return self
    }
    @discardableResult func add(_ v: UIView, height: CGFloat? = nil) -> Panel { stack.addArrangedSubview(v); if let height { v.heightAnchor.constraint(equalToConstant: height).isActive = true }; return self }
    @discardableResult func bar(_ buttons: Button...) -> Panel { bar(buttons) }
    @discardableResult func bar(_ buttons: [Button]) -> Panel {
        let row = UIStackView(); row.spacing = 6; row.isLayoutMarginsRelativeArrangement = true; row.layoutMargins = UIEdgeInsets(top: 3, left: 4, bottom: 3, right: 4)
        var first: UIView?
        for b in buttons {
            let v = UIButton(type: .system, primaryAction: UIAction(title: b.label) { _ in b.act() })
            v.titleLabel?.font = p.font(15); v.setTitleColor(b.accent ? p.textAccent : p.textSpecial, for: .normal); v.backgroundColor = b.accent ? p.accent : p.keySpecial; v.layer.cornerRadius = min(p.t.radius, 19)
            row.addArrangedSubview(v)
            if let first { v.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: b.weight / buttons[0].weight).isActive = true } else { first = v }
        }
        return add(row, height: 44)
    }

    /// 1行ずつの一覧
    static func list(_ p: Palette, _ title: String, _ rows: [String], pick: @escaping (Int) -> Void, _ buttons: Button...) -> Panel {
        let v = ItemsView(.list, onPick: pick); v.textSize = 16; v.style(p); v.set(rows.map { Item(text: $0.replacingOccurrences(of: "\n", with: " ")) })
        return Panel(p).title(title).add(v).bar(buttons)
    }

    private struct Category: Decodable { let name: String; let icon: String?; let items: [String] }
    private static let emoji = Store.decode([Category].self, Store.resource("emoji")) ?? []
    private static let symbols = Store.decode([Category].self, Store.resource("symbols")) ?? []

    /// 絵文字・記号
    static func palette(_ p: Palette, emoji on: Bool, text: @escaping (String) -> Void, back: @escaping () -> Void, delete: @escaping () -> Void) -> Panel {
        let kind = on ? "emoji" : "symbol", cats = on ? emoji : symbols
        let grid = ItemsView(.flow, onPick: { _ in }), tabs = ItemsView(.strip, onPick: { _ in })
        let show = { [unowned grid, unowned tabs] (i: Int) in
            tabs.set([Item(text: "最近")] + cats.map { Item(text: $0.icon ?? $0.name) }, selected: i, keepOffset: true)
            grid.set((i == 0 ? Store.recent(kind) : cats[i - 1].items).map { Item(text: $0) })
        }
        grid.onPick = { [unowned grid] i in let s = grid.items[i].text; Store.addRecent(kind, s); text(s) }
        tabs.onPick = show
        grid.minCell = 44; grid.textSize = on ? 25 : 19; grid.style(p); tabs.textSize = on ? 17 : 14; tabs.style(p)
        show(Store.recent(kind).isEmpty ? 1 : 0)
        return Panel(p).add(tabs, height: 38).add(grid).bar(Button(label: "戻る", act: back), Button(label: "空白", weight: 2) { text(" ") }, Button(label: "⌫", act: delete))
    }
}
