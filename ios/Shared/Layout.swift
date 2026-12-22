import UIKit

/// shared/data/layouts.json のキー1つ。フリックの向きは 0=中央 1=左 2=上 3=右 4=下
final class Key: Decodable {
    let x, y, w, h: CGFloat
    let t: String
    let o: String?, f: [String]?, a: String?, s: String?, c: String?, k: String?
    var action: String { a ?? "" }
    var hint: String { s ?? "" }
    var cycle: [Character] { Array(c ?? "") }
    func text(_ dir: Int) -> String { dir == 0 ? (a == nil ? o ?? t : "") : (f.flatMap { $0.indices.contains(dir - 1) ? $0[dir - 1] : nil } ?? "") }
}
final class KeyLayout: Decodable {
    let cols: CGFloat, rows: Int, flick: Bool, keys: [Key]
    static let all: [String: KeyLayout] = Store.decode([String: KeyLayout].self, Store.resource("layouts")) ?? [:]
}

/// Theme の文字列を描画用の色に変換したもの
struct Palette {
    let t: Theme
    let bg, bg2, key, keySpecial, accent, text, textSpecial, textAccent, hint, borderColor: UIColor
    let barText, barHint: UIColor   // 候補欄やパネル（背景の上に直接書く所）の文字色
    init(_ t: Theme) {
        self.t = t
        bg = UIColor(hex: t.bg); bg2 = UIColor(hex: t.bg2); key = UIColor(hex: t.key); keySpecial = UIColor(hex: t.keySpecial); accent = UIColor(hex: t.accent)
        text = UIColor(hex: t.text); textSpecial = UIColor(hex: t.textSpecial); textAccent = UIColor(hex: t.textAccent); hint = UIColor(hex: t.hint); borderColor = UIColor(hex: t.borderColor)
        barText = UIColor(hex: Colors.readable(t.bg, t.text)); barHint = UIColor(hex: Colors.readable(t.bg, t.hint, 2.5))
    }
    func font(_ size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: t.bold ? .bold : .regular) }
}

extension String {
    /// 中心をそろえて描く。幅に収まらないときは縮める
    func draw(center: CGPoint, room: CGFloat, font: UIFont, color: UIColor) {
        var f = font, size = (self as NSString).size(withAttributes: [.font: f])
        if size.width > room, room > 0 { f = f.withSize(f.pointSize * room / size.width); size = (self as NSString).size(withAttributes: [.font: f]) }
        (self as NSString).draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: [.font: f, .foregroundColor: color])
    }
}
