package com.example.matrix_lock

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ShieldDismissReceiver : BroadcastReceiver() {
    companion object {
        const val EXTRA_PACKAGE_NAME = "extra_package_name"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val pkg = intent.getStringExtra(EXTRA_PACKAGE_NAME) ?: return
        NotificationShieldService.stopBlinking(pkg)
        HiddenNotificationRegistry.removePackage(pkg)
    }
}
