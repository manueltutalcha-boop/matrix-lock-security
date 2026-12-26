package com.example.matrix_lock

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs

class NotificationShieldService : NotificationListenerService() {
    companion object {
        private const val TAG = "NotifShield"
        private const val SHIELD_ID_BASE = 20_000
        private const val CALL_BLINK_INTERVAL_MS = 850L
        private const val CALL_BLINK_MAX_TICKS = 40 // ~34 seconds max

        @Volatile
        var isConnected: Boolean = false
            private set

        private val mainHandler = Handler(Looper.getMainLooper())
        private val activeBlinkers = ConcurrentHashMap<String, Runnable>()

        fun isPermissionGranted(context: Context): Boolean {
            if (isConnected) return true
            return try {
                val flat = Settings.Secure.getString(
                    context.contentResolver,
                    "enabled_notification_listeners"
                ) ?: return false
                flat.contains(context.packageName)
            } catch (_: Exception) {
                false
            }
        }

        fun notificationIdFor(packageName: String): Int {
            return SHIELD_ID_BASE + (abs(packageName.hashCode()) % 9_000)
        }

        fun stopBlinkingAndDismiss(context: Context, packageName: String) {
            stopBlinking(packageName)
            HiddenNotificationRegistry.removePackage(packageName)
            val nm = context.getSystemService(NotificationManager::class.java)
            nm?.cancel(notificationIdFor(packageName))
        }

        fun stopBlinking(packageName: String) {
            activeBlinkers.remove(packageName)?.let { runnable ->
                mainHandler.removeCallbacks(runnable)
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        LockService.ensureNotificationChannels(this)
    }

    override fun onListenerDisconnected() {
        isConnected = false
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        isConnected = false
        for (pkg in activeBlinkers.keys.toList()) {
            stopBlinking(pkg)
        }
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName) return

        val config = LockConfigStore.load(this)
        if (!config.hideNotificationsForLockedApps || pkg !in config.lockedApps) {
            return
        }

        val notification = sbn.notification ?: return
        // Skip group summaries so we don't duplicate alerts
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) {
            return
        }

        val isCall = isCallNotification(sbn)
        // Skip silent ongoing background statuses (e.g. "WhatsApp Web active" or "Backing up")
        if (sbn.isOngoing && !isCall) {
            return
        }

        val appColor = AppColorRegistry.resolveColor(pkg, config.appColors)
        val notifId = notificationIdFor(pkg)

        // Store original PendingIntent and cancel the sensitive notification immediately
        HiddenNotificationRegistry.recordAlert(
            packageName = pkg,
            color = appColor,
            isCall = isCall,
            shieldNotificationId = notifId,
            originalContentIntent = notification.contentIntent
        )

        try {
            cancelNotification(sbn.key)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to cancel original notification for $pkg: ${e.message}")
        }

        postDisguisedNotification(
            packageName = pkg,
            color = appColor.toInt(),
            notifId = notifId,
            isCall = isCall,
            dotBright = true,
            silentUpdate = false
        )

        if (isCall) {
            startCallBlinker(pkg, appColor.toInt(), notifId)
        } else {
            stopBlinking(pkg)
        }
    }

    override fun onNotificationRemoved(
        sbn: StatusBarNotification?,
        rankingMap: RankingMap?,
        reason: Int
    ) {
        if (sbn == null) return
        // If user dismissed our own disguised notification, stop blinking and clean up
        if (sbn.packageName == packageName && sbn.id >= SHIELD_ID_BASE) {
            val targetPkg = sbn.notification?.extras?.getString("matrix_shield_pkg")
            if (!targetPkg.isNullOrBlank()) {
                stopBlinking(targetPkg)
                HiddenNotificationRegistry.removePackage(targetPkg)
            }
        }
    }

    private fun isCallNotification(sbn: StatusBarNotification): Boolean {
        val n = sbn.notification ?: return false
        if (n.category == Notification.CATEGORY_CALL) return true
        if (n.fullScreenIntent != null && (n.flags and Notification.FLAG_INSISTENT) != 0) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val template = n.extras?.getString(Notification.EXTRA_TEMPLATE)
            if (template == "android.app.Notification\$CallStyle") return true
        }
        val title = n.extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.lowercase() ?: ""
        val text = n.extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.lowercase() ?: ""
        val combined = "$title $text"
        val callKeywords = listOf(
            "llamada entrante",
            "llamando",
            "videollamada",
            "llamada de voz",
            "incoming call",
            "incoming voice call",
            "incoming video call",
            "video call",
            "voice call",
            "ringing"
        )
        return callKeywords.any { combined.contains(it) }
    }

    private fun startCallBlinker(pkg: String, color: Int, notifId: Int) {
        stopBlinking(pkg)
        var ticks = 0
        var bright = false
        val runnable = object : Runnable {
            override fun run() {
                if (ticks >= CALL_BLINK_MAX_TICKS) {
                    stopBlinking(pkg)
                    return
                }
                ticks++
                bright = !bright
                postDisguisedNotification(
                    packageName = pkg,
                    color = color,
                    notifId = notifId,
                    isCall = true,
                    dotBright = bright,
                    silentUpdate = true
                )
                mainHandler.postDelayed(this, CALL_BLINK_INTERVAL_MS)
            }
        }
        activeBlinkers[pkg] = runnable
        mainHandler.postDelayed(runnable, CALL_BLINK_INTERVAL_MS)
    }

    private fun postDisguisedNotification(
        packageName: String,
        color: Int,
        notifId: Int,
        isCall: Boolean,
        dotBright: Boolean,
        silentUpdate: Boolean
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        LockService.ensureNotificationChannels(this)

        // Tap always opens LockActivity (Pattern/PIN first), then launches the app
        val lockIntent = Intent(this, LockActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_APP_LOCK)
            putExtra(LockActivity.EXTRA_TARGET_PACKAGE, packageName)
            putExtra(LockActivity.EXTRA_LAUNCH_ON_UNLOCK, true)
            putExtra(LockActivity.EXTRA_SHIELD_NOTIF_ID, notifId)
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            notifId,
            lockIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dismissIntent = Intent(this, ShieldDismissReceiver::class.java).apply {
            putExtra(ShieldDismissReceiver.EXTRA_PACKAGE_NAME, packageName)
        }
        val deletePendingIntent = PendingIntent.getBroadcast(
            this,
            notifId,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dotBitmap = createColorDotBitmap(color, isCall = isCall, bright = dotBright)
        val channelId = if (isCall) {
            LockService.SHIELD_CALL_CHANNEL_ID
        } else {
            LockService.SHIELD_MSG_CHANNEL_ID
        }

        val extras = android.os.Bundle().apply {
            putString("matrix_shield_pkg", packageName)
        }

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.drawable.ic_notif_dot)
            .setLargeIcon(dotBitmap)
            .setColor(color)
            .setContentTitle("Notificación")
            .setContentText(if (isCall && dotBright) "●  ●  ●" else if (isCall) "○  ○  ○" else "●")
            .setCategory(if (isCall) NotificationCompat.CATEGORY_CALL else NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(if (isCall) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setOnlyAlertOnce(silentUpdate)
            .setSilent(silentUpdate)
            .setExtras(extras)
            .setContentIntent(contentPendingIntent)
            .setDeleteIntent(deletePendingIntent)

        val nm = getSystemService(NotificationManager::class.java)
        nm?.notify(notifId, builder.build())
    }

    private fun createColorDotBitmap(color: Int, isCall: Boolean, bright: Boolean): Bitmap {
        val size = 96
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val cx = size / 2f
        val cy = size / 2f

        // Dark OLED circular badge background
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = Color.parseColor("#0D0D0D")
            style = Paint.Style.FILL
        }
        canvas.drawCircle(cx, cy, size * 0.46f, bgPaint)

        if (isCall && !bright) {
            // Blink "off" phase: crisp colored ring so user sees rhythmic pulsing
            val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                alpha = 115
                style = Paint.Style.STROKE
                strokeWidth = 8f
            }
            canvas.drawCircle(cx, cy, size * 0.30f, ringPaint)
        } else {
            // Soft outer glow + vibrant solid colored dot
            val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                alpha = if (isCall) 110 else 80
                style = Paint.Style.FILL
            }
            canvas.drawCircle(cx, cy, size * 0.38f, glowPaint)

            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                style = Paint.Style.FILL
            }
            canvas.drawCircle(cx, cy, size * 0.26f, dotPaint)
        }

        return bitmap
    }
}
