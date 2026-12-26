package com.example.matrix_lock

import kotlin.math.abs

object AppColorRegistry {
    private val KNOWN_APP_COLORS: Map<String, Long> = mapOf(
        // WhatsApp / WhatsApp Business -> Verde
        "com.whatsapp" to 0xFF25D366L,
        "com.whatsapp.w4b" to 0xFF25D366L,
        // Instagram -> Rosado
        "com.instagram.android" to 0xFFE1306CL,
        "com.instagram.lite" to 0xFFE1306CL,
        // Facebook & Messenger -> Azul
        "com.facebook.katana" to 0xFF1877F2L,
        "com.facebook.lite" to 0xFF1877F2L,
        "com.facebook.orca" to 0xFF0084FFL,
        "com.facebook.mlite" to 0xFF0084FFL,
        // Telegram -> Celeste
        "org.telegram.messenger" to 0xFF26A5E4L,
        "org.telegram.messenger.web" to 0xFF26A5E4L,
        "org.thunderdog.challegram" to 0xFF26A5E4L,
        // TikTok -> Cian / Fucsia
        "com.zhiliaoapp.musically" to 0xFF00F2EAL,
        "com.ss.android.ugc.trill" to 0xFF00F2EAL,
        // Gmail / Correo -> Rojo
        "com.google.android.gm" to 0xFFEA4335L,
        "com.microsoft.office.outlook" to 0xFF0078D4L,
        // X / Twitter -> Azul cielo
        "com.twitter.android" to 0xFF1DA1F2L,
        // Snapchat -> Amarillo
        "com.snapchat.android" to 0xFFFFFC00L,
        // YouTube -> Rojo
        "com.google.android.youtube" to 0xFFFF0000L,
        // Discord -> Índigo
        "com.discord" to 0xFF5865F2L,
        // Signal -> Azul Signal
        "org.thoughtcrime.securesms" to 0xFF3A76F0L,
        // Spotify -> Verde Spotify
        "com.spotify.music" to 0xFF1DB954L,
        // Google Messages / SMS -> Azul mensajes
        "com.google.android.apps.messaging" to 0xFF1A73E8L,
        "com.samsung.android.messaging" to 0xFF1A73E8L,
        "com.android.mms" to 0xFF1A73E8L,
        // Bancos / pagos frecuentes en Colombia
        "com.nequi.MobileApp" to 0xFFDA0081L,
        "com.davivienda.daviplataapp" to 0xFFED1C24L,
        "co.com.bancolombia.personas.superapp" to 0xFFFDDA24L,
        "com.mercadopago.wallet" to 0xFF009EE3L,
        "com.nu.production" to 0xFF820AD1L
    )

    private val FALLBACK_PALETTE: List<Long> = listOf(
        0xFF00FF41L, // Matrix Green
        0xFFFF4081L, // Pink
        0xFF29B6F6L, // Light Blue
        0xFFFFB300L, // Amber
        0xFFAB47BCL, // Purple
        0xFF26C6DAL, // Cyan
        0xFFFF7043L, // Coral Orange
        0xFF66BB6AL  // Leaf Green
    )

    fun defaultColorFor(packageName: String): Long {
        KNOWN_APP_COLORS[packageName]?.let { return it }
        val lower = packageName.lowercase()
        return when {
            lower.contains("whatsapp") -> 0xFF25D366L
            lower.contains("instagram") -> 0xFFE1306CL
            lower.contains("telegram") -> 0xFF26A5E4L
            lower.contains("messenger") -> 0xFF0084FFL
            lower.contains("facebook") -> 0xFF1877F2L
            lower.contains("tiktok") || lower.contains("musically") -> 0xFF00F2EAL
            lower.contains("gmail") || lower.contains("mail") -> 0xFFEA4335L
            else -> FALLBACK_PALETTE[abs(packageName.hashCode()) % FALLBACK_PALETTE.size]
        }
    }

    fun resolveColor(packageName: String, customOverrides: Map<String, Long>): Long {
        return customOverrides[packageName] ?: defaultColorFor(packageName)
    }
}
