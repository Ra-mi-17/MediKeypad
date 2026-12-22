package com.medikeypad.ime

import com.medikeypad.data.Store
import com.medikeypad.data.objects
import com.medikeypad.data.strings
import org.json.JSONObject

class Key(val x: Float, val y: Float, val w: Float, val h: Float, val label: String, val out: String, val flicks: List<String>,
          val action: String, val hint: String, val cycle: String, val kind: String) {
    /** dir: 0=中央 1=左 2=上 3=右 4=下 */
    fun text(dir: Int) = if (dir == 0) out else flicks.getOrElse(dir - 1) { "" }
}

class KeyLayout(val name: String, val cols: Float, val rows: Int, val flick: Boolean, val keys: List<Key>) {
    companion object {
        private val all: Map<String, KeyLayout> by lazy {
            val j = JSONObject(Store.asset("layouts.json"))
            j.keys().asSequence().associateWith { n ->
                val l = j.getJSONObject(n)
                KeyLayout(n, l.getDouble("cols").toFloat(), l.getInt("rows"), l.getBoolean("flick"), l.getJSONArray("keys").objects().map { k ->
                    fun f(s: String) = k.getDouble(s).toFloat()
                    val action = k.optString("a")
                    Key(f("x"), f("y"), f("w"), f("h"), k.getString("t"), if (action.isEmpty()) k.optString("o", k.getString("t")) else "",
                        k.optJSONArray("f")?.strings() ?: emptyList(), action, k.optString("s"), k.optString("c"), k.optString("k"))
                })
            }
        }
        fun get(name: String) = all.getValue(name)
    }
}
