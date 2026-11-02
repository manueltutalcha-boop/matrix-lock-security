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
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat

class LockService : Service() {
    companion object {
        private const val TAG = "LockService"
        const val CHANNEL_ID = "matrix_screensaver_high_channel"
        private const val LEGACY_CHANNEL_ID = "matrix_channel"
        const val FOREGROUND_NOTIFICATION_ID = 1
        const val FULL_SCREEN_NOTIFICATION_ID = 2
        const val EXTRA_FROM_LOCK_SERVICE = "extra_from_lock_service"
        const val EXTRA_TURN_SCREEN_ON = "extra_turn_screen_on"

        private const val UNLOCK_COOLDOWN_MS = 2_500L
        private const val LAUNCH_DEBOUNCE_MS = 800L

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
    }

    private lateinit var receiver: BroadcastReceiver

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        promoteToForeground()

        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> {
                        // Solo armamos la siguiente sesión; NO encendemos la pantalla ni lanzamos Activity
                        armSession()
                    }
                    Intent.ACTION_SCREEN_ON -> {
                        if (!isSessionArmed || isWithinUnlockCooldown() || isCallActive(context)) {
                            return
                        }
                        launchScreensaver(context, turnScreenOn = false)
                    }
                    Intent.ACTION_POWER_CONNECTED -> {
                        if (isWithinUnlockCooldown() || isCallActive(context)) {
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

        val powerManager = context.getSystemService(PowerManager::class.java)
        val wakeLock = powerManager?.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "matrix_lock:ScreenStateWakeLock"
        )
        wakeLock?.acquire(1_500L)

        try {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                )
                putExtra(EXTRA_FROM_LOCK_SERVICE, true)
                putExtra(EXTRA_TURN_SCREEN_ON, turnScreenOn)
            }

            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                Settings.canDrawOverlays(context)
            ) {
                try {
                    context.startActivity(launchIntent)
                } catch (e: Exception) {
                    Log.e(TAG, "Direct startActivity failed", e)
                }
            }

            val pendingIntentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val fullScreenPendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                pendingIntentFlags
            )

            val fullScreenNotification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
                .setContentTitle("Matrix OLED Screensaver")
                .setContentText("Protector de pantalla activo")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(fullScreenPendingIntent)
                .setFullScreenIntent(fullScreenPendingIntent, true)
                .setAutoCancel(true)
                .build()

            val notificationManager = context.getSystemService(NotificationManager::class.java)
            notificationManager?.cancel(FULL_SCREEN_NOTIFICATION_ID)
            notificationManager?.notify(FULL_SCREEN_NOTIFICATION_ID, fullScreenNotification)
        } finally {
            if (wakeLock?.isHeld == true) {
                wakeLock.release()
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        promoteToForeground()
        return START_STICKY
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(receiver)
        } catch (_: IllegalArgumentException) {
            // Receiver was not registered
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun promoteToForeground() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
        }
        val pendingIntentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            1,
            launchIntent,
            pendingIntentFlags
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Matrix Screensaver Activo")
            .setContentText("Listo para encendido o carga")
            .setSmallIcon(android.R.drawable.ic_secure)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .setContentIntent(contentPendingIntent)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                FOREGROUND_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(FOREGROUND_NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager?.deleteNotificationChannel(LEGACY_CHANNEL_ID)

            val channel = NotificationChannel(
                CHANNEL_ID,
                "Protector OLED Matrix",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Canal requerido para mostrar el protector OLED Matrix."
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            }
            notificationManager?.createNotificationChannel(channel)
        }
    }
}
