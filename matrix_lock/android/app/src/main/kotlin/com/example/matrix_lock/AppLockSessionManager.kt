package com.example.matrix_lock

import android.os.SystemClock

/**
 * Tracks temporary per-app unlock state with zero false revocations while using the app
 * and instant re-lock the exact moment the user exits or switches to Home / another app.
 */
object AppLockSessionManager {
    private const val EXTERNAL_LAUNCH_WAIT_MS = 1_200L

    @Volatile
    private var unlockedPackage: String? = null

    @Volatile
    private var unlockedAtMs: Long = 0L

    @Volatile
    private var hasEnteredUnlockedApp: Boolean = false

    @Volatile
    private var launchedFromExternal: Boolean = false

    @Volatile
    private var lastActivityPromptPkg: String? = null

    @Volatile
    private var lastActivityPromptMs: Long = 0L

    @Synchronized
    fun markUnlocked(packageName: String, launchedFromExternal: Boolean = false) {
        unlockedPackage = packageName
        unlockedAtMs = SystemClock.elapsedRealtime()
        this.launchedFromExternal = launchedFromExternal
        hasEnteredUnlockedApp = !launchedFromExternal
        lastActivityPromptPkg = null
        lastActivityPromptMs = 0L
    }

    @Synchronized
    fun isTemporarilyUnlocked(packageName: String): Boolean {
        return unlockedPackage == packageName
    }

    @Synchronized
    fun getUnlockedPackage(): String? = unlockedPackage

    /**
     * Called with the authoritative focused/active application package (excluding IMEs & SystemUI).
     * Revokes unlock IMMEDIATELY whenever the user leaves the unlocked app for Home, Recents, or another app.
     */
    @Synchronized
    fun onActiveAppChanged(activePackage: String) {
        val currentUnlocked = unlockedPackage ?: return
        if (activePackage == currentUnlocked) {
            hasEnteredUnlockedApp = true
            return
        }

        if (launchedFromExternal && !hasEnteredUnlockedApp) {
            val elapsed = SystemClock.elapsedRealtime() - unlockedAtMs
            if (elapsed < EXTERNAL_LAUNCH_WAIT_MS) {
                return
            }
        }

        // User left the unlocked app -> re-lock IMMEDIATELY!
        revokeUnlocked()
    }

    @Synchronized
    fun revokeUnlocked() {
        unlockedPackage = null
        unlockedAtMs = 0L
        hasEnteredUnlockedApp = false
        launchedFromExternal = false
        lastActivityPromptPkg = null
        lastActivityPromptMs = 0L
    }

    @Synchronized
    fun shouldDebounceActivityFallback(packageName: String): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (lastActivityPromptPkg == packageName && (now - lastActivityPromptMs) < 700L) {
            return true
        }
        lastActivityPromptPkg = packageName
        lastActivityPromptMs = now
        return false
    }

    @Synchronized
    fun clearAll() {
        revokeUnlocked()
    }
}
