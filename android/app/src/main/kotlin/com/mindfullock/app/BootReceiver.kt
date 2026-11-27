package com.mindfullock.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Restores AppMonitorService and optional DnsFilterService after device reboot,
 * package update, time change, or periodic inexact watchdog wakeup.
 */
class BootReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_WATCHDOG_CHECK = "com.mindfullock.app.ACTION_WATCHDOG_CHECK"

        /**
         * Schedules an inexact watchdog alarm (no SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM required)
         * plus a periodic JobScheduler fallback to restart AppMonitorService if killed by the OS.
         */
        fun scheduleWatchdogAlarm(context: Context, delayMs: Long = 120_000L) {
            try {
                val appCtx = context.applicationContext ?: context
                val jsonString = BlockRulesManager.getBlockedRulesJson(appCtx)
                if (jsonString.isNullOrEmpty() || jsonString == "[]") return

                val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(appCtx, BootReceiver::class.java).apply {
                    action = ACTION_WATCHDOG_CHECK
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val pendingIntent = PendingIntent.getBroadcast(appCtx, 7701, intent, flags)
                val triggerAt = System.currentTimeMillis() + delayMs

                scheduleInexactAlarm(alarmManager, triggerAt, pendingIntent)

                // Persisted periodic JobScheduler backup (15-minute interval)
                JedaKeepAliveJobService.scheduleKeepAliveJobs(appCtx, if (delayMs <= 5000L) 5_000L else 60_000L)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        private fun scheduleInexactAlarm(
            alarmManager: AlarmManager,
            triggerAt: Long,
            pendingIntent: PendingIntent
        ) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pendingIntent)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        fun ensureServicesRunning(context: Context, isBootOrUnlockEvent: Boolean = false) {
            try {
                val appCtx = context.applicationContext ?: context
                val jsonString = BlockRulesManager.getBlockedRulesJson(appCtx)
                if (!jsonString.isNullOrEmpty() && jsonString != "[]") {
                    BlockRulesManager.loadRules(appCtx)
                    val serviceIntent = Intent(appCtx, AppMonitorService::class.java).apply {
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
                        scheduleWatchdogAlarm(appCtx, 15_000L)
                    }
                    scheduleWatchdogAlarm(appCtx, if (isBootOrUnlockEvent) 30_000L else 120_000L)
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
        val isBootEvent = action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"

        if (isBootEvent ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == Intent.ACTION_USER_PRESENT ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == ACTION_WATCHDOG_CHECK
        ) {
            ensureServicesRunning(
                context,
                isBootOrUnlockEvent = isBootEvent || action == Intent.ACTION_USER_PRESENT
            )
        }
    }
}
