package com.example.matrix_lock

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val APP_CHANNEL = "com.manueltutalcha.matrixlock/app"
        private const val REQUEST_NOTIFICATION_PERMISSION = 1001
        private const val REQUEST_PICK_IMAGE = 1002
        const val EXTRA_OPEN_UPDATES = "extra_open_updates"
        const val EXTRA_OPEN_APP_LOCK = "extra_open_app_lock"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var appChannel: MethodChannel? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var isRecordingVolumePattern = false
    private var launchToUpdates = false
    private var launchToAppLock = false
    private var pendingInstallFile: File? = null

    override fun getInitialRoute(): String {
        return if (intent?.getBooleanExtra(EXTRA_OPEN_UPDATES, false) == true) {
            "/config?updates=true"
        } else {
            "/config"
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        launchToUpdates = intent?.getBooleanExtra(EXTRA_OPEN_UPDATES, false) == true
        launchToAppLock = intent?.getBooleanExtra(EXTRA_OPEN_APP_LOCK, false) == true
        LockService.ensureNotificationChannels(this)
        val config = LockConfigStore.load(this)
        LockService.syncServiceState(this, config.serviceEnabled)
        UpdateScheduler.syncSchedule(this, config.autoUpdateCheckEnabled)
        NotificationShieldService.requestRebindIfPermitted(this)
    }

    override fun onResume() {
        super.onResume()
        AppLockSessionManager.clearAll()
        NotificationShieldService.requestRebindIfPermitted(this)
        val fileToInstall = pendingInstallFile
        if (fileToInstall != null &&
            fileToInstall.exists() &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
        ) {
            pendingInstallFile = null
            UpdateManager.launchApkInstaller(this, fileToInstall)
        }
        appChannel?.invokeMethod("onHostResumed", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(EXTRA_OPEN_UPDATES, false)) {
            launchToUpdates = true
            appChannel?.invokeMethod("onOpenUpdatesRequested", null)
        }
        if (intent.getBooleanExtra(EXTRA_OPEN_APP_LOCK, false)) {
            launchToAppLock = true
            appChannel?.invokeMethod("onOpenAppLockRequested", null)
        }
    }

    override fun onDestroy() {
        pendingPickResult = null
        pendingPermissionResult = null
        ioExecutor.shutdown()
        super.onDestroy()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (isRecordingVolumePattern &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                val direction = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) "UP" else "DOWN"
                appChannel?.invokeMethod("onVolumeButtonRecorded", direction)
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getConfig" -> result.success(buildConfigPayload())
                    "saveConfig" -> {
                        val map = call.arguments as? Map<*, *>
                        if (map == null) {
                            result.error("INVALID_ARGS", "Expected config map", null)
                            return@setMethodCallHandler
                        }
                        val updated = LockConfigStore.saveFromMap(this@MainActivity, map)
                        LockService.syncServiceState(this@MainActivity, updated.serviceEnabled)
                        UpdateScheduler.syncSchedule(this@MainActivity, updated.autoUpdateCheckEnabled)
                        result.success(buildConfigPayload(updated))
                    }
                    "getPermissionStatus" -> result.success(buildPermissionStatus())
                    "getInstalledApps" -> {
                        ioExecutor.execute {
                            val apps = InstalledAppsHelper.listLaunchableApps(this@MainActivity)
                            mainHandler.post { result.success(apps) }
                        }
                    }
                    "requestOverlayPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this@MainActivity)) {
                            safeStartActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                            )
                        }
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingPermissionResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQUEST_NOTIFICATION_PERMISSION
                            )
                        } else {
                            result.success(true)
                        }
                    }
                    "requestInstallPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            safeStartActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                            )
                        }
                        result.success(true)
                    }
                    "requestAccessibilityPermission" -> {
                        safeStartActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(true)
                    }
                    "requestNotificationListenerPermission" -> {
                        safeStartActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(true)
                    }
                    "openAppDetailsSettings" -> {
                        safeStartActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            )
                        )
                        result.success(true)
                    }
                    "requestBatteryOptimizationExemption" -> {
                        openBatteryOptimizationSettings()
                        result.success(true)
                    }
                    "setRecoveryQuestion" -> {
                        val args = call.arguments as? Map<*, *>
                        val question = args?.get("question") as? String ?: ""
                        val answer = args?.get("answer") as? String ?: ""
                        val ok = LockConfigStore.setRecoveryQuestion(this@MainActivity, question, answer)
                        result.success(if (ok) buildConfigPayload() else null)
                    }
                    "clearRecoveryQuestion" -> {
                        LockConfigStore.clearRecoveryQuestion(this@MainActivity)
                        result.success(buildConfigPayload())
                    }
                    "verifyRecoveryAnswer" -> {
                        val answer = call.arguments as? String ?: ""
                        result.success(LockConfigStore.verifyRecoveryAnswer(this@MainActivity, answer))
                    }
                    "canUseBiometric" -> {
                        result.success(BiometricHelper.canAuthenticate(this@MainActivity))
                    }
                    "authenticateBiometric" -> {
                        BiometricHelper.authenticate(
                            activity = this@MainActivity,
                            title = "Recuperar acceso a Configuración",
                            subtitle = "Usa tu huella dactilar para ingresar y cambiar tu clave"
                        ) { success, error ->
                            result.success(mapOf("success" to success, "error" to error))
                        }
                    }
                    "resetCredentials" -> {
                        val args = call.arguments as? Map<*, *>
                        val newPattern = (args?.get("newPattern") as? List<*>)
                            ?.mapNotNull { (it as? Number)?.toInt() }
                        val newPin = args?.get("newPin") as? String
                        val resetConfig = args?.get("resetConfigGuard") as? Boolean ?: false
                        val updated = LockConfigStore.resetCredentials(
                            this@MainActivity,
                            newPattern = newPattern,
                            newPin = newPin,
                            resetConfigGuard = resetConfig
                        )
                        result.success(buildConfigPayload(updated))
                    }
                    "pickWallpaperImage" -> {
                        if (pendingPickResult != null) {
                            result.error("BUSY", "Image picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val pickIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                        }
                        try {
                            startActivityForResult(pickIntent, REQUEST_PICK_IMAGE)
                        } catch (e: Exception) {
                            pendingPickResult = null
                            result.error("PICKER_UNAVAILABLE", e.message, null)
                        }
                    }
                    "clearWallpaperImage" -> {
                        deleteOldWallpapers()
                        LockConfigStore.setWallpaperPath(this@MainActivity, "")
                        result.success(true)
                    }
                    "launchLockNow" -> {
                        LockService.armSession()
                        val lockIntent = Intent(this@MainActivity, LockActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                            putExtra(LockActivity.EXTRA_LOCK_MODE, LockActivity.MODE_SCREEN_LOCK)
                        }
                        startActivity(lockIntent)
                        result.success(true)
                    }
                    "setVolumeRecording" -> {
                        isRecordingVolumePattern = (call.arguments as? Boolean) == true
                        result.success(true)
                    }
                    "consumeLaunchUpdateFlag" -> {
                        val value = launchToUpdates
                        launchToUpdates = false
                        result.success(value)
                    }
                    "consumeLaunchAppLockFlag" -> {
                        val value = launchToAppLock
                        launchToAppLock = false
                        result.success(value)
                    }
                    "getShortcutStatus" -> result.success(buildShortcutStatus())
                    "setDeviceLockShortcut" -> {
                        val enabled = (call.arguments as? Boolean) == true
                        ShortcutHelper.setDeviceLockShortcutEnabled(this@MainActivity, enabled)
                        result.success(buildShortcutStatus())
                    }
                    "setAppLockShortcut" -> {
                        val enabled = (call.arguments as? Boolean) == true
                        ShortcutHelper.setAppLockShortcutEnabled(this@MainActivity, enabled)
                        result.success(buildShortcutStatus())
                    }
                    "pinDeviceLockShortcut" -> {
                        result.success(ShortcutHelper.pinDeviceLockShortcut(this@MainActivity))
                    }
                    "pinAppLockShortcut" -> {
                        result.success(ShortcutHelper.pinAppLockShortcut(this@MainActivity))
                    }
                    "openExternalUrl" -> {
                        val url = call.arguments as? String
                        if (url.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            val opened = try {
                                val viewIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(viewIntent)
                                true
                            } catch (_: Exception) {
                                false
                            }
                            result.success(opened)
                        }
                    }
                    "checkForUpdates" -> {
                        ioExecutor.execute {
                            val updateResult = UpdateManager.checkForUpdate(this@MainActivity)
                            mainHandler.post { result.success(updateResult.toMap()) }
                        }
                    }
                    "downloadAndInstallUpdate" -> {
                        val args = call.arguments as? Map<*, *>
                        val url = args?.get("downloadUrl") as? String
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "No APK download URL provided", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                val file = UpdateManager.downloadApk(this@MainActivity, url) { pct ->
                                    mainHandler.post {
                                        appChannel?.invokeMethod("onUpdateDownloadProgress", pct)
                                    }
                                }
                                mainHandler.post {
                                    val launched = UpdateManager.launchApkInstaller(this@MainActivity, file)
                                    if (!launched) {
                                        pendingInstallFile = file
                                    }
                                    result.success(mapOf("launched" to launched, "needsPermission" to !launched))
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("DOWNLOAD_FAILED", e.message ?: "Error al descargar", null)
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun buildShortcutStatus(): Map<String, Boolean> {
        return mapOf(
            "deviceLock" to ShortcutHelper.isDeviceLockShortcutEnabled(this),
            "appLock" to ShortcutHelper.isAppLockShortcutEnabled(this)
        )
    }

    private fun safeStartActivity(intent: Intent) {
        try {
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    private fun buildConfigPayload(config: LockConfig = LockConfigStore.load(this)): Map<String, Any> {
        val (versionName, versionCode) = UpdateManager.getInstalledVersion(this)
        return config.toMap().toMutableMap().apply {
            put("appVersionName", versionName)
            put("appVersionCode", versionCode)
            put("serviceRunning", LockService.isRunning)
            put("biometricAvailable", BiometricHelper.canAuthenticate(this@MainActivity))
        }
    }

    private fun buildPermissionStatus(): Map<String, Boolean> {
        val overlay = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this)
        val notifications = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        val installPackages = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()
        val powerManager = getSystemService(PowerManager::class.java)
        val batteryIgnored = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            powerManager?.isIgnoringBatteryOptimizations(packageName) == true
        val accessibility = AppLockAccessibilityService.isServiceEnabled(this)
        val notificationListener = NotificationShieldService.isPermissionGranted(this)
        val biometricAvailable = BiometricHelper.canAuthenticate(this)

        return mapOf(
            "overlay" to overlay,
            "notifications" to notifications,
            "installPackages" to installPackages,
            "batteryIgnored" to batteryIgnored,
            "accessibility" to accessibility,
            "notificationListener" to notificationListener,
            "biometricAvailable" to biometricAvailable,
            "serviceRunning" to LockService.isRunning
        )
    }

    @SuppressLint("BatteryLife")
    private fun openBatteryOptimizationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        } else {
            Intent(Settings.ACTION_SETTINGS)
        }
        safeStartActivity(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICK_IMAGE) {
            val callback = pendingPickResult
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback?.success(null)
                return
            }
            val uri = data.data!!
            ioExecutor.execute {
                val savedPath = copyAndDownscaleImage(uri)
                mainHandler.post {
                    if (savedPath != null) {
                        LockConfigStore.setWallpaperPath(this@MainActivity, savedPath)
                    }
                    callback?.success(savedPath)
                }
            }
        }
    }

    private fun deleteOldWallpapers() {
        filesDir.listFiles()?.forEach { file ->
            if (file.name.startsWith("custom_wallpaper") && file.name.endsWith(".jpg")) {
                file.delete()
            }
        }
    }

    private fun copyAndDownscaleImage(uri: Uri): String? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            val maxDim = 1920
            var sampleSize = 1
            while (bounds.outWidth / sampleSize > maxDim || bounds.outHeight / sampleSize > maxDim) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val bitmap = contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, decodeOpts)
            } ?: return null

            deleteOldWallpapers()
            val destFile = File(filesDir, "custom_wallpaper_${System.currentTimeMillis()}.jpg")
            FileOutputStream(destFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 88, out)
            }
            bitmap.recycle()
            destFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATION_PERMISSION) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            if (granted && LockConfigStore.load(this).serviceEnabled) {
                LockService.syncServiceState(this, true)
            }
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }
}
