package com.mindfullock.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.os.Build
import android.os.IBinder
import android.util.DisplayMetrics
import androidx.core.app.NotificationCompat
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import kotlinx.coroutines.*

class AppMonitorService : Service() {

    companion object {
        private const val CHANNEL_ID = "mindfullock_service_v2"
        @Volatile
        var isServiceRunning: Boolean = false
            private set
    }

    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    private var keepAliveVirtualDisplay: VirtualDisplay? = null

    @Synchronized
    private fun ensureKeepAliveVirtualDisplay() {
        try {
            val currentDisplay = keepAliveVirtualDisplay?.display
            if (currentDisplay != null && currentDisplay.isValid) {
                return
            }
            keepAliveVirtualDisplay?.release()
            keepAliveVirtualDisplay = null

            val dm = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return
            val density = resources.displayMetrics.densityDpi.takeIf { it > 0 } ?: DisplayMetrics.DENSITY_DEFAULT
            keepAliveVirtualDisplay = dm.createVirtualDisplay(
                "JedaFocusGuardDisplay",
                1,
                1,
                density,
                null,
                0
            )
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    @Synchronized
    private fun releaseKeepAliveVirtualDisplay() {
        try {
            keepAliveVirtualDisplay?.release()
        } catch (_: Exception) {
        } finally {
            keepAliveVirtualDisplay = null
        }
    }
    
    private val updateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == "UPDATE_BLOCKED_LIST") {
                val extras = intent.getStringExtra("blocked_packages")
                if (extras != null) {
                    BlockRulesManager.updateRules(extras)
                    // Persist to both credential-encrypted and device-protected storage
                    BlockRulesManager.saveBlockedRulesJson(this@AppMonitorService, extras)
                    BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
                }
            }
        }
    }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action
            if (action == Intent.ACTION_SHUTDOWN || action == Intent.ACTION_REBOOT) {
                return
            }
            BlockRulesManager.loadRules(this@AppMonitorService)
            ensureKeepAliveVirtualDisplay()
            BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        isServiceRunning = true
        createNotificationChannel()
        startForegroundServiceWithNotification()
        ensureKeepAliveVirtualDisplay()

        BlockRulesManager.loadRules(this)
        BootReceiver.scheduleWatchdogAlarm(this, 120_000L)

        LocalBroadcastManager.getInstance(this).registerReceiver(
            updateReceiver,
            IntentFilter("UPDATE_BLOCKED_LIST")
        )
        try {
            val screenFilter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
                addAction(Intent.ACTION_SHUTDOWN)
                addAction(Intent.ACTION_REBOOT)
            }
            registerReceiver(screenReceiver, screenFilter)
        } catch (e: Exception) {
            e.printStackTrace()
        }
        
        // Start background app monitor loop and watchdog
        startMonitoringLoop()
        startWatchdog()
    }

    private fun startMonitoringLoop() {
        val overlayManager = OverlayManager.getInstance(this)
        var quotaTrackingApp = ""
        var quotaAccumulatedMs = 0L
        var lastCheckTime = System.currentTimeMillis()

        scope.launch {
            while (isActive) {
                try {
                    OverlayPermissionGuard.tick(this@AppMonitorService)

                    val now = System.currentTimeMillis()
                    val deltaMs = (now - lastCheckTime).coerceAtLeast(0L)
                    lastCheckTime = now

                    val foregroundApp = UsageStatsHelper.getForegroundApp(this@AppMonitorService)

                    if (foregroundApp != null && foregroundApp != this@AppMonitorService.packageName && !LauncherHelper.isSystemUi(foregroundApp)) {
                        if (LauncherHelper.isLauncher(this@AppMonitorService, foregroundApp)) {
                            // User is on home screen launcher: apply grace period so cold-starting blocked apps don't flicker
                            val homeClickedRecently = overlayManager.lastHomeClickTime >= overlayManager.lastOverlayShownTime
                            if (overlayManager.isShowing() && (homeClickedRecently || now - overlayManager.lastOverlayShownTime > 1500L)) {
                                withContext(Dispatchers.Main) {
                                    overlayManager.hideOverlay()
                                }
                            }
                            if (quotaTrackingApp.isNotEmpty() && quotaAccumulatedMs >= 1000L) {
                                val seconds = (quotaAccumulatedMs / 1000L).toInt()
                                BlockRulesManager.incrementQuotaUsage(quotaTrackingApp, seconds, this@AppMonitorService)
                            }
                            quotaTrackingApp = ""
                            quotaAccumulatedMs = 0L
                        } else {
                            // 1. Quota usage tracking (Accumulate and flush every second)
                            if (foregroundApp == quotaTrackingApp) {
                                quotaAccumulatedMs += deltaMs
                                if (quotaAccumulatedMs >= 1000L) {
                                    val seconds = (quotaAccumulatedMs / 1000L).toInt()
                                    BlockRulesManager.incrementQuotaUsage(foregroundApp, seconds, this@AppMonitorService)
                                    quotaAccumulatedMs %= 1000L
                                }
                            } else {
                                if (quotaTrackingApp.isNotEmpty() && quotaAccumulatedMs >= 1000L) {
                                    val seconds = (quotaAccumulatedMs / 1000L).toInt()
                                    BlockRulesManager.incrementQuotaUsage(quotaTrackingApp, seconds, this@AppMonitorService)
                                }
                                quotaTrackingApp = foregroundApp
                                quotaAccumulatedMs = 0L
                            }

                            // 2. Blocking logic (Always active even alongside AccessibilityService for zero-gap reliability)
                            val isBlocked = BlockRulesManager.isAppBlocked(foregroundApp, this@AppMonitorService)
                            if (isBlocked) {
                                if (!overlayManager.isShowing() && !overlayManager.isExitingBlockedApp(foregroundApp)) {
                                    withContext(Dispatchers.Main) {
                                        overlayManager.showOverlay(foregroundApp)
                                    }
                                    val intent = Intent("APP_BLOCKED_EVENT")
                                    intent.putExtra("package_name", foregroundApp)
                                    LocalBroadcastManager.getInstance(this@AppMonitorService).sendBroadcast(intent)
                                }
                            } else {
                                // Only hide if the blocked app is no longer blocked or user switched to an allowed app
                                if (overlayManager.isShowing() && !BlockRulesManager.isAppBlocked(overlayManager.lastBlockedPackageName, this@AppMonitorService)) {
                                    withContext(Dispatchers.Main) {
                                        overlayManager.hideOverlay()
                                    }
                                }
                            }
                        }
                    }
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                delay(300) // Poll every 300ms for snappy detection
            }
        }
    }

    private fun startWatchdog() {
        scope.launch {
            while (isActive) {
                try {
                    ensureKeepAliveVirtualDisplay()
                    val dnsEnabled = BlockRulesManager.isDnsFilterEnabled(this@AppMonitorService)
                    if (dnsEnabled && !DnsFilterService.isRunning) {
                        val dnsIntent = Intent(this@AppMonitorService, DnsFilterService::class.java)
                        startService(dnsIntent)
                    }
                    BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                delay(60000) // Check every 60 seconds (Save battery)
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isServiceRunning = true
        createNotificationChannel()
        startForegroundServiceWithNotification()
        ensureKeepAliveVirtualDisplay()

        intent?.getStringExtra("blocked_packages")?.let {
            BlockRulesManager.updateRules(it)
            BlockRulesManager.saveBlockedRulesJson(this, it)
        } ?: run {
            BlockRulesManager.loadRules(this)
        }
        BootReceiver.scheduleWatchdogAlarm(this, 120_000L)
        return START_STICKY
    }

    private fun startForegroundServiceWithNotification() {
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Jeda aktif \uD83C\uDF3F")
            .setContentText("Menjaga fokusmu di latar belakang")
            .setSmallIcon(android.R.drawable.ic_secure)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setSilent(true)
            .setOngoing(true)
            .build().apply {
                flags = flags or Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR
            }
            
        startForeground(1, notification)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Jeda Proteksi Fokus",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Menjaga penguncian aplikasi tetap berjalan di latar belakang"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun scheduleImmediateRestartIfNeeded() {
        try {
            if (!BlockRulesManager.hasAnyActiveRules(this)) return

            BootReceiver.scheduleWatchdogAlarm(this, 600L)

            val restartServiceIntent = Intent(applicationContext, AppMonitorService::class.java).also {
                it.action = "android.service.quicksettings.action.QS_TILE"
                it.setPackage(packageName)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val restartServicePendingIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                PendingIntent.getForegroundService(applicationContext, 1, restartServiceIntent, flags)
            } else {
                PendingIntent.getService(applicationContext, 1, restartServiceIntent, flags)
            }
            val alarmService = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val triggerAt = System.currentTimeMillis() + 700L
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    val info = AlarmManager.AlarmClockInfo(triggerAt, restartServicePendingIntent)
                    alarmService.setAlarmClock(info, restartServicePendingIntent)
                } else {
                    alarmService.setExact(AlarmManager.RTC_WAKEUP, triggerAt, restartServicePendingIntent)
                }
            } catch (_: Exception) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmService.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, restartServicePendingIntent)
                } else {
                    alarmService.set(AlarmManager.RTC_WAKEUP, triggerAt, restartServicePendingIntent)
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        scheduleImmediateRestartIfNeeded()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isServiceRunning = false
        releaseKeepAliveVirtualDisplay()
        scheduleImmediateRestartIfNeeded()
        super.onDestroy()
        scope.cancel()
        LocalBroadcastManager.getInstance(this).unregisterReceiver(updateReceiver)
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {}
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
