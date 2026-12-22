package com.medikeypad.ime

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import com.medikeypad.data.Theme
import kotlin.math.abs
import kotlin.math.hypot

/** キー面の描画とタッチ処理。複数の指（転がし打ち）に対応する */
@SuppressLint("ViewConstructor")
class KeysView(context: Context, private val host: Host) : View(context) {
    interface Host {
        fun onKeyDown(k: Key)
        fun onKey(k: Key, dir: Int, repeat: Boolean)
        fun onLongPress(k: Key): Boolean
        fun onCursorDrag(steps: Int)
        fun labelFor(k: Key): String
        fun isActive(k: Key): Boolean
        fun showGuide(k: Key, bounds: RectF, dir: Int)
        fun hideGuide()
    }

    private class Press(val key: Key, val x: Float, val y: Float) { var dir = 0; var fired = false; var dragging = false; var dragX = x; var timer: Runnable? = null }

    private val d = resources.displayMetrics.density
    private val handler = Handler(Looper.getMainLooper())
    private val presses = LinkedHashMap<Int, Press>()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val box = RectF()
    var layout: KeyLayout = KeyLayout.get("ja_flick"); set(v) { cancelAll(); field = v; a11y.invalidateRoot(); invalidate() }
    var theme: Theme? = null; set(v) { field = v; invalidate() }
    var sensitivity = 1f
    private val a11y = VirtualItems(this, { layout.keys.size }, { i -> layout.keys[i].let { SPOKEN[it.action] ?: host.labelFor(it) } },
        { i, r -> val b = RectF(); boundsOf(layout.keys[i], b); b.round(r) }, { i -> host.onKey(layout.keys[i], 0, false) })
    override fun dispatchHoverEvent(e: MotionEvent) = a11y.dispatchHoverEvent(e) || super.dispatchHoverEvent(e)

    fun boundsOf(k: Key, out: RectF) {
        val cw = width / layout.cols; val rh = height.toFloat() / layout.rows
        out.set(k.x * cw, k.y * rh, (k.x + k.w) * cw, (k.y + k.h) * rh)
    }

    private fun alpha(color: Int, a: Float) = Color.argb((Color.alpha(color) * a).toInt(), Color.red(color), Color.green(color), Color.blue(color))

    override fun onDraw(c: Canvas) {
        val t = theme ?: return
        val inset = t.gap * d; val r = t.radius * d
        val rowH = height.toFloat() / layout.rows
        for (k in layout.keys) {
            boundsOf(k, box); box.inset(inset * if (layout.flick) 1f else 0.9f, inset * 1.2f)
            val pressed = presses.values.any { it.key === k && !it.fired }
            val special = k.kind == "sp"; val accent = k.kind == "ac" || host.isActive(k)
            val base = if (accent) t.accent else if (special) t.keySpecial else t.key
            if (t.shadow) { paint.color = alpha(Color.BLACK, 0.16f * t.keyOpacity); c.drawRoundRect(box.left, box.top + 1.3f * d, box.right, box.bottom + 1.3f * d, r, r, paint) }
            paint.color = alpha(base, t.keyOpacity); c.drawRoundRect(box, r, r, paint)
            if (pressed) { paint.color = alpha(if (accent) t.textAccent else t.accent, 0.28f); c.drawRoundRect(box, r, r, paint) }
            if (t.border > 0) { paint.style = Paint.Style.STROKE; paint.strokeWidth = t.border * d; paint.color = t.borderColor; c.drawRoundRect(box, r, r, paint); paint.style = Paint.Style.FILL }

            val label = host.labelFor(k)
            val color = if (accent) t.textAccent else if (special) t.textSpecial else t.text
            paint.typeface = if (t.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            val multi = label.codePointCount(0, label.length) > 1
            var size = (if (special || k.action.isNotEmpty()) (if (multi) 14f else 21f) else if (multi) 16f else if (layout.flick) 24f else 22f) * t.fontScale * d
            size = minOf(size, rowH * 0.5f)
            paint.textSize = size
            val room = box.width() - 4 * d; val w = paint.measureText(label)
            if (w > room) paint.textSize = size * room / w
            paint.color = color
            c.drawText(label, box.centerX(), box.centerY() - (paint.ascent() + paint.descent()) / 2, paint)

            // 添え字: 数字面は四方向の単位、QWERTY は上フリックの記号
            if (layout.name == "num_flick" && k.flicks.isNotEmpty()) {
                paint.color = t.hint; paint.textSize = minOf(9.5f * t.fontScale * d, rowH * 0.19f)
                val my = box.centerY() - (paint.ascent() + paint.descent()) / 2
                paint.textAlign = Paint.Align.LEFT; c.drawText(k.flicks[0], box.left + 4 * d, my, paint)
                paint.textAlign = Paint.Align.RIGHT; c.drawText(k.flicks[2], box.right - 4 * d, my, paint)
                paint.textAlign = Paint.Align.CENTER
                c.drawText(k.flicks[1], box.centerX(), box.top + 11 * d, paint); c.drawText(k.flicks[3], box.centerX(), box.bottom - 4 * d, paint)
            } else if (k.hint.isNotEmpty()) {
                paint.color = t.hint; paint.textSize = minOf(10f * d, rowH * 0.22f)
                c.drawText(k.hint, box.right - 7 * d, box.top + 11 * d, paint)
            }
        }
    }

    private fun keyAt(x: Float, y: Float): Key? {
        val gx = (x / (width / layout.cols)).coerceIn(0f, layout.cols - 0.001f); val gy = (y / (height.toFloat() / layout.rows)).coerceIn(0f, layout.rows - 0.001f)
        // すき間を押しても、同じ段の一番近いキーに割り当てる
        return layout.keys.filter { gy >= it.y && gy < it.y + it.h }.minByOrNull { if (gx < it.x) it.x - gx else if (gx > it.x + it.w) gx - it.x - it.w else 0f }
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val i = e.actionIndex; val id = e.getPointerId(i)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                presses.values.filter { !it.fired && it.key.action != "shift" }.forEach { release(it) }
                val k = keyAt(e.getX(i), e.getY(i)) ?: return true
                val p = Press(k, e.getX(i), e.getY(i)); presses[id] = p
                host.onKeyDown(k); startTimer(p); guide(p); invalidate()
            }
            MotionEvent.ACTION_MOVE -> for (n in 0 until e.pointerCount) presses[e.getPointerId(n)]?.let { move(it, e.getX(n), e.getY(n)) }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> { presses[id]?.let { move(it, e.getX(i), e.getY(i)) }; presses.remove(id)?.let { release(it) }; if (presses.isEmpty()) host.hideGuide(); invalidate() }
            MotionEvent.ACTION_CANCEL -> cancelAll()
        }
        return true
    }

    private fun startTimer(p: Press) {
        val repeats = p.key.action in setOf("backspace", "left", "right")
        val r = object : Runnable {
            override fun run() {
                if (p.fired && !repeats) return
                if (repeats) { p.fired = true; host.onKey(p.key, 0, true); handler.postDelayed(this, 55) }
                else if (p.dir == 0 && !p.dragging) {
                    if (host.onLongPress(p.key)) { p.fired = true; host.hideGuide() }
                    else if (p.key.hint.isNotEmpty()) { p.dir = 2; guide(p) }
                }
            }
        }
        p.timer = r; handler.postDelayed(r, 380)
    }

    private fun move(p: Press, x: Float, y: Float) {
        if (p.fired) return
        val dx = x - p.x; val dy = y - p.y
        if (p.key.action == "space") {  // 空白キーを左右になぞるとカーソル移動
            if (!p.dragging && abs(dx) > 18 * d) { p.dragging = true; p.dragX = x }
            if (p.dragging) { val s = ((x - p.dragX) / (11 * d)).toInt(); if (s != 0) { p.dragX += s * 11 * d; host.onCursorDrag(s) } }
            return
        }
        if (p.key.flicks.isEmpty() && p.key.action != "backspace") return
        val limit = (if (layout.flick) 20f else 26f) * d / sensitivity
        val dir = if (hypot(dx, dy) < limit) 0 else if (abs(dx) > abs(dy)) (if (dx < 0) 1 else 3) else if (dy < 0) 2 else 4
        val valid = if (p.key.action == "backspace") (if (dir == 1) 1 else 0) else if (dir == 0 || p.key.text(dir).isNotEmpty()) dir else 0
        if (valid != p.dir) { p.dir = valid; if (valid != 0) p.timer?.let { handler.removeCallbacks(it) }; guide(p); invalidate() }
    }

    private fun guide(p: Press) { if (p.key.action.isEmpty()) { boundsOf(p.key, box); host.showGuide(p.key, RectF(box), p.dir) } }

    private fun release(p: Press) {
        p.timer?.let { handler.removeCallbacks(it) }
        if (!p.fired && !p.dragging) host.onKey(p.key, p.dir, false)
        p.fired = true
    }

    private fun cancelAll() { presses.values.forEach { p -> p.timer?.let { handler.removeCallbacks(it) }; p.fired = true }; presses.clear(); host.hideGuide(); invalidate() }
    private companion object {
        val SPOKEN = mapOf("backspace" to "削除", "left" to "左へ", "right" to "右へ", "undo" to "確定を取り消す", "modify" to "濁点・小文字", "shift" to "シフト", "mode" to "日本語と英語の切り替え", "num" to "数字", "sym" to "記号", "sym2" to "ほかの記号", "main" to "文字")
    }
    override fun onDetachedFromWindow() { cancelAll(); super.onDetachedFromWindow() }
}
