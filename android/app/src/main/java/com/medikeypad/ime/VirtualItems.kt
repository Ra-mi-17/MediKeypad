package com.medikeypad.ime

import android.graphics.Rect
import android.os.Bundle
import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import androidx.customview.widget.ExploreByTouchHelper

/** 1枚のビューに描いたキーや候補を、TalkBack に1つずつのボタンとして見せる */
class VirtualItems(view: View, private val count: () -> Int, private val label: (Int) -> String, private val bounds: (Int, Rect) -> Unit, private val click: (Int) -> Unit) : ExploreByTouchHelper(view) {
    private val r = Rect()
    init { ViewCompat.setAccessibilityDelegate(view, this) }
    override fun getVirtualViewAt(x: Float, y: Float): Int = (0 until count()).firstOrNull { bounds(it, r); r.contains(x.toInt(), y.toInt()) } ?: INVALID_ID
    override fun getVisibleVirtualViews(ids: MutableList<Int>) { ids.addAll(0 until count()) }
    override fun onPopulateNodeForVirtualView(id: Int, node: AccessibilityNodeInfoCompat) {
        if (id < count()) { bounds(id, r); node.contentDescription = label(id) } else { r.set(0, 0, 1, 1); node.contentDescription = "" }
        if (r.isEmpty) r.set(0, 0, 1, 1)
        @Suppress("DEPRECATION") node.setBoundsInParent(r); node.className = "android.widget.Button"; node.addAction(AccessibilityNodeInfoCompat.AccessibilityActionCompat.ACTION_CLICK)
    }
    override fun onPerformActionForVirtualView(id: Int, action: Int, args: Bundle?): Boolean = if (action == AccessibilityNodeInfoCompat.ACTION_CLICK && id < count()) { click(id); true } else false
}
