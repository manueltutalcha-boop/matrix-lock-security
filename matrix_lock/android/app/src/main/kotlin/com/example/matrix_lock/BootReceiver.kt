package com.example.matrix_lock

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val config = LockConfigStore.load(context)
            try {
                UpdateScheduler.syncSchedule(context, config.autoUpdateCheckEnabled)
            } catch (e: Exception) {
                Log.w("BootReceiver", "UpdateScheduler sync skipped on $action: ${e.message}")
            }

            if (LockService.shouldRun(config)) {
                try {
                    LockService.syncServiceState(context, config)
                } catch (e: Exception) {
                    Log.w("BootReceiver", "Service start on $action deferred: ${e.message}")
                }
            }

            try {
                NotificationShieldService.requestRebindIfPermitted(context)
            } catch (e: Exception) {
                Log.w("BootReceiver", "NotificationShield rebind skipped on $action: ${e.message}")
            }
        }
    }
}
