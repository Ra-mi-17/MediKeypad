package com.medikeypad.core

import android.content.Context
import java.io.File

/** shared/core の C API への橋渡し */
internal object Native {
    init { System.loadLibrary("mkcore") }
    external fun create(fd: Int, offset: Long, length: Long, dir: ByteArray): Long
    external fun destroy(h: Long)
    external fun setOption(h: Long, option: Int, value: Int)
    external fun loadWords(h: Long, slot: Int, path: ByteArray): Int
    external fun setMode(h: Long, mode: Int)
    external fun input(h: Long, s: ByteArray)
    external fun continues(h: Long, s: ByteArray): Boolean
    external fun replaceLast(h: Long, s: ByteArray)
    external fun modifyLast(h: Long): Boolean
    external fun backspace(h: Long): Boolean
    external fun moveRange(h: Long, d: Int)
    external fun isComposing(h: Long): Boolean
    external fun clear(h: Long)
    external fun state(h: Long): ByteArray
    external fun select(h: Long, i: Int): ByteArray
    external fun commitRaw(h: Long): ByteArray
    external fun undo(h: Long): ByteArray
    external fun forget(h: Long, i: Int): Boolean
    external fun setBefore(h: Long, s: ByteArray)
    external fun resetContext(h: Long)
    external fun clearHistory(h: Long)
    external fun save(h: Long): Boolean
}

class Candidate(val index: Int, val text: String, val consumed: Int, val flags: Int, val note: String) {
    val medical get() = flags and 1 != 0
    val history get() = flags and 2 != 0
}

/** text: 未確定文字列, range: 変換範囲の文字数 */
class EngineState(val text: String, val range: Int, val candidates: List<Candidate>) {
    companion object { val EMPTY = EngineState("", 0, emptyList()) }
}

enum class InputMode { KANA, ROMAJI, ENGLISH }

class Engine private constructor(private var h: Long) {
    fun setOption(option: Int, value: Int) = Native.setOption(h, option, value)
    fun setOption(option: Int, value: Boolean) = Native.setOption(h, option, if (value) 1 else 0)
    fun loadWords(slot: Int, file: File) = Native.loadWords(h, slot, file.path.toByteArray())
    fun setMode(m: InputMode) = Native.setMode(h, m.ordinal)
    fun input(s: String) = Native.input(h, s.toByteArray())
    /** 続けて入力するなら true。先に確定して区切るなら false */
    fun continues(s: String) = Native.continues(h, s.toByteArray())
    fun replaceLast(s: String) = Native.replaceLast(h, s.toByteArray())
    fun modifyLast() = Native.modifyLast(h)
    fun backspace() = Native.backspace(h)
    fun moveRange(d: Int) = Native.moveRange(h, d)
    val composing get() = Native.isComposing(h)
    fun clear() = Native.clear(h)
    fun select(i: Int) = String(Native.select(h, i))
    fun commitRaw() = String(Native.commitRaw(h))
    fun undo() = String(Native.undo(h))
    fun forget(i: Int) = Native.forget(h, i)
    /** カーソルの前の文章。数字の打ち始めに渡すと、項目名（体重など）に合う単位が候補に出る */
    fun setBefore(s: String) = Native.setBefore(h, s.toByteArray())
    fun resetContext() = Native.resetContext(h)
    fun clearHistory() = Native.clearHistory(h)
    fun save() = Native.save(h)
    fun close() { if (h != 0L) Native.destroy(h); h = 0 }

    fun state(): EngineState {
        val rec = String(Native.state(h)).split('\u001e')
        val head = rec[0].split('\u001f')
        return EngineState(head[0], head[1].toInt(), rec.drop(1).mapIndexed { i, r ->
            val f = r.split('\u001f')
            Candidate(i, f[0], f[1].toInt(), f[2].toInt(), f[3])
        })
    }

    companion object {
        const val MEDICAL = 0
        const val FUZZY = 1
        const val LEARN = 2
        const val PREDICT = 3

        fun open(context: Context): Engine {
            val dir = File(context.filesDir, "learning").apply { mkdirs() }
            context.assets.openFd("medikeypad.dic").use {
                val h = Native.create(it.parcelFileDescriptor.fd, it.startOffset, it.length, dir.path.toByteArray())
                check(h != 0L) { "辞書を開けませんでした" }
                return Engine(h)
            }
        }
    }
}
