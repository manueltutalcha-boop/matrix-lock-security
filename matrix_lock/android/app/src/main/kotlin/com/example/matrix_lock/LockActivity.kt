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
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class LockActivity : FlutterFragmentActivity() {
    companion object {
        private const val TAG = "LockActivity"
        private const val APP_CHANNEL = "com.manueltutalcha.matrixlock/app"
        private const val EMERGENCY_CORNER_DP = 100
        private const val BRING_TO_FRONT_DELAY_MS = 180L
        private const val BRING_TO_FRONT_MIN_INTERVAL_MS = 1_200L
        private const val MAX_BRING_TO_FRONT_ATTEMPTS = 4

        const val EXTRA_LOCK_MODE = "extra_lock_mode"
        const val EXTRA_TARGET_PACKAGE = "extra_target_package"
        const val EXTRA_LAUNCH_ON_UNLOCK = "extra_launch_on_unlock"
        const val EXTRA_SHIELD_NOTIF_ID = "extra_shield_notif_id"
        const val EXTRA_START_RECOVERY = "extra_start_recovery"

        const val MODE_SCREEN_LOCK = "screen_lock"
        const val MODE_APP_LOCK = "app_lock"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val releaseWakeFlagsRunnable = Runnable {
        releaseTurnScreenOnFlag()
        dismissFullScreenNotification()
    }
    private val bringToFrontRunnable = Runnable { bringToFrontIfStillLocked() }
    private val alertListener: () -> Unit = {
        mainHandler.post {
            appChannel?.invokeMethod("onShieldedAlertsUpdated", HiddenNotificationRegistry.getActiveAlerts())
        }
    }

    private var appChannel: MethodChannel? = null
    private var activeConfig: LockConfig = LockConfig()
    private var lockMode: String = MODE_SCREEN_LOCK
    private var targetPackage: String? = null
    private var launchTargetOnUnlock: Boolean = false
    private var shieldNotifId: Int = -1
    private var startRecoveryOnOpen: Boolean = false

    private var isSessionUnlocked = false
    private var biometricPromptActive = false
    private var lastBringToFrontMs = 0L
    private var bringToFrontAttempts = 0
    private var touchGestureAllowed = false
    private val volumeKeyHistory = mutableListOf<String>()

    override fun getInitialRoute(): String = "/lock"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        HiddenNotificationRegistry.addListener(alertListener)
        applyIntentState(intent, fromOnCreate = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        applyIntentState(intent, fromOnCreate = false)
        pushConfigToFlutter()
    }

    private fun applyIntentState(intent: Intent?, fromOnCreate: Boolean) {
        AppLockOverlayController.dismiss(this)
        val fromLockService = intent?.getBooleanExtra(LockService.EXTRA_FROM_LOCK_SERVICE, false) == true
        val incomingMode = intent?.getStringExtra(EXTRA_LOCK_MODE) ?: MODE_SCREEN_LOCK

        if (!fromOnCreate &&
            incomingMode == MODE_SCREEN_LOCK &&
            fromLockService &&
            (!LockService.isSessionArmed || LockService.isWithinUnlockCooldown())
        ) {
            moveTaskToBack(true)
            return
        }

        lockMode = incomingMode
        targetPackage = intent?.getStringExtra(EXTRA_TARGET_PACKAGE)?.takeIf { it.isNotBlank() }
        launchTargetOnUnlock = intent?.getBooleanExtra(EXTRA_LAUNCH_ON_UNLOCK, false) == true
        shieldNotifId = intent?.getIntExtra(EXTRA_SHIELD_NOTIF_ID, -1) ?: -1
        startRecoveryOnOpen = intent?.getBooleanExtra(EXTRA_START_RECOVERY, false) == true

        activeConfig = LockConfigStore.load(this)
        if (lockMode == MODE_SCREEN_LOCK && !fromLockService) {
            LockService.armSession()
        }

        if (fromOnCreate || isSessionUnlocked || lockMode == MODE_APP_LOCK) {
            isSessionUnlocked = false
            bringToFrontAttempts = 0
            volumeKeyHistory.clear()
        }

        val shouldTurnScreenOn = intent?.getBooleanExtra(LockService.EXTRA_TURN_SCREEN_ON, false) == true
        applyLockScreenFlags(turnScreenOn = shouldTurnScreenOn)
        applyImmersiveMode()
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
        if (!isSessionUnlocked &&
            !biometricPromptActive &&
            !isFinishing &&
            lockMode == MODE_SCREEN_LOCK &&
            isScreenInteractive()
        ) {
            scheduleBringToFront()
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!isSessionUnlocked &&
            !biometricPromptActive &&
            lockMode == MODE_SCREEN_LOCK &&
            isScreenInteractive()
        ) {
            scheduleBringToFront()
        }
    }

    override fun onDestroy() {
        HiddenNotificationRegistry.removeListener(alertListener)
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
        } else if (!isSessionUnlocked &&
            !biometricPromptActive &&
            lockMode == MODE_SCREEN_LOCK &&
            isScreenInteractive()
        ) {
            scheduleBringToFront()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isSessionUnlocked) {
            @Suppress("DEPRECATION")
            super.onBackPressed()
            return
        }
        if (lockMode == MODE_APP_LOCK) {
            // Safely exit to Home so the locked app beneath stays protected
            navigateHomeFromAppLock()
        }
    }

    private fun navigateHomeFromAppLock() {
        isSessionUnlocked = true
        AppLockSessionManager.clearAll()
        val homeIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(homeIntent)
        } catch (_: Exception) {
            moveTaskToBack(true)
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (isSessionUnlocked || lockMode == MODE_APP_LOCK) {
            return super.dispatchTouchEvent(ev)
        }

        // Allow touch when active shielded alerts are visible on screen lock or touch unlock is configured
        if (activeConfig.unlockMethod == LockConfig.UNLOCK_VOLUME &&
            HiddenNotificationRegistry.getActiveAlerts().isEmpty()
        ) {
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
            if (lockMode == MODE_APP_LOCK || isCallActive()) {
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
        if (isSessionUnlocked || biometricPromptActive || isFinishing || isDestroyed) return
        if (lockMode != MODE_SCREEN_LOCK) return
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
            putExtra(EXTRA_LOCK_MODE, MODE_SCREEN_LOCK)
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

        if (lockMode == MODE_APP_LOCK && !targetPackage.isNullOrBlank()) {
            val pkg = targetPackage!!
            AppLockSessionManager.markUnlocked(pkg, launchedFromExternal = launchTargetOnUnlock)
            NotificationShieldService.stopBlinking(pkg)
            if (shieldNotifId >= 0) {
                getSystemService(NotificationManager::class.java)?.cancel(shieldNotifId)
            } else {
                getSystemService(NotificationManager::class.java)
                    ?.cancel(NotificationShieldService.notificationIdFor(pkg))
            }

            val pendingIntent = HiddenNotificationRegistry.consumePendingIntent(pkg)
            if (launchTargetOnUnlock) {
                var launched = false
                if (pendingIntent != null) {
                    try {
                        pendingIntent.send()
                        launched = true
                    } catch (e: Exception) {
                        Log.w(TAG, "Stored notification PendingIntent expired: ${e.message}")
                    }
                }
                if (!launched) {
                    val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                    if (launchIntent != null) {
                        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        try {
                            startActivity(launchIntent)
                        } catch (e: Exception) {
                            Log.e(TAG, "Could not launch $pkg", e)
                        }
                    }
                }
            }

            clearShowWhenLockedFlags()
            val keyguardManager = getSystemService(KeyguardManager::class.java)
            if (launchTargetOnUnlock &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                keyguardManager?.isKeyguardLocked == true
            ) {
                keyguardManager.requestDismissKeyguard(this, null)
            }
            moveTaskToBack(true)
            return
        }

        LockService.onSessionUnlocked()
        clearShowWhenLockedFlags()

        val keyguardManager = getSystemService(KeyguardManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            keyguardManager?.isKeyguardLocked == true
        ) {
            keyguardManager.requestDismissKeyguard(this, null)
        }

        moveTaskToBack(true)
    }

    private fun clearShowWhenLockedFlags() {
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
                    "cancelAppLock" -> {
                        navigateHomeFromAppLock()
                        result.success(true)
                    }
                    "openShieldedAlert" -> {
                        val pkg = call.arguments as? String
                        if (!pkg.isNullOrBlank()) {
                            lockMode = MODE_APP_LOCK
                            targetPackage = pkg
                            launchTargetOnUnlock = true
                            shieldNotifId = NotificationShieldService.notificationIdFor(pkg)
                            pushConfigToFlutter()
                        }
                        result.success(true)
                    }
                    "verifyRecoveryAnswer" -> {
                        val answer = call.arguments as? String ?: ""
                        result.success(LockConfigStore.verifyRecoveryAnswer(this@LockActivity, answer))
                    }
                    "canUseBiometric" -> {
                        result.success(BiometricHelper.canAuthenticate(this@LockActivity))
                    }
                    "authenticateBiometric" -> {
                        biometricPromptActive = true
                        BiometricHelper.authenticate(
                            activity = this@LockActivity,
                            title = "Recuperar acceso",
                            subtitle = "Usa tu huella dactilar para desbloquear y restablecer tu clave"
                        ) { success, error ->
                            biometricPromptActive = false
                            result.success(mapOf("success" to success, "error" to error))
                        }
                    }
                    "consumeStartRecovery" -> {
                        startRecoveryOnOpen = false
                        result.success(true)
                    }
                    "resetCredentials" -> {
                        val args = call.arguments as? Map<*, *>
                        val newPattern = (args?.get("newPattern") as? List<*>)
                            ?.mapNotNull { (it as? Number)?.toInt() }
                        val newPin = args?.get("newPin") as? String
                        val resetConfig = args?.get("resetConfigGuard") as? Boolean ?: false
                        activeConfig = LockConfigStore.resetCredentials(
                            this@LockActivity,
                            newPattern = newPattern,
                            newPin = newPin,
                            resetConfigGuard = resetConfig
                        )
                        result.success(buildConfigPayload())
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun buildConfigPayload(): Map<String, Any?> {
        val pkg = targetPackage
        val resolvedAppColor = if (!pkg.isNullOrBlank()) {
            AppColorRegistry.resolveColor(pkg, activeConfig.appColors)
        } else {
            activeConfig.matrixColor
        }
        val appName = if (!pkg.isNullOrBlank()) {
            InstalledAppsHelper.getAppLabel(this, pkg)
        } else {
            ""
        }

        return activeConfig.toMap().toMutableMap<String, Any?>().apply {
            put("serviceRunning", LockService.isRunning)
            put("lockMode", lockMode)
            put("targetPackage", pkg ?: "")
            put("targetAppName", appName)
            put("targetAppColor", resolvedAppColor)
            put("shieldedAlerts", HiddenNotificationRegistry.getActiveAlerts())
            put("biometricAvailable", BiometricHelper.canAuthenticate(this@LockActivity))
            put("startRecovery", startRecoveryOnOpen)
        }
    }

    private fun pushConfigToFlutter() {
        appChannel?.invokeMethod("onConfigUpdated", buildConfigPayload())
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
            setShowWhenLocked(lockMode == MODE_SCREEN_LOCK)
            setTurnScreenOn(turnScreenOn)
        } else {
            if (lockMode == MODE_SCREEN_LOCK) {
                @Suppress("DEPRECATION")
                window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
            }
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
            if (lockMode == MODE_APP_LOCK) {
                screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            } else {
                val b = activeConfig.lockBrightness.toFloat()
                screenBrightness = if (b < 0f) {
                    WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                } else {
                    b.coerceIn(0.02f, 1.0f)
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                preferredRefreshRate = when {
                    lockMode == MODE_APP_LOCK -> 0f
                    activeConfig.backgroundMode == LockConfig.MODE_MATRIX ->
                        activeConfig.targetFps.toFloat().coerceIn(15f, 60f)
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
