package com.medikeypad.ime

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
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
import android.view.View
import android.view.ViewGroup
import com.medikeypad.data.Settings
import com.medikeypad.data.Store
import com.medikeypad.data.Theme
import java.io.File
import kotlin.math.max

/** 背景 → 候補欄 → キー面／パネル → フリックガイド、の順に重ねるキーボード全体 */
@SuppressLint("ViewConstructor")
class KeyboardRoot(context: Context, host: KeysView.Host, onCandidate: (Int) -> Unit, onCandidateHold: (Int) -> Unit, onMenu: () -> Unit, onExpand: () -> Unit) : ViewGroup(context) {
    private val d = resources.displayMetrics.density
    val keys = KeysView(context, host)
    val strip = ItemsView(context, ItemsView.Mode.STRIP, onCandidate, onCandidateHold)
    private val menu = ItemsView(context, ItemsView.Mode.STRIP, { onMenu() })
    private val expand = ItemsView(context, ItemsView.Mode.STRIP, { onExpand() })
    private val guide = Guide(context)
    var panel: View? = null; private set
    private var theme: Theme = Store.settings.theme
    private var settings: Settings = Store.settings
    private var image: Bitmap? = null
    private var imageKey = ""
    var bottomInset = 0; set(v) { if (field != v) { field = v; requestLayout() } }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    init {
        setWillNotDraw(false); menu.textSize = 22f; expand.textSize = 22f
        addView(keys); addView(strip); addView(menu); addView(expand); addView(guide)
        menu.set(listOf(ItemsView.Item("≡"))); expand.set(listOf(ItemsView.Item("▾")))
    }

    fun apply(s: Settings) {
        settings = s; theme = s.theme
        keys.theme = theme; keys.sensitivity = s.num("flickSensitivity").coerceIn(0.5f, 2f)
        strip.textSize = 18f * s.num("candidateSize"); listOf(strip, menu, expand).forEach { it.style(theme) }
        loadImage(); requestLayout(); invalidate()
    }

    fun setExpanded(on: Boolean) = expand.set(listOf(ItemsView.Item(if (on) "▴" else "▾")))
    fun showExpand(on: Boolean) { expand.visibility = if (on) VISIBLE else INVISIBLE }

    fun showPanel(v: View?) {
        panel?.let { removeView(it) }
        panel = v
        if (v != null) addView(v, childCount - 1)
        keys.visibility = if (v == null) VISIBLE else INVISIBLE
        requestLayout()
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
    private fun barHeight() = d * 44f * settings.num("candidateSize").coerceIn(0.8f, 1.5f)

    /** 片手モードとタブレットのフリック面では、キー面を狭めて寄せる */
    private fun keyArea(w: Int): Pair<Int, Int> {
        val hand = settings.str("oneHanded")
        val narrow = if (keys.layout.flick) (if (tablet || landscape) minOf(w.toFloat(), 460 * d) else if (hand != "off") w * 0.8f else w.toFloat()) else if (hand != "off") (if (tablet || landscape) minOf(w * 0.6f, 520 * d) else w * 0.86f) else w.toFloat()
        val left = when (hand) { "left" -> 0f; "right" -> w - narrow; else -> (w - narrow) / 2 }
        return left.toInt() to narrow.toInt()
    }

    override fun onMeasure(ws: Int, hs: Int) {
        val w = MeasureSpec.getSize(ws)
        val keysH = (rowHeight() * 4).toInt() + if (keys.layout.rows > 4) (rowHeight() * 0.8f).toInt() else 0
        val bar = barHeight().toInt(); val h = bar + keysH + bottomInset + (4 * d).toInt()
        fun m(v: View, cw: Int, ch: Int) = v.measure(MeasureSpec.makeMeasureSpec(cw, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(ch, MeasureSpec.EXACTLY))
        val side = (44 * d).toInt()
        m(keys, keyArea(w).second, keysH); m(strip, w - side * 2, bar); m(menu, side, bar); m(expand, side, bar); m(guide, w, h); panel?.let { m(it, w, keysH) }
        setMeasuredDimension(w, h)
    }

    override fun onLayout(ch: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = r - l; val bar = strip.measuredHeight; val side = menu.measuredWidth
        menu.layout(0, 0, side, bar); strip.layout(side, 0, w - side, bar); expand.layout(w - side, 0, w, bar)
        val (x, kw) = keyArea(w)
        keys.layout(x, bar, x + kw, bar + keys.measuredHeight); panel?.layout(0, bar, w, bar + keys.measuredHeight); guide.layout(0, 0, w, b - t)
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
            // 候補欄の文字が画像に埋もれないように下地を敷く
            paint.color = theme.bg; paint.alpha = 190; c.drawRect(0f, 0f, width.toFloat(), strip.bottom.toFloat(), paint)
        }
        paint.alpha = 255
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
