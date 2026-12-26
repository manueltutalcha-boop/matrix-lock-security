package com.example.matrix_lock

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.inputmethod.InputMethodManager

class AppLockAccessibilityService : AccessibilityService() {
    companion object {
        private const val TAG = "AppLockA11y"

        @Volatile
        var isConnected: Boolean = false
            private set

        private val IGNORED_SYSTEM_PACKAGES = setOf(
            "com.android.systemui",
            "android",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
            "com.miui.securitycenter",
            "com.lbe.security.miui",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller"
        )

        fun isServiceEnabled(context: Context): Boolean {
            if (isConnected) return true
            return try {
                val enabled = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false
                val target = "${context.packageName}/${AppLockAccessibilityService::class.java.name}"
                val shortTarget = "${context.packageName}/.AppLockAccessibilityService"
                enabled.split(':').any { it.equals(target, true) || it.equals(shortTarget, true) }
            } catch (_: Exception) {
                false
            }
        }
    }

    private var cachedImePackages: Set<String> = emptySet()
    private var lastImeRefreshMs: Long = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        isConnected = true
        refreshImePackages()
    }

    override fun onUnbind(intent: Intent?): Boolean {
        isConnected = false
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        isConnected = false
        super.onDestroy()
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return
        }

        val pkg = event.packageName?.toString()?.takeIf { it.isNotBlank() } ?: return

        // Ignore our own app, SystemUI overlays, permission dialogs, and active keyboards (IMEs)
        if (pkg == packageName || pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) {
            return
        }

        // Immediately revoke any previously unlocked app when leaving it for Home or another app
        AppLockSessionManager.onForegroundAppChanged(pkg)

        val config = LockConfigStore.load(this)
        if (!config.appLockEnabled || pkg !in config.lockedApps) {
            return
        }

        if (AppLockSessionManager.isTemporarilyUnlocked(pkg)) {
            return
        }

        if (AppLockSessionManager.shouldDebounceLockPrompt(pkg)) {
            return
        }

        val lockIntent = Intent(this, LockActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION
            )
            putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_APP_LOCK)
            putExtra(LockActivity.EXTRA_TARGET_PACKAGE, pkg)
            putExtra(LockActivity.EXTRA_LAUNCH_ON_UNLOCK, false)
        }
        try {
            startActivity(lockIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch app lock overlay for $pkg", e)
        }
    }

    private fun isInputMethodPackage(pkg: String): Boolean {
        val now = System.currentTimeMillis()
        if (now - lastImeRefreshMs > 60_000L || cachedImePackages.isEmpty()) {
            refreshImePackages()
        }
        return pkg in cachedImePackages
    }

    private fun refreshImePackages() {
        lastImeRefreshMs = System.currentTimeMillis()
        cachedImePackages = try {
            val imm = getSystemService(InputMethodManager::class.java)
            imm?.enabledInputMethodList?.map { it.packageName }?.toSet() ?: emptySet()
        } catch (_: Exception) {
            emptySet()
        }
    }
}
