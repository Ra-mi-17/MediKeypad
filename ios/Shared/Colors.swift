import UIKit

/// 配色の計算。Android 版の Colors.kt と同じ式。色は "#RRGGBB" で受け渡す
enum Colors {
    static let dark = "#14181A", light = "#FFFFFF"

    static func rgb(_ c: String) -> [Double] {
        let v = UInt32(c.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        return [Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255]
    }
    static func hex(_ c: [Double]) -> String {
        let v = c.map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", v[0], v[1], v[2])
    }
    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> String {
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double { let k = (n + h / 30).truncatingRemainder(dividingBy: 12); return l - a * max(-1, min(k - 3, 9 - k, 1)) }
        return hex([f(0), f(8), f(4)])
    }
    /// 色あい(0-360)・あざやかさ・明るさ
    static func toHsl(_ c: [Double]) -> (h: Double, s: Double, l: Double) {
        let hi = c.max()!, lo = c.min()!, d = hi - lo, l = (hi + lo) / 2
        if d < 0.001 { return (0, 0, l) }
        let h = hi == c[0] ? (c[1] - c[2]) / d + 6 : hi == c[1] ? (c[2] - c[0]) / d + 2 : (c[0] - c[1]) / d + 4
        return ((h * 60).truncatingRemainder(dividingBy: 360), d / (1 - abs(2 * l - 1)), l)
    }
    static func luminance(_ c: [Double]) -> Double {
        let v = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    }
    static func contrast(_ a: String, _ b: String) -> Double { let x = luminance(rgb(a)), y = luminance(rgb(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    /// want が下地 on の上で読みにくければ、黒か白に替える
    static func readable(_ on: String, _ want: String, _ least: Double = 3) -> String {
        contrast(on, want) >= least ? want : contrast(on, dark) > contrast(on, light) ? dark : light
    }

    /// 1色から、読みやすさを保った配色一式を作る。キーの形や背景画像はそのまま
    static func theme(_ seed: String, dark isDark: Bool, _ base: Theme) -> Theme {
        let c = toHsl(rgb(seed)), h = c.h, s = min(c.s, 0.85)
        var l = isDark ? 0.62 : 0.44
        if isDark { while l < 0.9, contrast(hsl(h, s, l), dark) < 7 { l += 0.02 } } else { while l > 0.1, contrast(hsl(h, s, l), light) < 4.5 { l -= 0.02 } }
        var t = base; t.name = ""; t.dark = isDark
        t.accent = hsl(h, s, l); t.textAccent = isDark ? dark : light
        if isDark {
            t.bg = hsl(h, s * 0.35, 0.09); t.key = hsl(h, s * 0.28, 0.20); t.keySpecial = hsl(h, s * 0.32, 0.14); t.text = hsl(h, s * 0.2, 0.95); t.textSpecial = hsl(h, s * 0.25, 0.84); t.hint = hsl(h, s * 0.2, 0.62)
        } else {
            t.bg = hsl(h, s * 0.5, 0.90); t.key = hsl(h, s * 0.6, 0.99); t.keySpecial = hsl(h, s * 0.42, 0.79); t.text = hsl(h, s * 0.4, 0.12); t.textSpecial = hsl(h, s * 0.4, 0.18); t.hint = hsl(h, s * 0.2, 0.42)
        }
        t.bg2 = t.bg; t.borderColor = t.keySpecial
        return t
    }

    /// 画像でいちばん目立つ色と、全体が暗いかどうか
    static func from(_ image: UIImage) -> (seed: String, dark: Bool)? {
        let n = 32; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = image.cgImage, let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .medium; c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let data = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var weight = [Double](repeating: 0, count: 12), sum = [[Double]](repeating: [0, 0, 0], count: 12), lum = 0.0
        for i in 0..<n * n {
            let p = (0..<3).map { Double(data[i * 4 + $0]) / 255 }, v = toHsl(p), w = v.s * (1 - abs(2 * v.l - 1)) + 0.001, k = min(11, Int(v.h / 30))
            lum += luminance(p); weight[k] += w; for j in 0..<3 { sum[k][j] += w * p[j] }
        }
        let k = weight.indices.max { weight[$0] < weight[$1] }!
        return (hex(sum[k].map { $0 / weight[k] }), lum / Double(n * n) < 0.25)
    }

    /// 色を1つ変える。キーの色を変えて文字が読めなくなるときは、文字の色も合わせる
    static func change(_ t: Theme, _ k: WritableKeyPath<Theme, String>, _ c: String) -> Theme {
        var n = t; n[keyPath: k] = c; n.name = ""
        if k == \Theme.key { n.text = readable(c, n.text, 4.5); n.hint = readable(c, n.hint) }
        if k == \Theme.keySpecial { n.textSpecial = readable(c, n.textSpecial, 4.5) }
        if k == \Theme.accent { n.textAccent = readable(c, n.textAccent, 4.5) }
        if k == \Theme.borderColor, t.border <= 0 { n.border = 1 }
        return n
    }
}
