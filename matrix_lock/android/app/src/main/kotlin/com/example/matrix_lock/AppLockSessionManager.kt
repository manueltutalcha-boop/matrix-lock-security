package com.example.matrix_lock

import android.os.SystemClock

/**
 * Tracks temporary per-app unlock state so that EVERY time the user exits,
 * minimizes, switches away from, or closes a protected app, it is re-locked
 * immediately with zero stale grace window.
 */
object AppLockSessionManager {
    private const val NOTIF_LAUNCH_MAX_WAIT_MS = 1_400L
    private const val BENEATH_TRANSITION_MS = 280L

    @Volatile
    private var unlockedPackage: String? = null

    @Volatile
    private var unlockedAtMs: Long = 0L

    @Volatile
    private var hasEnteredUnlockedApp: Boolean = false

    @Volatile
    private var launchedFromNotification: Boolean = false

    @Volatile
    private var lastLockedPromptPkg: String? = null

    @Volatile
    private var lastLockedPromptMs: Long = 0L

    @Synchronized
    fun markUnlocked(packageName: String, launchedFromExternal: Boolean = false) {
        unlockedPackage = packageName
        unlockedAtMs = SystemClock.elapsedRealtime()
        launchedFromNotification = launchedFromExternal
        hasEnteredUnlockedApp = !launchedFromExternal
        lastLockedPromptPkg = null
        lastLockedPromptMs = 0L
    }

    @Synchronized
    fun isTemporarilyUnlocked(packageName: String): Boolean {
        return unlockedPackage == packageName
    }

    @Synchronized
    fun getUnlockedPackage(): String? = unlockedPackage

    @Synchronized
    fun markEnteredIfMatches(packageName: String) {
        if (unlockedPackage == packageName) {
            hasEnteredUnlockedApp = true
        }
    }

    /**
     * Called when a non-ignored foreground app or launcher becomes active.
     * Immediately revokes the unlocked app once the user exits or switches away.
     */
    @Synchronized
    fun onForegroundAppChanged(newPackage: String) {
        val currentUnlocked = unlockedPackage ?: return
        if (newPackage == currentUnlocked) {
            hasEnteredUnlockedApp = true
            return
        }

        val elapsed = SystemClock.elapsedRealtime() - unlockedAtMs
        if (launchedFromNotification && !hasEnteredUnlockedApp && elapsed < NOTIF_LAUNCH_MAX_WAIT_MS) {
            // Waiting briefly for the notification PendingIntent to bring target app to front
            return
        }
        if (!launchedFromNotification && elapsed < BENEATH_TRANSITION_MS) {
            // Brief window while LockActivity finishes moveTaskToBack animation
            return
        }

        revokeUnlocked()
    }

    /**
     * Called on TYPE_WINDOWS_CHANGED with the set of currently visible TYPE_APPLICATION
     * packages (excluding SystemUI, keyboards, and our own package).
     * If our lock screen is NOT covering the display and the unlocked app is no longer
     * the active visible app (e.g. user went Home or swiped it away in Recents), revoke immediately!
     */
    @Synchronized
    fun onVisibleApplicationWindowsChanged(
        topAppPackage: String?,
        visibleAppPackages: Set<String>,
        ownAppVisible: Boolean
    ) {
        val currentUnlocked = unlockedPackage ?: return
        if (ownAppVisible) {
            // LockActivity is still animating out
            return
        }

        if (topAppPackage == currentUnlocked) {
            hasEnteredUnlockedApp = true
            return
        }

        val elapsed = SystemClock.elapsedRealtime() - unlockedAtMs
        if (launchedFromNotification && !hasEnteredUnlockedApp && elapsed < NOTIF_LAUNCH_MAX_WAIT_MS) {
            return
        }
        if (!launchedFromNotification && elapsed < BENEATH_TRANSITION_MS) {
            return
        }

        // If the unlocked app is no longer on top (or no longer visible at all), re-lock immediately!
        if (topAppPackage != currentUnlocked || currentUnlocked !in visibleAppPackages) {
            revokeUnlocked()
        }
    }

    @Synchronized
    fun revokeUnlocked() {
        unlockedPackage = null
        unlockedAtMs = 0L
        hasEnteredUnlockedApp = false
        launchedFromNotification = false
        lastLockedPromptPkg = null
        lastLockedPromptMs = 0L
    }

    @Synchronized
    fun shouldDebounceLockPrompt(packageName: String): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (lastLockedPromptPkg == packageName && (now - lastLockedPromptMs) < 700L) {
            return true
        }
        lastLockedPromptPkg = packageName
        lastLockedPromptMs = now
        return false
    }

    @Synchronized
    fun clearAll() {
        revokeUnlocked()
    }
}
