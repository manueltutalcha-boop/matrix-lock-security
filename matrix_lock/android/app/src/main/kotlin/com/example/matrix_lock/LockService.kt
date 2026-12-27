package com.example.matrix_lock

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat

class LockService : Service() {
    companion object {
        private const val TAG = "LockService"
        const val SERVICE_CHANNEL_ID = "matrix_service_low"
        const val FULLSCREEN_CHANNEL_ID = "matrix_fullscreen_alert"
        const val UPDATES_CHANNEL_ID = "matrix_updates_channel"
        const val SHIELD_MSG_CHANNEL_ID = "matrix_shield_msg_v2"
        const val SHIELD_CALL_CHANNEL_ID = "matrix_shield_call_v2"
        private const val LEGACY_CHANNEL_ID = "matrix_channel"
        private const val LEGACY_HIGH_CHANNEL_ID = "matrix_screensaver_high_channel"
        private const val LEGACY_SHIELD_MSG_CHANNEL_ID = "matrix_shield_msg_channel"
        private const val LEGACY_SHIELD_CALL_CHANNEL_ID = "matrix_shield_call_channel"

        const val FOREGROUND_NOTIFICATION_ID = 1
        const val FULL_SCREEN_NOTIFICATION_ID = 2
        const val UPDATE_NOTIFICATION_ID = 3

        const val EXTRA_FROM_LOCK_SERVICE = "extra_from_lock_service"
        const val EXTRA_TURN_SCREEN_ON = "extra_turn_screen_on"

        private const val UNLOCK_COOLDOWN_MS = 2_500L
        private const val LAUNCH_DEBOUNCE_MS = 800L

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var isSessionArmed: Boolean = false
            private set

        @Volatile
        private var lastUnlockElapsedMs: Long = 0L

        @Volatile
        private var lastLaunchElapsedMs: Long = 0L

        fun armSession() {
            isSessionArmed = true
        }

        fun onSessionUnlocked() {
            isSessionArmed = false
            lastUnlockElapsedMs = SystemClock.elapsedRealtime()
        }

        fun isWithinUnlockCooldown(): Boolean {
            return lastUnlockElapsedMs > 0L &&
                (SystemClock.elapsedRealtime() - lastUnlockElapsedMs) < UNLOCK_COOLDOWN_MS
        }

        /**
         * Keeps the ultra-light foreground service alive whenever either Screen Lock OR
         * Notification Privacy Shield is active, preventing Xiaomi HyperOS / OEMs from
         * killing the process and unbinding NotificationShieldService.
         */
        fun shouldRun(config: LockConfig): Boolean {
            val shieldActive = config.hideNotificationsForLockedApps &&
                (config.shieldAllApps || config.lockedApps.isNotEmpty())
            return config.serviceEnabled || shieldActive
        }

        fun syncServiceState(context: Context, config: LockConfig) {
            val serviceIntent = Intent(context, LockService::class.java)
            if (shouldRun(config)) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(serviceIntent)
                    } else {
                        context.startService(serviceIntent)
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Could not start LockService: ${e.message}")
                }
            } else {
                context.stopService(serviceIntent)
            }
        }

        fun ensureNotificationChannels(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val notificationManager = context.getSystemService(NotificationManager::class.java) ?: return
                notificationManager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
                notificationManager.deleteNotificationChannel(LEGACY_HIGH_CHANNEL_ID)
                notificationManager.deleteNotificationChannel(LEGACY_SHIELD_MSG_CHANNEL_ID)
                notificationManager.deleteNotificationChannel(LEGACY_SHIELD_CALL_CHANNEL_ID)

                val serviceChannel = NotificationChannel(
                    SERVICE_CHANNEL_ID,
                    "Servicio Matrix Lock",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Mantiene activa la protección de pantalla y el escudo de notificaciones privadas."
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                }

                val fullscreenChannel = NotificationChannel(
                    FULLSCREEN_CHANNEL_ID,
                    "Activación de Pantalla de Bloqueo",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Respaldo para mostrar el bloqueo cuando no hay permiso de superposición."
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(false)
                }

                val updatesChannel = NotificationChannel(
                    UPDATES_CHANNEL_ID,
                    "Actualizaciones de Matrix Lock",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Notifica cuando hay una nueva versión disponible para mejorar la app."
                }

                val shieldMsgChannel = NotificationChannel(
                    SHIELD_MSG_CHANNEL_ID,
                    "Notificaciones privadas (mensajes)",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Muestra alertas privadas solo con \"Notificación\" y el color de cada app."
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableLights(true)
                    enableVibration(true)
                }

                val shieldCallChannel = NotificationChannel(
                    SHIELD_CALL_CHANNEL_ID,
                    "Notificaciones privadas (llamadas)",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Avisa llamadas de apps protegidas con punto de color intermitente."
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableLights(true)
                    enableVibration(true)
                }

                notificationManager.createNotificationChannel(serviceChannel)
                notificationManager.createNotificationChannel(fullscreenChannel)
                notificationManager.createNotificationChannel(updatesChannel)
                notificationManager.createNotificationChannel(shieldMsgChannel)
                notificationManager.createNotificationChannel(shieldCallChannel)
            }
        }
    }

    private lateinit var receiver: BroadcastReceiver

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        ensureNotificationChannels(this)
        promoteToForeground(LockConfigStore.load(this))
        NotificationShieldService.requestRebindIfPermitted(this)

        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val config = LockConfigStore.load(context)
                if (!shouldRun(config)) {
                    stopSelf()
                    return
                }

                // Self-heal NotificationShieldService if HyperOS unbound it in background
                if (config.hideNotificationsForLockedApps && !NotificationShieldService.isConnected) {
                    NotificationShieldService.requestRebindIfPermitted(context)
                }

                if (!config.serviceEnabled) {
                    return
                }

                when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> armSession()
                    Intent.ACTION_SCREEN_ON -> {
                        if (!config.triggerOnScreenOn ||
                            !isSessionArmed ||
                            isWithinUnlockCooldown() ||
                            isCallActive(context)
                        ) {
                            return
                        }
                        launchScreensaver(context, turnScreenOn = false)
                    }
                    Intent.ACTION_POWER_CONNECTED -> {
                        if (!config.triggerOnPowerConnected ||
                            isWithinUnlockCooldown() ||
                            isCallActive(context)
                        ) {
                            return
                        }
                        armSession()
                        launchScreensaver(context, turnScreenOn = true)
                    }
                }
            }
        }

        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_POWER_CONNECTED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
    }

    private fun isCallActive(context: Context): Boolean {
        val audioManager = context.getSystemService(AudioManager::class.java) ?: return false
        val mode = audioManager.mode
        return mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION ||
            mode == AudioManager.MODE_RINGTONE
    }

    private fun launchScreensaver(context: Context, turnScreenOn: Boolean) {
        val now = SystemClock.elapsedRealtime()
        if (lastLaunchElapsedMs > 0L && (now - lastLaunchElapsedMs) < LAUNCH_DEBOUNCE_MS) {
            return
        }
        lastLaunchElapsedMs = now

        val launchIntent = Intent(context, LockActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            putExtra(EXTRA_FROM_LOCK_SERVICE, true)
            putExtra(EXTRA_TURN_SCREEN_ON, turnScreenOn)
        }

        var startedDirectly = false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)) {
            try {
                context.startActivity(launchIntent)
                startedDirectly = true
            } catch (e: Exception) {
                Log.e(TAG, "Direct startActivity failed", e)
            }
        }

        if (!startedDirectly) {
            val pendingIntentFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val fullScreenPendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                pendingIntentFlags
            )

            val fullScreenNotification = NotificationCompat.Builder(context, FULLSCREEN_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
                .setContentTitle("Matrix Lock")
                .setContentText("Protector de pantalla activo")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(fullScreenPendingIntent)
                .setFullScreenIntent(fullScreenPendingIntent, true)
                .setAutoCancel(true)
                .build()

            val notificationManager = context.getSystemService(NotificationManager::class.java)
            notificationManager?.notify(FULL_SCREEN_NOTIFICATION_ID, fullScreenNotification)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val config = LockConfigStore.load(this)
        if (!shouldRun(config)) {
            stopSelf()
            return START_NOT_STICKY
        }
        promoteToForeground(config)
        NotificationShieldService.requestRebindIfPermitted(this)
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        try {
            unregisterReceiver(receiver)
        } catch (_: IllegalArgumentException) {
            // Receiver was not registered
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun promoteToForeground(config: LockConfig) {
        val configIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pendingIntentFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            1,
            configIntent,
            pendingIntentFlags
        )

        val subtitle = when {
            config.serviceEnabled && config.hideNotificationsForLockedApps ->
                "Bloqueo de pantalla y notificaciones privadas activos"
            config.hideNotificationsForLockedApps ->
                "Escudo de notificaciones privadas activo"
            else ->
                "Protector de pantalla activo • Toca para configurar"
        }

        val notification = NotificationCompat.Builder(this, SERVICE_CHANNEL_ID)
            .setContentTitle("Matrix Lock Activo")
            .setContentText(subtitle)
            .setSmallIcon(android.R.drawable.ic_secure)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .setContentIntent(contentPendingIntent)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    FOREGROUND_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(FOREGROUND_NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Unable to promote LockService to foreground: ${e.message}", e)
            stopSelf()
        }
    }
}
