package com.example.matrix_lock

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import kotlin.math.hypot
import kotlin.math.min

/**
 * Pure native Android 3x3 Pattern Lock View for zero-latency (<15ms) WindowManager App Lock overlays.
 * Supports both visible and hidden (stealth) modes plus automatic intermediate-node connection.
 */
class NativePatternView(
    context: Context,
    private val accentColor: Int,
    private val hiddenMode: Boolean,
    private val onPatternComplete: (List<Int>) -> Unit
) : View(context) {

    private val selectedNodes = mutableListOf<Int>()
    private var dragX: Float = -1f
    private var dragY: Float = -1f
    private var isDragging = false
    private var isError = false

    private val density = resources.displayMetrics.density

    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(70, 255, 255, 255)
        style = Paint.Style.STROKE
        strokeWidth = 1.6f * density
    }

    private val activeRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = accentColor
        style = Paint.Style.STROKE
        strokeWidth = 2.6f * density
    }

    private val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(150, 255, 255, 255)
        style = Paint.Style.FILL
    }

    private val activeDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = accentColor
        style = Paint.Style.FILL
    }

    private val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(180, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor))
        style = Paint.Style.STROKE
        strokeWidth = 3.5f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    private val path = Path()

    fun flashError() {
        isError = true
        updateActiveColors(Color.parseColor("#FF5252"))
        invalidate()
        postDelayed({
            isError = false
            updateActiveColors(accentColor)
            invalidate()
        }, 700L)
    }

    private fun updateActiveColors(color: Int) {
        activeRingPaint.color = color
        activeDotPaint.color = color
        linePaint.color = Color.argb(180, Color.red(color), Color.green(color), Color.blue(color))
    }

    private fun nodeCenter(index: Int): Pair<Float, Float> {
        val side = min(width, height).toFloat()
        val offsetX = (width - side) / 2f
        val offsetY = (height - side) / 2f
        val cell = side / 3f
        val col = index % 3
        val row = index / 3
        return Pair(offsetX + cell * (col + 0.5f), offsetY + cell * (row + 0.5f))
    }

    private fun hitTest(x: Float, y: Float): Int? {
        val side = min(width, height).toFloat()
        if (side <= 0f) return null
        val radius = (side / 3f) * 0.34f
        for (i in 0..8) {
            val (cx, cy) = nodeCenter(i)
            if (hypot((x - cx).toDouble(), (y - cy).toDouble()) <= radius) {
                return i
            }
        }
        return null
    }

    private fun intermediateNode(a: Int, b: Int): Int? {
        val ax = a % 3
        val ay = a / 3
        val bx = b % 3
        val by = b / 3
        if ((ax + bx) % 2 == 0 && (ay + by) % 2 == 0) {
            val mid = ((ay + by) / 2) * 3 + ((ax + bx) / 2)
            if (mid != a && mid != b) return mid
        }
        return null
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                selectedNodes.clear()
                isDragging = true
                handlePoint(event.x, event.y)
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (isDragging) {
                    handlePoint(event.x, event.y)
                }
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (isDragging) {
                    isDragging = false
                    val completed = selectedNodes.toList()
                    selectedNodes.clear()
                    dragX = -1f
                    dragY = -1f
                    invalidate()
                    if (completed.isNotEmpty()) {
                        onPatternComplete(completed)
                    }
                }
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    private fun handlePoint(x: Float, y: Float) {
        dragX = x
        dragY = y
        val hit = hitTest(x, y)
        if (hit != null && hit !in selectedNodes) {
            if (selectedNodes.isNotEmpty()) {
                val mid = intermediateNode(selectedNodes.last(), hit)
                if (mid != null && mid !in selectedNodes) {
                    selectedNodes.add(mid)
                }
            }
            selectedNodes.add(hit)
            performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
        if (!hiddenMode) {
            invalidate()
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (hiddenMode) return

        if (selectedNodes.isNotEmpty()) {
            path.reset()
            val (fx, fy) = nodeCenter(selectedNodes.first())
            path.moveTo(fx, fy)
            for (i in 1 until selectedNodes.size) {
                val (nx, ny) = nodeCenter(selectedNodes[i])
                path.lineTo(nx, ny)
            }
            if (isDragging && dragX >= 0f && dragY >= 0f) {
                path.lineTo(dragX, dragY)
            }
            canvas.drawPath(path, linePaint)
        }

        val rNormal = 14f * density
        val rSelected = 18f * density
        val dNormal = 4.2f * density
        val dSelected = 7f * density

        for (i in 0..8) {
            val (cx, cy) = nodeCenter(i)
            val active = i in selectedNodes
            canvas.drawCircle(cx, cy, if (active) rSelected else rNormal, if (active) activeRingPaint else ringPaint)
            canvas.drawCircle(cx, cy, if (active) dSelected else dNormal, if (active) activeDotPaint else dotPaint)
        }
    }
}
