package com.example.matrix_lock

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.InputType
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast

/**
 * Displays a pure-black OLED WindowManager overlay (`TYPE_APPLICATION_OVERLAY`) in <15ms
 * directly on top of any locked app. Completely immune to Android's 5s Home cooldown
 * (`STOP_APP_SWITCHES`) and Xiaomi HyperOS background startActivity restrictions.
 */
object AppLockOverlayController {
    private const val TAG = "AppLockOverlay"

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var overlayView: View? = null

    @Volatile
    private var lockedPackage: String? = null

    @Volatile
    private var showingRecovery: Boolean = false

    fun isShowing(): Boolean = overlayView != null

    fun currentPackage(): String? = lockedPackage

    fun show(
        context: Context,
        targetPackage: String,
        onExitToHome: () -> Unit
    ): Boolean {
        val appContext = context.applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(appContext)) {
            return false
        }

        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { showOnMain(appContext, targetPackage, onExitToHome) }
            return true
        }
        return showOnMain(appContext, targetPackage, onExitToHome)
    }

    fun dismiss(context: Context? = null) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { dismissOnMain(context?.applicationContext) }
            return
        }
        dismissOnMain(context?.applicationContext)
    }

    private fun dismissOnMain(context: Context?) {
        val view = overlayView ?: return
        overlayView = null
        lockedPackage = null
        showingRecovery = false
        try {
            val wm = (context ?: view.context).getSystemService(WindowManager::class.java)
            wm?.removeViewImmediate(view)
        } catch (e: Exception) {
            Log.w(TAG, "Error removing overlay: ${e.message}")
        }
    }

    private fun showOnMain(
        context: Context,
        targetPackage: String,
        onExitToHome: () -> Unit
    ): Boolean {
        if (overlayView != null && lockedPackage == targetPackage) {
            return true
        }

        // Remove any stale overlay for a different package first
        dismissOnMain(context)

        val config = LockConfigStore.load(context)
        val accentColor = AppColorRegistry.resolveColor(targetPackage, config.appColors).toInt()
        val wm = context.getSystemService(WindowManager::class.java) ?: return false

        showingRecovery = false
        val root = buildOverlayRoot(
            context = context,
            config = config,
            targetPackage = targetPackage,
            accentColor = accentColor,
            onUnlockSuccess = {
                AppLockSessionManager.markUnlocked(targetPackage, launchedFromExternal = false)
                NotificationShieldService.stopBlinking(targetPackage)
                context.getSystemService(NotificationManager::class.java)
                    ?.cancel(NotificationShieldService.notificationIdFor(targetPackage))
                HiddenNotificationRegistry.removePackage(targetPackage)
                dismissOnMain(context)
            },
            onExitToHome = {
                AppLockSessionManager.clearAll()
                dismissOnMain(context)
                onExitToHome()
            },
            onRequestBiometricRecovery = {
                dismissOnMain(context)
                val recoveryIntent = Intent(context, LockActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                    )
                    putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_APP_LOCK)
                    putExtra(LockActivity.EXTRA_TARGET_PACKAGE, targetPackage)
                    putExtra(LockActivity.EXTRA_LAUNCH_ON_UNLOCK, false)
                    putExtra(LockActivity.EXTRA_START_RECOVERY, true)
                }
                try {
                    context.startActivity(recoveryIntent)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to open biometric recovery: ${e.message}")
                }
            }
        )

        val windowType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            windowType,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.OPAQUE
        ).apply {
            gravity = Gravity.CENTER
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        }

        return try {
            wm.addView(root, params)
            overlayView = root
            lockedPackage = targetPackage
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to add WindowManager overlay: ${e.message}", e)
            false
        }
    }

    private fun buildOverlayRoot(
        context: Context,
        config: LockConfig,
        targetPackage: String,
        accentColor: Int,
        onUnlockSuccess: () -> Unit,
        onExitToHome: () -> Unit,
        onRequestBiometricRecovery: () -> Unit
    ): View {
        val d = context.resources.displayMetrics.density
        fun dp(v: Int): Int = (v * d).toInt()

        val root = object : FrameLayout(context) {
            override fun dispatchKeyEvent(event: KeyEvent): Boolean {
                if (event.keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP) {
                    onExitToHome()
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }.apply {
            setBackgroundColor(Color.BLACK)
            isFocusable = true
            isFocusableInTouchMode = true
            requestFocus()
        }

        val container = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(64), dp(24), dp(36))
        }

        // Colored glowing app dot
        val dot = View(context).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(accentColor)
            }
        }
        container.addView(dot, LinearLayout.LayoutParams(dp(18), dp(18)))

        val titleView = TextView(context).apply {
            text = "Acceso protegido"
            setTextColor(Color.argb(215, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, dp(24))
        }
        container.addView(titleView)

        val contentHolder = FrameLayout(context)
        val holderParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            0,
            1f
        )
        container.addView(contentHolder, holderParams)

        lateinit var showMainUnlockView: () -> Unit
        lateinit var showRecoveryView: () -> Unit

        showMainUnlockView = {
            showingRecovery = false
            contentHolder.removeAllViews()
            titleView.text = "Acceso protegido"
            titleView.setTextColor(Color.argb(215, 255, 255, 255))

            if (config.appUnlockMethod == LockConfig.APP_UNLOCK_PIN) {
                contentHolder.addView(
                    buildNativePinPad(
                        context = context,
                        expectedPin = config.pinCode,
                        accentColor = accentColor,
                        titleView = titleView,
                        onSuccess = onUnlockSuccess
                    ),
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                        Gravity.CENTER
                    )
                )
            } else {
                val patternSize = dp(if (config.patternHidden) 310 else 280)
                lateinit var patternView: NativePatternView
                patternView = NativePatternView(
                    context = context,
                    accentColor = accentColor,
                    hiddenMode = config.patternHidden
                ) { attempt ->
                    if (attempt == config.touchPattern) {
                        patternView.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        onUnlockSuccess()
                    } else {
                        patternView.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        patternView.flashError()
                        titleView.text = "Patrón incorrecto"
                        titleView.setTextColor(Color.parseColor("#FF5252"))
                        titleView.postDelayed({
                            if (!showingRecovery) {
                                titleView.text = "Acceso protegido"
                                titleView.setTextColor(Color.argb(215, 255, 255, 255))
                            }
                        }, 900L)
                    }
                }
                contentHolder.addView(
                    patternView,
                    FrameLayout.LayoutParams(patternSize, patternSize, Gravity.CENTER)
                )
            }
        }

        showRecoveryView = {
            showingRecovery = true
            contentHolder.removeAllViews()
            titleView.text = "Recuperar acceso"
            titleView.setTextColor(accentColor)

            val recLayout = LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                setPadding(dp(8), dp(12), dp(8), dp(12))
            }

            val errorLabel = TextView(context).apply {
                setTextColor(Color.parseColor("#FF5252"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                gravity = Gravity.CENTER
                visibility = View.GONE
                setPadding(0, dp(8), 0, dp(8))
            }

            val biometricAvailable = config.biometricRecoveryEnabled && BiometricHelper.canAuthenticate(context)
            val biometricBtn = Button(context).apply {
                text = "Usar huella dactilar"
                setTextColor(Color.BLACK)
                background = GradientDrawable().apply {
                    cornerRadius = dp(24).toFloat()
                    setColor(accentColor)
                }
                visibility = if (!config.hasRecoveryQuestion && biometricAvailable) View.VISIBLE else View.GONE
                setOnClickListener { onRequestBiometricRecovery() }
            }

            if (config.hasRecoveryQuestion) {
                val questionText = TextView(context).apply {
                    text = config.recoveryQuestion
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                    gravity = Gravity.CENTER
                    setPadding(0, 0, 0, dp(12))
                }
                recLayout.addView(questionText)

                val answerInput = EditText(context).apply {
                    hint = "Escribe tu respuesta secreta"
                    setHintTextColor(Color.argb(120, 255, 255, 255))
                    setTextColor(Color.WHITE)
                    inputType = InputType.TYPE_CLASS_TEXT
                    setPadding(dp(14), dp(12), dp(14), dp(12))
                    background = GradientDrawable().apply {
                        cornerRadius = dp(12).toFloat()
                        setColor(Color.parseColor("#161B16"))
                        setStroke(dp(1), Color.argb(110, 255, 255, 255))
                    }
                }
                recLayout.addView(
                    answerInput,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { bottomMargin = dp(12) }
                )

                val verifyBtn = Button(context).apply {
                    text = "Verificar respuesta"
                    setTextColor(Color.BLACK)
                    background = GradientDrawable().apply {
                        cornerRadius = dp(24).toFloat()
                        setColor(accentColor)
                    }
                    setOnClickListener {
                        val raw = answerInput.text?.toString() ?: ""
                        if (LockConfigStore.verifyRecoveryAnswer(context, raw)) {
                            Toast.makeText(
                                context,
                                "Identidad verificada. Puedes cambiar tu clave en Matrix Config.",
                                Toast.LENGTH_SHORT
                            ).show()
                            onUnlockSuccess()
                        } else {
                            errorLabel.text = "Respuesta incorrecta"
                            errorLabel.visibility = View.VISIBLE
                            if (biometricAvailable) {
                                biometricBtn.visibility = View.VISIBLE
                            }
                        }
                    }
                }
                recLayout.addView(
                    verifyBtn,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { bottomMargin = dp(10) }
                )

                if (biometricAvailable) {
                    val forgotAnswerLink = TextView(context).apply {
                        text = "¿Olvidaste también la respuesta?"
                        setTextColor(Color.argb(185, 255, 255, 255))
                        setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                        setPadding(dp(8), dp(8), dp(8), dp(8))
                        setOnClickListener {
                            biometricBtn.visibility = View.VISIBLE
                        }
                    }
                    recLayout.addView(forgotAnswerLink)
                }
            } else if (!biometricAvailable) {
                val emptyInfo = TextView(context).apply {
                    text = "Configura una pregunta secreta o huella dactilar en Matrix Config."
                    setTextColor(Color.argb(180, 255, 255, 255))
                    gravity = Gravity.CENTER
                    setPadding(0, dp(8), 0, dp(12))
                }
                recLayout.addView(emptyInfo)
            }

            recLayout.addView(errorLabel)
            recLayout.addView(
                biometricBtn,
                LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { topMargin = dp(8) }
            )

            val backBtn = TextView(context).apply {
                text = "Volver al bloqueo"
                setTextColor(Color.argb(170, 255, 255, 255))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
                setPadding(dp(12), dp(16), dp(12), dp(8))
                setOnClickListener { showMainUnlockView() }
            }
            recLayout.addView(backBtn)

            contentHolder.addView(
                recLayout,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.WRAP_CONTENT,
                    Gravity.CENTER
                )
            )
        }

        showMainUnlockView()

        // Bottom bar: Salir (Home) & ¿Olvidaste tu clave?
        val bottomRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(12), dp(8), dp(8))
        }

        val exitBtn = TextView(context).apply {
            text = "Salir"
            setTextColor(Color.argb(170, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setPadding(dp(16), dp(12), dp(16), dp(12))
            setOnClickListener { onExitToHome() }
        }

        val spacer = View(context)

        val forgotBtn = TextView(context).apply {
            text = "¿Olvidaste tu clave?"
            setTextColor(accentColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            setPadding(dp(16), dp(12), dp(16), dp(12))
            setOnClickListener {
                if (showingRecovery) showMainUnlockView() else showRecoveryView()
            }
        }

        bottomRow.addView(exitBtn)
        bottomRow.addView(spacer, LinearLayout.LayoutParams(0, 1, 1f))
        bottomRow.addView(forgotBtn)
        container.addView(
            bottomRow,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        root.addView(
            container,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        return root
    }

    private fun buildNativePinPad(
        context: Context,
        expectedPin: String,
        accentColor: Int,
        titleView: TextView,
        onSuccess: () -> Unit
    ): View {
        val d = context.resources.displayMetrics.density
        fun dp(v: Int): Int = (v * d).toInt()

        val entered = StringBuilder()
        val dots = mutableListOf<View>()

        val wrapper = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }

        val dotsRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(22))
        }

        fun refreshDots(error: Boolean = false) {
            val fill = if (error) Color.parseColor("#FF5252") else accentColor
            for (i in dots.indices) {
                val active = i < entered.length
                dots[i].background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (active) fill else Color.TRANSPARENT)
                    setStroke(dp(2), if (active) fill else Color.argb(110, 255, 255, 255))
                }
            }
        }

        val pinLen = expectedPin.length.coerceIn(4, 8)
        for (i in 0 until pinLen) {
            val dot = View(context)
            dots.add(dot)
            dotsRow.addView(
                dot,
                LinearLayout.LayoutParams(dp(12), dp(12)).apply {
                    marginStart = dp(7)
                    marginEnd = dp(7)
                }
            )
        }
        refreshDots()
        wrapper.addView(dotsRow)

        fun onDigit(digit: String) {
            if (entered.length >= 8) return
            entered.append(digit)
            refreshDots()
            if (entered.length == expectedPin.length) {
                val attempt = entered.toString()
                if (attempt == expectedPin) {
                    onSuccess()
                } else {
                    entered.clear()
                    refreshDots(error = true)
                    titleView.text = "PIN incorrecto"
                    titleView.setTextColor(Color.parseColor("#FF5252"))
                    titleView.postDelayed({
                        refreshDots(error = false)
                        if (!showingRecovery) {
                            titleView.text = "Acceso protegido"
                            titleView.setTextColor(Color.argb(215, 255, 255, 255))
                        }
                    }, 800L)
                }
            }
        }

        fun makeKey(label: String, onClick: () -> Unit): TextView {
            return TextView(context).apply {
                text = label
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 22f)
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.argb(20, 255, 255, 255))
                    setStroke(dp(1), Color.argb(95, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor)))
                }
                setOnClickListener {
                    performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    onClick()
                }
            }
        }

        val rows = listOf(
            listOf("1", "2", "3"),
            listOf("4", "5", "6"),
            listOf("7", "8", "9"),
            listOf("⌫", "0", "✓")
        )

        for (rowKeys in rows) {
            val rowLayout = LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
            }
            for (key in rowKeys) {
                val btn = makeKey(key) {
                    when (key) {
                        "⌫" -> if (entered.isNotEmpty()) {
                            entered.deleteCharAt(entered.length - 1)
                            refreshDots()
                        }
                        "✓" -> {
                            if (entered.toString() == expectedPin) {
                                onSuccess()
                            } else {
                                entered.clear()
                                refreshDots(error = true)
                            }
                        }
                        else -> onDigit(key)
                    }
                }
                rowLayout.addView(
                    btn,
                    LinearLayout.LayoutParams(dp(64), dp(64)).apply {
                        setMargins(dp(10), dp(6), dp(10), dp(6))
                    }
                )
            }
            wrapper.addView(rowLayout)
        }

        return wrapper
    }
}
