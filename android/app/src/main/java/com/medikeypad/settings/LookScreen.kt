package com.medikeypad.settings

import android.content.ClipData
import android.content.ClipboardManager
import android.graphics.BitmapFactory
import android.graphics.RectF
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.medikeypad.data.Colors
import com.medikeypad.data.Settings
import com.medikeypad.data.Store
import com.medikeypad.data.Theme
import com.medikeypad.data.objects
import com.medikeypad.ime.ItemsView
import com.medikeypad.ime.Key
import com.medikeypad.ime.KeyLayout
import com.medikeypad.ime.KeyboardRoot
import com.medikeypad.ime.KeysView
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.min

private object PreviewHost : KeysView.Host {
    override fun onKeyDown(k: Key) {}
    override fun onKey(k: Key, dir: Int, repeat: Boolean) {}
    override fun onLongPress(k: Key) = false
    override fun onCursorDrag(steps: Int) {}
    override fun labelFor(k: Key) = k.label
    override fun isActive(k: Key) = false
    override fun showGuide(k: Key, bounds: RectF, dir: Int) {}
    override fun hideGuide() {}
}

/** 色を選べる部分と、その中の項目 */
private class Part(val id: String, val name: String, val items: List<Pair<String, String>>)
private val parts = listOf(
    Part("key", "文字キー", listOf("key" to "キー", "text" to "文字", "hint" to "小さい文字")), Part("keySpecial", "機能キー", listOf("keySpecial" to "キー", "textSpecial" to "文字")),
    Part("accent", "目立つキー", listOf("accent" to "キー", "textAccent" to "文字")), Part("bg", "背景", listOf("bg" to "全体", "bg1" to "上だけ", "bg2" to "下だけ")), Part("borderColor", "枠線", listOf("borderColor" to "枠線")))

/** 見本の色: 無彩色の段と、10の色あい × 5つの明るさ */
private val swatches: List<List<Int>> = listOf((0..9).map { Colors.hsl(0f, 0f, 1f - it / 9f) }) +
    listOf(0.93f to 0.7f, 0.82f to 0.65f, 0.62f to 0.65f, 0.42f to 0.7f, 0.2f to 0.55f).map { (l, s) -> hues.map { Colors.hsl(it, s, l) } }
private val hues get() = listOf(0f, 25f, 45f, 80f, 140f, 175f, 200f, 225f, 270f, 330f)
private val gradients = listOf("#FFE3EC" to "#D9E7FF", "#FFF1C9" to "#FFC9B5", "#D5F5E3" to "#BFE3F2", "#E4DBFF" to "#FFD9EC", "#1B2A49" to "#5B3A6E", "#0F3D3E" to "#14181A", "#3A1C40" to "#C4573A", "#0B1B33" to "#1E5A7A")
private class Shape(val name: String, val radius: Double, val gap: Double, val border: Double, val shadow: Boolean)
private val shapes = listOf(Shape("標準", 8.0, 3.0, 0.0, true), Shape("丸い", 24.0, 3.5, 0.0, true), Shape("四角", 0.0, 1.5, 0.0, false), Shape("すき間なし", 0.0, 0.0, 0.5, false), Shape("ふちどり", 10.0, 3.0, 1.5, false))

/** 直前の状態に戻すための記録。スライダーの一続きの動きは1回と数える */
object LookHistory {
    private val past = mutableStateListOf<String>(); private var key = ""; private var at = 0L
    val any get() = past.isNotEmpty()
    fun mark(k: String) {
        val now = System.currentTimeMillis()
        if (k != key || now - at > 1200) { past += Store.settings.json.toString(); if (past.size > 50) past.removeAt(0) }
        key = k; at = now
    }
    fun clear() = past.clear()
    fun undo() { past.removeLastOrNull()?.let { Store.replace(JSONObject(it)) }; key = "" }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LookScreen() {
    val s = rememberSettings()
    var tab by remember { mutableIntStateOf(0) }; var part by remember { mutableStateOf("key") }
    fun theme(k: String, t: Theme, save: Boolean = true) { LookHistory.mark(k); Store.setTheme(t, save) }
    Column {
        Preview(s) { part = it; tab = 2 }
        PrimaryTabRow(tab) { listOf("テーマ", "背景", "色", "形", "高さ").forEachIndexed { i, n -> Tab(i == tab, { tab = i }, text = { Text(n, maxLines = 1, softWrap = false) }) } }
        key(tab) {
            Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
                when (tab) {
                    0 -> ThemeTab(s, ::theme)
                    1 -> BackgroundTab(s.theme, ::theme)
                    2 -> ColorTab(s.theme, part, { part = it }, ::theme)
                    3 -> ShapeTab(s.theme, ::theme)
                    else -> PlaceTab(s) { k, v, save -> LookHistory.mark(k); Store.set(k, v, save) }
                }
            }
        }
    }
}

/** 実物と同じ部品で描くプレビュー。触った所の色を選べる */
@Composable
private fun Preview(s: Settings, pick: (String) -> Unit) {
    val density = LocalDensity.current; var view by remember { mutableStateOf<KeyboardRoot?>(null) }
    val limit = with(density) { (LocalConfiguration.current.screenHeightDp * 0.42f).dp.roundToPx() }  // 高いキーボードでも、設定の欄が隠れないように縮めて見せる
    Box(Modifier.fillMaxWidth().clipToBounds().background(MaterialTheme.colorScheme.surfaceVariant).layout { m, c ->
        val p = m.measure(Constraints(c.maxWidth, c.maxWidth, 0, Constraints.Infinity)); val k = min(1f, limit / p.height.toFloat())
        layout(c.maxWidth, (p.height * k).toInt()) { p.placeWithLayer(((c.maxWidth - c.maxWidth * k) / 2).toInt(), 0) { scaleX = k; scaleY = k; transformOrigin = TransformOrigin(0f, 0f) } }
    }) {
        AndroidView({ KeyboardRoot(it, PreviewHost, {}, {}, {}, {}).also { v -> view = v; v.importantForAccessibility = android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS } }, Modifier.fillMaxWidth()) { v ->
            v.keys.layout = KeyLayout.get("ja_" + s.str("jaLayout")); v.apply(s)
            v.strip.set(listOf(ItemsView.Item("心筋梗塞", marked = true), ItemsView.Item("心筋梗塞後症候群", marked = true), ItemsView.Item("新金庫")), 0)
        }
        Box(Modifier.matchParentSize().pointerInput(Unit) { detectTapGestures { o -> view?.let { pick(it.partAt(o.x, o.y)) } } }.semantics { contentDescription = "キーボードの見本。色を変えたい所を押すと、その部分の色を選べます" })
    }
}

@Composable private fun Note(t: String) = Text(t, Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)

/** テーマの色で描いた小さなキーボード */
@Composable
private fun ThemeCard(t: Theme, name: String, on: Boolean, modifier: Modifier = Modifier, remove: (() -> Unit)? = null, pick: () -> Unit) = Column(modifier.padding(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    val edge = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant
    Canvas(Modifier.fillMaxWidth().height(66.dp).clip(RoundedCornerShape(10.dp)).border(if (on) 3.dp else 1.dp, edge, RoundedCornerShape(10.dp)).clickable(onClick = pick).semantics { contentDescription = name; selected = on }) {
        drawRect(Brush.verticalGradient(listOf(Color(t.bg), Color(t.bg2))))
        val m = 7.dp.toPx(); val w = (size.width - m * 2) / 5; val h = (size.height - m * 2) / 3; val g = 1.5.dp.toPx(); val r = CornerRadius((t.radius * 0.45f).dp.toPx())
        for (y in 0..2) for (x in 0..4) {
            val c = if (x == 4 && y == 2) t.accent else if (x == 0 || x == 4) t.keySpecial else t.key
            val o = Offset(m + x * w + g, m + y * h + g); val z = Size(w - g * 2, h - g * 2)
            drawRoundRect(Color(c), o, z, r, alpha = t.keyOpacity)
            drawCircle(Color(if (x == 4 && y == 2) t.textAccent else if (x == 0 || x == 4) t.textSpecial else t.text), 1.6.dp.toPx(), Offset(o.x + z.width / 2, o.y + z.height / 2))
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(name, Modifier.weight(1f, false), style = MaterialTheme.typography.labelMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (remove != null) Text("削除", Modifier.clickable(onClick = remove).padding(8.dp), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.labelMedium)
    }
}

/** 1行に n 個ずつ並べる */
@Composable
private fun <T> Grid(items: List<T>, n: Int, pad: Int = 12, cell: @Composable RowScope.(T) -> Unit) = Column(Modifier.padding(horizontal = pad.dp)) {
    items.chunked(n).forEach { row -> Row(Modifier.fillMaxWidth()) { row.forEach { cell(it) }; repeat(n - row.size) { Spacer(Modifier.weight(1f)) } } }
}

@Composable
private fun Swatches(value: Int, title: String, pick: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Grid(swatches.flatten(), 10) { c ->
        val on = c == value
        Box(Modifier.weight(1f).aspectRatio(1f).clickable { pick(c) }.padding(2.5.dp).clip(CircleShape).background(Color(c)).border(if (on) 3.dp else 1.dp, if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, CircleShape).semantics { contentDescription = Colors.hex(c); selected = on })
    }
    Row(Modifier.padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(28.dp).clip(CircleShape).background(Color(value)).border(1.dp, MaterialTheme.colorScheme.outline, CircleShape)); Spacer(Modifier.width(8.dp)); Text("今の色 ${Colors.hex(value)}", Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        OutlinedButton({ open = true }) { Text("ほかの色を作る") }
    }
    if (open) ColorDialog(title, Color(value), { open = false }) { pick(android.graphics.Color.parseColor(it)); open = false }
}

@Composable
private fun ThemeTab(s: Settings, set: (String, Theme, Boolean) -> Unit) {
    val t = s.theme; val c = LocalContext.current; val clip = remember { c.getSystemService(ClipboardManager::class.java) }
    val mine = s.json.getJSONArray("myThemes").objects().map { Theme(it) }
    // 背景画像は、テーマを替えても残す
    fun use(n: Theme) = set("theme", Theme(JSONObject(n.json.toString()).put("image", t.image).put("imageOpacity", t.imageOpacity.toDouble()).put("imageBlur", t.imageBlur.toDouble())), true)
    fun same(a: Theme) = a.name == t.name && listOf("bg", "key", "keySpecial", "accent", "text").all { a.json.optString(it) == t.json.optString(it) }
    var naming by remember { mutableStateOf(false) }
    Section("テーマを選ぶ")
    Grid(Store.themes, 3) { x -> ThemeCard(x, x.name, same(x), Modifier.weight(1f)) { use(x) } }
    Section("好きな1色から作る")
    Note("色を1つ選ぶと、読みやすい組み合わせに自動でそろえます。")
    var dark by remember(t.dark) { mutableStateOf(t.dark) }
    Choice("明るさ", listOf(false to "明るい", true to "暗い"), dark) { dark = it; set("auto", Colors.theme(t.accent, it, t), true) }
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp)) {
        hues.map { Colors.hsl(it, 0.65f, 0.5f) }.plus(Colors.hsl(0f, 0f, 0.4f)).forEach { x -> Box(Modifier.size(48.dp).clickable { set("auto", Colors.theme(x, dark, t), true) }.padding(5.dp).clip(CircleShape).background(Color(x)).semantics { contentDescription = "この色で作る " + Colors.hex(x) }) }
    }
    Section("自分のテーマ")
    if (mine.isEmpty()) Note("今の見た目に名前を付けて残し、いつでも呼び出せます。")
    Grid(mine.withIndex().toList(), 3) { (i, x) -> ThemeCard(x, x.name, same(x), Modifier.weight(1f), { Store.set("myThemes", JSONArray(mine.filterIndexed { n, _ -> n != i }.map { it.json })) }) { use(x) } }
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
        Button({ naming = true }) { Text("今の見た目を保存") }
        OutlinedButton({ clip.setPrimaryClip(ClipData.newPlainText("theme", JSONObject(t.json.toString()).put("image", "").toString())) }) { Text("コピー") }
        OutlinedButton({
            val j = runCatching { JSONObject(clip.primaryClip?.getItemAt(0)?.text.toString()) }.getOrNull()
            if (j != null && j.has("key") && j.has("bg")) use(Theme(j)) else Toast.makeText(c, "コピーした内容はテーマではありません", Toast.LENGTH_SHORT).show()
        }) { Text("貼り付け") }
    }
    Note("コピーと貼り付けで、別の端末やiPhone版に配色を渡せます。保存とコピーに背景画像は含みません。")
    if (naming) {
        var name by remember { mutableStateOf("テーマ${mine.size + 1}") }
        AlertDialog({ naming = false }, title = { Text("テーマの名前") }, text = { OutlinedTextField(name, { name = it }, singleLine = true) }, dismissButton = { TextButton({ naming = false }) { Text("キャンセル") } }, confirmButton = {
            TextButton({
                val n = JSONObject(t.json.toString()).put("name", name.trim()).put("image", "")
                Store.set("myThemes", JSONArray((mine.filter { it.name != name.trim() }.map { it.json }) + n)); Store.setTheme(t.with("name", name.trim())); naming = false
            }, enabled = name.isNotBlank()) { Text("保存") }
        })
    }
}

@Composable
private fun BackgroundTab(t: Theme, set: (String, Theme, Boolean) -> Unit) {
    val c = LocalContext.current; var wanted by remember { mutableStateOf<String?>(null) }
    val kind = wanted ?: if (t.image.isNotEmpty()) "image" else if (t.bg != t.bg2) "gradient" else "plain"
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u -> if (u != null) { val n = Store.importImage(u); if (n != null) set("image", Store.settings.theme.with("image", n), true) else Toast.makeText(c, "画像を読み込めませんでした", Toast.LENGTH_SHORT).show() } }
    @Composable fun slide(name: String, k: String, v: Float, max: Float, label: (Float) -> String, step: Float = 0.01f) = Slide(name, v, 0f..max, label, step, { set(k, Store.settings.theme.with(k, it), false) }) { set(k, Store.settings.theme.with(k, it), true) }
    Spacer(Modifier.height(8.dp))
    Choice("背景の種類", listOf("plain" to "1色", "gradient" to "2色", "image" to "写真"), kind) { k ->
        wanted = k
        if (k != "image" && t.image.isNotEmpty() || k == "plain" && t.bg != t.bg2) set("kind", Theme(JSONObject(t.json.toString()).put("image", "").apply { if (k == "plain") put("bg2", getString("bg")) }), true)
    }
    when (kind) {
        "plain" -> Swatches(t.bg, "背景") { set("bg", Colors.change(Colors.change(t, "bg", it), "bg2", it), true) }
        "gradient" -> {
            Grid(gradients, 4) { (a, b) ->
                Box(Modifier.weight(1f).height(52.dp).padding(4.dp).clip(RoundedCornerShape(8.dp)).background(Brush.verticalGradient(listOf(a, b).map { Color(android.graphics.Color.parseColor(it)) })).clickable { set("bg", Theme(JSONObject(t.json.toString()).put("bg", a).put("bg2", b).put("name", "")), true) }.semantics { contentDescription = "上 $a 下 $b" })
            }
            var end by remember { mutableStateOf("bg") }
            Choice("自分で選ぶ", listOf("bg" to "上の色", "bg2" to "下の色"), end) { end = it }
            Swatches(if (end == "bg") t.bg else t.bg2, "背景") { set(end, Colors.change(t, end, it), true) }
        }
        else -> {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp), Arrangement.spacedBy(8.dp)) {
                Button({ picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) { Text(if (t.image.isEmpty()) "写真を選ぶ" else "写真を変える") }
                if (t.image.isNotEmpty()) {
                    OutlinedButton({
                        BitmapFactory.decodeFile(File(Store.imageDir, t.image).path)?.let { b -> val (x, dark) = Colors.fromImage(b); set("fit", Colors.theme(x, dark, t).with("keyOpacity", 0.75), true) }
                    }) { Text("色を写真に合わせる") }
                    OutlinedButton({ wanted = null; set("image", t.with("image", ""), true) }) { Text("外す") }
                }
            }
            if (t.image.isNotEmpty()) { slide("写真の濃さ", "imageOpacity", t.imageOpacity, 1f, percent); slide("ぼかし", "imageBlur", t.imageBlur, 12f, { "%.0f".format(it) }, 1f) }
        }
    }
    Section("透け具合")
    slide("キーの濃さ", "keyOpacity", t.keyOpacity, 1f, percent); slide("背景の濃さ", "bgOpacity", t.bgOpacity, 1f, percent)
    Note("左へ動かすほど透明になります。")
}

@Composable
private fun ColorTab(t: Theme, part: String, choose: (String) -> Unit, set: (String, Theme, Boolean) -> Unit) {
    val p = parts.first { it.id == part }; var item by remember(part) { mutableStateOf(p.items[0].first) }
    Note("上の見本で、色を変えたい所を押してください。")
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp), Arrangement.spacedBy(6.dp)) { parts.forEach { FilterChip(it.id == part, { choose(it.id) }, { Text(it.name) }) } }
    if (p.items.size > 1) Choice(p.name, p.items, item) { item = it }
    val key = if (item == "bg1") "bg" else item; val now = android.graphics.Color.parseColor(t.json.getString(key))
    Swatches(now, p.name) { c -> set(item, if (item == "bg") Colors.change(Colors.change(t, "bg", c), "bg2", c) else Colors.change(t, key, c), true) }
    if (item == p.id && part != "bg" && part != "borderColor") Note("キーの色を変えて文字が読みにくくなるときは、文字の色も自動で変わります。")
}

@Composable
private fun ShapeTab(t: Theme, set: (String, Theme, Boolean) -> Unit) {
    @Composable fun slide(name: String, k: String, v: Float, range: ClosedFloatingPointRange<Float>, label: (Float) -> String, step: Float = 0.1f) = Slide(name, v, range, label, step, { set(k, Store.settings.theme.with(k, it), false) }) { set(k, Store.settings.theme.with(k, it), true) }
    Section("形を選ぶ")
    Grid(shapes, 3) { x ->
        val n = Theme(JSONObject(t.json.toString()).put("radius", x.radius).put("gap", x.gap).put("border", x.border).put("shadow", x.shadow))
        val on = t.radius == n.radius && t.gap == n.gap && t.border == n.border
        OutlinedButton({ set("shape", n, true) }, Modifier.weight(1f).padding(4.dp), shape = RoundedCornerShape((x.radius * 0.8).dp), border = BorderStrokeOf(on), contentPadding = PaddingValues(4.dp)) { Text(x.name, maxLines = 1) }
    }
    Section("細かく調節")
    slide("キーの丸み", "radius", t.radius, 0f..28f, { "%.0f".format(it) }, 1f); slide("キーの間隔", "gap", t.gap, 0f..8f, { "%.1f".format(it) }, 0.5f); slide("枠線の太さ", "border", t.border, 0f..3f, { "%.1f".format(it) }, 0.5f)
    slide("文字の大きさ", "fontScale", t.fontScale, 0.7f..1.5f, percent, 0.05f)
    ListItem({ Text("太字") }, trailingContent = { Switch(t.bold, { set("bold", t.with("bold", it), true) }) }); ListItem({ Text("キーの影") }, trailingContent = { Switch(t.shadow, { set("shadow", t.with("shadow", it), true) }) })
}
@Composable private fun BorderStrokeOf(on: Boolean) = androidx.compose.foundation.BorderStroke(if (on) 3.dp else 1.dp, if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline)

@Composable
private fun PlaceTab(s: Settings, set: (String, Any, Boolean) -> Unit) {
    @Composable fun slide(name: String, k: String, range: ClosedFloatingPointRange<Float>, label: (Float) -> String, step: Float) = Slide(name, s.num(k), range, label, step, { set(k, it, false) }) { set(k, it, true) }
    val dp: (Float) -> String = { if (it < 1) "なし" else "%.0f".format(it) }
    Section("画面の下からの高さ")
    Note("画面の下のナビゲーションバーなどと重なって押しにくいときに、キーボード全体を持ち上げます。キーボードの「位置・高さ」ボタンでも変えられます。")
    slide("縦画面", "bottomGap", 0f..160f, dp, 4f); slide("横画面", "bottomGapLandscape", 0f..160f, dp, 4f)
    Section("キーボードの高さ")
    slide("縦画面", "height", 0.7f..1.4f, percent, 0.05f); slide("横画面", "heightLandscape", 0.7f..1.4f, percent, 0.05f)
    Section("候補と片手モード")
    slide("候補の文字の大きさ", "candidateSize", 0.8f..1.5f, percent, 0.05f)
    Choice("片手モード", listOf("left" to "左寄せ", "off" to "オフ", "right" to "右寄せ"), s.str("oneHanded"), "タブレットのフリック入力では、左右の置き場所になります") { set("oneHanded", it, true) }
}
