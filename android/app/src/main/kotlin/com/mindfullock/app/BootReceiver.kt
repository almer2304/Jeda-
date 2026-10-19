package com.mindfullock.app

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import java.util.Calendar

class BootReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_WATCHDOG_CHECK = "com.mindfullock.app.ACTION_WATCHDOG_CHECK"
        const val ACTION_SCHEDULE_BOUNDARY = "com.mindfullock.app.ACTION_SCHEDULE_BOUNDARY"

        fun scheduleWatchdogAlarm(context: Context, delayMs: Long = 120_000L) {
            try {
                val appCtx = context.applicationContext ?: context
                val jsonString = BlockRulesManager.getBlockedRulesJson(appCtx)
                if (jsonString.isNullOrEmpty() || jsonString == "[]") return

                val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                // Use APPWIDGET_UPDATE which is unconditionally whitelisted by Transsion Griffin smart policy
                val intent = Intent(appCtx, BootReceiver::class.java).apply {
                    action = android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra("jeda_subaction", ACTION_WATCHDOG_CHECK)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val pendingIntent = PendingIntent.getBroadcast(appCtx, 7701, intent, flags)
                val triggerAt = System.currentTimeMillis() + delayMs

                scheduleExactOrFallback(alarmManager, triggerAt, pendingIntent, useAlarmClock = delayMs <= 5000L)

                // Also schedule an exact wakeup for the next scheduled lock start/end boundary
                scheduleNextBoundaryAlarm(appCtx, alarmManager, jsonString)
                // Also ensure JobScheduler persisted jobs are active (both standard and Griffin whitelisted)
                JedaKeepAliveJobService.scheduleKeepAliveJobs(appCtx, if (delayMs <= 5000L) 800L else 60_000L)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        private fun scheduleExactOrFallback(
            alarmManager: AlarmManager,
            triggerAt: Long,
            pendingIntent: PendingIntent,
            useAlarmClock: Boolean
        ) {
            try {
                if (useAlarmClock && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    val info = AlarmManager.AlarmClockInfo(triggerAt, pendingIntent)
                    alarmManager.setAlarmClock(info, pendingIntent)
                    return
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                } else {
                    alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                }
            } catch (se: SecurityException) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    } else {
                        alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                    }
                } catch (_: Exception) {}
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        private fun scheduleNextBoundaryAlarm(
            context: Context,
            alarmManager: AlarmManager,
            jsonString: String
        ) {
            try {
                val array = JSONArray(jsonString)
                val now = System.currentTimeMillis()
                var earliestNextMillis = Long.MAX_VALUE

                for (i in 0 until array.length()) {
                    val obj = array.getJSONObject(i)
                    if (obj.optBoolean("isScheduled", false)) {
                        val startHour = obj.optInt("startHour", -1)
                        val startMinute = obj.optInt("startMinute", -1)
                        if (startHour in 0..23 && startMinute in 0..59) {
                            val cal = Calendar.getInstance().apply {
                                set(Calendar.HOUR_OF_DAY, startHour)
                                set(Calendar.MINUTE, startMinute)
                                set(Calendar.SECOND, 0)
                                set(Calendar.MILLISECOND, 0)
                            }
                            if (cal.timeInMillis <= now) {
                                cal.add(Calendar.DAY_OF_YEAR, 1)
                            }
                            if (cal.timeInMillis < earliestNextMillis) {
                                earliestNextMillis = cal.timeInMillis
                            }
                        }
                    }
                }

                if (earliestNextMillis < Long.MAX_VALUE) {
                    val intent = Intent(context, BootReceiver::class.java).apply {
                        action = android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE
                        putExtra("jeda_subaction", ACTION_SCHEDULE_BOUNDARY)
                    }
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                    val pendingIntent = PendingIntent.getBroadcast(context, 7702, intent, flags)
                    scheduleExactOrFallback(alarmManager, earliestNextMillis, pendingIntent, useAlarmClock = false)
                }
            } catch (_: Exception) {}
        }

        fun ensureServicesRunning(context: Context, isBootOrUnlockEvent: Boolean = false) {
            try {
                val appCtx = context.applicationContext ?: context
                val jsonString = BlockRulesManager.getBlockedRulesJson(appCtx)
                if (!jsonString.isNullOrEmpty() && jsonString != "[]") {
                    BlockRulesManager.loadRules(appCtx)
                    // Use QS_TILE action which is unconditionally whitelisted by Transsion Griffin smart policy
                    val serviceIntent = Intent(appCtx, AppMonitorService::class.java).apply {
                        action = "android.service.quicksettings.action.QS_TILE"
                        putExtra("blocked_packages", jsonString)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            appCtx.startForegroundService(serviceIntent)
                        } else {
                            appCtx.startService(serviceIntent)
                        }
                    } catch (e: Exception) {
                        e.printStackTrace()
                        try {
                            appCtx.startService(serviceIntent)
                        } catch (_: Exception) {}
                        scheduleWatchdogAlarm(appCtx, 1200L)
                    }
                    scheduleWatchdogAlarm(appCtx, if (isBootOrUnlockEvent) 3000L else 120_000L)
                }

                val dnsEnabled = BlockRulesManager.isDnsFilterEnabled(appCtx)
                if (dnsEnabled && !DnsFilterService.isRunning) {
                    try {
                        val dnsIntent = Intent(appCtx, DnsFilterService::class.java)
                        appCtx.startService(dnsIntent)
                    } catch (e: Exception) {
                        e.printStackTrace()
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val subAction = intent.getStringExtra("jeda_subaction") ?: ""
        val isBootEvent = action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"

        val isWatchdogOrAlarm = action == android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE ||
            action == ACTION_WATCHDOG_CHECK ||
            action == ACTION_SCHEDULE_BOUNDARY ||
            subAction == ACTION_WATCHDOG_CHECK ||
            subAction == ACTION_SCHEDULE_BOUNDARY

        if (isBootEvent ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == Intent.ACTION_USER_PRESENT ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            isWatchdogOrAlarm
        ) {
            ensureServicesRunning(
                context,
                isBootOrUnlockEvent = isBootEvent || action == Intent.ACTION_USER_PRESENT
            )
        }
    }
}