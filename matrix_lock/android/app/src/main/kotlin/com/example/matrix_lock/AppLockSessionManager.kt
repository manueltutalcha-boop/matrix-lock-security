package com.example.matrix_lock

import android.os.SystemClock

/**
 * Tracks temporary per-app unlock state so that every time the user exits
 * a protected app (switches to Home or another app, or turns off the screen),
 * the app is immediately re-locked.
 */
object AppLockSessionManager {
    private const val LAUNCH_GRACE_MS = 1_500L

    @Volatile
    private var unlockedPackage: String? = null

    @Volatile
    private var unlockedAtMs: Long = 0L

    @Volatile
    private var lastLockedPromptPkg: String? = null

    @Volatile
    private var lastLockedPromptMs: Long = 0L

    @Synchronized
    fun markUnlocked(packageName: String) {
        unlockedPackage = packageName
        unlockedAtMs = SystemClock.elapsedRealtime()
        lastLockedPromptPkg = null
        lastLockedPromptMs = 0L
    }

    @Synchronized
    fun isTemporarilyUnlocked(packageName: String): Boolean {
        return unlockedPackage == packageName
    }

    /**
     * Called whenever a non-transient foreground app window becomes active.
     * Revokes the unlocked app immediately as soon as the user exits to Home or another app.
     */
    @Synchronized
    fun onForegroundAppChanged(newPackage: String) {
        val currentUnlocked = unlockedPackage ?: return
        if (newPackage == currentUnlocked) {
            return
        }
        // Grace period while LockActivity transitions back into the newly unlocked app
        val elapsed = SystemClock.elapsedRealtime() - unlockedAtMs
        if (elapsed < LAUNCH_GRACE_MS) {
            return
        }
        unlockedPackage = null
        unlockedAtMs = 0L
    }

    @Synchronized
    fun shouldDebounceLockPrompt(packageName: String): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (lastLockedPromptPkg == packageName && (now - lastLockedPromptMs) < 900L) {
            return true
        }
        lastLockedPromptPkg = packageName
        lastLockedPromptMs = now
        return false
    }

    @Synchronized
    fun clearAll() {
        unlockedPackage = null
        unlockedAtMs = 0L
        lastLockedPromptPkg = null
        lastLockedPromptMs = 0L
    }
}
