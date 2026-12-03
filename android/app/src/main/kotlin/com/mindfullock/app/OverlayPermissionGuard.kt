package com.mindfullock.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat

/**
 * Guard that monitors "Display over other apps" (SYSTEM_ALERT_WINDOW) permission.
 * If user turns off this permission while active rules exist, Jeda sends continuous,
 * high-priority notifications (similar to rapid WhatsApp messages) to nag the user.
 * Once the user re-enables the permission, the nag notifications are cleared and
 * a warm, positive appreciation notification is sent.
 */
object OverlayPermissionGuard {
    private const val CHANNEL_ID_NAG = "jeda_overlay_nag_v2"
    private const val CHANNEL_ID_POSITIVE = "jeda_overlay_positive_v2"

    private const val NAG_NOTIFICATION_BASE_ID = 8810
    private const val POSITIVE_NOTIFICATION_ID = 8899

    @Volatile
    private var isNaggingActive: Boolean = false

    fun isCurrentlyNagging(): Boolean = isNaggingActive

    @Volatile
    private var lastNagTimestamp: Long = 0L

    @Volatile
    private var nagMessageIndex: Int = 0

    private val nagMessages = listOf(
        Pair(
            "🚨 Jeda: Izin Overlay Dimatikan!",
            "Izin 'Tampilkan di Atas Aplikasi Lain' baru saja dimatikan! Ketuk di sini untuk menyalakan sekarang."
        ),
        Pair(
            "⚠️ Hei! Jangan coba curang!",
            "Aplikasi yang kamu kunci tidak bisa dilindungi tanpa izin ini. Yuk, nyalakan kembali sekarang!"
        ),
        Pair(
            "📱 Perlindungan Terhenti!",
            "Jeda butuh izin overlay untuk mengunci aplikasi. Ketuk untuk membuka Pengaturan segera."
        ),
        Pair(
            "🔔 Pengingat Komitmen Fokus!",
            "Ingat target fokusmu hari ini. Aktifkan kembali izin 'Tampilkan di Atas Aplikasi Lain' sekarang!"
        ),
        Pair(
            "⚡ Segera Nyalakan Izin!",
            "Ketuk notifikasi ini untuk langsung menuju menu perizinan Jeda dan menyalakannya kembali."
        )
    )

    fun hasOverlayPermission(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(context)
        } else {
            true
        }
    }

    private fun createNotificationChannels(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            // 1. Nag Channel (WhatsApp-like urgency: high importance, vibration, heads-up)
            val nagChannel = NotificationChannel(
                CHANNEL_ID_NAG,
                "Peringatan Izin Overlay",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifikasi mendesak saat izin Tampilkan di Atas Aplikasi Lain dimatikan"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 250, 150, 250)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(nagChannel)

            // 2. Positive Channel (Appreciation)
            val positiveChannel = NotificationChannel(
                CHANNEL_ID_POSITIVE,
                "Apresiasi Kepatuhan Fokus",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifikasi positif saat izin overlay berhasil diaktifkan kembali"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 150, 100, 150)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(positiveChannel)
        }
    }

    fun tick(context: Context) {
        val appCtx = context.applicationContext ?: context
        // Use in-memory cached rules to avoid SharedPreferences I/O every tick
        if (!BlockRulesManager.hasCachedRules()) {
            if (isNaggingActive) {
                clearNagNotifications(appCtx)
                isNaggingActive = false
            }
            return
        }

        val hasPermission = hasOverlayPermission(appCtx)
        val now = System.currentTimeMillis()

        if (!hasPermission) {
            // Permission is OFF!
            isNaggingActive = true
            // Nag every 3.5 seconds like incoming chat messages
            if (now - lastNagTimestamp >= 3500L) {
                lastNagTimestamp = now
                sendNagNotification(appCtx)
            }
        } else {
            // Permission is ON!
            if (isNaggingActive) {
                // Transition: user just turned the permission back ON!
                isNaggingActive = false
                clearNagNotifications(appCtx)
                sendPositiveNotification(appCtx)
            }
        }
    }

    private fun sendNagNotification(context: Context) {
        try {
            createNotificationChannels(context)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            val (title, body) = nagMessages[nagMessageIndex % nagMessages.size]
            val notifId = NAG_NOTIFICATION_BASE_ID + (nagMessageIndex % 3)
            nagMessageIndex++

            val settingsIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:${context.packageName}")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                }
            } else {
                Intent(Settings.ACTION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            }

            val pendingIntent = PendingIntent.getActivity(
                context,
                notifId,
                settingsIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            )

            val builder = NotificationCompat.Builder(context, CHANNEL_ID_NAG)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setVibrate(longArrayOf(0, 250, 150, 250))
                .setOnlyAlertOnce(false)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)

            nm.notify(notifId, builder.build())
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    fun clearNagNotifications(context: Context) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            for (i in 0..4) {
                nm.cancel(NAG_NOTIFICATION_BASE_ID + i)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    fun sendPositiveNotification(context: Context) {
        try {
            createNotificationChannels(context)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }

            val pendingIntent = if (launchIntent != null) {
                PendingIntent.getActivity(
                    context,
                    POSITIVE_NOTIFICATION_ID,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                )
            } else null

            val title = "Izin Berhasil Dinyalakan Kembali! 🌟"
            val body = "Terima kasih telah berkomitmen dan menjaga integritas fokusmu! Perlindungan aplikasi Jeda kembali aktif sepenuhnya. Tetap semangat! 🌱💪"

            val builder = NotificationCompat.Builder(context, CHANNEL_ID_POSITIVE)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_STATUS)
                .setVibrate(longArrayOf(0, 150, 100, 150))
                .setAutoCancel(true)

            if (pendingIntent != null) {
                builder.setContentIntent(pendingIntent)
            }

            nm.notify(POSITIVE_NOTIFICATION_ID, builder.build())
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
}
