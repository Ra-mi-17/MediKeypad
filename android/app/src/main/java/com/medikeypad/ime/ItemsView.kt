package com.medikeypad.ime

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.View
import android.widget.OverScroller
import com.medikeypad.data.Theme
import kotlin.math.max
import kotlin.math.min

/**
 * 候補・絵文字・一覧を描く軽量ビュー。
 * STRIP: 横一列のスクロール / FLOW: 折り返し / LIST: 1行1項目
 */
@SuppressLint("ViewConstructor")
class ItemsView(context: Context, private val mode: Mode, private val onPick: (Int) -> Unit, private val onHold: (Int) -> Unit = {}) : View(context) {
    enum class Mode { STRIP, FLOW, LIST }
    class Item(val text: String, val note: String = "", val marked: Boolean = false, val chip: Boolean = false)

    private val d = resources.displayMetrics.density
    var items: List<Item> = emptyList(); private set
    var selected = -1; private set
    private val boxes = ArrayList<RectF>()
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val note = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private var textColor = 0; private var hintColor = 0; private var accent = 0; private var onAccent = 0; private var chipColor = 0; private var chipText = 0
    private val scroller = OverScroller(context)
    private var offset = 0f
    private var extent = 0f
    var minCell = 0f       // 0 なら文字幅に合わせる（絵文字は固定幅にする）
    var rowHeight = 44f * d
    var textSize = 18f

    private val gestures = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent): Boolean { scroller.forceFinished(true); return true }
        override fun onSingleTapUp(e: MotionEvent): Boolean { hit(e)?.let { onPick(it) }; return true }
        override fun onLongPress(e: MotionEvent) { hit(e)?.let { onHold(it) } }
        override fun onScroll(a: MotionEvent?, b: MotionEvent, dx: Float, dy: Float): Boolean { move(offset + if (mode == Mode.STRIP) dx else dy); return true }
        override fun onFling(a: MotionEvent?, b: MotionEvent, vx: Float, vy: Float): Boolean {
            scroller.fling(offset.toInt(), 0, -(if (mode == Mode.STRIP) vx else vy).toInt(), 0, 0, limit().toInt(), 0, 0); postInvalidateOnAnimation(); return true
        }
    })

    private val a11y = VirtualItems(this, { boxes.size }, { i -> items[i].let { if (it.marked) it.text + "、医学用語" else it.text } },
        { i, r -> val b = RectF(boxes[i]); if (mode == Mode.STRIP) b.offset(-offset, 0f) else b.offset(0f, -offset); b.round(r); if (!r.intersect(0, 0, width, height)) r.setEmpty() }, { onPick(it) })
    override fun dispatchHoverEvent(e: MotionEvent) = a11y.dispatchHoverEvent(e) || super.dispatchHoverEvent(e)

    fun style(t: Theme) {
        textColor = t.barText; hintColor = t.barHint; chipText = t.textSpecial; accent = t.accent; onAccent = t.textAccent; chipColor = t.keySpecial
        paint.typeface = if (t.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        layoutItems(); invalidate()
    }

    fun set(list: List<Item>, selected: Int = -1, keepOffset: Boolean = false) {
        items = list; this.selected = selected
        scroller.forceFinished(true)
        if (!keepOffset) offset = 0f
        layoutItems()
        if (selected in boxes.indices) reveal(boxes[selected])
        a11y.invalidateRoot()
        invalidate()
    }

    private fun reveal(b: RectF) {
        if (mode == Mode.STRIP) { if (b.left < offset) offset = b.left else if (b.right > offset + width) offset = b.right - width }
        else { if (b.top < offset) offset = b.top else if (b.bottom > offset + height) offset = b.bottom - height }
        offset = offset.coerceIn(0f, limit())
    }

    private fun limit() = max(0f, extent - if (mode == Mode.STRIP) width else height)
    private fun move(o: Float) { offset = o.coerceIn(0f, limit()); invalidate() }
    private fun hit(e: MotionEvent): Int? {
        val x = e.x + if (mode == Mode.STRIP) offset else 0f; val y = e.y + if (mode == Mode.STRIP) 0f else offset
        return boxes.indexOfFirst { it.contains(x, y) }.takeIf { it >= 0 }
    }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { layoutItems() }

    private fun layoutItems() {
        boxes.clear(); if (width == 0) return
        paint.textSize = textSize * d; note.textSize = 10f * d
        val pad = 12f * d
        fun widthOf(i: Item) = max(max(paint.measureText(i.text), 0f) + (if (i.note.isEmpty()) 0f else note.measureText(i.note) + 5 * d) + pad * 2, max(minCell, 38f * d))
        when (mode) {
            Mode.STRIP -> { var x = 0f; for (i in items) { val w = widthOf(i); boxes += RectF(x, 0f, x + w, height.toFloat()); x += w }; extent = x }
            Mode.LIST -> { var y = 0f; for (i in items) { boxes += RectF(0f, y, width.toFloat(), y + rowHeight); y += rowHeight }; extent = y }
            Mode.FLOW -> {
                var x = 0f; var y = 0f
                // 固定幅のときは端数を配って右端をそろえる
                val cell = if (minCell > 0) width / max(1f, (width / minCell).toInt().toFloat()) else 0f
                for (i in items) {
                    val natural = widthOf(i)
                    val w = min(width.toFloat(), if (cell > 0) cell * kotlin.math.ceil((natural - 0.5f) / cell).coerceAtLeast(1f).let { n -> if (natural <= cell * 1.02f) 1f else n } else natural)
                    if (x + w > width + 0.5f) { x = 0f; y += rowHeight }
                    boxes += RectF(x, y, x + w, y + rowHeight); x += w
                }
                extent = if (items.isEmpty()) 0f else y + rowHeight
            }
        }
        offset = offset.coerceIn(0f, limit())
    }

    override fun computeScroll() { if (scroller.computeScrollOffset()) { offset = scroller.currX.toFloat().coerceIn(0f, limit()); postInvalidateOnAnimation() } }

    override fun onDraw(c: Canvas) {
        c.save()
        c.translate(if (mode == Mode.STRIP) -offset else 0f, if (mode == Mode.STRIP) 0f else -offset)
        val lo = offset; val hi = offset + if (mode == Mode.STRIP) width else height
        for ((n, b) in boxes.withIndex()) {
            if (if (mode == Mode.STRIP) b.right < lo || b.left > hi else b.bottom < lo || b.top > hi) continue
            val i = items[n]; val on = n == selected
            if (on || i.chip) { fill.color = if (on) accent else chipColor; val m = 4 * d; c.drawRoundRect(b.left + m / 2, b.top + m, b.right - m / 2, b.bottom - m, 8 * d, 8 * d, fill) }
            paint.color = if (on) onAccent else if (i.chip) chipText else textColor; note.color = if (on) onAccent else hintColor
            val noteW = if (i.note.isEmpty()) 0f else note.measureText(i.note) + 5 * d
            val room = b.width() - 16 * d - noteW
            val s = if (paint.measureText(i.text) > room) TextUtils.ellipsize(i.text, paint, room, TextUtils.TruncateAt.END).toString() else i.text
            val tw = paint.measureText(s)
            val x = if (mode == Mode.LIST) b.left + 14 * d else b.centerX() - (tw + noteW) / 2
            val base = b.centerY() - (paint.ascent() + paint.descent()) / 2
            c.drawText(s, x, base, paint)
            if (noteW > 0) c.drawText(i.note, x + tw + 5 * d, base, note)
            if (i.marked) { fill.color = if (on) onAccent else accent; c.drawRoundRect(x, b.bottom - 8 * d, x + tw, b.bottom - 6 * d, d, d, fill) }  // 医学用語の印
        }
        c.restore()
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean { parent?.requestDisallowInterceptTouchEvent(true); return gestures.onTouchEvent(e) }
}
