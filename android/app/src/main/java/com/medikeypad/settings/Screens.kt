package com.medikeypad.settings

import android.content.ClipData
import android.content.ClipboardManager
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.medikeypad.data.Claude
import com.medikeypad.data.Store
import com.medikeypad.data.Titled
import org.json.JSONObject

@Composable
fun InputScreen() {
    val s = rememberSettings()
    Column(Modifier.verticalScroll(rememberScrollState())) {
        Section("キー配列")
        Choice("日本語", listOf("flick" to "フリック", "qwerty" to "ローマ字"), s.str("jaLayout")) { Store.set("jaLayout", it) }
        Choice("英語", listOf("qwerty" to "QWERTY", "flick" to "フリック"), s.str("enLayout")) { Store.set("enLayout", it) }
        Toggle(s, "numberRow", "QWERTYに数字の段を付ける")
        Section("フリック")
        Toggle(s, "flickGuide", "フリックの十字ガイドを出す"); Toggle(s, "toggleInput", "連打でも入力する", "同じキーを続けて押すと「あ→い→う」と変わります")
        Slide("フリックの感度", s.num("flickSensitivity"), 0.5f..2f, percent) { Store.set("flickSensitivity", it) }
        Section("変換")
        Choice("医学用語の優先度", listOf(0 to "低い", 1 to "標準", 2 to "高い"), s.int("medicalLevel"), "同音の一般語と医学用語のどちらを先に出すか") { Store.set("medicalLevel", it) }
        Toggle(s, "predict", "予測候補を出す"); Toggle(s, "fuzzy", "濁点・小文字の省略を補う", "「たいちようえん」でも「大腸炎」を出します"); Toggle(s, "learn", "選んだ候補を学習する")
        Section("英語"); Toggle(s, "autoCap", "文の先頭を大文字にする"); Toggle(s, "doubleSpace", "空白2回でピリオド")
        Section("音・振動・履歴")
        Choice("振動", listOf(0 to "なし", 1 to "弱", 2 to "中", 3 to "強"), s.int("haptic")) { Store.set("haptic", it) }
        Toggle(s, "sound", "キー操作音"); Toggle(s, "clipboard", "コピー履歴を残す", "端末内だけに保存し、24時間で消えます")
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
fun WordsScreen() {
    val c = LocalContext.current
    var words by remember { mutableStateOf(Store.words()) }
    var reading by remember { mutableStateOf("") }; var surface by remember { mutableStateOf("") }; var topic by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf("") }; var message by remember { mutableStateOf("") }
    var found by remember { mutableStateOf<List<Pair<String, String>>>(emptyList()) }
    var addon by remember { mutableStateOf(Store.addonWords.exists()) }; var confirmErase by remember { mutableStateOf(false) }
    fun save(w: List<Triple<String, String, String>>) { Store.saveWords(w); words = Store.words() }
    val import = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { u: Uri? ->
        if (u != null) runCatching {
            val b = c.contentResolver.openInputStream(u)!!.use { it.readBytes() }
            val text = if (b.size > 2 && b[0] == 0xFF.toByte() && b[1] == 0xFE.toByte()) String(b, Charsets.UTF_16) else String(b).takeUnless { it.contains('\uFFFD') } ?: String(b, charset("MS932"))
            val add = text.removePrefix("\uFEFF").lines().filter { it.isNotBlank() && !it.startsWith("#") && !it.startsWith("!") }.mapNotNull { l -> val f = l.split('\t', ','); if (f.size >= 2) Triple(f[0], f[1], f.getOrElse(2) { "名詞" }) else null }
            save(add + words); message = "${add.size}語を読み込みました"
        }.onFailure { message = "読み込めませんでした" }
    }
    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { u: Uri? -> if (u != null) c.contentResolver.openOutputStream(u)?.use { it.write(words.joinToString("\n") { w -> "${w.first}\t${w.second}\t${w.third}" }.toByteArray()) } }
    LazyColumn {
        item {
            Section("単語を登録")
            Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(reading, { reading = it }, Modifier.fillMaxWidth(), label = { Text("読み（ひらがな・英数字）") }, singleLine = true); OutlinedTextField(surface, { surface = it }, Modifier.fillMaxWidth(), label = { Text("変換後の文字") })
                Button({ save(listOf(Triple(reading, surface, "名詞")) + words); reading = ""; surface = "" }, enabled = reading.isNotBlank() && surface.isNotBlank()) { Text("登録する") }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { OutlinedButton({ import.launch(arrayOf("text/*", "application/octet-stream")) }) { Text("ファイルから読み込む") }; OutlinedButton({ export.launch("medikeypad_words.txt") }, enabled = words.isNotEmpty()) { Text("書き出す") } }
                Text("Google日本語入力・Microsoft IME・ATOKの単語一覧（タブ区切り）を読み込めます。", style = MaterialTheme.typography.bodySmall); if (message.isNotEmpty()) Text(message)
            }
            Section("AIで用語集を作る")
            Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
                Text("分野名や用語の一覧を入れると、Claudeが読み付きの用語を作ります。確認してから登録できます。", style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(topic, { topic = it }, Modifier.fillMaxWidth(), label = { Text("例: 不整脈のカテーテルアブレーション") })
                Button({ busy = "ai"; message = ""; Claude.words(topic) { r -> busy = ""; r.onSuccess { found = it }.onFailure { message = it.message.orEmpty() } } }, enabled = topic.isNotBlank() && busy.isEmpty()) { Text(if (busy == "ai") "作成中…" else "用語を作る") }
            }
            Section("追加辞書")
            ListItem({ Text("DMiME 医学医療用語変換辞書") }, supportingContent = { Text((if (addon) "導入済み。" else "約4万語・2.6MB。") + "GPL-2.0のため同梱せず、GitHubの配布元から直接取得します。") }, trailingContent = {
                if (addon) TextButton({ Store.addonWords.delete(); addon = false; Store.dictionaryChanged() }) { Text("削除") }
                else TextButton({ busy = "dl"; Claude.downloadDmime { r -> busy = ""; r.onSuccess { addon = true; message = "${it}語を追加しました" }.onFailure { message = it.message.orEmpty() } } }, enabled = busy.isEmpty()) { Text(if (busy == "dl") "取得中…" else "追加") }
            })
            Section("学習"); ListItem({ Text("学習した内容をすべて消す") }, Modifier.clickable { confirmErase = true }, supportingContent = { Text("1語だけ消すときは、キーボードの候補を長押しします") })
            Section("登録した単語（${words.size}）")
        }
        itemsIndexed(words) { i, w -> ListItem({ Text(w.second) }, supportingContent = { Text(w.first) }, trailingContent = { TextButton({ save(words.filterIndexed { n, _ -> n != i }) }) { Text("削除") } }) }
        item { Spacer(Modifier.height(24.dp)) }
    }
    if (found.isNotEmpty()) {
        val off = remember(found) { mutableStateListOf<Int>() }
        AlertDialog({ found = emptyList() }, title = { Text("${found.size}語できました") }, text = { LazyColumn(Modifier.heightIn(max = 420.dp)) { itemsIndexed(found) { i, (r, w) -> Row(Modifier.fillMaxWidth().clickable { if (!off.remove(i)) off += i }, verticalAlignment = Alignment.CenterVertically) { Checkbox(i !in off, { if (!off.remove(i)) off += i }); Column { Text(w); Text(r, style = MaterialTheme.typography.bodySmall) } } } } },
            confirmButton = { TextButton({ save(found.filterIndexed { i, _ -> i !in off }.map { Triple(it.first, it.second, "名詞") } + words); found = emptyList() }) { Text("登録する") } }, dismissButton = { TextButton({ found = emptyList() }) { Text("やめる") } })
    }
    if (confirmErase) AlertDialog({ confirmErase = false }, title = { Text("学習内容を消しますか？") }, text = { Text("元に戻せません。登録した単語は残ります。") }, confirmButton = { TextButton({ Store.eraseLearning(); confirmErase = false; message = "学習内容を消しました" }) { Text("消す") } }, dismissButton = { TextButton({ confirmErase = false }) { Text("キャンセル") } })
}

/** 定型文・AIメニューの編集 */
@Composable
fun ListScreen(key: String, first: String, second: String, label: String) {
    val s = rememberSettings(); val list = if (key == "ai") s.ai else s.snippets
    var edit by remember { mutableStateOf<Int?>(null) }
    LazyColumn {
        itemsIndexed(list) { i, it -> ListItem({ Text(it.title) }, Modifier.clickable { edit = i }, supportingContent = { Text(it.body, maxLines = 2) }, trailingContent = { if (i > 0) TextButton({ Store.setList(key, first, second, list.toMutableList().apply { add(i - 1, removeAt(i)) }) }) { Text("↑") } }) }
        item { Button({ edit = -1 }, Modifier.padding(16.dp)) { Text("追加する") } }
    }
    edit?.let { n ->
        var a by remember(n) { mutableStateOf(list.getOrNull(n)?.title.orEmpty()) }; var b by remember(n) { mutableStateOf(list.getOrNull(n)?.body.orEmpty()) }
        AlertDialog({ edit = null }, title = { Text(if (n < 0) "追加" else "編集") }, text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { OutlinedTextField(a, { a = it }, label = { Text("名前") }, singleLine = true); OutlinedTextField(b, { b = it }, label = { Text(label) }, minLines = 4, maxLines = 10) } },
            confirmButton = { TextButton({ val x = Titled(a.trim(), b); Store.setList(key, first, second, if (n < 0) list + x else list.mapIndexed { i, o -> if (i == n) x else o }); edit = null }, enabled = a.isNotBlank() && b.isNotBlank()) { Text("保存") } },
            dismissButton = { Row { if (n >= 0) TextButton({ Store.setList(key, first, second, list.filterIndexed { i, _ -> i != n }); edit = null }) { Text("削除") }; TextButton({ edit = null }) { Text("キャンセル") } } })
    }
}

@Composable
fun AiScreen() {
    val s = rememberSettings(); var key by remember { mutableStateOf("") }; var has by remember { mutableStateOf(Store.apiKey.isNotEmpty()) }
    Column(Modifier.padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Text("Claude ConsoleのAPIキーを登録すると使えます。料金はAnthropicからご自身に請求されます。キーはこの端末に暗号化して保存します。")
        if (has) Row(verticalAlignment = Alignment.CenterVertically) { Text("APIキー: 登録済み", Modifier.weight(1f)); TextButton({ Store.apiKey = ""; has = false }) { Text("削除") } }
        else { OutlinedTextField(key, { key = it }, Modifier.fillMaxWidth(), label = { Text("APIキー") }, singleLine = true, visualTransformation = PasswordVisualTransformation()); Button({ Store.apiKey = key; key = ""; has = Store.apiKey.isNotEmpty() }, enabled = key.isNotBlank()) { Text("保存する") } }
        Text("対象の文章はAnthropicのAPIに送信されます。患者さんを特定できる情報は送らず、所属施設の規程に従ってください。", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
        Claude.models.forEach { (id, l) -> Row(Modifier.fillMaxWidth().clickable { Store.set("aiModel", id) }, verticalAlignment = Alignment.CenterVertically) { RadioButton(s.str("aiModel") == id, { Store.set("aiModel", id) }); Text(l) } }
    }
    Section("メニューと指示文"); ListScreen("ai", "name", "prompt", "Claudeへの指示")
}
