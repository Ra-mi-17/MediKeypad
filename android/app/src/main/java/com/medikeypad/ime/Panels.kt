package com.medikeypad.ime

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Typeface
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.medikeypad.data.Store
import com.medikeypad.data.Theme
import com.medikeypad.data.objects
import com.medikeypad.data.strings
import org.json.JSONArray

/** 見出しタブ＋一覧＋下段ボタン、という共通のパネル */
@SuppressLint("ViewConstructor")
class Panel(context: Context, private val theme: Theme) : LinearLayout(context) {
    private val d = resources.displayMetrics.density
    init { orientation = VERTICAL; isClickable = true }

    fun button(label: String, accent: Boolean = false, weight: Float = 1f, onClick: () -> Unit) = TextView(context).apply {
        text = label; gravity = Gravity.CENTER; textSize = 15f
        setTextColor(if (accent) theme.textAccent else theme.textSpecial); typeface = if (theme.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        background = android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x33888888),
            android.graphics.drawable.GradientDrawable().apply { cornerRadius = theme.radius * d; setColor(if (accent) theme.accent else theme.keySpecial) }, null)
        layoutParams = LayoutParams(0, LayoutParams.MATCH_PARENT, weight).apply { val m = (3 * d).toInt(); setMargins(m, m, m, m) }
        setOnClickListener { onClick() }
    }
    fun bar(vararg v: View) { addView(LinearLayout(context).apply { v.forEach { addView(it) } }, LayoutParams(LayoutParams.MATCH_PARENT, (44 * d).toInt())) }
    fun fill(v: View) { addView(v, LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)) }
    fun title(s: String) { addView(TextView(context).apply { text = s; textSize = 12f; setTextColor(theme.barHint); setPadding((14 * d).toInt(), (4 * d).toInt(), (14 * d).toInt(), (4 * d).toInt()); maxLines = 2; ellipsize = android.text.TextUtils.TruncateAt.END }) }
    fun body(s: String) { fill(ScrollView(context).apply { addView(TextView(context).apply { text = s; textSize = 17f; setTextColor(theme.barText); setPadding((14 * d).toInt(), (6 * d).toInt(), (14 * d).toInt(), (6 * d).toInt()) }) }) }

    companion object {
        private val emoji by lazy { JSONArray(Store.asset("emoji.json")).objects().map { Triple(it.getString("name"), it.getString("icon"), it.getJSONArray("items").strings()) } }
        private val symbols by lazy { JSONArray(Store.asset("symbols.json")).objects().map { Triple(it.getString("name"), it.getString("name"), it.getJSONArray("items").strings()) } }

        /** 絵文字・記号 */
        fun palette(c: Context, theme: Theme, isEmoji: Boolean, onText: (String) -> Unit, onBack: () -> Unit, onDelete: () -> Unit): Panel {
            val p = Panel(c, theme); val d = c.resources.displayMetrics.density
            val kind = if (isEmoji) "emoji" else "symbol"
            val cats = listOf(Triple("最近", "最近", Store.recent(kind))) + if (isEmoji) emoji else symbols
            var at = if (cats[0].third.isEmpty()) 1 else 0
            lateinit var grid: ItemsView; lateinit var tabs: ItemsView
            fun show(i: Int) {
                at = i; val list = if (i == 0) Store.recent(kind) else cats[i].third
                tabs.set(cats.map { ItemsView.Item(it.second) }, i, keepOffset = true); grid.set(list.map { ItemsView.Item(it) })
            }
            grid = ItemsView(c, ItemsView.Mode.FLOW, { i -> val s = grid.items[i].text; Store.addRecent(kind, s); onText(s) })
            grid.minCell = 44 * d; grid.textSize = if (isEmoji) 25f else 19f; grid.rowHeight = 44 * d; grid.style(theme)
            tabs = ItemsView(c, ItemsView.Mode.STRIP, { show(it) }); tabs.textSize = if (isEmoji) 17f else 14f; tabs.style(theme)
            p.addView(tabs, LayoutParams(LayoutParams.MATCH_PARENT, (38 * d).toInt())); p.fill(grid)
            p.bar(p.button("戻る") { onBack() }, p.button("空白", weight = 2f) { onText(" ") }, p.button("⌫") { onDelete() })
            p.post { show(at) }
            return p
        }

        /** 1行ずつの一覧 */
        fun list(c: Context, theme: Theme, title: String, rows: List<String>, onPick: (Int) -> Unit, vararg buttons: Pair<String, () -> Unit>): Panel {
            val p = Panel(c, theme); p.title(title)
            val v = ItemsView(c, ItemsView.Mode.LIST, onPick); v.textSize = 16f; v.style(theme); p.fill(v)
            v.set(rows.map { ItemsView.Item(it.replace('\n', ' ')) })
            p.bar(*buttons.map { (l, f) -> p.button(l) { f() } }.toTypedArray())
            return p
        }
    }
}
