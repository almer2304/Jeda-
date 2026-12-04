package com.mindfullock.app.detector

import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import com.mindfullock.app.BlockRulesManager
import com.mindfullock.app.LauncherHelper
import kotlinx.coroutines.*

/**
 * Default foreground detector powered by UsageStatsManager.queryEvents().
 * Works without AccessibilityService.
 *
 * Efficiency guarantees:
 * - Polls only while the screen is interactive AND at least one blocking rule is cached.
 * - Retains lastKnownPackage across quiet intervals instead of resetting to null.
 */
class UsageStatsDetector(private val context: Context) : ForegroundDetector {

    companion object {
        /** Single configurable polling interval (300–500 ms recommended). */
        const val POLLING_INTERVAL_MS: Long = 400L
        private const val EVENT_LOOKBACK_WINDOW_MS: Long = 10_000L
        /** Max sleep when only future scheduled rules exist (cheap boundary check). */
        private const val MAX_IDLE_SCHEDULE_SLEEP_MS: Long = 30_000L
    }

    private val appContext = context.applicationContext
    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    private var pollingJob: Job? = null

    @Volatile
    private var isScreenOn: Boolean = true

    @Volatile
    private var lastKnownPackage: String? = null

    @Volatile
    private var lastQueryTimestamp: Long = 0L

    @Volatile
    private var isStarted: Boolean = false

    private var callback: ((String) -> Unit)? = null

    private val screenStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> {
                    isScreenOn = true
                    ensurePollingIfNeeded()
                }
                Intent.ACTION_SCREEN_OFF -> {
                    isScreenOn = false
                    stopPollingLoop()
                }
            }
        }
    }

    override fun start(onForegroundChanged: (packageName: String) -> Unit) {
        if (isStarted) {
            callback = onForegroundChanged
            ensurePollingIfNeeded()
            return
        }
        isStarted = true
        callback = onForegroundChanged
        isScreenOn = checkScreenInteractive()
        lastQueryTimestamp = System.currentTimeMillis() - EVENT_LOOKBACK_WINDOW_MS

        try {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.registerReceiver(screenStateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                appContext.registerReceiver(screenStateReceiver, filter)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        ensurePollingIfNeeded()
    }

    override fun stop() {
        isStarted = false
        callback = null
        stopPollingLoop()
        try {
            appContext.unregisterReceiver(screenStateReceiver)
        } catch (_: Exception) {}
    }

    fun onRulesUpdated() {
        if (isStarted) {
            isScreenOn = checkScreenInteractive()
            ensurePollingIfNeeded()
        }
    }

    private fun checkScreenInteractive(): Boolean {
        val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val km = appContext.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val interactive = pm?.isInteractive ?: true
        val locked = km?.isKeyguardLocked ?: false
        return interactive && !locked
    }

    private fun isDisplayInteractive(): Boolean {
        val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        return pm?.isInteractive ?: true
    }

    @Synchronized
    private fun ensurePollingIfNeeded() {
        // Re-check physical display power state so polling never stays stuck off after boot/unlock
        isScreenOn = isDisplayInteractive()
        if (!isStarted || !isScreenOn || !BlockRulesManager.hasCachedRules()) {
            stopPollingLoop()
            return
        }
        if (pollingJob?.isActive == true) return

        pollingJob = scope.launch {
            while (isActive && isStarted && isScreenOn) {
                if (!BlockRulesManager.hasCachedRules()) {
                    delay(POLLING_INTERVAL_MS * 3)
                    continue
                }
                // Cheap schedule-boundary wakeup: when no rule is actively blocking right now
                // (e.g. only future scheduled rules exist), sleep until the next schedule boundary
                // without hitting UsageStatsManager, so a schedule starting while screen is ON
                // still triggers right on time.
                if (!BlockRulesManager.hasActiveRuleNow(appContext)) {
                    val msUntilNext = BlockRulesManager.millisUntilNextScheduledStart(appContext)
                    val sleepMs = if (msUntilNext != null) {
                        msUntilNext.coerceIn(POLLING_INTERVAL_MS, MAX_IDLE_SCHEDULE_SLEEP_MS)
                    } else {
                        MAX_IDLE_SCHEDULE_SLEEP_MS
                    }
                    delay(sleepMs)
                    continue
                }
                try {
                    val detected = queryForegroundPackage()
                    if (!detected.isNullOrEmpty()) {
                        callback?.invoke(detected)
                    }
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                delay(POLLING_INTERVAL_MS)
            }
        }
    }

    @Synchronized
    private fun stopPollingLoop() {
        pollingJob?.cancel()
        pollingJob = null
    }

    private fun queryForegroundPackage(): String? {
        if (!isDisplayInteractive()) {
            isScreenOn = false
            return null
        }
        // While display is ON at the lock screen (keyguard locked), skip querying without
        // killing the polling loop so unlocking immediately resumes detection.
        if (!checkScreenInteractive()) {
            return null
        }

        val usm = appContext.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return lastKnownPackage

        val now = System.currentTimeMillis()
        val startTime = maxOf(lastQueryTimestamp - 1_000L, now - EVENT_LOOKBACK_WINDOW_MS)
        val events = usm.queryEvents(startTime, now)
        val event = UsageEvents.Event()

        var newestPkg: String? = null
        var newestTimestamp = 0L

        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName ?: continue
            if (pkg == appContext.packageName || LauncherHelper.isSystemUi(pkg)) continue

            val isForegroundEvent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                event.eventType == UsageEvents.Event.ACTIVITY_RESUMED
            } else {
                @Suppress("DEPRECATION")
                event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
            }

            if (isForegroundEvent && event.timeStamp >= newestTimestamp) {
                newestPkg = pkg
                newestTimestamp = event.timeStamp
            }
        }

        lastQueryTimestamp = now
        if (newestPkg != null) {
            lastKnownPackage = newestPkg
        }
        // Retain lastKnownPackage when no new foreground transition happened
        return lastKnownPackage
    }
}
