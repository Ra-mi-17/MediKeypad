package com.medikeypad.data

import android.graphics.Bitmap
import android.graphics.Color
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min

/** 配色の計算。iOS 版の Colors.swift と同じ式 */
object Colors {
    const val DARK = 0xFF14181A.toInt(); const val LIGHT = 0xFFFFFFFF.toInt()
    fun hex(c: Int) = "#%06X".format(c and 0xFFFFFF)

    fun hsl(h: Float, s: Float, l: Float): Int {
        val a = s * min(l, 1 - l)
        fun f(n: Int): Int { val k = (n + h / 30f) % 12; return Math.round((l - a * max(-1f, min(min(k - 3, 9 - k), 1f))) * 255).coerceIn(0, 255) }
        return Color.rgb(f(0), f(8), f(4))
    }
    /** 色あい(0-360)・あざやかさ・明るさ */
    fun toHsl(c: Int): FloatArray {
        val r = Color.red(c) / 255f; val g = Color.green(c) / 255f; val b = Color.blue(c) / 255f
        val hi = max(r, max(g, b)); val lo = min(r, min(g, b)); val d = hi - lo; val l = (hi + lo) / 2
        if (d < 0.001f) return floatArrayOf(0f, 0f, l)
        val h = when (hi) { r -> (g - b) / d + 6; g -> (b - r) / d + 2; else -> (r - g) / d + 4 }
        return floatArrayOf(h * 60 % 360, d / (1 - kotlin.math.abs(2 * l - 1)), l)
    }
    fun contrast(a: Int, b: Int): Float { val x = Color.luminance(a); val y = Color.luminance(b); return (max(x, y) + 0.05f) / (min(x, y) + 0.05f) }
    /** want が下地 on の上で読みにくければ、黒か白に替える */
    fun readable(on: Int, want: Int, least: Float = 3f) = if (contrast(on, want) >= least) want else if (contrast(on, DARK) > contrast(on, LIGHT)) DARK else LIGHT

    /** 1色から、読みやすさを保った配色一式を作る。キーの形や背景画像はそのまま */
    fun theme(seed: Int, dark: Boolean, base: Theme): Theme {
        val (h, s0, _) = toHsl(seed); val s = min(s0, 0.85f)
        var l = if (dark) 0.62f else 0.44f
        if (dark) while (l < 0.9f && contrast(hsl(h, s, l), DARK) < 7f) l += 0.02f else while (l > 0.1f && contrast(hsl(h, s, l), LIGHT) < 4.5f) l -= 0.02f
        val j = JSONObject(base.json.toString()).put("name", "").put("dark", dark)
        fun put(k: String, sat: Float, light: Float) = j.put(k, hex(hsl(h, s * sat, light)))
        j.put("accent", hex(hsl(h, s, l))).put("textAccent", hex(if (dark) DARK else LIGHT))
        if (dark) { put("bg", 0.35f, 0.09f); put("key", 0.28f, 0.20f); put("keySpecial", 0.32f, 0.14f); put("text", 0.2f, 0.95f); put("textSpecial", 0.25f, 0.84f); put("hint", 0.2f, 0.62f) }
        else { put("bg", 0.5f, 0.90f); put("key", 0.6f, 0.99f); put("keySpecial", 0.42f, 0.79f); put("text", 0.4f, 0.12f); put("textSpecial", 0.4f, 0.18f); put("hint", 0.2f, 0.42f) }
        return Theme(j.put("bg2", j.getString("bg")).put("borderColor", j.getString("keySpecial")))
    }

    /** 画像でいちばん目立つ色と、全体が暗いかどうか */
    fun fromImage(b: Bitmap): Pair<Int, Boolean> {
        val s = Bitmap.createScaledBitmap(b, 32, 32, true); val weight = FloatArray(12); val sum = Array(12) { FloatArray(3) }; var lum = 0f
        for (y in 0 until 32) for (x in 0 until 32) {
            val c = s.getPixel(x, y); val (h, sat, l) = toHsl(c); lum += Color.luminance(c)
            val w = sat * (1 - kotlin.math.abs(2 * l - 1)) + 0.001f; val i = (h / 30).toInt().coerceIn(0, 11)
            weight[i] += w; sum[i][0] += w * Color.red(c); sum[i][1] += w * Color.green(c); sum[i][2] += w * Color.blue(c)
        }
        val i = weight.indices.maxBy { weight[it] }
        fun v(n: Int) = (sum[i][n] / weight[i]).toInt().coerceIn(0, 255)
        return Color.rgb(v(0), v(1), v(2)) to (lum / 1024 < 0.25f)
    }

    private val pair = mapOf("key" to "text", "keySpecial" to "textSpecial", "accent" to "textAccent")
    /** 色を1つ変える。キーの色を変えて文字が読めなくなるときは、文字の色も合わせる */
    fun change(t: Theme, k: String, c: Int): Theme {
        val j = JSONObject(t.json.toString()).put(k, hex(c)).put("name", "")
        fun at(n: String) = Color.parseColor(j.getString(n))
        pair[k]?.let { j.put(it, hex(readable(c, at(it), 4.5f))) }
        if (k == "key") j.put("hint", hex(readable(c, at("hint"))))
        if (k == "borderColor" && t.border <= 0f) j.put("border", 1)
        return Theme(j)
    }
}
