package com.example.matrix_lock

import android.content.Context
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity

object BiometricHelper {
    private const val ALLOWED_AUTHENTICATORS = BiometricManager.Authenticators.BIOMETRIC_STRONG

    fun canAuthenticate(context: Context): Boolean {
        return try {
            val manager = BiometricManager.from(context)
            manager.canAuthenticate(ALLOWED_AUTHENTICATORS) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    fun authenticate(
        activity: FragmentActivity,
        title: String,
        subtitle: String,
        onFinished: (success: Boolean, errorMessage: String?) -> Unit
    ) {
        if (!canAuthenticate(activity)) {
            onFinished(false, "No hay huella dactilar configurada en este dispositivo.")
            return
        }

        val executor = ContextCompat.getMainExecutor(activity)
        var delivered = false
        fun finishOnce(success: Boolean, error: String?) {
            if (delivered) return
            delivered = true
            onFinished(success, error)
        }

        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    finishOnce(true, null)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    finishOnce(false, errString.toString())
                }

                override fun onAuthenticationFailed() {
                    // System keeps prompt open for retry; do not finish yet
                }
            }
        )

        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(ALLOWED_AUTHENTICATORS)
            .setNegativeButtonText("Cancelar")
            .build()

        try {
            prompt.authenticate(promptInfo)
        } catch (e: Exception) {
            finishOnce(false, e.message ?: "No se pudo iniciar la huella dactilar.")
        }
    }
}
