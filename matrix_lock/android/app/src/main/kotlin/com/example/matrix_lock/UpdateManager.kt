package com.example.matrix_lock

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class UpdateCheckResult(
    val available: Boolean,
    val currentVersion: String,
    val currentCode: Long,
    val latestVersion: String,
    val latestComparableCode: Long,
    val releaseNotes: String,
    val downloadUrl: String,
    val htmlUrl: String,
    val assetName: String,
    val assetSize: Long,
    val error: String? = null
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "available" to available,
        "currentVersion" to currentVersion,
        "currentCode" to currentCode,
        "latestVersion" to latestVersion,
        "latestComparableCode" to latestComparableCode,
        "releaseNotes" to releaseNotes,
        "downloadUrl" to downloadUrl,
        "htmlUrl" to htmlUrl,
        "assetName" to assetName,
        "assetSize" to assetSize,
        "error" to error
    )
}

object UpdateManager {
    private const val CONNECT_TIMEOUT_MS = 10_000
    private const val READ_TIMEOUT_MS = 15_000

    fun getInstalledVersion(context: Context): Pair<String, Long> {
        val pm = context.packageManager
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(context.packageName, 0)
        }
        val versionName = info.versionName ?: BuildConfig.VERSION_NAME
        val versionCode = BuildConfig.BASE_VERSION_CODE
        return Pair(versionName, versionCode)
    }

    fun checkForUpdate(context: Context): UpdateCheckResult {
        val config = LockConfigStore.load(context)
        val (currentVersion, currentCode) = getInstalledVersion(context)
        val endpoint =
            "https://api.github.com/repos/${config.githubOwner}/${config.githubRepo}/releases/latest"

        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "MatrixLock-Android/$currentVersion")
            }

            val code = connection.responseCode
            if (code == 404) {
                return UpdateCheckResult(
                    available = false,
                    currentVersion = currentVersion,
                    currentCode = currentCode,
                    latestVersion = currentVersion,
                    latestComparableCode = toComparableVersionScore(currentVersion, currentCode),
                    releaseNotes = "Aún no hay versiones publicadas en GitHub Releases.",
                    downloadUrl = "",
                    htmlUrl = "https://github.com/${config.githubOwner}/${config.githubRepo}/releases",
                    assetName = "",
                    assetSize = 0L
                )
            }
            if (code !in 200..299) {
                return UpdateCheckResult(
                    available = false,
                    currentVersion = currentVersion,
                    currentCode = currentCode,
                    latestVersion = currentVersion,
                    latestComparableCode = 0L,
                    releaseNotes = "",
                    downloadUrl = "",
                    htmlUrl = "",
                    assetName = "",
                    assetSize = 0L,
                    error = "Error del servidor de actualizaciones (HTTP $code)"
                )
            }

            val responseBody = connection.inputStream.bufferedReader().use { it.readText() }
            val json = JSONObject(responseBody)
            val tagName = json.optString("tag_name", "").trim()
            val htmlUrl = json.optString("html_url", "")
            val bodyNotes = json.optString("body", "").trim()

            val (cleanRemoteName, remoteBuildCode) = parseTagVersion(tagName)
            val localScore = toComparableVersionScore(currentVersion, currentCode)
            val remoteScore = toComparableVersionScore(cleanRemoteName, remoteBuildCode)

            val assets = json.optJSONArray("assets")
            val apkAssets = mutableListOf<Triple<String, String, Long>>()
            if (assets != null) {
                for (i in 0 until assets.length()) {
                    val asset = assets.optJSONObject(i) ?: continue
                    val name = asset.optString("name", "")
                    val url = asset.optString("browser_download_url", "")
                    val size = asset.optLong("size", 0L)
                    if (name.endsWith(".apk", ignoreCase = true) && url.isNotBlank()) {
                        apkAssets.add(Triple(name, url, size))
                    }
                }
            }

            val selectedAsset = selectBestApkAsset(apkAssets)
            val isNewer = remoteScore > localScore

            UpdateCheckResult(
                available = isNewer,
                currentVersion = currentVersion,
                currentCode = currentCode,
                latestVersion = if (cleanRemoteName.isNotBlank()) cleanRemoteName else tagName,
                latestComparableCode = remoteScore,
                releaseNotes = bodyNotes.ifBlank { "Mejoras de rendimiento, batería y estabilidad." },
                downloadUrl = selectedAsset?.second ?: "",
                htmlUrl = htmlUrl,
                assetName = selectedAsset?.first ?: "",
                assetSize = selectedAsset?.third ?: 0L
            )
        } catch (e: Exception) {
            UpdateCheckResult(
                available = false,
                currentVersion = currentVersion,
                currentCode = currentCode,
                latestVersion = currentVersion,
                latestComparableCode = 0L,
                releaseNotes = "",
                downloadUrl = "",
                htmlUrl = "",
                assetName = "",
                assetSize = 0L,
                error = e.message ?: "No se pudo verificar actualizaciones"
            )
        } finally {
            connection?.disconnect()
        }
    }

    private fun selectBestApkAsset(
        assets: List<Triple<String, String, Long>>
    ): Triple<String, String, Long>? {
        if (assets.isEmpty()) return null
        for (abi in Build.SUPPORTED_ABIS) {
            val match = assets.firstOrNull { it.first.contains(abi, ignoreCase = true) }
            if (match != null) return match
        }
        return assets.firstOrNull { it.first.contains("universal", ignoreCase = true) }
            ?: assets.firstOrNull()
    }

    private fun parseTagVersion(rawTag: String): Pair<String, Long> {
        val stripped = rawTag.trim().removePrefix("v").removePrefix("V")
        val parts = stripped.split("+", limit = 2)
        val semver = parts[0].trim()
        val build = parts.getOrNull(1)?.toLongOrNull() ?: 0L
        return Pair(semver, build)
    }

    fun toComparableVersionScore(versionName: String, buildCode: Long): Long {
        val clean = versionName.trim().removePrefix("v").removePrefix("V").split("+")[0]
        val nums = clean.split(".").map { it.filter { ch -> ch.isDigit() }.toLongOrNull() ?: 0L }
        val major = nums.getOrElse(0) { 0L }.coerceIn(0L, 999L)
        val minor = nums.getOrElse(1) { 0L }.coerceIn(0L, 999L)
        val patch = nums.getOrElse(2) { 0L }.coerceIn(0L, 999L)
        val build = buildCode.coerceIn(0L, 9999L)
        return major * 10_000_000_000L + minor * 10_000_000L + patch * 10_000L + build
    }

    fun showUpdateNotification(context: Context, result: UpdateCheckResult) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        LockService.ensureNotificationChannels(context)
        val openConfigIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(MainActivity.EXTRA_OPEN_UPDATES, true)
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            LockService.UPDATE_NOTIFICATION_ID,
            openConfigIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val summary = result.releaseNotes.lineSequence().firstOrNull { it.isNotBlank() }
            ?: "Toca para descargar e instalar las últimas mejoras."

        val notification = NotificationCompat.Builder(context, LockService.UPDATES_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Actualización disponible: v${result.latestVersion}")
            .setContentText(summary)
            .setStyle(
                NotificationCompat.BigTextStyle()
                    .bigText("Nueva versión v${result.latestVersion} lista.\n${result.releaseNotes}")
            )
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        val nm = context.getSystemService(NotificationManager::class.java)
        nm?.notify(LockService.UPDATE_NOTIFICATION_ID, notification)
    }

    fun downloadApk(
        context: Context,
        downloadUrl: String,
        onProgress: (Int) -> Unit
    ): File {
        val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
        updatesDir.listFiles()?.forEach { it.delete() }
        val targetFile = File(updatesDir, "matrix_lock_update.apk")

        var connection: HttpURLConnection? = null
        try {
            var currentUrl = downloadUrl
            var redirects = 0
            while (redirects < 5) {
                connection = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    connectTimeout = CONNECT_TIMEOUT_MS
                    readTimeout = 30_000
                    setRequestProperty("User-Agent", "MatrixLock-Android")
                }
                val status = connection.responseCode
                if (status in listOf(301, 302, 303, 307, 308)) {
                    val location = connection.getHeaderField("Location")
                        ?: throw IllegalStateException("Redirección de descarga inválida")
                    connection.disconnect()
                    currentUrl = location
                    redirects++
                } else {
                    break
                }
            }

            val conn = connection ?: throw IllegalStateException("No se pudo conectar al servidor")
            if (conn.responseCode !in 200..299) {
                throw IllegalStateException("Error descargando APK (HTTP ${conn.responseCode})")
            }

            val totalBytes = conn.contentLengthLong
            BufferedInputStream(conn.inputStream).use { input ->
                FileOutputStream(targetFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var downloaded = 0L
                    var lastReported = -1
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        downloaded += read
                        if (totalBytes > 0) {
                            val pct = ((downloaded * 100L) / totalBytes).toInt().coerceIn(0, 100)
                            if (pct != lastReported) {
                                lastReported = pct
                                onProgress(pct)
                            }
                        }
                    }
                }
            }
            if (!targetFile.exists() || targetFile.length() == 0L) {
                throw IllegalStateException("El archivo APK descargado está vacío")
            }
            onProgress(100)
            return targetFile
        } finally {
            connection?.disconnect()
        }
    }

    /** Returns true if installer launched, false if user needs to enable unknown sources first. */
    fun launchApkInstaller(activity: Activity, apkFile: File): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            val permissionIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}")
            )
            activity.startActivity(permissionIntent)
            return false
        }

        val uri = FileProvider.getUriForFile(
            activity,
            "${activity.packageName}.fileprovider",
            apkFile
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(installIntent)
        return true
    }
}
