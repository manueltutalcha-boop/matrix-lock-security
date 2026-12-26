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

        @Volatile
        private var instance: AppLockAccessibilityService? = null

        private val IGNORED_SYSTEM_PACKAGES = setOf(
            "com.android.systemui",
            "android",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
            "com.lbe.security.miui",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.miui.freeform",
            "com.xiaomi.joyose"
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

        fun goHome(fallbackContext: Context) {
            val svc = instance
            if (svc != null) {
                try {
                    if (svc.performGlobalAction(GLOBAL_ACTION_HOME)) {
                        return
                    }
                } catch (_: Exception) {
                }
            }
            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                fallbackContext.startActivity(homeIntent)
            } catch (_: Exception) {
            }
        }
    }

    private var cachedImePackages: Set<String> = emptySet()
    private var lastImeRefreshMs: Long = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        isConnected = true
        refreshImePackages()
    }

    override fun onUnbind(intent: Intent?): Boolean {
        instance = null
        isConnected = false
        AppLockOverlayController.dismiss(this)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        instance = null
        isConnected = false
        AppLockOverlayController.dismiss(this)
        super.onDestroy()
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return

        when (event.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> handleWindowStateChanged(event)
            AccessibilityEvent.TYPE_WINDOWS_CHANGED -> handleWindowsChanged()
        }
    }

    private fun handleWindowStateChanged(event: AccessibilityEvent) {
        val pkg = event.packageName?.toString()?.takeIf { it.isNotBlank() } ?: return
        if (pkg == packageName || pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) {
            return
        }

        // Ignore transient non-fullscreen toasts/tooltips that do not represent an Activity/Window switch
        val className = event.className?.toString() ?: ""
        if (className.endsWith("Toast", ignoreCase = true) ||
            className.contains("PopupWindow", ignoreCase = true) ||
            className.contains("Tooltip", ignoreCase = true)
        ) {
            return
        }

        processActivePackage(pkg)
    }

    private fun handleWindowsChanged() {
        val activePkg = resolveFocusedApplicationPackage() ?: return
        if (activePkg == packageName) {
            return
        }
        processActivePackage(activePkg)
    }

    /**
     * Resolves the strictly focused/active TYPE_APPLICATION package without ever letting
     * unfocused floating system windows overwrite the real foreground app.
     */
    private fun resolveFocusedApplicationPackage(): String? {
        // 1. Authoritative active window root first
        val activeRootPkg = try {
            val root = rootInActiveWindow
            val p = root?.packageName?.toString()?.takeIf { it.isNotBlank() }
            try {
                @Suppress("DEPRECATION")
                root?.recycle()
            } catch (_: Exception) {
            }
            p
        } catch (_: Exception) {
            null
        }

        if (activeRootPkg != null &&
            activeRootPkg !in IGNORED_SYSTEM_PACKAGES &&
            !isInputMethodPackage(activeRootPkg)
        ) {
            return activeRootPkg
        }

        // 2. Fall back to strictly focused/active TYPE_APPLICATION windows only
        val currentWindows = try {
            windows
        } catch (_: Exception) {
            null
        } ?: return null

        var focusedPkg: String? = null
        var activePkg: String? = null
        var highestAppPkg: String? = null
        var highestLayer = Int.MIN_VALUE

        for (window in currentWindows) {
            if (window.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
            val pkg = try {
                val root = window.root
                val p = root?.packageName?.toString()?.takeIf { it.isNotBlank() }
                try {
                    @Suppress("DEPRECATION")
                    root?.recycle()
                } catch (_: Exception) {
                }
                p
            } catch (_: Exception) {
                null
            } ?: continue

            if (pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) continue

            if (window.isFocused) {
                focusedPkg = pkg
                break
            }
            if (window.isActive && activePkg == null) {
                activePkg = pkg
            }
            if (window.layer > highestLayer) {
                highestLayer = window.layer
                highestAppPkg = pkg
            }
        }

        return focusedPkg ?: activePkg ?: highestAppPkg
    }

    private fun processActivePackage(pkg: String) {
        if (pkg == packageName || pkg in IGNORED_SYSTEM_PACKAGES || isInputMethodPackage(pkg)) {
            return
        }

        // Revoke any previously unlocked app IMMEDIATELY when switching to Home, Recents, or another app
        AppLockSessionManager.onActiveAppChanged(pkg)

        val config = LockConfigStore.load(this)
        val isLockedTarget = config.appLockEnabled && pkg in config.lockedApps

        if (!isLockedTarget) {
            // If user exited to Home or an unlocked app while overlay was open, dismiss overlay cleanly
            if (AppLockOverlayController.isShowing() && AppLockOverlayController.currentPackage() != pkg) {
                AppLockOverlayController.dismiss(this)
            }
            return
        }

        if (AppLockSessionManager.isTemporarilyUnlocked(pkg)) {
            return
        }

        // 1. Primary path: INSTANT (<15ms) native WindowManager overlay (zero HyperOS/BAL delay!)
        val shownOverlay = AppLockOverlayController.show(
            context = this,
            targetPackage = pkg,
            onExitToHome = { goHome(this) }
        )
        if (shownOverlay) {
            return
        }

        // 2. Fallback if SYSTEM_ALERT_WINDOW is not granted yet: launch LockActivity
        if (AppLockSessionManager.shouldDebounceActivityFallback(pkg)) {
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
            Log.e(TAG, "Fallback LockActivity launch failed for $pkg", e)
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
