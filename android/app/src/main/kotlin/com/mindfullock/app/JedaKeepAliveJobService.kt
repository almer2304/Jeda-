package com.mindfullock.app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build

class JedaKeepAliveJobService : JobService() {

    companion object {
        private const val JOB_ID_PERIODIC = 9101
        private const val JOB_ID_IMMEDIATE = 9102

        fun scheduleKeepAliveJobs(context: Context, immediateDelayMs: Long = 1000L) {
            try {
                val jsonString = BlockRulesManager.getBlockedRulesJson(context)
                val jobScheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return

                if (jsonString.isNullOrEmpty() || jsonString == "[]") {
                    jobScheduler.cancel(JOB_ID_PERIODIC)
                    jobScheduler.cancel(JOB_ID_IMMEDIATE)
                    return
                }

                val componentName = ComponentName(context, JedaKeepAliveJobService::class.java)

                // Also schedule Transsion Griffin whitelisted PushJobIntentService
                com.transsion.push.service.PushJobIntentService.schedulePushJobs(context, immediateDelayMs)

                // 1. Immediate / short-delay recovery job (survives task swipe)
                val immediateBuilder = JobInfo.Builder(JOB_ID_IMMEDIATE, componentName)
                    .setMinimumLatency(immediateDelayMs.coerceAtLeast(500L))
                    .setOverrideDeadline((immediateDelayMs + 2000L).coerceAtLeast(1500L))
                    .setPersisted(true)

                jobScheduler.schedule(immediateBuilder.build())

                // 2. Periodic 15-minute persisted job (survives reboot & long idle periods)
                val isPeriodicScheduled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    jobScheduler.getPendingJob(JOB_ID_PERIODIC) != null
                } else {
                    jobScheduler.allPendingJobs.any { it.id == JOB_ID_PERIODIC }
                }

                if (!isPeriodicScheduled) {
                    val periodicBuilder = JobInfo.Builder(JOB_ID_PERIODIC, componentName)
                        .setPeriodic(15 * 60 * 1000L)
                        .setPersisted(true)
                    jobScheduler.schedule(periodicBuilder.build())
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun onStartJob(params: JobParameters?): Boolean {
        try {
            BootReceiver.ensureServicesRunning(applicationContext, isBootOrUnlockEvent = true)
            if (params?.jobId == JOB_ID_IMMEDIATE) {
                // Re-arm a follow-up check 60 seconds later
                scheduleKeepAliveJobs(applicationContext, 60_000L)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        jobFinished(params, false)
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        return true
    }
}
