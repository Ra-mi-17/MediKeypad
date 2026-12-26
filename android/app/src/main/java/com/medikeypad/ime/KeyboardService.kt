package com.medikeypad.ime

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Insets as Margins
import android.graphics.RectF
import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.Build
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.text.InputType
import android.text.SpannableString
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.text.style.UnderlineSpan
import android.view.KeyEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.ExtractedTextRequest
import android.view.inputmethod.InputMethodManager
import android.widget.Toast
import com.medikeypad.core.Candidate
import com.medikeypad.core.Engine
import com.medikeypad.core.EngineState
import com.medikeypad.core.InputMode
import com.medikeypad.data.Claude
import com.medikeypad.data.Store
import com.medikeypad.settings.MainActivity

class KeyboardService : InputMethodService(), KeysView.Host {
    private lateinit var engine: Engine
    private var root: KeyboardRoot? = null
    private var state = EngineState.EMPTY
    private var selected = -1            // 変換キーで選択中の候補
    private var shown = ""               // 入力欄に出している未確定の文字
    private var last = ""                // その1つ前の文字
    private var japanese = true
    private var page = "main"            // main / num / sym / sym2
    private var shift = 0                // 0:小文字 1:次の1文字だけ大文字 2:大文字固定
    private var direct = false           // パスワード・メールアドレス・数字など、変換せず直接入力する欄
    private var url = false              // URL の欄。ブラウザの検索欄を兼ねるので候補は出すが、自動の大文字とピリオドは使わない
    private var kept: Boolean? = null    // 変換しない欄に入る前の言語（true: 日本語）
    private var secret = false           // 学習・履歴を残さない欄
    private var adjusting = false        // 位置と高さを調節中
    private var dismissed = false        // 次の語の予測をたたんで、メニューを出している
    private val margins = HashMap<Int, Margins>()   // 画面の向きごとの、ナビゲーションバーなどの分の余白
    private var loadedDictionary = -1
    private var lastEdit = 0L
    private var lastTap: Pair<Key, Long>? = null
    private var tapIndex = 0
    private var lastSpace = 0L
    private var shiftAt = 0L
    private val settings get() = Store.settings
    private val onSettings: () -> Unit = { applySettings(); refresh() }
    private val clipboard by lazy { getSystemService(ClipboardManager::class.java) }
    private val onClip = ClipboardManager.OnPrimaryClipChangedListener {
        // コピー元が「機密」と印を付けたもの（パスワード管理アプリなど）は記録しない
        val c = clipboard.primaryClip ?: return@OnPrimaryClipChangedListener
        val sensitive = c.description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true
        if (settings.bool("clipboard") && !secret && !sensitive && c.itemCount > 0) c.getItemAt(0).text?.toString()?.let { Store.addClip(it) }
    }

    override fun onCreate() {
        super.onCreate()
        engine = Engine.open(this)
        Store.listen(onSettings); Store.clearLearning = { engine.clearHistory(); refresh() }
        clipboard.addPrimaryClipChangedListener(onClip)
    }

    override fun onDestroy() {
        Store.unlisten(onSettings); Store.clearLearning = null
        clipboard.removePrimaryClipChangedListener(onClip)
        engine.close(); super.onDestroy()
    }

    override fun onCreateInputView(): View {
        val r = KeyboardRoot(this, this, ::pick, ::hold, ::toggleExpanded, { requestHideSelf(0) })
        // 古いOSでは IME のウィンドウがナビゲーションバーの上に置かれるので余白は不要
        if (Build.VERSION.SDK_INT >= 35) {
            // 画面を回すと作り直され、余白はウィンドウの大きさが決まった後に届く。同じ向きで前に届いた余白から始めて、開いた直後のずれを防ぐ
            val side = resources.configuration.orientation
            fun pad(p: Margins) = r.setPadding(p.left, 0, p.right, p.bottom)
            margins[side]?.let(::pad)
            r.setOnApplyWindowInsetsListener { _, i ->
                val p = i.getInsets(WindowInsets.Type.navigationBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.tappableElement())
                if (p.left != r.paddingLeft || p.right != r.paddingRight || p.bottom != r.paddingBottom) {
                    pad(p); r.post { r.requestLayout() }  // ウィンドウの大きさも決め直す（しないと、次に打つまで低い位置のままになる）
                }
                margins[side] = p; i
            }
        }
        root = r; applySettings(); refresh()
        return r
    }

    // 横画面でも全画面の入力欄にしない
    override fun onEvaluateFullscreenMode() = false

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val cls = info.inputType and InputType.TYPE_MASK_CLASS; val variation = info.inputType and InputType.TYPE_MASK_VARIATION
        val text = cls == InputType.TYPE_CLASS_TEXT
        val password = (text && variation in setOf(InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) ||
            (cls == InputType.TYPE_CLASS_NUMBER && variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        val numeric = cls == InputType.TYPE_CLASS_NUMBER || cls == InputType.TYPE_CLASS_PHONE || cls == InputType.TYPE_CLASS_DATETIME
        secret = password || info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0
        url = text && variation == InputType.TYPE_TEXT_VARIATION_URI
        direct = password || numeric || cls == InputType.TYPE_NULL || (text && variation in setOf(InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS))
        if (!restarting) { engine.clear(); shown = ""; engine.resetContext(); selected = -1; adjusting = false; dismissed = false; root?.showPanel(null) }
        else if (engine.composing) resume()
        if (!direct) { japanese = kept ?: japanese; kept = null } else if (!numeric && kept == null) { kept = japanese; japanese = false }
        page = if (numeric) "num" else "main"
        shift = 0; applySettings(); autoCapitalize(); refresh()
    }

    /**
     * 入力中に、アプリが入力欄をつなぎ直した。送信ボタンで欄を空にしたときもここに来る。
     * 未確定の文字が残っていれば続きから打てるようにし、消えていれば捨てる（捨てないと、次に打った文字の前に入ってしまう）
     */
    private fun resume() {
        val ic = currentInputConnection; val t = ic?.getExtractedText(ExtractedTextRequest(), 0)
        if (t?.text == null) { if (remains() == false) discard(); return }
        fun ends(s: String) = s.isNotEmpty() && t.selectionStart == t.selectionEnd && t.selectionEnd >= s.length && t.text.startsWith(s, t.selectionEnd - s.length)
        // つなぎ直しの直前に打った分は、入力欄に届いていないことがある。そのときは1つ前の文字が残っている
        val now = if (ends(shown)) shown else if (ends(last)) last else return discard()
        // つなぎ直すと未確定の印が外れることがあるので付け直す（付けないと、次に打ったときに同じ文字が二重に入る）
        val end = t.startOffset + t.selectionEnd
        ic.setComposingRegion(end - now.length, end)
        if (now != shown) showComposing()
    }

    /** 未確定の文字が、入力欄のカーソルの前に残っているか。読み取れない入力欄では null */
    private fun remains(): Boolean? = currentInputConnection?.getTextBeforeCursor(shown.length, 0)?.let { it.toString() == shown }

    /** 未確定の文字を、入力欄はそのままにしてキーボード側だけ忘れる */
    private fun discard() { engine.clear(); selected = -1; shown = ""; currentInputConnection?.finishComposingText(); engine.resetContext() }

    override fun onFinishInputView(finishing: Boolean) {
        if (engine.composing) { engine.clear(); shown = ""; currentInputConnection?.finishComposingText() }
        selected = -1; engine.save(); super.onFinishInputView(finishing)
    }

    override fun onConfigurationChanged(c: Configuration) { super.onConfigurationChanged(c); applySettings() }

    private fun applySettings() {
        engine.setOption(Engine.MEDICAL, settings.int("medicalLevel")); engine.setOption(Engine.FUZZY, settings.bool("fuzzy"))
        engine.setOption(Engine.LEARN, settings.bool("learn") && !secret); engine.setOption(Engine.PREDICT, settings.bool("predict"))
        if (loadedDictionary != Store.dictionaryVersion) { engine.loadWords(0, Store.userWords); engine.loadWords(1, Store.addonWords); loadedDictionary = Store.dictionaryVersion }
        updateLayout(); root?.apply(settings)
        window?.window?.let { w ->
            val t = settings.theme
            @Suppress("DEPRECATION") if (Build.VERSION.SDK_INT < 35) w.navigationBarColor = t.bg2
            if (Build.VERSION.SDK_INT >= 30) WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS.let { w.insetsController?.setSystemBarsAppearance(if (Color.luminance(t.bg2) > 0.5f) it else 0, it) }
        }
    }

    private fun updateLayout() {
        val lang = if (japanese) "ja" else "en"; val style = settings.str(if (japanese) "jaLayout" else "enLayout")
        val name = when (page) {
            "num" -> "num_flick"; "sym" -> "${lang}_sym"; "sym2" -> "${lang}_sym2"
            else -> "${lang}_$style" + if (style == "qwerty" && settings.bool("numberRow")) "_num" else ""
        }
        root?.keys?.let { if (it.layout.name != name) { it.layout = KeyLayout.get(name); root?.requestLayout() } }
        engine.setMode(if (!japanese) InputMode.ENGLISH else if (style == "qwerty" && page != "num") InputMode.ROMAJI else InputMode.KANA)
    }

    // ---- 表示の更新 ------------------------------------------------------

    private fun refresh() {
        state = if (direct) EngineState.EMPTY else engine.state()
        val r = root ?: return
        if (r.panel?.tag == "candidates" && !engine.composing) closePanel()
        if (engine.composing) { dismissed = false; adjusting = false }
        if (adjusting) { r.strip.set(ADJUST.map { ItemsView.Item(it.first, chip = true) }, keepOffset = true); r.showExpand(false) }
        else if (menu) { r.strip.set(MENU.map { ItemsView.Item(it.first, chip = true) }); r.showExpand(false) }
        else if (!engine.composing) { r.strip.set(listOf(ItemsView.Item("メニュー", chip = true)) + state.candidates.map(::item)); r.showExpand(false) }  // 次の語の予測
        else { r.strip.set(state.candidates.map(::item), selected); r.showExpand(true); (r.panel?.takeIf { it.tag == "candidates" } as? ItemsView)?.set(state.candidates.map(::item), selected) }
        r.keys.invalidate()
    }

    /** 候補欄にメニューを出しているか */
    private val menu get() = dismissed || state.candidates.isEmpty()
    private fun item(c: Candidate) = ItemsView.Item(c.text.replace('\n', ' '), c.note, c.medical)

    /** 未確定文字列を入力欄に反映する */
    private fun showComposing() {
        val ic = currentInputConnection ?: return
        lastEdit = SystemClock.uptimeMillis()
        val s = engine.state(); state = s
        val pick = s.candidates.getOrNull(selected)
        last = shown; shown = if (pick != null) pick.text + s.text.drop(pick.consumed) else s.text
        if (shown.isEmpty()) { ic.setComposingText("", 1); ic.finishComposingText() } else {
            val span = SpannableString(shown)
            span.setSpan(UnderlineSpan(), 0, shown.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE or Spanned.SPAN_COMPOSING)
            val head = if (pick != null) pick.text.length else if (s.range < s.text.length) s.range else 0
            if (head in 1..shown.length) span.setSpan(BackgroundColorSpan(0x553FA7B5), 0, head, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE or Spanned.SPAN_COMPOSING)
            ic.setComposingText(span, 1)
        }
        refresh()
    }

    private fun commit(s: String) {
        lastEdit = SystemClock.uptimeMillis()
        currentInputConnection?.commitText(s, 1); shown = ""
    }

    private fun pick(i: Int) {
        if (adjusting) { ADJUST.getOrNull(i)?.second?.invoke(this); return }
        if (menu) { MENU.getOrNull(i)?.second?.invoke(this); return }
        if (engine.composing) { feedback(); choose(i) } else if (i == 0) { dismissed = true; refresh() } else { feedback(); choose(i - 1) }
    }

    private fun choose(i: Int) {
        val ic = currentInputConnection
        ic?.beginBatchEdit()
        commit(engine.select(i)); selected = -1
        if (engine.composing) showComposing() else refresh()
        ic?.endBatchEdit()
        autoCapitalize()
    }

    private fun hold(i: Int) {
        if (adjusting || menu) return
        val n = if (engine.composing) i else i - 1; val c = state.candidates.getOrNull(n) ?: return
        if (engine.forget(n)) { toast("「${c.text}」を学習から削除しました"); refresh() } else toast(if (c.medical) "医学用語辞書の語です" else "標準辞書の語です")
    }

    /** 選択中の候補、または未確定文字列を確定する */
    private fun flush() {
        if (!engine.composing) return
        if (selected >= 0) { choose(selected); if (engine.composing) { commit(engine.commitRaw()) } }
        else commit(engine.commitRaw())
        selected = -1; refresh()
    }

    // ---- キー操作 --------------------------------------------------------

    override fun onKeyDown(k: Key) = feedback()

    private fun feedback() {
        val level = settings.int("haptic")
        if (level > 0) getSystemService(Vibrator::class.java)?.takeIf { it.hasVibrator() }?.vibrate(VibrationEffect.createOneShot(8L + level * 4, (40 * level).coerceIn(1, 255)))
        if (settings.bool("sound")) getSystemService(AudioManager::class.java)?.playSoundEffect(AudioManager.FX_KEYPRESS_STANDARD, -1f)
    }

    override fun labelFor(k: Key): String = when (k.action) {
        "space" -> if (engine.composing && japanese) "変換" else if (japanese) "空白" else "space"
        "enter" -> if (engine.composing && japanese) "確定" else when ((currentInputEditorInfo?.imeOptions ?: 0) and (EditorInfo.IME_MASK_ACTION or EditorInfo.IME_FLAG_NO_ENTER_ACTION)) {
            EditorInfo.IME_ACTION_SEARCH -> "検索"; EditorInfo.IME_ACTION_SEND -> "送信"; EditorInfo.IME_ACTION_GO -> "実行"; EditorInfo.IME_ACTION_NEXT -> "次へ"; EditorInfo.IME_ACTION_DONE -> "完了"; else -> "改行" }
        "mode" -> if (japanese) "あ/A" else "A/あ"
        "shift" -> if (shift == 2) "⇪" else "⇧"
        "" -> if (shift > 0 && k.out.length == 1 && k.out[0] in 'a'..'z') k.out.uppercase() else k.label
        else -> k.label
    }

    override fun isActive(k: Key) = k.action == "shift" && shift > 0
    override fun showGuide(k: Key, bounds: RectF, dir: Int) { root?.guide(k, bounds, dir, settings.bool("flickGuide")) }
    override fun hideGuide() { root?.hideGuide() }

    override fun onLongPress(k: Key): Boolean = when (k.action) {
        "mode" -> { getSystemService(InputMethodManager::class.java).showInputMethodPicker(); true }
        "shift" -> { shift = 2; root?.keys?.invalidate(); true }
        "num" -> { openPalette(false); true }
        else -> false
    }

    override fun onCursorDrag(steps: Int) = moveCursor(steps)

    /** カーソルを動かす。入力中なら確定してから */
    private fun moveCursor(steps: Int) {
        val ic = currentInputConnection
        if (engine.composing && ic != null) {
            // 確定の直後に矢印キーを送ると、確定前の状態に戻って文字が消える入力欄があるので、1回の編集にまとめる
            val e = ic.getExtractedText(ExtractedTextRequest(), 0)
            ic.beginBatchEdit(); flush()
            if (e?.text != null) (e.startOffset + e.selectionEnd + steps).coerceIn(e.startOffset, e.startOffset + e.text.length).let { ic.setSelection(it, it) }
            ic.endBatchEdit()
            if (e?.text != null) return
        }
        repeat(kotlin.math.abs(steps)) { sendDownUpKeyEvents(if (steps < 0) KeyEvent.KEYCODE_DPAD_LEFT else KeyEvent.KEYCODE_DPAD_RIGHT) }
    }

    override fun onKey(k: Key, dir: Int, repeat: Boolean) {
        dismissed = false
        when (k.action) {
            "" -> character(k, dir)
            "backspace" -> if (dir == 1) deleteLine() else backspace()
            "space" -> space()
            "enter" -> enter()
            "modify" -> modify()
            "undo" -> undo()
            "left", "right" -> arrow(if (k.action == "left") -1 else 1)
            "shift" -> { shift = when { shift == 2 -> 0; shift == 1 -> if (SystemClock.uptimeMillis() - shiftAt < 350) 2 else 0; else -> 1 }; shiftAt = SystemClock.uptimeMillis(); refresh() }
            "mode" -> { flush(); japanese = !japanese; page = "main"; shift = 0; updateLayout(); autoCapitalize(); refresh() }
            "num", "sym", "sym2" -> { page = k.action; updateLayout(); refresh() }
            "main" -> { page = "main"; updateLayout(); refresh() }
        }
        if (k.action != "") lastTap = null
    }

    private fun character(k: Key, dir: Int) {
        var s = k.text(dir).ifEmpty { return }
        val now = SystemClock.uptimeMillis()
        // トグル入力（同じキーの連打で あ→い→う）
        if (settings.bool("toggleInput") && dir == 0 && k.cycle.isNotEmpty() && !direct) {
            val prev = lastTap
            if (prev != null && prev.first === k && now - prev.second < 1000 && engine.composing) {
                tapIndex = (tapIndex + 1) % k.cycle.length; lastTap = k to now
                engine.replaceLast(k.cycle[tapIndex].toString()); showComposing(); return
            }
            tapIndex = 0; lastTap = k to now
        } else lastTap = null
        if (shift > 0 && s.length == 1 && s[0] in 'a'..'z') { s = s.uppercase(); if (shift == 1) shift = 0 }
        if (selected >= 0) flush()
        if (direct) { commit(s); refresh(); return }
        // 数字も記号も入力中にする。語と記号の切れ目では、先に前の分を確定する
        val ic = currentInputConnection
        ic?.beginBatchEdit()
        if (engine.composing && !engine.continues(s)) commit(engine.commitRaw())
        if (s[0] in '0'..'9' && !engine.composing) ic?.getTextBeforeCursor(40, 0)?.let { engine.setBefore(it.toString()) }   // 「体重」の後なら kg を出す
        engine.input(s); showComposing()
        ic?.endBatchEdit()
    }

    private fun backspace() {
        when {
            selected >= 0 -> { selected = -1; showComposing() }
            engine.composing -> { engine.backspace(); showComposing() }
            else -> { lastEdit = SystemClock.uptimeMillis(); engine.resetContext(); sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL); refresh(); autoCapitalize() }
        }
    }

    /** 削除キーの左フリック: 未確定文字、または行頭までをまとめて消す */
    private fun deleteLine() {
        if (engine.composing) { engine.clear(); selected = -1; showComposing(); return }
        val ic = currentInputConnection ?: return
        val before = ic.getTextBeforeCursor(1000, 0)?.toString().orEmpty()
        val n = before.length - (before.trimEnd('\n').lastIndexOf('\n') + 1)
        lastEdit = SystemClock.uptimeMillis(); engine.resetContext()
        if (n > 0) ic.deleteSurroundingText(n, 0) else sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL)
        refresh()
    }

    private fun space() {
        val now = SystemClock.uptimeMillis()
        if (engine.composing && japanese) {
            if (state.candidates.isNotEmpty()) { selected = (selected + 1) % state.candidates.size; showComposing() }
            return
        }
        flush()
        val ic = currentInputConnection
        if (!japanese && settings.bool("doubleSpace") && !direct && !url && now - lastSpace < 600 && ic?.getTextBeforeCursor(2, 0)?.let { it.length == 2 && it[0].isLetterOrDigit() && it[1] == ' ' } == true) {
            ic.deleteSurroundingText(1, 0); commit(". "); lastSpace = 0
        } else { commit(if (japanese && !direct) "　" else " "); lastSpace = now }
        engine.resetContext(); refresh(); autoCapitalize()
    }

    private fun enter() {
        if (engine.composing) { flush(); if (japanese) return }   // 英語は、確定と改行・実行を1回で行う
        val info = currentInputEditorInfo
        val action = (info?.imeOptions ?: 0) and EditorInfo.IME_MASK_ACTION
        engine.resetContext()
        if (info != null && info.imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION == 0 && action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED) currentInputConnection?.performEditorAction(action)
        else if (info != null && info.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT) commit("\n") else sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
        refresh(); autoCapitalize()
    }

    private fun modify() {
        if (engine.composing && selected < 0 && engine.modifyLast()) showComposing()
        else if (!japanese) { shift = if (shift == 0) 1 else 0; refresh() }
    }

    private fun arrow(dir: Int) {
        // 変換範囲を動かすのは日本語の語だけ。「（）」の後の ← などは、確定してカーソルを動かす
        if (engine.composing && japanese && state.text.any { it.isLetterOrDigit() }) { selected = -1; engine.moveRange(dir); showComposing(); return }
        moveCursor(dir)
    }

    /** 直前の確定を取り消して未確定に戻す */
    private fun undo() {
        val ic = currentInputConnection ?: return
        if (selected >= 0) { selected = -1; showComposing(); return }
        val had = if (engine.composing) state.text else ""
        val text = engine.undo()
        if (text.isEmpty()) return
        ic.beginBatchEdit()
        if (had.isNotEmpty()) { ic.setComposingText("", 1); ic.finishComposingText(); shown = "" }
        if (ic.getTextBeforeCursor(text.length, 0)?.toString() == text) { ic.deleteSurroundingText(text.length, 0); showComposing() }
        else { engine.clear(); refresh() }
        ic.endBatchEdit()
    }

    private fun autoCapitalize() {
        if (japanese || direct || url || !settings.bool("autoCap") || shift == 2 || engine.composing) return
        val info = currentInputEditorInfo ?: return
        val on = info.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT && currentInputConnection?.getCursorCapsMode(InputType.TYPE_TEXT_FLAG_CAP_SENTENCES) ?: 0 != 0
        val v = if (on) 1 else 0
        if (shift != v) { shift = v; root?.keys?.invalidate() }
    }

    override fun onUpdateSelection(os: Int, oe: Int, ns: Int, ne: Int, cs: Int, ce: Int) {
        super.onUpdateSelection(os, oe, ns, ne, cs, ce)
        if (engine.composing) {
            // 利用者がカーソルを動かした、またはアプリが文字を消した
            // Webページでは、この時点で中身を読み取れないことがある。そのときは、カーソルが未確定の文字より前へ戻ったかで見分ける
            if (if (ce >= 0) ns != ce || ne != ce else !(remains() ?: (ns >= shown.length || ns >= os))) { discard(); refresh() }
        } else if (SystemClock.uptimeMillis() - lastEdit > 400) { engine.resetContext(); refresh(); autoCapitalize() }
    }

    // ---- パネル ----------------------------------------------------------

    private fun closePanel() { root?.setExpanded(false); root?.showPanel(null) }

    private fun toggleExpanded() {
        val r = root ?: return
        if (r.panel != null) { closePanel(); return }
        val v = ItemsView(this, ItemsView.Mode.FLOW, ::choose, ::hold).apply { tag = "candidates"; isClickable = true; style(settings.theme) }
        r.showPanel(v); r.setExpanded(true); v.post { v.set(state.candidates.map(::item), selected) }
    }

    private fun insert(s: String) { flush(); commit(s); engine.resetContext() }

    private fun openPalette(emoji: Boolean) { flush(); root?.showPanel(Panel.palette(this, settings.theme, emoji, { feedback(); insert(it) }, ::closePanel, ::backspace)) }

    private fun openSnippets() {
        val s = settings.snippets
        root?.showPanel(Panel.list(this, settings.theme, "定型文（設定アプリで編集できます）", s.map { it.title }, { insert(s[it].body); closePanel() }, "戻る" to ::closePanel, "編集" to { openSettings("snippets") }))
    }

    private fun openClips() {
        val s = Store.clips()
        root?.showPanel(Panel.list(this, settings.theme, if (s.isEmpty()) "コピー履歴はまだありません" else "コピー履歴（24時間で消えます）", s, { insert(s[it]); closePanel() }, "戻る" to ::closePanel, "すべて消去" to { Store.clearClips(); openClips() }))
    }

    /** AIの対象: 選択範囲 → なければカーソル前の段落 */
    private fun openAi() {
        flush()
        val ic = currentInputConnection ?: return
        if (secret) { toast("この入力欄ではAIを使えません"); return }
        val sel = ic.getSelectedText(0)?.toString().orEmpty()
        val target = sel.ifEmpty { ic.getTextBeforeCursor(2000, 0)?.toString().orEmpty().trimEnd().let { b -> b.substring(b.lastIndexOf("\n\n").let { if (it < 0) 0 else it + 2 }) } }
        if (target.isBlank()) { toast("文章を選ぶか入力してから使ってください"); return }
        if (Store.apiKey.isEmpty()) { root?.showPanel(Panel(this, settings.theme).apply { title("AI"); body("Claude の APIキーを登録すると、文章の校正・翻訳・要約などが使えます。"); bar(button("戻る") { closePanel() }, button("設定を開く", accent = true) { openSettings("ai") }) }); return }
        root?.showPanel(Panel.list(this, settings.theme, "対象: ${target.replace('\n', ' ')}\n※Claudeに送信されます。患者さんを特定できる情報は含めないでください", settings.ai.map { it.title }, { runAi(it, target, sel.isNotEmpty()) }, "戻る" to ::closePanel))
    }

    private fun runAi(i: Int, target: String, selection: Boolean) {
        val action = settings.ai[i]
        val wait = Panel(this, settings.theme).apply { title(action.title); body("処理しています…"); bar(button("中止") { closePanel() }) }
        root?.showPanel(wait)
        Claude.run(action.body, target) { r ->
            if (root?.panel !== wait) return@run  // 中止された
            val p = Panel(this, settings.theme); p.title(action.title)
            r.onSuccess { text ->
                p.body(text)
                p.bar(p.button("戻る") { closePanel() }, p.button("コピー") { clipboard.setPrimaryClip(ClipData.newPlainText("MediKeypad", text)); closePanel() },
                    p.button("追記") { if (selection) currentInputConnection?.let { ic -> val e = ic.getExtractedText(android.view.inputmethod.ExtractedTextRequest(), 0); if (e != null) { val end = e.startOffset + maxOf(e.selectionStart, e.selectionEnd); ic.setSelection(end, end) } }; insert(text); closePanel() },
                    p.button("置き換え", accent = true) { replaceWith(text, target, selection) })
            }.onFailure { p.body(it.message ?: "失敗しました"); p.bar(p.button("戻る") { openAi() }, p.button("やり直す", accent = true) { runAi(i, target, selection) }) }
            root?.showPanel(p)
        }
    }

    private fun replaceWith(text: String, target: String, selection: Boolean) {
        val ic = currentInputConnection ?: return
        if (selection) { if (ic.getSelectedText(0)?.toString() != target) { toast("選択範囲が変わったため置き換えできません"); return }; insert(text) }
        else {
            val before = ic.getTextBeforeCursor(2100, 0)?.toString().orEmpty(); val tail = before.length - before.trimEnd().length
            if (!before.trimEnd().endsWith(target)) { toast("文章が変わったため置き換えできません"); return }
            ic.beginBatchEdit(); ic.deleteSurroundingText(target.length + tail, 0); insert(text); ic.endBatchEdit()
        }
        closePanel(); refresh()
    }

    private fun cycleHand() { val n = when (settings.str("oneHanded")) { "off" -> "right"; "right" -> "left"; else -> "off" }; Store.set("oneHanded", n) }
    private fun openSettings(tab: String = "") { startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra("tab", tab)) }
    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_SHORT).show()

    /** 位置と高さの調節。結果を見ながら動かせるように、キーは出したまま候補欄のボタンで行う */
    private fun adjust(gap: Int = 0, height: Float = 0f) {
        val side = if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) "Landscape" else ""
        if (gap != 0) Store.set("bottomGap$side", (settings.num("bottomGap$side") + gap).coerceIn(0f, 160f))
        if (height != 0f) Store.set("height$side", Math.round((settings.num("height$side") + height).coerceIn(0.7f, 1.4f) * 100) / 100f)
    }

    private companion object {
        val MENU: List<Pair<String, KeyboardService.() -> Unit>> = listOf(
            "絵文字" to { openPalette(true) }, "記号" to { openPalette(false) }, "定型文" to { openSnippets() },
            "AI" to { openAi() }, "コピー履歴" to { openClips() }, "片手" to { cycleHand() }, "位置・高さ" to { adjusting = true; toast("上へ・下へ: キーボードの位置\n縮める・広げる: キーの高さ"); refresh() },
            "単語登録" to { openSettings("words") }, "設定" to { openSettings() })
        val ADJUST: List<Pair<String, KeyboardService.() -> Unit>> = listOf(
            "完了" to { adjusting = false; refresh() }, "上へ" to { adjust(gap = 8) }, "下へ" to { adjust(gap = -8) },
            "縮める" to { adjust(height = -0.05f) }, "広げる" to { adjust(height = 0.05f) })
    }
}
