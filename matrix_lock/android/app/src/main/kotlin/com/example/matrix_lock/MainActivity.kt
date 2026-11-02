package com.example.matrix_lock

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Rect
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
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

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "MainActivity"
        private const val NOTIFICATION_PERMISSION_REQUEST = 1001
        private const val SCREEN_CHANNEL = "com.example.matrix_lock/screen"
        private const val EMERGENCY_CORNER_DP = 100
        private const val BRING_TO_FRONT_DELAY_MS = 150L
        private const val BRING_TO_FRONT_MIN_INTERVAL_MS = 1_200L
        private val VOLUME_PASSCODE = listOf(
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_VOLUME_DOWN
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val releaseWakeFlagsRunnable = Runnable {
        releaseTurnScreenOnFlag()
        dismissFullScreenNotification()
    }
    private val bringToFrontRunnable = Runnable { bringToFrontIfStillLocked() }

    private var pendingNotificationCheckAfterOverlay = false
    private var permissionRequestInFlight = false
    private var isSessionUnlocked = false
    private var lastBringToFrontMs = 0L
    private var touchGestureAllowed = false
    private val volumeKeyHistory = mutableListOf<Int>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        isSessionUnlocked = false
        volumeKeyHistory.clear()
        LockService.armSession()

        val shouldTurnScreenOn = intent?.getBooleanExtra(LockService.EXTRA_TURN_SCREEN_ON, false) == true
        applyLockScreenFlags(turnScreenOn = shouldTurnScreenOn)
        applyImmersiveMode()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            pendingNotificationCheckAfterOverlay = true
            val overlayIntent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(overlayIntent)
        } else {
            requestNotificationPermissionIfNeeded()
        }

        startLockService()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        val fromLockService = intent.getBooleanExtra(LockService.EXTRA_FROM_LOCK_SERVICE, false)

        // Si llega un Intent rezagado del servicio justo después de haber desbloqueado, lo ignoramos
        if (fromLockService && (!LockService.isSessionArmed || LockService.isWithinUnlockCooldown())) {
            moveTaskToBack(true)
            return
        }

        if (!fromLockService) {
            // Abierto manualmente desde el ícono o notificación permanente
            LockService.armSession()
        }

        // Solo reiniciamos el historial de botones cuando pasamos de desbloqueado -> bloqueado,
        // evitando que un segundo Intent (FullScreenIntent tras startActivity) borre pulsaciones en curso.
        if (isSessionUnlocked) {
            isSessionUnlocked = false
            volumeKeyHistory.clear()
        }

        val shouldTurnScreenOn = intent.getBooleanExtra(LockService.EXTRA_TURN_SCREEN_ON, false)
        applyLockScreenFlags(turnScreenOn = shouldTurnScreenOn)
        applyImmersiveMode()
    }

    override fun onResume() {
        super.onResume()
        mainHandler.removeCallbacks(bringToFrontRunnable)
        if (!isSessionUnlocked) {
            applyImmersiveMode()
            updateGestureExclusionRects()
        }

        if (pendingNotificationCheckAfterOverlay) {
            pendingNotificationCheckAfterOverlay = false
            requestNotificationPermissionIfNeeded()
        }

        // Liberar turnScreenOn y limpiar notificación flotante una vez visible para que
        // la pantalla respete el tiempo de apagado por inactividad del sistema.
        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        mainHandler.postDelayed(releaseWakeFlagsRunnable, 400L)
    }

    override fun onPause() {
        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        // Si el usuario salió con un gesto táctil (Inicio, Recientes, etc.) mientras la sesión
        // sigue bloqueada, se vuelve a traer Matrix al frente.
        if (!isSessionUnlocked && !isFinishing) {
            scheduleBringToFront()
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!isSessionUnlocked) {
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
            mainHandler.removeCallbacks(bringToFrontRunnable)
            if (!isSessionUnlocked) {
                applyImmersiveMode()
                updateGestureExclusionRects()
            }
        } else if (!isSessionUnlocked) {
            // Se perdió el foco (por ejemplo, al deslizar la cortina de notificaciones)
            collapseStatusBarPanels()
            scheduleBringToFront()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isSessionUnlocked) {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
        // Ignora el botón/gesto Atrás mientras la sesión esté bloqueada
    }

    /**
     * Bloqueo táctil: mientras la sesión no esté desbloqueada con el patrón de volumen,
     * se consumen todos los toques. La única excepción es la esquina superior derecha
     * (botón de emergencia con pulsación larga).
     */
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (isSessionUnlocked) {
            return super.dispatchTouchEvent(ev)
        }
        if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
            touchGestureAllowed = isInsideEmergencyCorner(ev.x, ev.y)
        }
        return if (touchGestureAllowed) super.dispatchTouchEvent(ev) else true
    }

    private fun isInsideEmergencyCorner(x: Float, y: Float): Boolean {
        val size = EMERGENCY_CORNER_DP * resources.displayMetrics.density
        val width = window.decorView.width
        return x >= width - size && y <= size
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        if (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                volumeKeyHistory.add(keyCode)
                if (volumeKeyHistory.size > VOLUME_PASSCODE.size) {
                    volumeKeyHistory.removeAt(0)
                }
                Log.d(TAG, "Volume input: $volumeKeyHistory")
                if (volumeKeyHistory == VOLUME_PASSCODE) {
                    window.decorView.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    unlockSession()
                }
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun scheduleBringToFront() {
        mainHandler.removeCallbacks(bringToFrontRunnable)
        mainHandler.postDelayed(bringToFrontRunnable, BRING_TO_FRONT_DELAY_MS)
    }

    private fun bringToFrontIfStillLocked() {
        if (isSessionUnlocked || isFinishing || isDestroyed) return
        // No interrumpir los diálogos/pantallas de permisos del primer arranque
        if (pendingNotificationCheckAfterOverlay || permissionRequestInFlight) return
        // Ya estamos al frente y con foco: nada que hacer
        if (hasWindowFocus()) return

        // Pantalla apagada: el servicio se encarga de relanzar al encender
        val powerManager = getSystemService(PowerManager::class.java)
        if (powerManager?.isInteractive != true) return
        // No tapar llamadas entrantes o en curso
        if (isCallActive()) return

        val now = SystemClock.elapsedRealtime()
        if (now - lastBringToFrontMs < BRING_TO_FRONT_MIN_INTERVAL_MS) {
            scheduleBringToFront()
            return
        }
        lastBringToFrontMs = now

        val relaunchIntent = Intent(this, MainActivity::class.java).apply {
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

    /** Intento de cerrar la cortina de notificaciones; si el sistema no lo permite, se ignora. */
    @Suppress("PrivateApi", "WrongConstant")
    private fun collapseStatusBarPanels() {
        try {
            val statusBarService = getSystemService("statusbar") ?: return
            val statusBarClass = Class.forName("android.app.StatusBarManager")
            statusBarClass.getMethod("collapsePanels").invoke(statusBarService)
        } catch (_: Throwable) {
            // Sin acceso en este dispositivo/versión
        }
    }

    private fun unlockSession() {
        if (isSessionUnlocked) return
        isSessionUnlocked = true
        volumeKeyHistory.clear()
        LockService.onSessionUnlocked()
        mainHandler.removeCallbacks(releaseWakeFlagsRunnable)
        mainHandler.removeCallbacks(bringToFrontRunnable)
        dismissFullScreenNotification()

        // Desactivar showWhenLocked antes de enviar al fondo para no quedar atrapado sobre el Keyguard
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveToBackground" -> {
                        unlockSession()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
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

    private fun requestNotificationPermissionIfNeeded() {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
        ) {
            permissionRequestInFlight = true
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST
            )
        }
    }

    private fun startLockService() {
        val serviceIntent = Intent(this, LockService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(serviceIntent)
        } else {
            startService(serviceIntent)
        }
    }

    private fun dismissFullScreenNotification() {
        val notificationManager = getSystemService(NotificationManager::class.java)
        notificationManager?.cancel(LockService.FULL_SCREEN_NOTIFICATION_ID)
    }

    @Deprecated("Deprecated in Android, retained for the notification permission callback")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST) {
            permissionRequestInFlight = false
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                startLockService()
            }
        }
    }
}
