package com.example.matrix_lock

import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.os.Bundle
import android.util.Log

/**
 * Transparent bridge activity launched when tapping a private disguised notification.
 * Opens the original chat/app directly (or routes through LockActivity if the user
 * enabled "Pedir clave al abrir notificación").
 */
class ShieldOpenActivity : Activity() {
    companion object {
        private const val TAG = "ShieldOpenActivity"
        const val EXTRA_TARGET_PACKAGE = "extra_target_package"
        const val EXTRA_SHIELD_NOTIF_ID = "extra_shield_notif_id"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pkg = intent?.getStringExtra(EXTRA_TARGET_PACKAGE)?.takeIf { it.isNotBlank() }
        val notifId = intent?.getIntExtra(EXTRA_SHIELD_NOTIF_ID, -1) ?: -1

        if (pkg == null) {
            finish()
            return
        }

        val config = LockConfigStore.load(this)
        if (config.requireUnlockOnNotificationTap) {
            val lockIntent = Intent(this, LockActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                )
                putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_NOTIFICATION_UNLOCK)
                putExtra(LockActivity.EXTRA_TARGET_PACKAGE, pkg)
                putExtra(LockActivity.EXTRA_LAUNCH_ON_UNLOCK, true)
                putExtra(LockActivity.EXTRA_SHIELD_NOTIF_ID, notifId)
            }
            try {
                startActivity(lockIntent)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to open LockActivity for notification: ${e.message}")
                openTargetDirectly(pkg, notifId)
            }
            finish()
            return
        }

        openTargetDirectly(pkg, notifId)
        finish()
    }

    private fun openTargetDirectly(pkg: String, notifId: Int) {
        NotificationShieldService.stopBlinking(pkg)
        val nm = getSystemService(NotificationManager::class.java)
        nm?.cancel(if (notifId >= 0) notifId else NotificationShieldService.notificationIdFor(pkg))

        val pendingIntent = HiddenNotificationRegistry.consumePendingIntent(pkg)
        if (pendingIntent != null) {
            try {
                pendingIntent.send()
                return
            } catch (e: Exception) {
                Log.w(TAG, "Stored notification PendingIntent expired for $pkg: ${e.message}")
            }
        }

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
