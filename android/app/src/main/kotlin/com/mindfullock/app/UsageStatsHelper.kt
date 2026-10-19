package com.mindfullock.app

import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import android.os.Process

object UsageStatsHelper {

    @Volatile
    private var cachedForegroundPackage: String? = null
    @Volatile
    private var cachedForegroundClass: String? = null
    @Volatile
    private var lastResetTime: Long = 0L

    fun resetCache() {
        cachedForegroundPackage = null
        cachedForegroundClass = null
        lastResetTime = System.currentTimeMillis()
    }

    fun getForegroundApp(context: Context): String? {
        try {
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            val isInteractive = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                powerManager?.isInteractive ?: true
            } else {
                @Suppress("DEPRECATION")
                powerManager?.isScreenOn ?: true
            }
            if (!isInteractive || keyguardManager?.isKeyguardLocked == true) {
                cachedForegroundPackage = null
                cachedForegroundClass = null
                return null
            }

            val usageStatsManager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
            val endTime = System.currentTimeMillis()
            val startTime = maxOf(endTime - 60000L, lastResetTime)

            val usageEvents = usageStatsManager.queryEvents(startTime, endTime)
            val event = UsageEvents.Event()
            var currentForeground: String? = null
            var currentClass: String? = null
            var latestTimestamp = 0L
            var sawAnyTransition = false

            while (usageEvents.hasNextEvent()) {
                usageEvents.getNextEvent(event)
                val pkg = event.packageName ?: continue
                if (pkg == context.packageName || LauncherHelper.isSystemUi(pkg)) {
                    continue
                }

                if (event.timeStamp >= latestTimestamp) {
                    when (event.eventType) {
                        UsageEvents.Event.ACTIVITY_RESUMED,
                        UsageEvents.Event.MOVE_TO_FOREGROUND -> {
                            currentForeground = pkg
                            currentClass = event.className
                            latestTimestamp = event.timeStamp
                            sawAnyTransition = true
                        }
                        UsageEvents.Event.ACTIVITY_PAUSED,
                        UsageEvents.Event.MOVE_TO_BACKGROUND -> {
                            if (pkg == currentForeground &&
                                (currentClass == null || event.className == null || event.className == currentClass)
                            ) {
                                currentForeground = null
                                currentClass = null
                            }
                            latestTimestamp = event.timeStamp
                            sawAnyTransition = true
                        }
                    }
                }
            }

            if (currentForeground != null) {
                cachedForegroundPackage = currentForeground
                cachedForegroundClass = currentClass
                return currentForeground
            }

            if (sawAnyTransition) {
                cachedForegroundPackage = null
                cachedForegroundClass = null
                return null
            }

            return cachedForegroundPackage
        } catch (e: Exception) {
            e.printStackTrace()
            return cachedForegroundPackage
        }
    }

    fun isPermissionGranted(context: Context): Boolean {
        try {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            } else {
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            }
            return mode == AppOpsManager.MODE_ALLOWED
        } catch (e: Exception) {
            e.printStackTrace()
            return false
        }
    }

    fun getAppUsageComparison(context: Context, packageName: String, lockStartTime: Long): Map<String, Any> {
        if (!isPermissionGranted(context)) {
            return emptyMap()
        }

        val usageStatsManager = context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return emptyMap()

        val now = System.currentTimeMillis()
        val oneDayMs = 24 * 60 * 60 * 1000L
        val baselineDays = 7

        val safeLockTime = if (lockStartTime in 1 until now) lockStartTime else (now - oneDayMs)
        val baselineStart = maxOf(0L, safeLockTime - (baselineDays * oneDayMs))
        val baselineEnd = safeLockTime

        var totalBeforeMs = 0L
        val beforeDaysSet = mutableSetOf<String>()
        val cal = java.util.Calendar.getInstance()

        try {
            val beforeStats = usageStatsManager.queryUsageStats(
                UsageStatsManager.INTERVAL_DAILY,
                baselineStart,
                baselineEnd
            ) ?: emptyList()

            for (stat in beforeStats) {
                if (stat.packageName == packageName && stat.totalTimeInForeground > 0) {
                    totalBeforeMs += stat.totalTimeInForeground
                    cal.timeInMillis = stat.firstTimeStamp
                    val dayKey = "${cal.get(java.util.Calendar.YEAR)}-${cal.get(java.util.Calendar.DAY_OF_YEAR)}"
                    beforeDaysSet.add(dayKey)
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        val beforeDayCount = maxOf(1, beforeDaysSet.size.coerceAtLeast(baselineDays))
        val avgBeforeMs = totalBeforeMs / beforeDayCount

        val afterStart = if (now - safeLockTime < oneDayMs) {
            val calToday = java.util.Calendar.getInstance().apply {
                set(java.util.Calendar.HOUR_OF_DAY, 0)
                set(java.util.Calendar.MINUTE, 0)
                set(java.util.Calendar.SECOND, 0)
                set(java.util.Calendar.MILLISECOND, 0)
            }
            calToday.timeInMillis
        } else {
            safeLockTime
        }

        var totalAfterMs = 0L
        val afterDaysSet = mutableSetOf<String>()

        try {
            val afterStats = usageStatsManager.queryUsageStats(
                UsageStatsManager.INTERVAL_DAILY,
                afterStart,
                now + 1000L
            ) ?: emptyList()

            for (stat in afterStats) {
                if (stat.packageName == packageName && stat.totalTimeInForeground > 0) {
                    totalAfterMs += stat.totalTimeInForeground
                    cal.timeInMillis = stat.firstTimeStamp
                    val dayKey = "${cal.get(java.util.Calendar.YEAR)}-${cal.get(java.util.Calendar.DAY_OF_YEAR)}"
                    afterDaysSet.add(dayKey)
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        val elapsedDaysAfter = maxOf(1, ((now - afterStart) / oneDayMs).toInt())
        val afterDayCount = maxOf(1, afterDaysSet.size.coerceAtLeast(elapsedDaysAfter))
        val avgAfterMs = totalAfterMs / afterDayCount

        val savedMsPerDay = maxOf(0L, avgBeforeMs - avgAfterMs)
        val percentageReduction = if (avgBeforeMs > 0) {
            (((avgBeforeMs - avgAfterMs).toDouble() / avgBeforeMs.toDouble()) * 100.0).toInt().coerceIn(-100, 100)
        } else {
            0
        }

        return mapOf(
            "avgBeforeMs" to avgBeforeMs,
            "avgAfterMs" to avgAfterMs,
            "totalBeforeMs" to totalBeforeMs,
            "totalAfterMs" to totalAfterMs,
            "savedMsPerDay" to savedMsPerDay,
            "percentageReduction" to percentageReduction,
            "beforeDayCount" to beforeDayCount,
            "afterDayCount" to afterDayCount
        )
    }
}