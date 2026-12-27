package com.example.matrix_lock

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs

/**
 * Self-healing NotificationListenerService that intercepts and hides original notifications
 * (messages and calls) from protected apps and replaces them with a discreet "Notificación"
 * alert carrying only the app's color dot (fixed dot for messages, blinking dot for calls).
 */
class NotificationShieldService : NotificationListenerService() {
    companion object {
        private const val TAG = "NotifShield"
        private const val SHIELD_ID_BASE = 20_000
        private const val TEST_MSG_NOTIF_ID = 29_901
        private const val TEST_CALL_NOTIF_ID = 29_902
        private const val CALL_BLINK_INTERVAL_MS = 750L
        private const val CALL_BLINK_MAX_TICKS = 46 // ~34 seconds max
        private const val SUMMARY_DEDUP_WINDOW_MS = 1_800L
        private const val SOUND_COOLDOWN_MS = 1_200L
        private const val REBIND_THROTTLE_MS = 4_000L

        private val SUPPRESSION_WAVE_DELAYS_MS = longArrayOf(80L, 250L, 650L, 1_300L)

        // Core Android/MIUI packages never masked even in "Todas las apps" mode
        private val EXCLUDED_SYSTEM_PACKAGES = setOf(
            "android",
            "com.android.systemui",
            "com.android.settings",
            "com.android.providers.downloads",
            "com.android.providers.downloads.ui",
            "com.android.vending",
            "com.google.android.gms",
            "com.android.deskclock",
            "com.google.android.deskclock",
            "com.miui.securitycenter",
            "com.miui.powerkeeper",
            "com.xiaomi.xmsf",
            "com.android.phone",
            "com.android.server.telecom",
            "com.android.incallui",
            "com.google.android.dialer"
        )

        private val UTILITY_KEYWORDS = listOf(
            "buscando mensajes",
            "checking for new messages",
            "copia de seguridad",
            "backing up",
            "backup",
            "whatsapp web",
            "dispositivos vinculados",
            "linked devices",
            "descargando",
            "downloading",
            "subiendo",
            "uploading",
            "cargando multimedia"
        )

        private val CALL_KEYWORDS = listOf(
            "llamada entrante",
            "llamada de voz",
            "llamada perdida",
            "llamando",
            "videollamada",
            "llamada",
            "incoming call",
            "incoming voice call",
            "incoming video call",
            "video call",
            "voice call",
            "calling",
            "ringing"
        )

        private val CALL_ACTION_KEYWORDS = listOf(
            "contestar",
            "rechazar",
            "colgar",
            "aceptar",
            "answer",
            "decline",
            "reject",
            "accept",
            "hang up"
        )

        @Volatile
        var isConnected: Boolean = false
            private set

        @Volatile
        private var activeInstance: NotificationShieldService? = null

        @Volatile
        private var lastRebindRequestMs: Long = 0L

        private val mainHandler = Handler(Looper.getMainLooper())
        private val activeBlinkers = ConcurrentHashMap<String, Runnable>()
        private val activeSuppressionWaves = ConcurrentHashMap<String, List<Runnable>>()
        private val lastShieldPostMs = ConcurrentHashMap<String, Long>()
        private val lastAlertSoundMs = ConcurrentHashMap<String, Long>()

        fun isPermissionGranted(context: Context): Boolean {
            return try {
                val flat = Settings.Secure.getString(
                    context.contentResolver,
                    "enabled_notification_listeners"
                ) ?: return isConnected
                flat.contains(context.packageName) || isConnected
            } catch (_: Exception) {
                isConnected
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

        fun requestRebindIfPermitted(context: Context) {
            if (isConnected) return
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            if (!isPermissionGranted(context)) return

            val now = SystemClock.elapsedRealtime()
            if (now - lastRebindRequestMs < REBIND_THROTTLE_MS) return
            lastRebindRequestMs = now

            try {
                requestRebind(ComponentName(context.applicationContext, NotificationShieldService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "requestRebind failed: ${e.message}")
            }
        }

        /**
         * Forces Android/HyperOS NotificationManagerService to re-bind this listener
         * by cycling the service component state and calling requestRebind().
         */
        fun forceReconnect(context: Context): Boolean {
            val appCtx = context.applicationContext
            if (!isPermissionGranted(appCtx)) return false
            val component = ComponentName(appCtx, NotificationShieldService::class.java)
            val pm = appCtx.packageManager
            try {
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    lastRebindRequestMs = SystemClock.elapsedRealtime()
                    requestRebind(component)
                }
                return true
            } catch (e: Exception) {
                Log.w(TAG, "forceReconnect failed: ${e.message}")
                return false
            }
        }

        fun sweepActiveNow() {
            activeInstance?.let { svc ->
                mainHandler.post { svc.sweepExistingShieldedNotifications() }
            }
        }

        /**
         * Sends a live preview private notification so the user can verify messages (fixed dot)
         * and calls (blinking dot) directly from Matrix Config.
         */
        fun postTestNotification(context: Context, isCall: Boolean): Boolean {
            val appCtx = context.applicationContext
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                appCtx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }

            LockService.ensureNotificationChannels(appCtx)
            val fakePkg = if (isCall) "com.instagram.android" else "com.whatsapp"
            val color = if (isCall) 0xFFE1306C.toInt() else 0xFF25D366.toInt()
            val notifId = if (isCall) TEST_CALL_NOTIF_ID else TEST_MSG_NOTIF_ID
            val key = if (isCall) "__test_call__" else "__test_msg__"

            postNotificationInternal(
                context = appCtx,
                targetPackage = fakePkg,
                color = color,
                notifId = notifId,
                isCall = isCall,
                dotBright = true,
                silentUpdate = false,
                isTest = true
            )

            if (isCall) {
                stopBlinking(key)
                var ticks = 0
                var bright = true
                val runnable = object : Runnable {
                    override fun run() {
                        if (ticks >= 10) {
                            stopBlinking(key)
                            return
                        }
                        ticks++
                        bright = !bright
                        postNotificationInternal(
                            context = appCtx,
                            targetPackage = fakePkg,
                            color = color,
                            notifId = notifId,
                            isCall = true,
                            dotBright = bright,
                            silentUpdate = true,
                            isTest = true
                        )
                        mainHandler.postDelayed(this, CALL_BLINK_INTERVAL_MS)
                    }
                }
                activeBlinkers[key] = runnable
                mainHandler.postDelayed(runnable, CALL_BLINK_INTERVAL_MS)
            }
            return true
        }

        private fun postNotificationInternal(
            context: Context,
            targetPackage: String,
            color: Int,
            notifId: Int,
            isCall: Boolean,
            dotBright: Boolean,
            silentUpdate: Boolean,
            isTest: Boolean
        ) {
            val contentIntent = if (isTest) {
                Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                }
            } else {
                Intent(context, ShieldOpenActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putExtra(ShieldOpenActivity.EXTRA_TARGET_PACKAGE, targetPackage)
                    putExtra(ShieldOpenActivity.EXTRA_SHIELD_NOTIF_ID, notifId)
                }
            }

            val contentPendingIntent = PendingIntent.getActivity(
                context,
                notifId,
                contentIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val dismissIntent = Intent(context, ShieldDismissReceiver::class.java).apply {
                putExtra(
                    ShieldDismissReceiver.EXTRA_PACKAGE_NAME,
                    if (isTest) (if (isCall) "__test_call__" else "__test_msg__") else targetPackage
                )
            }
            val deletePendingIntent = PendingIntent.getBroadcast(
                context,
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

            val extras = Bundle().apply {
                putString("matrix_shield_pkg", targetPackage)
                putBoolean("matrix_shield_test", isTest)
            }

            val builder = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.drawable.ic_notif_dot)
                .setLargeIcon(dotBitmap)
                .setColor(color)
                .setContentTitle("Notificación")
                .setContentText(if (isCall && dotBright) "●  ●  ●" else if (isCall) "○  ○  ○" else "●")
                .setCategory(if (isCall) NotificationCompat.CATEGORY_CALL else NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setOnlyAlertOnce(silentUpdate)
                .setSilent(silentUpdate)
                .setExtras(extras)
                .setContentIntent(contentPendingIntent)
                .setDeleteIntent(deletePendingIntent)

            val nm = context.getSystemService(NotificationManager::class.java)
            nm?.notify(notifId, builder.build())
        }

        private fun createColorDotBitmap(color: Int, isCall: Boolean, bright: Boolean): Bitmap {
            val size = 96
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val cx = size / 2f
            val cy = size / 2f

            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = Color.parseColor("#0A0A0A")
                style = Paint.Style.FILL
            }
            canvas.drawCircle(cx, cy, size * 0.47f, bgPaint)

            if (isCall && !bright) {
                val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    this.color = color
                    alpha = 125
                    style = Paint.Style.STROKE
                    strokeWidth = 8f
                }
                canvas.drawCircle(cx, cy, size * 0.30f, ringPaint)
            } else {
                val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    this.color = color
                    alpha = if (isCall) 125 else 85
                    style = Paint.Style.FILL
                }
                canvas.drawCircle(cx, cy, size * 0.39f, glowPaint)

                val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    this.color = color
                    style = Paint.Style.FILL
                }
                canvas.drawCircle(cx, cy, size * 0.27f, dotPaint)
            }

            return bitmap
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        activeInstance = this
        LockService.ensureNotificationChannels(this)
        sweepExistingShieldedNotifications()
    }

    override fun onListenerDisconnected() {
        isConnected = false
        if (activeInstance === this) {
            activeInstance = null
        }
        super.onListenerDisconnected()
        // Immediately ask Android/HyperOS to rebind so protection never stays dead
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isPermissionGranted(this)) {
            try {
                requestRebind(ComponentName(this, NotificationShieldService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "Auto-rebind on disconnect failed: ${e.message}")
            }
        }
    }

    override fun onDestroy() {
        isConnected = false
        if (activeInstance === this) {
            activeInstance = null
        }
        for (pkg in activeBlinkers.keys.toList()) {
            stopBlinking(pkg)
        }
        for (pkg in activeSuppressionWaves.keys.toList()) {
            cancelPendingWaves(pkg)
        }
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName) return

        val config = LockConfigStore.load(this)
        if (!shouldShieldPackage(pkg, config)) {
            return
        }

        val notification = sbn.notification ?: return
        val isGroupSummary = (notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        val isCall = isCallNotification(sbn)

        if (isIgnorableBackgroundUtility(sbn, isCall, isGroupSummary)) {
            return
        }

        // Wave 0 (immediate) + scheduled waves to eliminate WhatsApp/Instagram group & avatar updates
        suppressAllOriginalForPackage(pkg, primaryKey = sbn.key, allowSnooze = true)
        scheduleSuppressionWaves(pkg, primaryKey = sbn.key)

        val now = SystemClock.elapsedRealtime()
        val lastPosted = lastShieldPostMs[pkg] ?: 0L
        if (isGroupSummary && !isCall && (now - lastPosted) < SUMMARY_DEDUP_WINDOW_MS) {
            // Summary was already destroyed above; skip duplicate alert posting
            return
        }
        lastShieldPostMs[pkg] = now

        val lastSound = lastAlertSoundMs[pkg] ?: 0L
        val silentUpdate = !isCall && (now - lastSound) < SOUND_COOLDOWN_MS
        if (!silentUpdate) {
            lastAlertSoundMs[pkg] = now
        }

        val appColor = AppColorRegistry.resolveColor(pkg, config.appColors)
        val notifId = notificationIdFor(pkg)

        HiddenNotificationRegistry.recordAlert(
            packageName = pkg,
            color = appColor,
            isCall = isCall,
            shieldNotificationId = notifId,
            originalContentIntent = notification.contentIntent
        )

        postDisguisedNotification(
            packageName = pkg,
            color = appColor.toInt(),
            notifId = notifId,
            isCall = isCall,
            dotBright = true,
            silentUpdate = silentUpdate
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
        val pkg = sbn.packageName ?: return

        if (pkg == packageName && sbn.id >= SHIELD_ID_BASE) {
            val targetPkg = sbn.notification?.extras?.getString("matrix_shield_pkg")
            val isTest = sbn.notification?.extras?.getBoolean("matrix_shield_test", false) == true
            if (isTest) {
                stopBlinking("__test_call__")
                stopBlinking("__test_msg__")
            } else if (!targetPkg.isNullOrBlank()) {
                stopBlinking(targetPkg)
                HiddenNotificationRegistry.removePackage(targetPkg)
            }
            return
        }

        // If the source app itself ended a call (not cancelled by us), stop blinking immediately
        val cancelledByListener = reason == REASON_LISTENER_CANCEL ||
            reason == REASON_LISTENER_CANCEL_ALL ||
            reason == REASON_SNOOZED
        if (!cancelledByListener && isCallNotification(sbn)) {
            stopBlinking(pkg)
        }
    }

    private fun shouldShieldPackage(pkg: String, config: LockConfig): Boolean {
        if (!config.hideNotificationsForLockedApps) return false
        if (pkg == packageName) return false
        if (config.shieldAllApps) {
            return pkg !in EXCLUDED_SYSTEM_PACKAGES
        }
        return pkg in config.lockedApps
    }

    private fun isIgnorableBackgroundUtility(
        sbn: StatusBarNotification,
        isCall: Boolean,
        isGroupSummary: Boolean
    ): Boolean {
        if (isCall || isGroupSummary) return false
        if (!sbn.isOngoing && sbn.isClearable) return false

        val n = sbn.notification ?: return false
        val category = n.category
        if (category == Notification.CATEGORY_PROGRESS ||
            category == Notification.CATEGORY_SERVICE ||
            category == Notification.CATEGORY_TRANSPORT
        ) {
            return true
        }

        val extras = n.extras
        val title = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.lowercase() ?: ""
        val text = extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.lowercase() ?: ""
        val combined = "$title $text"
        return UTILITY_KEYWORDS.any { combined.contains(it) }
    }

    private fun sweepExistingShieldedNotifications() {
        val config = LockConfigStore.load(this)
        if (!config.hideNotificationsForLockedApps) return
        if (!config.shieldAllApps && config.lockedApps.isEmpty()) return

        val active = try {
            activeNotifications
        } catch (_: Exception) {
            return
        } ?: return

        val handledPackages = HashSet<String>()
        val keysToCancel = ArrayList<String>()

        for (sbn in active) {
            val pkg = sbn.packageName ?: continue
            if (!shouldShieldPackage(pkg, config)) continue

            val isCall = isCallNotification(sbn)
            val isGroupSummary = ((sbn.notification?.flags ?: 0) and Notification.FLAG_GROUP_SUMMARY) != 0
            if (isIgnorableBackgroundUtility(sbn, isCall, isGroupSummary)) continue

            keysToCancel.add(sbn.key)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && (!sbn.isClearable || (isCall && sbn.isOngoing))) {
                try {
                    snoozeNotification(sbn.key, 60_000L)
                } catch (_: Exception) {
                }
            }

            if (handledPackages.add(pkg)) {
                val appColor = AppColorRegistry.resolveColor(pkg, config.appColors)
                val notifId = notificationIdFor(pkg)
                HiddenNotificationRegistry.recordAlert(
                    packageName = pkg,
                    color = appColor,
                    isCall = isCall,
                    shieldNotificationId = notifId,
                    originalContentIntent = sbn.notification?.contentIntent
                )
                postDisguisedNotification(
                    packageName = pkg,
                    color = appColor.toInt(),
                    notifId = notifId,
                    isCall = isCall,
                    dotBright = true,
                    silentUpdate = true
                )
                if (isCall) {
                    startCallBlinker(pkg, appColor.toInt(), notifId)
                }
            }
        }

        if (keysToCancel.isNotEmpty()) {
            try {
                cancelNotifications(keysToCancel.toTypedArray())
            } catch (_: Exception) {
                for (key in keysToCancel) {
                    try {
                        cancelNotification(key)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    private fun cancelPendingWaves(pkg: String) {
        activeSuppressionWaves.remove(pkg)?.forEach { runnable ->
            mainHandler.removeCallbacks(runnable)
        }
    }

    private fun scheduleSuppressionWaves(pkg: String, primaryKey: String) {
        cancelPendingWaves(pkg)
        val scheduled = ArrayList<Runnable>(SUPPRESSION_WAVE_DELAYS_MS.size)
        for (delay in SUPPRESSION_WAVE_DELAYS_MS) {
            val r = Runnable {
                suppressAllOriginalForPackage(pkg, primaryKey = primaryKey, allowSnooze = true)
            }
            scheduled.add(r)
            mainHandler.postDelayed(r, delay)
        }
        activeSuppressionWaves[pkg] = scheduled
    }

    private fun suppressAllOriginalForPackage(
        pkg: String,
        primaryKey: String?,
        allowSnooze: Boolean
    ) {
        if (!primaryKey.isNullOrBlank()) {
            try {
                cancelNotification(primaryKey)
            } catch (e: Exception) {
                Log.w(TAG, "cancelNotification($primaryKey) failed: ${e.message}")
            }
        }

        val activeList = try {
            activeNotifications
        } catch (_: Exception) {
            null
        } ?: return

        val keysToCancel = ArrayList<String>()
        for (active in activeList) {
            if (active.packageName != pkg) continue
            val flags = active.notification?.flags ?: 0
            val isGroupSummary = (flags and Notification.FLAG_GROUP_SUMMARY) != 0
            val isCall = isCallNotification(active)
            if (isIgnorableBackgroundUtility(active, isCall, isGroupSummary)) continue

            keysToCancel.add(active.key)

            // Non-clearable or ongoing call banners on HyperOS/Android 14+ resist cancelNotification:
            // snoozeNotification hides them immediately from shade and lockscreen.
            if (allowSnooze &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                (!active.isClearable || (isCall && active.isOngoing))
            ) {
                try {
                    snoozeNotification(active.key, 60_000L)
                } catch (_: Exception) {
                }
            }
        }

        if (keysToCancel.isNotEmpty()) {
            try {
                cancelNotifications(keysToCancel.toTypedArray())
            } catch (_: Exception) {
                for (key in keysToCancel) {
                    try {
                        cancelNotification(key)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    private fun isCallNotification(sbn: StatusBarNotification): Boolean {
        val n = sbn.notification ?: return false
        if (n.category == Notification.CATEGORY_CALL) return true
        if (n.fullScreenIntent != null) return true
        if ((n.flags and Notification.FLAG_INSISTENT) != 0) return true

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val template = n.extras?.getString(Notification.EXTRA_TEMPLATE)
            if (template == "android.app.Notification\$CallStyle") return true
        }

        val audioManager = getSystemService(AudioManager::class.java)
        if (audioManager?.mode == AudioManager.MODE_RINGTONE && sbn.isOngoing) {
            return true
        }

        n.actions?.forEach { action ->
            val label = action.title?.toString()?.lowercase() ?: ""
            if (CALL_ACTION_KEYWORDS.any { label.contains(it) }) {
                return true
            }
        }

        val extras = n.extras
        val title = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.lowercase() ?: ""
        val text = extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.lowercase() ?: ""
        val subText = extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.lowercase() ?: ""
        val combined = "$title $text $subText"
        return CALL_KEYWORDS.any { combined.contains(it) }
    }

    private fun startCallBlinker(pkg: String, color: Int, notifId: Int) {
        stopBlinking(pkg)
        var ticks = 0
        var bright = true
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
        postNotificationInternal(
            context = this,
            targetPackage = packageName,
            color = color,
            notifId = notifId,
            isCall = isCall,
            dotBright = dotBright,
            silentUpdate = silentUpdate,
            isTest = false
        )
    }
}
