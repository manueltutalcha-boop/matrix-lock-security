package com.example.matrix_lock

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat

object ShortcutHelper {
    private const val DEVICE_LOCK_ALIAS = "com.example.matrix_lock.DeviceLockLauncherAlias"

    fun isDeviceLockShortcutEnabled(context: Context): Boolean {
        return isAliasEnabled(context, DEVICE_LOCK_ALIAS, defaultEnabled = true)
    }

    fun setDeviceLockShortcutEnabled(context: Context, enabled: Boolean): Boolean {
        return setAliasEnabled(context, DEVICE_LOCK_ALIAS, enabled)
    }

    fun pinDeviceLockShortcut(context: Context): Boolean {
        if (!ShortcutManagerCompat.isRequestPinShortcutSupported(context)) return false
        val intent = Intent(context, LockActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_SCREEN_LOCK)
        }
        val shortcut = ShortcutInfoCompat.Builder(context, "pin_device_lock")
            .setShortLabel("Bloquear Pantalla")
            .setLongLabel("Bloquear Pantalla (Matrix Lock)")
            .setIcon(IconCompat.createWithResource(context, R.mipmap.ic_launcher_lock))
            .setIntent(intent)
            .build()
        return ShortcutManagerCompat.requestPinShortcut(context, shortcut, null)
    }

    private fun isAliasEnabled(
        context: Context,
        aliasClassName: String,
        defaultEnabled: Boolean
    ): Boolean {
        return try {
            val component = ComponentName(context.packageName, aliasClassName)
            when (context.packageManager.getComponentEnabledSetting(component)) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
                else -> defaultEnabled
            }
        } catch (_: Exception) {
            defaultEnabled
        }
    }

    private fun setAliasEnabled(
        context: Context,
        aliasClassName: String,
        enabled: Boolean
    ): Boolean {
        return try {
            val component = ComponentName(context.packageName, aliasClassName)
            val newState = if (enabled) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            }
            context.packageManager.setComponentEnabledSetting(
                component,
                newState,
                PackageManager.DONT_KILL_APP
            )
            true
        } catch (_: Exception) {
            false
        }
    }
}
