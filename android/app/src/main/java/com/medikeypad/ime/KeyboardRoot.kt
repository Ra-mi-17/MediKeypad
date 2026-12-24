package com.medikeypad.ime

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.RippleDrawable
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import com.medikeypad.R
import com.medikeypad.data.Settings
import com.medikeypad.data.Store
import com.medikeypad.data.Theme
import java.io.File
import kotlin.math.max

/** 背景 → 候補欄 → キー面／パネル → フリックガイド、の順に重ねるキーボード全体 */
@SuppressLint("ViewConstructor")
class KeyboardRoot(context: Context, host: KeysView.Host, onCandidate: (Int) -> Unit, onCandidateHold: (Int) -> Unit, onExpand: () -> Unit, onClose: () -> Unit) : ViewGroup(context) {
    private val d = resources.displayMetrics.density
    val keys = KeysView(context, host)
    val strip = ItemsView(context, ItemsView.Mode.STRIP, onCandidate, onCandidateHold)
    private val expand = ItemsView(context, ItemsView.Mode.STRIP, { onExpand() })
    private val close = ImageView(context)
    private val guide = Guide(context)
    var panel: View? = null; private set
    private var theme: Theme = Store.settings.theme
    private var settings: Settings = Store.settings
    private var image: Bitmap? = null
    private var imageKey = ""
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    init {
        setWillNotDraw(false); expand.textSize = 22f; expand.visibility = GONE
        addView(keys); addView(strip); addView(expand); addView(close); addView(guide)
        expand.set(listOf(ItemsView.Item("▾")))
        close.setImageResource(R.drawable.ic_hide); close.scaleType = ImageView.ScaleType.CENTER; close.contentDescription = "キーボードを閉じる"
        close.background = RippleDrawable(ColorStateList.valueOf(0x33888888), null, null); close.setOnClickListener { onClose() }
    }

    fun apply(s: Settings) {
        settings = s; theme = s.theme
        keys.theme = theme; keys.sensitivity = s.num("flickSensitivity").coerceIn(0.5f, 2f)
        strip.textSize = 18f * s.num("candidateSize"); listOf(strip, expand).forEach { it.style(theme) }; close.imageTintList = ColorStateList.valueOf(theme.barText)
        loadImage(); requestLayout(); invalidate()
    }

    fun setExpanded(on: Boolean) = expand.set(listOf(ItemsView.Item(if (on) "▴" else "▾")))
    fun showExpand(on: Boolean) { val v = if (on) VISIBLE else GONE; if (expand.visibility != v) { expand.visibility = v; requestLayout() } }

    fun showPanel(v: View?) {
        panel?.let { removeView(it) }
        panel = v
        if (v != null) addView(v, childCount - 1)
        keys.visibility = if (v == null) VISIBLE else INVISIBLE
        requestLayout(); invalidate()
    }

    private fun loadImage() {
        val key = "${theme.image}/${theme.imageBlur}"
        if (key == imageKey) return
        imageKey = key; image = null
        val f = File(Store.imageDir, theme.image)
        if (theme.image.isEmpty() || !f.isFile) return
        val b = BitmapFactory.decodeFile(f.path) ?: return
        // ぼかしは縮小→拡大で表現する（どのOS版でも同じ見た目になる）
        val k = 1f + theme.imageBlur * 1.5f
        image = if (theme.imageBlur <= 0) b else Bitmap.createScaledBitmap(b, max(2, (b.width / k).toInt()), max(2, (b.height / k).toInt()), true)
    }

    private val tablet get() = resources.configuration.smallestScreenWidthDp >= 600
    private val landscape get() = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    private fun rowHeight() = d * if (landscape && !tablet) 40f * settings.num("heightLandscape") else (if (tablet) 62f else 54f) * settings.num(if (landscape) "heightLandscape" else "height")
    /** ナビゲーションバーなどと重ならないように、利用者が決めた分だけ持ち上げる */
    private fun gap() = (d * settings.num(if (landscape) "bottomGapLandscape" else "bottomGap").coerceIn(0f, 160f)).toInt()
    private fun barHeight() = d * 44f * settings.num("candidateSize").coerceIn(0.8f, 1.5f)

    /** 片手モードとタブレットのフリック面では、キー面を狭めて寄せる */
    private fun keyArea(w: Int): Pair<Int, Int> {
        val hand = settings.str("oneHanded")
        val narrow = if (keys.layout.flick) (if (tablet || landscape) minOf(w.toFloat(), 460 * d) else if (hand != "off") w * 0.8f else w.toFloat()) else if (hand != "off") (if (tablet || landscape) minOf(w * 0.6f, 520 * d) else w * 0.86f) else w.toFloat()
        val left = when (hand) { "left" -> 0f; "right" -> w - narrow; else -> (w - narrow) / 2 }
        return left.toInt() to narrow.toInt()
    }

    override fun onMeasure(ws: Int, hs: Int) {
        val full = MeasureSpec.getSize(ws); val w = full - paddingLeft - paddingRight  // 余白はナビゲーションバーやカメラ穴の分
        val keysH = (rowHeight() * 4).toInt() + if (keys.layout.rows > 4) (rowHeight() * 0.8f).toInt() else 0
        val bar = barHeight().toInt(); val h = bar + keysH + paddingBottom + gap() + (4 * d).toInt()
        fun m(v: View, cw: Int, ch: Int) = v.measure(MeasureSpec.makeMeasureSpec(cw, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(ch, MeasureSpec.EXACTLY))
        val side = (44 * d).toInt()
        m(keys, keyArea(w).second, keysH); m(strip, w - side * (if (expand.visibility == GONE) 1 else 2), bar); m(expand, side, bar); m(close, side, bar); m(guide, full, h); panel?.let { m(it, w, keysH) }
        setMeasuredDimension(full, h)
    }

    override fun onLayout(ch: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val x0 = paddingLeft; val w = r - l - paddingRight; val bar = strip.measuredHeight; val side = close.measuredWidth
        strip.layout(x0, 0, x0 + strip.measuredWidth, bar); expand.layout(w - side * 2, 0, w - side, bar); close.layout(w - side, 0, w, bar)
        val (x, kw) = keyArea(w - x0)
        keys.layout(x0 + x, bar, x0 + x + kw, bar + keys.measuredHeight); panel?.layout(x0, bar, w, bar + keys.measuredHeight); guide.layout(0, 0, r - l, b - t)
    }

    override fun onDraw(c: Canvas) {
        val a = (theme.bgOpacity * 255).toInt().coerceIn(0, 255)
        paint.shader = LinearGradient(0f, 0f, 0f, height.toFloat(), theme.bg, theme.bg2, Shader.TileMode.CLAMP); paint.alpha = a
        c.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint); paint.shader = null
        image?.let {
            paint.alpha = (theme.imageOpacity * 255).toInt().coerceIn(0, 255)
            val s = max(width.toFloat() / it.width, height.toFloat() / it.height)
            val sw = (width / s).toInt(); val sh = (height / s).toInt(); val sx = (it.width - sw) / 2; val sy = (it.height - sh) / 2
            c.drawBitmap(it, Rect(sx, sy, sx + sw, sy + sh), Rect(0, 0, width, height), paint)
        }
        // 候補欄の文字が画像に埋もれないように下地を敷く。広げた候補などのパネルにも、候補欄から続けて同じ色を敷く
        val base = panel?.bottom ?: if (image != null) strip.bottom else 0
        if (base > 0) { paint.color = theme.bg; paint.alpha = 190; c.drawRect(0f, 0f, width.toFloat(), base.toFloat(), paint) }
        paint.alpha = 255
    }

    /** その場所の色を決めている部分（見た目の設定で、触った所の色を選ぶため） */
    fun partAt(x: Float, y: Float): String {
        if (y < strip.bottom) return if (x < 110 * d) "accent" else "bg"
        if (y > keys.bottom || x < keys.left || x > keys.right) return "bg"
        val k = keys.keyAt(x - keys.left, y - keys.top)
        return when (k?.kind) { "sp" -> "keySpecial"; "ac" -> "accent"; else -> "key" }
    }

    fun guide(k: Key, b: RectF, dir: Int, flickGuide: Boolean) { b.offset(keys.left.toFloat(), keys.top.toFloat()); guide.show(k, b, dir, keys.layout.flick, flickGuide) }
    fun hideGuide() = guide.hide()

    /** 押している間に出る拡大表示とフリックの十字ガイド */
    private inner class Guide(context: Context) : View(context) {
        private var key: Key? = null; private val r = RectF(); private var dir = 0; private var cross = false
        private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
        init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO }
        fun show(k: Key, b: RectF, dir: Int, flick: Boolean, all: Boolean) { key = k; r.set(b); this.dir = dir; cross = flick && all; invalidate() }
        fun hide() { if (key != null) { key = null; invalidate() } }
        private fun cell(c: Canvas, text: String, cx: Float, cy: Float, w: Float, h: Float, on: Boolean) {
            if (text.isEmpty()) return
            val x = cx.coerceIn(w / 2, width - w / 2); val y = max(cy, h / 2)
            p.color = if (on) theme.accent else theme.key; p.setShadowLayer(4 * d, 0f, d, Color.argb(70, 0, 0, 0))
            c.drawRoundRect(x - w / 2, y - h / 2, x + w / 2, y + h / 2, theme.radius * d, theme.radius * d, p); p.clearShadowLayer()
            p.color = if (on) theme.textAccent else theme.text; p.typeface = if (theme.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            p.textSize = h * 0.5f; val tw = p.measureText(text); if (tw > w - 6 * d) p.textSize *= (w - 6 * d) / tw
            c.drawText(text, x, y - (p.ascent() + p.descent()) / 2, p)
        }
        override fun onDraw(c: Canvas) {
            val k = key ?: return
            val w = r.width() * 0.92f; val h = r.height() * 0.92f
            if (!keys.layout.flick) { cell(c, k.text(dir), r.centerX(), r.top - h * 0.55f, max(w, 40 * d), h, dir != 0); return }
            if (cross && dir == 0) {
                cell(c, k.text(1), r.centerX() - r.width(), r.centerY(), w, h, false); cell(c, k.text(3), r.centerX() + r.width(), r.centerY(), w, h, false)
                cell(c, k.text(2), r.centerX(), r.centerY() - r.height(), w, h, false); cell(c, k.text(4), r.centerX(), r.centerY() + r.height(), w, h, false)
                cell(c, k.text(0), r.centerX(), r.centerY(), w, h, true)
            } else if (dir != 0) {
                val dx = when (dir) { 1 -> -1; 3 -> 1; else -> 0 }; val dy = when (dir) { 2 -> -1; 4 -> 1; else -> 0 }
                cell(c, k.text(dir), r.centerX() + dx * r.width(), r.centerY() + dy * r.height(), w, h, true)
            }
        }
    }
}
