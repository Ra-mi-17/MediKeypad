package com.medikeypad

import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.inputmethod.InputMethodManager
import android.webkit.WebView
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Button as ComposeButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier

/**
 * 自動テスト用: 送信すると入力欄を空にする、チャットのような画面。
 * 空にする方法はアプリによって違い、キーボードへの伝わり方も変わるので mode で切り替える
 */
class ChatActivity : ComponentActivity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        when (val mode = intent.getStringExtra("mode")) {
            "compose" -> setContent {
                var text by remember { mutableStateOf("") }; var sent by remember { mutableStateOf("") }
                Column(Modifier.safeDrawingPadding()) {
                    TextField(text, { text = it }, Modifier.fillMaxWidth())
                    ComposeButton({ sent = text; text = "" }) { Text("送信") }; Text("済:$sent")
                }
            }
            "web" -> setContentView(WebView(this).apply {
                fitsSystemWindows = true; settings.javaScriptEnabled = true
                loadDataWithBaseURL(null, "<meta name=viewport content='width=device-width'><body style='padding-top:40px;font-size:24px'><input id=f style='width:90%;font-size:24px'><p><button style='font-size:24px' onmousedown='event.preventDefault()' onclick='s.textContent=\"済:\"+f.value;f.value=\"\"'>送信</button><p id=s>済:", "text/html", "utf-8", null)
            })
            else -> setContentView(LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL; fitsSystemWindows = true
                val field = EditText(context); val sent = TextView(context).apply { text = "済:" }
                // restart: 文字が変わるたびに入力欄をつなぎ直すアプリ
                if (mode == "restart") field.addTextChangedListener(object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                    override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                    override fun afterTextChanged(s: Editable?) { field.post { getSystemService(InputMethodManager::class.java).restartInput(field) } }
                })
                addView(field, LinearLayout.LayoutParams(-1, -2))
                addView(Button(context).apply { text = "送信"; setOnClickListener { sent.text = "済:${field.text}"; if (mode == "clear") field.text.clear() else field.setText("") } }, LinearLayout.LayoutParams(-2, -2))
                addView(sent)
            })
        }
    }
}
