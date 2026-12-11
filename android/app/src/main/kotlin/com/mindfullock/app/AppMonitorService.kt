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
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import com.mindfullock.app.detector.DetectorSelector
import kotlinx.coroutines.*

/**
 * Core foreground service responsible for app-blocking enforcement, scheduled lock
 * evaluation, daily quota tracking, and detector orchestration (UsageStats / Accessibility).
 */
class AppMonitorService : Service() {

    companion object {
        private const val CHANNEL_ID = "mindfullock_service_v2"
        private const val QUOTA_TICK_INTERVAL_MS = 1000L

        @Volatile
        var isServiceRunning: Boolean = false
            private set
    }

    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    private lateinit var detectorSelector: DetectorSelector
    private val sessionReminderTracker = SessionReminderTracker()

    @Volatile
    private var currentForegroundPackage: String = ""

    @Volatile
    private var lastOverlayTriggerTime: Long = 0L

    private val updateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                "UPDATE_BLOCKED_LIST" -> {
                    val extras = intent.getStringExtra("blocked_packages")
                    if (extras != null) {
                        BlockRulesManager.updateRules(extras)
                        BlockRulesManager.saveBlockedRulesJson(this@AppMonitorService, extras)
                        detectorSelector.refreshActiveDetector()
                        refreshAccessibilityScope()
                        BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
                    }
                }
                JedaAccessibilityService.ACTION_ACCESSIBILITY_STATE_CHANGED -> {
                    detectorSelector.refreshActiveDetector()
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
            if (action == Intent.ACTION_SCREEN_OFF) {
                currentForegroundPackage = ""
                BlockRulesManager.flushPendingQuotaUsage(this@AppMonitorService)
                return
            }
            BlockRulesManager.loadRules(this@AppMonitorService)
            detectorSelector.refreshActiveDetector()
            BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        isServiceRunning = true
        createNotificationChannel()
        startForegroundServiceWithNotification()

        BlockRulesManager.loadRules(this)
        ResilienceTracker.recordAliveIfDue(this, force = true)
        detectorSelector = DetectorSelector(this)
        BootReceiver.scheduleWatchdogAlarm(this, 120_000L)

        val localFilter = IntentFilter().apply {
            addAction("UPDATE_BLOCKED_LIST")
            addAction(JedaAccessibilityService.ACTION_ACCESSIBILITY_STATE_CHANGED)
        }
        LocalBroadcastManager.getInstance(this).registerReceiver(updateReceiver, localFilter)

        try {
            val screenFilter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
                addAction(Intent.ACTION_SHUTDOWN)
                addAction(Intent.ACTION_REBOOT)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(screenReceiver, screenFilter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(screenReceiver, screenFilter)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        detectorSelector.start { pkg ->
            handleForegroundPackage(pkg)
        }
        startQuotaAndPermissionLoop()
        startWatchdog()
    }

    private fun handleForegroundPackage(foregroundApp: String) {
        if (foregroundApp.isEmpty() || foregroundApp == packageName || LauncherHelper.isSystemUi(foregroundApp)) {
            return
        }

        val overlayManager = OverlayManager.getInstance(this)
        val now = System.currentTimeMillis()

        if (LauncherHelper.isLauncher(this, foregroundApp)) {
            currentForegroundPackage = ""
            val homeClickedRecently = overlayManager.lastHomeClickTime >= overlayManager.lastOverlayShownTime
            if (overlayManager.isShowing() && (homeClickedRecently || now - overlayManager.lastOverlayShownTime > 1500L)) {
                overlayManager.hideOverlay()
            }
            return
        }

        currentForegroundPackage = foregroundApp

        // Dismiss soft session reminder if user switched away from the reminded app
        if (overlayManager.isReminderShowing() && overlayManager.reminderPackageName != foregroundApp) {
            overlayManager.hideReminderOverlay()
        }

        // Evaluate cached rules (direct, scheduled, quota) + dynamic strict mode guard
        val evalStartMs = SystemClock.elapsedRealtime()
        val isBlocked = BlockRulesManager.isAppBlocked(foregroundApp, this) ||
            StrictModeGuard.shouldBlockSystemPackage(this, foregroundApp)
        if (isBlocked) {
            val alreadyShowingForPkg = overlayManager.isShowing() && overlayManager.lastBlockedPackageName == foregroundApp
            val debounced = (now - lastOverlayTriggerTime) < 300L && overlayManager.lastBlockedPackageName == foregroundApp
            if (!alreadyShowingForPkg && !debounced && !overlayManager.isExitingBlockedApp(foregroundApp)) {
                lastOverlayTriggerTime = now
                if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                    val detectorName = if (detectorSelector.isUsingAccessibility()) "Accessibility" else "UsageStats"
                    val evalMs = SystemClock.elapsedRealtime() - evalStartMs
                    Log.d("JedaLatency", "detected pkg=$foregroundApp detector=$detectorName evalMs=$evalMs ts=$now")
                }
                overlayManager.showOverlay(foregroundApp)
                sendUserToHome()

                val intent = Intent("APP_BLOCKED_EVENT")
                intent.putExtra("package_name", foregroundApp)
                LocalBroadcastManager.getInstance(this).sendBroadcast(intent)
            }
        } else if (overlayManager.isShowing() &&
            !BlockRulesManager.isAppBlocked(overlayManager.lastBlockedPackageName, this) &&
            !StrictModeGuard.shouldBlockSystemPackage(this, overlayManager.lastBlockedPackageName)
        ) {
            overlayManager.hideOverlay()
        }
    }

    private fun refreshAccessibilityScope() {
        val extras = if (StrictModeGuard.isStrictModeActive(this)) {
            StrictModeGuard.getProtectedSystemPackages(this)
        } else {
            emptySet()
        }
        JedaAccessibilityService.refreshScopedPackages(extras)
    }

    private fun sendUserToHome() {
        try {
            if (!JedaAccessibilityService.sendUserToHome()) {
                val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                    addCategory(Intent.CATEGORY_HOME)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                startActivity(homeIntent)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun startQuotaAndPermissionLoop() {
        scope.launch {
            var lastTrackedPkg = ""
            var lastTickElapsedMs = 0L

            while (isActive) {
                try {
                    val nowElapsed = SystemClock.elapsedRealtime()
                    val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val screenOn = pm?.isInteractive ?: true

                    TamperingGuard.tick(this@AppMonitorService, isScreenOn = screenOn)

                    val activePkg = currentForegroundPackage
                    val isTargetForeground = activePkg.isNotEmpty() &&
                        !LauncherHelper.isLauncher(this@AppMonitorService, activePkg) &&
                        !BlockRulesManager.isAppBlocked(activePkg, this@AppMonitorService)

                    if (!screenOn || !isTargetForeground || activePkg != lastTrackedPkg) {
                        if (lastTrackedPkg.isNotEmpty() && activePkg != lastTrackedPkg) {
                            BlockRulesManager.flushPendingQuotaUsage(this@AppMonitorService)
                        }
                        lastTrackedPkg = if (screenOn && isTargetForeground) activePkg else ""
                        lastTickElapsedMs = if (screenOn && isTargetForeground) nowElapsed else 0L
                    } else {
                        val elapsedSec = QuotaTracker.calculateElapsedSeconds(
                            lastTickElapsedMs = lastTickElapsedMs,
                            nowElapsedMs = nowElapsed,
                            isScreenOn = screenOn,
                            isTargetForeground = isTargetForeground
                        )
                        if (elapsedSec > 0) {
                            lastTickElapsedMs = nowElapsed
                            BlockRulesManager.incrementQuotaUsage(activePkg, elapsedSec, this@AppMonitorService)
                            // Re-check immediately in case this tick exhausted the daily quota
                            if (BlockRulesManager.isAppBlocked(activePkg, this@AppMonitorService)) {
                                handleForegroundPackage(activePkg)
                            } else if (
                                BlockRulesManager.isSessionReminderEnabled(this@AppMonitorService) &&
                                BlockRulesManager.isEligibleForSessionReminder(activePkg, this@AppMonitorService)
                            ) {
                                val isDemo = BlockRulesManager.isDemoModeEnabled(this@AppMonitorService)
                                val triggeredSec = sessionReminderTracker.onTick(
                                    packageName = activePkg,
                                    deltaSeconds = elapsedSec,
                                    nowElapsedMs = nowElapsed,
                                    isDemoMode = isDemo
                                )
                                if (triggeredSec != null) {
                                    val label = SessionReminderTracker.formatDurationLabel(triggeredSec, isDemo)
                                    OverlayManager.getInstance(this@AppMonitorService)
                                        .showSessionReminderOverlay(activePkg, label, isDemo) {
                                            sendUserToHome()
                                        }
                                }
                            }
                        }
                    }
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                delay(QUOTA_TICK_INTERVAL_MS)
            }
        }
    }

    private fun startWatchdog() {
        scope.launch {
            while (isActive) {
                try {
                    BootReceiver.scheduleWatchdogAlarm(this@AppMonitorService, 120_000L)
                    // Coarse last_alive flush (at most once every 5 minutes, zero per-second I/O)
                    ResilienceTracker.recordAliveIfDue(this@AppMonitorService)
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                delay(60_000L)
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isServiceRunning = true
        createNotificationChannel()
        startForegroundServiceWithNotification()

        intent?.getStringExtra("blocked_packages")?.let {
            BlockRulesManager.updateRules(it)
            BlockRulesManager.saveBlockedRulesJson(this, it)
        } ?: run {
            BlockRulesManager.loadRules(this)
        }
        if (::detectorSelector.isInitialized) {
            detectorSelector.refreshActiveDetector()
        }
        refreshAccessibilityScope()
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

    private fun scheduleRestartIfNeeded() {
        try {
            if (!BlockRulesManager.hasAnyActiveRules(this)) return

            BootReceiver.scheduleWatchdogAlarm(this, 5_000L)

            val restartServiceIntent = Intent(applicationContext, AppMonitorService::class.java).also {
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
            val triggerAt = System.currentTimeMillis() + 5_000L
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmService.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, restartServicePendingIntent)
            } else {
                alarmService.set(AlarmManager.RTC_WAKEUP, triggerAt, restartServicePendingIntent)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        ResilienceTracker.recordStopReason(this, "onTaskRemoved")
        scheduleRestartIfNeeded()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isServiceRunning = false
        ResilienceTracker.recordStopReason(this, "onDestroy")
        BlockRulesManager.flushPendingQuotaUsage(this)
        if (::detectorSelector.isInitialized) {
            detectorSelector.stop()
        }
        TamperingGuard.onUnexpectedServiceStop(this)
        scheduleRestartIfNeeded()
        super.onDestroy()
        scope.cancel()
        LocalBroadcastManager.getInstance(this).unregisterReceiver(updateReceiver)
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {}
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
