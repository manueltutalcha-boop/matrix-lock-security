package com.example.matrix_lock

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Lightweight shortcut entry point for the "Bloquear Apps" launcher / home icon.
 * Opens Matrix Config directly to the App Lock section & app picker.
 */
class AppLockShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val openConfigIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(MainActivity.EXTRA_OPEN_APP_LOCK, true)
        }
        startActivity(openConfigIntent)
        finish()
    }
}
