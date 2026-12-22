package com.medikeypad.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** 配色。項目名は iOS 版と共通の JSON（shared/data/themes.json）に合わせる */
class Theme(val json: JSONObject) {
    val name: String get() = json.optString("name")
    val dark get() = json.optBoolean("dark")
    val bg get() = color("bg"); val bg2 get() = color("bg2")
    val key get() = color("key"); val keySpecial get() = color("keySpecial"); val accent get() = color("accent")
    val text get() = color("text"); val textSpecial get() = color("textSpecial"); val textAccent get() = color("textAccent"); val hint get() = color("hint")
    val borderColor get() = color("borderColor")
    val bgOpacity get() = num("bgOpacity", 1f); val keyOpacity get() = num("keyOpacity", 1f)
    val image: String get() = json.optString("image"); val imageOpacity get() = num("imageOpacity", 1f); val imageBlur get() = num("imageBlur", 0f)
    val radius get() = num("radius", 8f); val gap get() = num("gap", 3f); val border get() = num("border", 0f)
    val shadow get() = json.optBoolean("shadow"); val fontScale get() = num("fontScale", 1f); val bold get() = json.optBoolean("bold")
    private fun num(k: String, d: Float) = json.optDouble(k, d.toDouble()).toFloat()
    private fun color(k: String) = runCatching { Color.parseColor(json.getString(k)) }.getOrDefault(Color.GRAY)
    /** 候補欄やパネル（背景の上に直接書く所）の文字色 */
    val barText get() = Colors.readable(bg, text); val barHint get() = Colors.readable(bg, hint, 2.5f)
    fun with(k: String, v: Any) = Theme(JSONObject(json.toString()).put(k, v))
}

class Titled(val title: String, val body: String)

class Settings(val json: JSONObject) {
    val theme by lazy { Theme(json.getJSONObject("theme")) }
    fun str(k: String): String = json.optString(k)
    fun bool(k: String) = json.optBoolean(k)
    fun int(k: String) = json.optInt(k)
    fun num(k: String) = json.optDouble(k, 1.0).toFloat()
    val snippets by lazy { json.getJSONArray("snippets").objects().map { Titled(it.optString("title"), it.optString("text")) } }
    val ai by lazy { json.getJSONArray("ai").objects().map { Titled(it.optString("name"), it.optString("prompt")) } }
}

fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }
fun JSONArray.strings() = (0 until length()).map { getString(it) }

/** 設定・ユーザー辞書・クリップボード履歴の置き場。IME と設定画面は同じプロセスなので変更はその場で伝わる */
object Store {
    private lateinit var app: Context
    private val listeners = mutableListOf<() -> Unit>()
    lateinit var settings: Settings private set
    var dictionaryVersion = 0; private set

    private val file get() = File(app.filesDir, "settings.json")
    val userWords get() = File(app.filesDir, "user_words.tsv")
    val addonWords get() = File(app.filesDir, "addon_dmime.tsv")
    val imageDir get() = File(app.filesDir, "images").apply { mkdirs() }

    fun asset(name: String) = app.assets.open(name).bufferedReader().use { it.readText() }
    val themes by lazy { JSONArray(asset("themes.json")).objects().map { Theme(it) } }

    fun init(context: Context) {
        app = context.applicationContext
        settings = Settings(merge(runCatching { JSONObject(file.readText()) }.getOrDefault(JSONObject())))
    }

    private fun merge(user: JSONObject): JSONObject {
        val d = JSONObject(asset("defaults.json"))
        for (k in user.keys()) if (d.has(k)) {
            if (k == "theme") { val t = d.getJSONObject("theme"); val u = user.optJSONObject("theme") ?: continue; for (x in u.keys()) t.put(x, u.get(x)) }
            else if (d.get(k)::class == user.get(k)::class || (d.get(k) is Number && user.get(k) is Number)) d.put(k, user.get(k))
        }
        return d
    }

    /** save = false は、スライダーを動かしている間の見た目の確認用（ファイルには書かない） */
    fun set(k: String, v: Any, save: Boolean = true) = replace(JSONObject(settings.json.toString()).put(k, v), save)
    fun setTheme(t: Theme, save: Boolean = true) = set("theme", t.json, save)
    fun replace(j: JSONObject, save: Boolean = true) {
        settings = Settings(merge(j))
        if (!save) { notifyChanged(); return }
        val tmp = File(file.path + ".tmp"); tmp.writeText(settings.json.toString()); tmp.renameTo(file)
        notifyChanged()
    }
    fun setList(k: String, first: String, second: String, items: List<Titled>) =
        set(k, JSONArray(items.map { JSONObject().put(first, it.title).put(second, it.body) }))

    fun listen(f: () -> Unit) { listeners += f }
    fun unlisten(f: () -> Unit) { listeners -= f }
    private fun notifyChanged() = listeners.toList().forEach { it() }

    // ---- ユーザー辞書（読み<TAB>表記<TAB>品詞） ----
    fun words(): List<Triple<String, String, String>> = if (!userWords.exists()) emptyList() else userWords.readLines().mapNotNull {
        val c = it.split('\t'); if (it.startsWith("#") || c.size < 2) null else Triple(c[0], c[1], c.getOrElse(2) { "名詞" })
    }
    fun saveWords(w: List<Triple<String, String, String>>) {
        fun clean(s: String) = s.replace('\t', ' ').replace('\n', ' ').trim()
        userWords.writeText(w.filter { it.first.isNotBlank() && it.second.isNotBlank() }.distinctBy { it.first to it.second }.joinToString("") { "${clean(it.first)}\t${clean(it.second)}\t${clean(it.third)}\n" })
        dictionaryChanged()
    }
    fun dictionaryChanged() { dictionaryVersion++; notifyChanged() }

    // ---- 学習の消去は、エンジンを持つ IME 側へ頼む ----
    var clearLearning: (() -> Unit)? = null
    fun eraseLearning() { clearLearning?.invoke() ?: File(app.filesDir, "learning/history.tsv").delete() }

    // ---- 背景画像 ----
    fun importImage(uri: Uri): String? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        app.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, o) }
        if (o.outWidth <= 0) return null
        val opt = BitmapFactory.Options().apply { inSampleSize = Integer.highestOneBit(maxOf(1, maxOf(o.outWidth, o.outHeight) / 1600)) }
        val bmp = app.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opt) } ?: return null
        val name = "bg_${System.currentTimeMillis()}.jpg"
        imageDir.listFiles()?.forEach { if (it.name != settings.theme.image) it.delete() }  // 直前の画像は「元に戻す」用に残す
        File(imageDir, name).outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        return name
    }

    // ---- クリップボード履歴（端末内だけ・最大30件・24時間で消去） ----
    private val clipFile get() = File(app.filesDir, "clips.json")
    private fun liveClips(): List<JSONObject> {
        val now = System.currentTimeMillis()
        return runCatching { JSONArray(clipFile.readText()).objects().filter { now - it.getLong("t") < 86_400_000 } }.getOrDefault(emptyList())
    }
    fun clips(): List<String> = liveClips().map { it.getString("s") }
    fun addClip(s: String) {
        if (s.isBlank() || s.length > 5000) return
        val l = listOf(JSONObject().put("s", s).put("t", System.currentTimeMillis())) + liveClips().filter { it.getString("s") != s }
        clipFile.writeText(JSONArray(l.take(30)).toString())
    }
    fun clearClips() { clipFile.delete() }

    // ---- 最近使った絵文字・記号 ----
    private val prefs get() = app.getSharedPreferences("recent", Context.MODE_PRIVATE)
    fun recent(k: String) = prefs.getString(k, "")!!.split('\u001f').filter { it.isNotEmpty() }
    fun addRecent(k: String, s: String) = prefs.edit().putString(k, (listOf(s) + recent(k).filter { it != s }).take(40).joinToString("\u001f")).apply()

    // ---- APIキー: Android Keystore の鍵で暗号化して保存 ----
    private fun secret(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey("mk_api", null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder("mk_api", KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
    }
    var apiKey: String
        get() = runCatching {
            val b = Base64.decode(app.getSharedPreferences("secure", Context.MODE_PRIVATE).getString("k", "")!!, Base64.NO_WRAP)
            if (b.size < 13) return ""
            val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, b, 0, 12)) }
            String(c.doFinal(b, 12, b.size - 12))
        }.getOrDefault("")
        set(v) {
            val p = app.getSharedPreferences("secure", Context.MODE_PRIVATE).edit()
            if (v.isBlank()) { p.remove("k").apply(); return }
            val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, secret()) }
            p.putString("k", Base64.encodeToString(c.iv + c.doFinal(v.trim().toByteArray()), Base64.NO_WRAP)).apply()
        }
}
