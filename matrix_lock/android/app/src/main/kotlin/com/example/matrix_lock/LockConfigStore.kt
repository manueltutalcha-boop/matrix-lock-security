package com.example.matrix_lock

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray

data class LockConfig(
    val serviceEnabled: Boolean = true,
    val triggerOnScreenOn: Boolean = true,
    val triggerOnPowerConnected: Boolean = true,
    val allowEmergencyCornerBackup: Boolean = true,
    val backgroundMode: String = MODE_MATRIX,
    val matrixColor: Long = 0xFF00FF41L,
    val targetFps: Int = 24,
    val matrixDensity: Double = 0.75,
    val lockBrightness: Double = 0.12,
    val wallpaperPath: String = "",
    val wallpaperDim: Double = 0.45,
    val unlockMethod: String = UNLOCK_VOLUME,
    val volumePattern: List<String> = DEFAULT_VOLUME_PATTERN,
    val touchPattern: List<Int> = DEFAULT_TOUCH_PATTERN,
    val patternHidden: Boolean = false,
    val longPressSector: String = SECTOR_TOP_RIGHT,
    val longPressDurationMs: Int = 1500,
    val longPressHidden: Boolean = true,
    val pinCode: String = "1234",
    val protectConfig: Boolean = false,
    val configGuardType: String = GUARD_PIN,
    val configPin: String = "1234",
    val configPattern: List<Int> = DEFAULT_TOUCH_PATTERN,
    val autoUpdateCheckEnabled: Boolean = true,
    val githubOwner: String = DEFAULT_GITHUB_OWNER,
    val githubRepo: String = DEFAULT_GITHUB_REPO,
    val lastNotifiedVersionCode: Long = 0L
) {
    companion object {
        const val MODE_BLACK = "black"
        const val MODE_MATRIX = "matrix"
        const val MODE_IMAGE = "image"

        const val UNLOCK_VOLUME = "volume"
        const val UNLOCK_PATTERN = "pattern"
        const val UNLOCK_LONG_PRESS = "long_press"
        const val UNLOCK_PIN = "pin"

        const val SECTOR_TOP_RIGHT = "top_right"
        const val SECTOR_TOP_LEFT = "top_left"
        const val SECTOR_BOTTOM_RIGHT = "bottom_right"
        const val SECTOR_BOTTOM_LEFT = "bottom_left"
        const val SECTOR_CENTER = "center"

        const val GUARD_PIN = "pin"
        const val GUARD_PATTERN = "pattern"

        const val DEFAULT_GITHUB_OWNER = "manueltutalcha-boop"
        const val DEFAULT_GITHUB_REPO = "matrix-lock-security"

        val DEFAULT_VOLUME_PATTERN = listOf("UP", "UP", "DOWN", "DOWN", "DOWN")
        val DEFAULT_TOUCH_PATTERN = listOf(0, 1, 2, 5, 8)
    }

    fun toMap(): Map<String, Any> = mapOf(
        "serviceEnabled" to serviceEnabled,
        "triggerOnScreenOn" to triggerOnScreenOn,
        "triggerOnPowerConnected" to triggerOnPowerConnected,
        "allowEmergencyCornerBackup" to allowEmergencyCornerBackup,
        "backgroundMode" to backgroundMode,
        "matrixColor" to matrixColor,
        "targetFps" to targetFps,
        "matrixDensity" to matrixDensity,
        "lockBrightness" to lockBrightness,
        "wallpaperPath" to wallpaperPath,
        "wallpaperDim" to wallpaperDim,
        "unlockMethod" to unlockMethod,
        "volumePattern" to volumePattern,
        "touchPattern" to touchPattern,
        "patternHidden" to patternHidden,
        "longPressSector" to longPressSector,
        "longPressDurationMs" to longPressDurationMs,
        "longPressHidden" to longPressHidden,
        "pinCode" to pinCode,
        "protectConfig" to protectConfig,
        "configGuardType" to configGuardType,
        "configPin" to configPin,
        "configPattern" to configPattern,
        "autoUpdateCheckEnabled" to autoUpdateCheckEnabled,
        "githubOwner" to githubOwner,
        "githubRepo" to githubRepo,
        "lastNotifiedVersionCode" to lastNotifiedVersionCode
    )
}

object LockConfigStore {
    private const val PREFS_NAME = "matrix_lock_config_prefs"

    private const val KEY_SERVICE_ENABLED = "service_enabled"
    private const val KEY_TRIGGER_SCREEN_ON = "trigger_screen_on"
    private const val KEY_TRIGGER_POWER = "trigger_power"
    private const val KEY_EMERGENCY_CORNER = "emergency_corner"
    private const val KEY_BG_MODE = "bg_mode"
    private const val KEY_MATRIX_COLOR = "matrix_color"
    private const val KEY_TARGET_FPS = "target_fps"
    private const val KEY_MATRIX_DENSITY = "matrix_density"
    private const val KEY_LOCK_BRIGHTNESS = "lock_brightness"
    private const val KEY_WALLPAPER_PATH = "wallpaper_path"
    private const val KEY_WALLPAPER_DIM = "wallpaper_dim"
    private const val KEY_UNLOCK_METHOD = "unlock_method"
    private const val KEY_VOLUME_PATTERN = "volume_pattern"
    private const val KEY_TOUCH_PATTERN = "touch_pattern"
    private const val KEY_PATTERN_HIDDEN = "pattern_hidden"
    private const val KEY_LONG_PRESS_SECTOR = "long_press_sector"
    private const val KEY_LONG_PRESS_DURATION_MS = "long_press_duration_ms"
    private const val KEY_LONG_PRESS_HIDDEN = "long_press_hidden"
    private const val KEY_PIN_CODE = "pin_code"
    private const val KEY_PROTECT_CONFIG = "protect_config"
    private const val KEY_CONFIG_GUARD_TYPE = "config_guard_type"
    private const val KEY_CONFIG_PIN = "config_pin"
    private const val KEY_CONFIG_PATTERN = "config_pattern"
    private const val KEY_AUTO_UPDATE_CHECK = "auto_update_check"
    private const val KEY_GITHUB_OWNER = "github_owner"
    private const val KEY_GITHUB_REPO = "github_repo"
    private const val KEY_LAST_NOTIFIED_VERSION = "last_notified_version_code"

    private fun prefs(context: Context): SharedPreferences {
        return context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    fun load(context: Context): LockConfig {
        val p = prefs(context)
        return LockConfig(
            serviceEnabled = p.getBoolean(KEY_SERVICE_ENABLED, true),
            triggerOnScreenOn = p.getBoolean(KEY_TRIGGER_SCREEN_ON, true),
            triggerOnPowerConnected = p.getBoolean(KEY_TRIGGER_POWER, true),
            allowEmergencyCornerBackup = p.getBoolean(KEY_EMERGENCY_CORNER, true),
            backgroundMode = p.getString(KEY_BG_MODE, LockConfig.MODE_MATRIX) ?: LockConfig.MODE_MATRIX,
            matrixColor = p.getLong(KEY_MATRIX_COLOR, 0xFF00FF41L),
            targetFps = p.getInt(KEY_TARGET_FPS, 24).coerceIn(10, 60),
            matrixDensity = p.getFloat(KEY_MATRIX_DENSITY, 0.75f).toDouble().coerceIn(0.3, 1.0),
            lockBrightness = p.getFloat(KEY_LOCK_BRIGHTNESS, 0.12f).toDouble(),
            wallpaperPath = p.getString(KEY_WALLPAPER_PATH, "") ?: "",
            wallpaperDim = p.getFloat(KEY_WALLPAPER_DIM, 0.45f).toDouble().coerceIn(0.0, 0.9),
            unlockMethod = p.getString(KEY_UNLOCK_METHOD, LockConfig.UNLOCK_VOLUME) ?: LockConfig.UNLOCK_VOLUME,
            volumePattern = readStringList(p.getString(KEY_VOLUME_PATTERN, null), LockConfig.DEFAULT_VOLUME_PATTERN),
            touchPattern = readIntList(p.getString(KEY_TOUCH_PATTERN, null), LockConfig.DEFAULT_TOUCH_PATTERN),
            patternHidden = p.getBoolean(KEY_PATTERN_HIDDEN, false),
            longPressSector = p.getString(KEY_LONG_PRESS_SECTOR, LockConfig.SECTOR_TOP_RIGHT) ?: LockConfig.SECTOR_TOP_RIGHT,
            longPressDurationMs = p.getInt(KEY_LONG_PRESS_DURATION_MS, 1500).coerceIn(500, 10000),
            longPressHidden = p.getBoolean(KEY_LONG_PRESS_HIDDEN, true),
            pinCode = p.getString(KEY_PIN_CODE, "1234") ?: "1234",
            protectConfig = p.getBoolean(KEY_PROTECT_CONFIG, false),
            configGuardType = p.getString(KEY_CONFIG_GUARD_TYPE, LockConfig.GUARD_PIN) ?: LockConfig.GUARD_PIN,
            configPin = p.getString(KEY_CONFIG_PIN, "1234") ?: "1234",
            configPattern = readIntList(p.getString(KEY_CONFIG_PATTERN, null), LockConfig.DEFAULT_TOUCH_PATTERN),
            autoUpdateCheckEnabled = p.getBoolean(KEY_AUTO_UPDATE_CHECK, true),
            githubOwner = p.getString(KEY_GITHUB_OWNER, LockConfig.DEFAULT_GITHUB_OWNER)
                ?.takeIf { it.isNotBlank() } ?: LockConfig.DEFAULT_GITHUB_OWNER,
            githubRepo = p.getString(KEY_GITHUB_REPO, LockConfig.DEFAULT_GITHUB_REPO)
                ?.takeIf { it.isNotBlank() } ?: LockConfig.DEFAULT_GITHUB_REPO,
            lastNotifiedVersionCode = p.getLong(KEY_LAST_NOTIFIED_VERSION, 0L)
        )
    }

    fun saveFromMap(context: Context, map: Map<*, *>): LockConfig {
        val current = load(context)
        val editor = prefs(context).edit()

        (map["serviceEnabled"] as? Boolean)?.let { editor.putBoolean(KEY_SERVICE_ENABLED, it) }
        (map["triggerOnScreenOn"] as? Boolean)?.let { editor.putBoolean(KEY_TRIGGER_SCREEN_ON, it) }
        (map["triggerOnPowerConnected"] as? Boolean)?.let { editor.putBoolean(KEY_TRIGGER_POWER, it) }
        (map["allowEmergencyCornerBackup"] as? Boolean)?.let { editor.putBoolean(KEY_EMERGENCY_CORNER, it) }
        (map["backgroundMode"] as? String)?.let { editor.putString(KEY_BG_MODE, it) }
        (map["matrixColor"] as? Number)?.let { editor.putLong(KEY_MATRIX_COLOR, it.toLong()) }
        (map["targetFps"] as? Number)?.let { editor.putInt(KEY_TARGET_FPS, it.toInt().coerceIn(10, 60)) }
        (map["matrixDensity"] as? Number)?.let { editor.putFloat(KEY_MATRIX_DENSITY, it.toFloat().coerceIn(0.3f, 1.0f)) }
        (map["lockBrightness"] as? Number)?.let { editor.putFloat(KEY_LOCK_BRIGHTNESS, it.toFloat()) }
        (map["wallpaperPath"] as? String)?.let { editor.putString(KEY_WALLPAPER_PATH, it) }
        (map["wallpaperDim"] as? Number)?.let { editor.putFloat(KEY_WALLPAPER_DIM, it.toFloat().coerceIn(0.0f, 0.9f)) }
        (map["unlockMethod"] as? String)?.let { editor.putString(KEY_UNLOCK_METHOD, it) }
        (map["volumePattern"] as? List<*>)?.let { raw ->
            val list = raw.mapNotNull { it as? String }.filter { it == "UP" || it == "DOWN" }
            if (list.isNotEmpty()) {
                editor.putString(KEY_VOLUME_PATTERN, JSONArray(list).toString())
            }
        }
        (map["touchPattern"] as? List<*>)?.let { raw ->
            val list = raw.mapNotNull { (it as? Number)?.toInt() }.filter { it in 0..8 }
            if (list.size >= 4) {
                editor.putString(KEY_TOUCH_PATTERN, JSONArray(list).toString())
            }
        }
        (map["patternHidden"] as? Boolean)?.let { editor.putBoolean(KEY_PATTERN_HIDDEN, it) }
        (map["longPressSector"] as? String)?.let { editor.putString(KEY_LONG_PRESS_SECTOR, it) }
        (map["longPressDurationMs"] as? Number)?.let { editor.putInt(KEY_LONG_PRESS_DURATION_MS, it.toInt().coerceIn(500, 10000)) }
        (map["longPressHidden"] as? Boolean)?.let { editor.putBoolean(KEY_LONG_PRESS_HIDDEN, it) }
        (map["pinCode"] as? String)?.let { pin ->
            if (pin.length in 4..8 && pin.all { it.isDigit() }) {
                editor.putString(KEY_PIN_CODE, pin)
            }
        }
        (map["protectConfig"] as? Boolean)?.let { editor.putBoolean(KEY_PROTECT_CONFIG, it) }
        (map["configGuardType"] as? String)?.let { editor.putString(KEY_CONFIG_GUARD_TYPE, it) }
        (map["configPin"] as? String)?.let { pin ->
            if (pin.length in 4..8 && pin.all { it.isDigit() }) {
                editor.putString(KEY_CONFIG_PIN, pin)
            }
        }
        (map["configPattern"] as? List<*>)?.let { raw ->
            val list = raw.mapNotNull { (it as? Number)?.toInt() }.filter { it in 0..8 }
            if (list.size >= 4) {
                editor.putString(KEY_CONFIG_PATTERN, JSONArray(list).toString())
            }
        }
        (map["autoUpdateCheckEnabled"] as? Boolean)?.let { editor.putBoolean(KEY_AUTO_UPDATE_CHECK, it) }
        (map["githubOwner"] as? String)?.let { if (it.isNotBlank()) editor.putString(KEY_GITHUB_OWNER, it.trim()) }
        (map["githubRepo"] as? String)?.let { if (it.isNotBlank()) editor.putString(KEY_GITHUB_REPO, it.trim()) }

        editor.apply()
        return load(context).also {
            if (it == current) return it
        }
    }

    fun setWallpaperPath(context: Context, path: String) {
        prefs(context).edit().putString(KEY_WALLPAPER_PATH, path).apply()
    }

    fun setLastNotifiedVersionCode(context: Context, versionCode: Long) {
        prefs(context).edit().putLong(KEY_LAST_NOTIFIED_VERSION, versionCode).apply()
    }

    private fun readStringList(json: String?, fallback: List<String>): List<String> {
        if (json.isNullOrBlank()) return fallback
        return try {
            val array = JSONArray(json)
            val result = mutableListOf<String>()
            for (i in 0 until array.length()) {
                val item = array.optString(i)
                if (item == "UP" || item == "DOWN") result.add(item)
            }
            if (result.isEmpty()) fallback else result
        } catch (_: Exception) {
            fallback
        }
    }

    private fun readIntList(json: String?, fallback: List<Int>): List<Int> {
        if (json.isNullOrBlank()) return fallback
        return try {
            val array = JSONArray(json)
            val result = mutableListOf<Int>()
            for (i in 0 until array.length()) {
                val item = array.optInt(i, -1)
                if (item in 0..8) result.add(item)
            }
            if (result.size < 4) fallback else result
        } catch (_: Exception) {
            fallback
        }
    }
}
