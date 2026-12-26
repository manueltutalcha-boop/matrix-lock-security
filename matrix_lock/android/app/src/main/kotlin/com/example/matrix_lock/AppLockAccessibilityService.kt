package com.example.matrix_lock

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo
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
        if (event == null) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_WINDOWS_CHANGED -> handleWindowsChanged()
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> handleWindowStateChanged(event)
        }
    }

    private fun handleWindowsChanged() {
        val currentWindows = try {
            windows
        } catch (_: Exception) {
            null
        } ?: return

        var ownAppVisible = false
        var topAppPackage: String? = null
        var topAppLayer = Int.MIN_VALUE
        val visibleAppPackages = LinkedHashSet<String>()

        for (window in currentWindows) {
            if (window.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
            val root = try {
                window.root
            } catch (_: Exception) {
                null
            }
            val pkg = root?.packageName?.toString()?.takeIf { it.isNotBlank() }
            try {
                @Suppress("DEPRECATION")
                root?.recycle()
            } catch (_: Exception) {
            }

            if (pkg == null) continue
            if (pkg == packageName) {
                ownAppVisible = true
                continue
            }
            if (pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) {
                continue
            }

            visibleAppPackages.add(pkg)
            if (window.isFocused || window.isActive || window.layer > topAppLayer) {
                if (window.isFocused || window.isActive || topAppPackage == null || window.layer > topAppLayer) {
                    topAppPackage = pkg
                    topAppLayer = window.layer
                }
            }
        }

        AppLockSessionManager.onVisibleApplicationWindowsChanged(
            topAppPackage = topAppPackage,
            visibleAppPackages = visibleAppPackages,
            ownAppVisible = ownAppVisible
        )

        // If user switched directly to another locked app via Recents/gesture and our lock isn't up yet
        if (!ownAppVisible && topAppPackage != null) {
            maybeLockPackage(topAppPackage)
        }
    }

    private fun handleWindowStateChanged(event: AccessibilityEvent) {
        val pkg = event.packageName?.toString()?.takeIf { it.isNotBlank() } ?: return

        // Ignore our own app, SystemUI overlays, permission dialogs, and active keyboards (IMEs)
        if (pkg == packageName || pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) {
            return
        }

        // Immediately revoke any previously unlocked app when leaving it for Home or another app
        AppLockSessionManager.onForegroundAppChanged(pkg)
        maybeLockPackage(pkg)
    }

    private fun maybeLockPackage(pkg: String) {
        val config = LockConfigStore.load(this)
        if (!config.appLockEnabled || pkg !in config.lockedApps) {
            return
        }

        if (AppLockSessionManager.isTemporarilyUnlocked(pkg)) {
            AppLockSessionManager.markEnteredIfMatches(pkg)
            return
        }

        if (AppLockSessionManager.shouldDebounceLockPrompt(pkg)) {
            return
        }

        val lockIntent = Intent(this, LockActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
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
