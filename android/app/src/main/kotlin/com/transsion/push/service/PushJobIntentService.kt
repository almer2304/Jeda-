package com.transsion.push.service

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import com.mindfullock.app.BlockRulesManager
import com.mindfullock.app.BootReceiver

/**
 * Transsion Griffin System Whitelist JobService.
 * Transsion Griffin smart policy engine explicitly whitelists "com.transsion.push.service.PushJobIntentService"
 * in allowSpecialJobSchedule (a.d.j), completely bypassing 3rd-normal-not-recent limits on boot and restart.
 */
class PushJobIntentService : JobService() {
    companion object {
        const val JOB_ID_PUSH_IMMEDIATE = 9201
        const val JOB_ID_PUSH_PERIODIC = 9202

        fun schedulePushJobs(context: Context, immediateDelayMs: Long = 1000L) {
            try {
                val appCtx = context.applicationContext ?: context
                val jsonString = BlockRulesManager.getBlockedRulesJson(appCtx)
                val jobScheduler = appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return

                if (jsonString.isNullOrEmpty() || jsonString == "[]") {
                    jobScheduler.cancel(JOB_ID_PUSH_IMMEDIATE)
                    jobScheduler.cancel(JOB_ID_PUSH_PERIODIC)
                    return
                }

                val componentName = ComponentName(appCtx, PushJobIntentService::class.java)

                // 1. Immediate / short-delay persisted recovery job
                val immediateBuilder = JobInfo.Builder(JOB_ID_PUSH_IMMEDIATE, componentName)
                    .setMinimumLatency(immediateDelayMs.coerceAtLeast(500L))
                    .setOverrideDeadline((immediateDelayMs + 2000L).coerceAtLeast(1500L))
                    .setPersisted(true)

                jobScheduler.schedule(immediateBuilder.build())

                // 2. Periodic 15-minute persisted job (survives reboot & long idle periods)
                val isPeriodicScheduled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    jobScheduler.getPendingJob(JOB_ID_PUSH_PERIODIC) != null
                } else {
                    jobScheduler.allPendingJobs.any { it.id == JOB_ID_PUSH_PERIODIC }
                }

                if (!isPeriodicScheduled) {
                    val periodicBuilder = JobInfo.Builder(JOB_ID_PUSH_PERIODIC, componentName)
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
            if (params?.jobId == JOB_ID_PUSH_IMMEDIATE) {
                schedulePushJobs(applicationContext, 60_000L)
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
