package com.example.matrix_lock

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.os.Build
import java.io.ByteArrayOutputStream

object InstalledAppsHelper {
    fun listLaunchableApps(context: Context): List<Map<String, Any?>> {
        val pm = context.packageManager
        val config = LockConfigStore.load(context)
        val lockedSet = config.lockedApps.toSet()

        val launcherIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(launcherIntent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, 0)
        }

        val seenPackages = HashSet<String>()
        val results = mutableListOf<Map<String, Any?>>()

        for (info in resolved) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == context.packageName || !seenPackages.add(pkg)) continue

            val appName = try {
                info.loadLabel(pm)?.toString()?.trim().takeIf { !it.isNullOrBlank() } ?: pkg
            } catch (_: Exception) {
                pkg
            }

            val iconBytes = try {
                drawableToPngBytes(info.loadIcon(pm))
            } catch (_: Exception) {
                null
            }

            val defaultColor = AppColorRegistry.defaultColorFor(pkg)
            val resolvedColor = AppColorRegistry.resolveColor(pkg, config.appColors)

            results.add(
                mapOf(
                    "packageName" to pkg,
                    "appName" to appName,
                    "locked" to (pkg in lockedSet),
                    "defaultColor" to defaultColor,
                    "color" to resolvedColor,
                    "iconBytes" to iconBytes
                )
            )
        }

        return results.sortedWith(
            compareByDescending<Map<String, Any?>> { it["locked"] == true }
                .thenBy { (it["appName"] as? String)?.lowercase() ?: "" }
        )
    }

    fun getAppLabel(context: Context, packageName: String): String {
        return try {
            val pm = context.packageManager
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(packageName, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(packageName, 0)
            }
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: Exception) {
            packageName
        }
    }

    private fun drawableToPngBytes(drawable: Drawable): ByteArray {
        val size = 64
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 85, out)
        bitmap.recycle()
        return out.toByteArray()
    }
}
