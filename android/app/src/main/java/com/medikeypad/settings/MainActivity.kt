package com.medikeypad.settings

import android.content.Intent
import android.os.Bundle
import android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS
import android.view.inputmethod.InputMethodManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.medikeypad.BuildConfig
import com.medikeypad.data.Settings
import com.medikeypad.data.Store

class MainActivity : ComponentActivity() {
    private var screen by mutableStateOf("home")
    private var focusTick by mutableIntStateOf(0)

    override fun onCreate(b: Bundle?) {
        super.onCreate(b); enableEdgeToEdge(); open(intent)
        setContent { AppTheme { App(screen, focusTick) { screen = it } } }
    }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); open(i) }
    override fun onWindowFocusChanged(f: Boolean) { super.onWindowFocusChanged(f); if (f) focusTick++ }
    private fun open(i: Intent?) { screen = i?.getStringExtra("tab")?.ifEmpty { null } ?: screen }
}

@Composable
fun AppTheme(content: @Composable () -> Unit) {
    val teal = Color(0xFF0F7C8A)
    MaterialTheme(if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xFF6CC5D1), onPrimary = Color(0xFF06262B)) else lightColorScheme(primary = teal, secondaryContainer = Color(0xFFD5E9EC)), content = content)
}

/** Store の設定を Compose から監視する */
@Composable
fun rememberSettings(): Settings {
    var s by remember { mutableStateOf(Store.settings) }
    DisposableEffect(Unit) { val f = { s = Store.settings }; Store.listen(f); onDispose { Store.unlisten(f) } }
    return s
}

private val screens = listOf(
    Triple("look", "見た目", "テーマ・背景・色・形・キーボードの高さ"), Triple("input", "入力", "フリック／QWERTY、変換、音と振動"), Triple("words", "辞書と学習", "単語登録、追加辞書、AIで用語集を作る"),
    Triple("snippets", "定型文", "SOAP、所見、紹介状などのひな形"), Triple("ai", "AI", "Claudeによる校正・翻訳・要約"), Triple("about", "このアプリについて", "プライバシーとライセンス"))

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun App(screen: String, tick: Int, go: (String) -> Unit) {
    LaunchedEffect(screen) { LookHistory.clear() }
    BackHandler(screen != "home") { go("home") }
    Scaffold(topBar = {
        TopAppBar(title = { Text(screens.find { it.first == screen }?.second ?: "MediKeypad") }, navigationIcon = { if (screen != "home") TextButton({ go("home") }) { Text("‹ 戻る") } }, actions = { if (screen == "look") TextButton({ LookHistory.undo() }, enabled = LookHistory.any) { Text("元に戻す") } })
    }) { pad ->
        Box(Modifier.padding(pad).consumeWindowInsets(pad).imePadding().fillMaxSize(), Alignment.TopCenter) {
            Column(Modifier.widthIn(max = 720.dp).fillMaxSize()) {
                when (screen) {
                    "look" -> LookScreen(); "input" -> InputScreen(); "words" -> WordsScreen(); "snippets" -> ListScreen("snippets", "title", "text", "ひな形"); "ai" -> AiScreen(); "about" -> AboutScreen()
                    else -> HomeScreen(tick, go)
                }
            }
        }
    }
}

@Composable
private fun HomeScreen(tick: Int, go: (String) -> Unit) {
    val c = LocalContext.current
    val imm = remember { c.getSystemService(InputMethodManager::class.java) }
    val enabled = remember(tick) { imm.enabledInputMethodList.any { it.packageName == c.packageName } }
    val current = remember(tick) { android.provider.Settings.Secure.getString(c.contentResolver, "default_input_method").orEmpty().startsWith(c.packageName + "/") }
    var trial by remember { mutableStateOf("") }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        if (!enabled || !current) Card(Modifier.fillMaxWidth().padding(16.dp)) {
            Column(Modifier.padding(16.dp), Arrangement.spacedBy(10.dp)) {
                Text(if (!enabled) "はじめに、キーボードを有効にします" else "あとは、使うキーボードを切り替えるだけです", style = MaterialTheme.typography.titleMedium)
                if (!enabled) { Text("開いた画面で「MediKeypad」をオンにしてください。Androidの警告は、すべての追加キーボードに表示されるものです。"); Button({ c.startActivity(Intent(ACTION_INPUT_METHOD_SETTINGS)) }) { Text("キーボードの設定を開く") } }
                else Button({ imm.showInputMethodPicker() }) { Text("MediKeypadに切り替える") }
            }
        }
        OutlinedTextField(trial, { trial = it }, Modifier.fillMaxWidth().padding(16.dp), label = { Text("ためし打ち") }, placeholder = { Text("例: しんきんこうそく") }, minLines = 2)
        screens.forEach { (id, title, sub) -> ListItem({ Text(title) }, Modifier.clickable { go(id) }, supportingContent = { Text(sub) }, trailingContent = { Text("›", style = MaterialTheme.typography.titleLarge) }) }
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun AboutScreen() {
    val notices = remember { Store.asset("notices.txt") }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Text("MediKeypad ${BuildConfig.VERSION_NAME}", style = MaterialTheme.typography.titleMedium)
        Text("プライバシー", style = MaterialTheme.typography.titleMedium)
        Text("変換と学習は端末の中だけで行い、入力内容を外部に送りません。通信するのは、AI機能を実行したときと、追加辞書をダウンロードしたときだけです。AI機能では対象の文章がAnthropicのAPIに送信されます。患者さんを特定できる情報は送らないでください。")
        Text("変換結果や薬剤名、AIの出力が正しいことは保証できません。診療に使う前に必ず確認してください。")
        Text("使用しているデータとライセンス", style = MaterialTheme.typography.titleMedium)
        SelectionContainer { Text(notices, style = MaterialTheme.typography.bodySmall) }
    }
}
