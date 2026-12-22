package com.medikeypad.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import com.medikeypad.data.Settings
import com.medikeypad.data.Store

@Composable fun Section(s: String) = Text(s, Modifier.padding(start = 16.dp, top = 20.dp, bottom = 4.dp), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleSmall)

@Composable
fun Toggle(s: Settings, key: String, title: String, sub: String = "") = ListItem({ Text(title) }, Modifier.clickable { Store.set(key, !s.bool(key)) },
    supportingContent = if (sub.isEmpty()) null else ({ Text(sub) }), trailingContent = { Switch(s.bool(key), { Store.set(key, it) }) })

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun <T : Any> Choice(title: String, options: List<Pair<T, String>>, value: T, sub: String = "", set: (T) -> Unit) = Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
    Text(title); if (sub.isNotEmpty()) Text(sub, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
    Spacer(Modifier.height(6.dp))
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) { options.forEachIndexed { i, (v, l) -> SegmentedButton(v == value, { set(v) }, SegmentedButtonDefaults.itemShape(i, options.size), icon = {}) { Text(l, maxLines = 1) } } }
}

/** 指を離したときに保存するスライダー */
@Composable
fun Slide(title: String, value: Float, range: ClosedFloatingPointRange<Float>, label: (Float) -> String, set: (Float) -> Unit) {
    var v by remember(value) { mutableFloatStateOf(value) }
    Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
        Row { Text(title, Modifier.weight(1f)); Text(label(v), color = MaterialTheme.colorScheme.onSurfaceVariant) }
        Slider(v, { v = it }, valueRange = range, onValueChangeFinished = { set(Math.round(v * 100) / 100f) })
    }
}
val percent: (Float) -> String = { "${Math.round(it * 100)}%" }

@Composable
fun ColorRow(title: String, hex: String, set: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val c = runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(Color.Gray)
    ListItem({ Text(title) }, Modifier.clickable { open = true }, trailingContent = { Box(Modifier.size(34.dp).clip(CircleShape).background(c).border(1.dp, MaterialTheme.colorScheme.outline, CircleShape)) })
    if (open) ColorDialog(title, c, { open = false }) { set(it); open = false }
}

@Composable
private fun ColorDialog(title: String, initial: Color, close: () -> Unit, ok: (String) -> Unit) {
    val hsv = remember { FloatArray(3).also { android.graphics.Color.colorToHSV(initial.toArgb(), it) } }
    var h by remember { mutableFloatStateOf(hsv[0]) }; var s by remember { mutableFloatStateOf(hsv[1]) }; var v by remember { mutableFloatStateOf(hsv[2]) }
    fun hex() = "#%06X".format(android.graphics.Color.HSVToColor(floatArrayOf(h, s, v)) and 0xFFFFFF)
    var text by remember { mutableStateOf(hex()) }
    fun col(a: Float, b: Float, c: Float) = Color(android.graphics.Color.HSVToColor(floatArrayOf(a, b, c)))
    @Composable fun bar(name: String, value: Float, max: Float, colors: List<Color>, set: (Float) -> Unit) = Column {
        Text(name, style = MaterialTheme.typography.bodySmall)
        Box(contentAlignment = Alignment.Center) {
            Box(Modifier.fillMaxWidth().height(14.dp).clip(RoundedCornerShape(7.dp)).background(Brush.horizontalGradient(colors)))
            Slider(value, { set(it); text = hex() }, valueRange = 0f..max, colors = SliderDefaults.colors(activeTrackColor = Color.Transparent, inactiveTrackColor = Color.Transparent))
        }
    }
    AlertDialog(close, confirmButton = { TextButton({ ok(hex()) }) { Text("決定") } }, dismissButton = { TextButton(close) { Text("キャンセル") } }, title = { Text(title) }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(10.dp)).background(col(h, s, v)))
            bar("色あい", h, 360f, (0..6).map { col(it * 60f % 360f, 1f, 1f) }) { h = it }
            bar("あざやかさ", s, 1f, listOf(col(h, 0f, v), col(h, 1f, v))) { s = it }
            bar("明るさ", v, 1f, listOf(Color.Black, col(h, s, 1f))) { v = it }
            OutlinedTextField(text, { t ->
                text = t
                if (t.matches(Regex("#?[0-9a-fA-F]{6}"))) { val a = FloatArray(3); android.graphics.Color.colorToHSV(android.graphics.Color.parseColor("#" + t.removePrefix("#")), a); h = a[0]; s = a[1]; v = a[2] }
            }, label = { Text("カラーコード") }, singleLine = true)
        }
    })
}
