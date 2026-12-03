package com.mindfullock.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Local-only tampering detector for Level 1 permissions (Overlay, Usage Access, Notifications)
 * and unexpected AppMonitorService termination.
 *
 * Delegates overlay nag notifications to OverlayPermissionGuard and adds local alerts
 * for Usage Access revocation and unexpected service stops, plus a no-op hook for
 * future Trusted Person integration.
 */
object TamperingGuard {
    private const val CHANNEL_ID = "jeda_tampering_local_v1"
    private const val USAGE_ALERT_NOTIFICATION_ID = 8901
    private const val SERVICE_STOP_NOTIFICATION_ID = 8902
    private const val ALERT_COOLDOWN_MS = 60_000L
    private const val CHECK_INTERVAL_MS = 30_000L

    @Volatile
    var alertHook: TamperingAlertHook = NoOpTamperingAlertHook

    @Volatile
    private var lastCheckElapsedMs = 0L

    @Volatile
    private var lastUsageAlertTime = 0L

    @Volatile
    private var lastNotificationRevokedDispatchTime = 0L

    @Volatile
    private var wasUsageRevoked = false

    fun tick(context: Context, isScreenOn: Boolean = true) {
        if (!isScreenOn) return
        if (!BlockRulesManager.hasCachedRules()) return

        val nowElapsed = SystemClock.elapsedRealtime()
        val overlayNagActive = OverlayPermissionGuard.isCurrentlyNagging()
        if (!overlayNagActive && lastCheckElapsedMs > 0L && (nowElapsed - lastCheckElapsedMs) < CHECK_INTERVAL_MS) {
            return
        }
        lastCheckElapsedMs = nowElapsed
        val now = System.currentTimeMillis()

        // 1. Overlay permission check (existing guard + hook dispatch)
        if (!OverlayManager.getInstance(context).isPermissionGranted()) {
            OverlayPermissionGuard.tick(context)
            alertHook.onTamperingDetected(TamperingEventType.OVERLAY_REVOKED, now)
        } else {
            OverlayPermissionGuard.tick(context)
        }

        // 2. Usage Access permission check
        val hasUsage = UsageStatsHelper.isPermissionGranted(context)
        if (!hasUsage) {
            wasUsageRevoked = true
            if (now - lastUsageAlertTime >= ALERT_COOLDOWN_MS) {
                lastUsageAlertTime = now
                showLocalAlert(
                    context = context,
                    notificationId = USAGE_ALERT_NOTIFICATION_ID,
                    title = "Jeda: Akses Penggunaan Dimatikan",
                    body = "Izin Akses Penggunaan dicabut saat sesi fokus aktif. Ketuk untuk mengaktifkan kembali agar penguncian tetap berjalan.",
                    targetIntent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                )
                alertHook.onTamperingDetected(TamperingEventType.USAGE_ACCESS_REVOKED, now)
            }
        } else if (wasUsageRevoked) {
            wasUsageRevoked = false
            cancelAlert(context, USAGE_ALERT_NOTIFICATION_ID)
        }

        // 3. Notifications permission check (hook only, since OS blocks displaying notifications when revoked)
        val hasNotifications = NotificationManagerCompat.from(context).areNotificationsEnabled()
        if (!hasNotifications && now - lastNotificationRevokedDispatchTime >= ALERT_COOLDOWN_MS) {
            lastNotificationRevokedDispatchTime = now
            alertHook.onTamperingDetected(TamperingEventType.NOTIFICATIONS_REVOKED, now)
        }
    }

    fun onUnexpectedServiceStop(context: Context) {
        if (!BlockRulesManager.hasCachedRules()) return
        val now = System.currentTimeMillis()
        showLocalAlert(
            context = context,
            notificationId = SERVICE_STOP_NOTIFICATION_ID,
            title = "Layanan Pemantau Jeda Terhenti",
            body = "Sistem menghentikan pemantau fokus di latar belakang. Ketuk untuk membuka Jeda atau periksa panduan autostart.",
            targetIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(Settings.ACTION_SETTINGS)
        )
        alertHook.onTamperingDetected(TamperingEventType.SERVICE_STOPPED_UNEXPECTEDLY, now)
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Peringatan Izin & Proteksi Jeda",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Peringatan lokal jika izin inti dicabut atau pemantau terhenti"
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun showLocalAlert(
        context: Context,
        notificationId: Int,
        title: String,
        body: String,
        targetIntent: Intent
    ) {
        try {
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
            ensureChannel(context)

            targetIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pendingIntent = PendingIntent.getActivity(context, notificationId, targetIntent, flags)

            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)
                .build()

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.notify(notificationId, notification)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun cancelAlert(context: Context, notificationId: Int) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(notificationId)
        } catch (_: Exception) {}
    }
}
