package com.example.matrix_lock

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Intent
import android.graphics.Rect
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class LockActivity : FlutterActivity() {
    companion object {
        private const val TAG = "LockActivity"
        private const val APP_CHANNEL = "com.manueltutalcha.matrixlock/app"
        private const val EMERGENCY_CORNER_DP = 100
        private const val BRING_TO_FRONT_DELAY_MS = 180L
        private const val BRING_TO_FRONT_MIN_INTERVAL_MS = 1_200L
        private const val MAX_BRING_TO_FRONT_ATTEMPTS = 4
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val releaseWakeFlagsRunnable = Runnable {
        releaseTurnScreenOnFlag()
        dismissFullScreenNotification()
    }
    private val bringToFrontRunnable = Runnable { bringToFrontIfStillLocked() }

    private var appChannel: MethodChannel? = null
    private var activeConfig: LockConfig = LockConfig()
    private var isSessionUnlocked = false
    private var lastBringToFrontMs = 0L
    private var bringToFrontAttempts = 0
    private var touchGestureAllowed = false
    private val volumeKeyHistory = mutableListOf<String>()

    override fun getInitialRoute(): String = "/lock"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        isSessionUnlocked = false
        bringToFrontAttempts = 0
        volumeKeyHistory.clear()
        activeConfig = LockConfigStore.load(this)
        LockService.armSession()

        val shouldTurnScreenOn = intent?.getBooleanExtra(LockService.EXTRA_TURN_SCREEN_ON, false) == true
        applyLockScreenFlags(turnScreenOn = shouldTurnScreenOn)
        applyImmersiveMode()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        val fromLockService = intent.getBooleanExtra(LockService.EXTRA_FROM_LOCK_SERVICE, false)
        if (fromLockService && (!LockService.isSessionArmed || LockService.isWithinUnlockCooldown())) {
            moveTaskToBack(true)
            return
        }

        if (!fromLockService) {
            LockService.armSession()
        }

        activeConfig = LockConfigStore.load(this)
        if (isSessionUnlocked) {
            isSessionUnlocked = false
            bringToFrontAttempts = 0
            volumeKeyHistory.clear()
        }

        val shouldTurnScreenOn = intent.getBooleanExtra(LockService.EXTRA_TURN_SCREEN_ON, false)
        applyLockScreenFlags(turnScreenOn = shouldTurnScreenOn)
        applyImmersiveMode()
        pushConfigToFlutter()
    }

    override fun onResume() {
        super.onResume()
        mainHandler.removeCallbacks(bringToFrontRunnable)
        activeConfig = LockConfigStore.load(this)
        if (!isSessionUnlocked) {
            applyDisplayOptimization()
            applyImmersiveMode()
            updateGestureExclusionRects()
            pushConfigToFlutter()
        }

        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        mainHandler.postDelayed(releaseWakeFlagsRunnable, 400L)
    }

    override fun onPause() {
        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        if (!isSessionUnlocked && !isFinishing && isScreenInteractive()) {
            scheduleBringToFront()
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!isSessionUnlocked && isScreenInteractive()) {
            scheduleBringToFront()
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            bringToFrontAttempts = 0
            mainHandler.removeCallbacks(bringToFrontRunnable)
            if (!isSessionUnlocked) {
                applyImmersiveMode()
                updateGestureExclusionRects()
            }
        } else if (!isSessionUnlocked && isScreenInteractive()) {
            scheduleBringToFront()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isSessionUnlocked) {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (isSessionUnlocked) {
            return super.dispatchTouchEvent(ev)
        }

        // Only block touches natively when volume-only mode is active;
        // touch-based modes (pattern, pin, long_press) are handled in Flutter.
        if (activeConfig.unlockMethod == LockConfig.UNLOCK_VOLUME) {
            if (!activeConfig.allowEmergencyCornerBackup) {
                return true
            }
            if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
                touchGestureAllowed = isInsideEmergencyCorner(ev.x, ev.y)
            }
            return if (touchGestureAllowed) super.dispatchTouchEvent(ev) else true
        }

        return super.dispatchTouchEvent(ev)
    }

    private fun isInsideEmergencyCorner(x: Float, y: Float): Boolean {
        val size = EMERGENCY_CORNER_DP * resources.displayMetrics.density
        val width = window.decorView.width
        return x >= width - size && y <= size
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        if (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (isCallActive()) {
                return super.dispatchKeyEvent(event)
            }
            if (activeConfig.unlockMethod == LockConfig.UNLOCK_VOLUME &&
                event.action == KeyEvent.ACTION_DOWN &&
                event.repeatCount == 0
            ) {
                val direction = if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) "UP" else "DOWN"
                val pattern = activeConfig.volumePattern
                volumeKeyHistory.add(direction)
                if (volumeKeyHistory.size > pattern.size) {
                    volumeKeyHistory.removeAt(0)
                }
                if (volumeKeyHistory == pattern) {
                    window.decorView.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    unlockSession()
                }
            }
            // Swallow hardware volume events while locked so pocket presses don't change volume.
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun isScreenInteractive(): Boolean {
        val powerManager = getSystemService(PowerManager::class.java)
        return powerManager?.isInteractive == true
    }

    private fun scheduleBringToFront() {
        if (bringToFrontAttempts >= MAX_BRING_TO_FRONT_ATTEMPTS) return
        mainHandler.removeCallbacks(bringToFrontRunnable)
        mainHandler.postDelayed(bringToFrontRunnable, BRING_TO_FRONT_DELAY_MS)
    }

    private fun bringToFrontIfStillLocked() {
        if (isSessionUnlocked || isFinishing || isDestroyed) return
        if (hasWindowFocus()) return
        if (!isScreenInteractive() || isCallActive()) return
        if (bringToFrontAttempts >= MAX_BRING_TO_FRONT_ATTEMPTS) return

        val now = SystemClock.elapsedRealtime()
        if (now - lastBringToFrontMs < BRING_TO_FRONT_MIN_INTERVAL_MS) {
            scheduleBringToFront()
            return
        }
        lastBringToFrontMs = now
        bringToFrontAttempts++

        val relaunchIntent = Intent(this, LockActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
        }
        try {
            startActivity(relaunchIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Bring to front failed", e)
        }
    }

    private fun isCallActive(): Boolean {
        val audioManager = getSystemService(AudioManager::class.java) ?: return false
        val mode = audioManager.mode
        return mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION ||
            mode == AudioManager.MODE_RINGTONE
    }

    private fun unlockSession() {
        if (isSessionUnlocked) return
        isSessionUnlocked = true
        volumeKeyHistory.clear()
        LockService.onSessionUnlocked()
        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        mainHandler.removeCallbacks(bringToFrontRunnable)
        dismissFullScreenNotification()

        // Restore default system brightness & refresh rate
        window.attributes = window.attributes.apply {
            screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                preferredRefreshRate = 0f
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val keyguardManager = getSystemService(KeyguardManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            keyguardManager?.isKeyguardLocked == true
        ) {
            keyguardManager.requestDismissKeyguard(this, null)
        }

        moveTaskToBack(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getConfig" -> result.success(buildConfigPayload())
                    "unlockScreen" -> {
                        unlockSession()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun buildConfigPayload(): Map<String, Any> {
        return activeConfig.toMap().toMutableMap().apply {
            put("serviceRunning", LockService.isRunning)
        }
    }

    private fun pushConfigToFlutter() {
        appChannel?.invokeMethod("onConfigUpdated", buildConfigPayload())
    }

    override fun popSystemNavigator(): Boolean {
        unlockSession()
        return true
    }

    private fun applyImmersiveMode() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    }

    private fun updateGestureExclusionRects() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.decorView.post {
                val width = window.decorView.width
                val height = window.decorView.height
                if (width > 0 && height > 0) {
                    val exclusionWidth = (40 * resources.displayMetrics.density).toInt()
                    val exclusionRects = listOf(
                        Rect(0, 0, exclusionWidth, height),
                        Rect(width - exclusionWidth, 0, width, height)
                    )
                    window.decorView.systemGestureExclusionRects = exclusionRects
                }
            }
        }
    }

    private fun applyLockScreenFlags(turnScreenOn: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(turnScreenOn)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
            if (turnScreenOn) {
                @Suppress("DEPRECATION")
                window.addFlags(WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
            }
        }
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        applyDisplayOptimization()
    }

    private fun applyDisplayOptimization() {
        window.attributes = window.attributes.apply {
            val b = activeConfig.lockBrightness.toFloat()
            screenBrightness = if (b < 0f) {
                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            } else {
                b.coerceIn(0.02f, 1.0f)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                preferredRefreshRate = when (activeConfig.backgroundMode) {
                    LockConfig.MODE_MATRIX -> activeConfig.targetFps.toFloat().coerceIn(15f, 60f)
                    else -> 24f
                }
            }
        }
    }

    private fun releaseTurnScreenOnFlag() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun dismissFullScreenNotification() {
        val notificationManager = getSystemService(NotificationManager::class.java)
        notificationManager?.cancel(LockService.FULL_SCREEN_NOTIFICATION_ID)
    }
}
