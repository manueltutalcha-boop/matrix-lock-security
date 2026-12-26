package com.example.matrix_lock

import android.app.PendingIntent
import java.util.concurrent.CopyOnWriteArrayList

data class ShieldedAlert(
    val packageName: String,
    val color: Long,
    val isCall: Boolean,
    val count: Int,
    val timestampMs: Long,
    val shieldNotificationId: Int,
    val originalContentIntent: PendingIntent?
) {
    fun toMap(): Map<String, Any> = mapOf(
        "packageName" to packageName,
        "color" to color,
        "isCall" to isCall,
        "count" to count,
        "timestampMs" to timestampMs
    )
}

object HiddenNotificationRegistry {
    private val alertsByPackage = LinkedHashMap<String, ShieldedAlert>()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    @Synchronized
    fun recordAlert(
        packageName: String,
        color: Long,
        isCall: Boolean,
        shieldNotificationId: Int,
        originalContentIntent: PendingIntent?
    ): ShieldedAlert {
        val existing = alertsByPackage[packageName]
        val nextCount = if (existing != null && !isCall) existing.count + 1 else 1
        val alert = ShieldedAlert(
            packageName = packageName,
            color = color,
            isCall = isCall || (existing?.isCall == true && (System.currentTimeMillis() - existing.timestampMs) < 35_000L),
            count = nextCount,
            timestampMs = System.currentTimeMillis(),
            shieldNotificationId = shieldNotificationId,
            originalContentIntent = originalContentIntent ?: existing?.originalContentIntent
        )
        alertsByPackage.remove(packageName)
        alertsByPackage[packageName] = alert
        notifyListeners()
        return alert
    }

    @Synchronized
    fun consumePendingIntent(packageName: String): PendingIntent? {
        val removed = alertsByPackage.remove(packageName)
        notifyListeners()
        return removed?.originalContentIntent
    }

    @Synchronized
    fun removePackage(packageName: String) {
        if (alertsByPackage.remove(packageName) != null) {
            notifyListeners()
        }
    }

    @Synchronized
    fun getActiveAlerts(): List<Map<String, Any>> {
        return alertsByPackage.values
            .sortedByDescending { it.timestampMs }
            .map { it.toMap() }
    }

    fun addListener(listener: () -> Unit) {
        listeners.add(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    private fun notifyListeners() {
        for (listener in listeners) {
            try {
                listener()
            } catch (_: Exception) {
            }
        }
    }
}
