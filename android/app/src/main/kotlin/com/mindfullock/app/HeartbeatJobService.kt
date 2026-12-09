package com.mindfullock.app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.util.Log
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Pure, testable helper logic for T15d periodic device heartbeat.
 */
object HeartbeatLogic {
    const val PERIOD_MILLIS: Long = 4L * 60L * 60L * 1000L // 4 hours
    const val TIMEOUT_MILLIS: Int = 5_000

    fun shouldSendHeartbeat(
        isCommitmentMode: Boolean,
        deviceId: String?,
        deviceSecret: String?,
        apiBaseUrl: String?
    ): Boolean {
        if (!isCommitmentMode) return false
        if (deviceId.isNullOrBlank()) return false
        if (deviceSecret.isNullOrBlank()) return false
        if (apiBaseUrl.isNullOrBlank()) return false
        return apiBaseUrl.startsWith("https://") || apiBaseUrl.startsWith("http://")
    }

    fun buildHeartbeatEndpoint(apiBaseUrl: String): String {
        val trimmed = apiBaseUrl.trimEnd('/')
        return "$trimmed/devices/heartbeat"
    }

    private fun escapeJson(value: String): String {
        val sb = StringBuilder(value.length + 4)
        for (ch in value) {
            when (ch) {
                '\\' -> sb.append("\\\\")
                '"' -> sb.append("\\\"")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    fun buildHeartbeatPayload(deviceId: String, deviceSecret: String): String {
        return "{\"device_id\":\"${escapeJson(deviceId)}\",\"device_secret\":\"${escapeJson(deviceSecret)}\"}"
    }
}

object HeartbeatScheduler {
    private const val JOB_ID = 7715
    private const val KEY_DEVICE_ID = "hb_device_id"
    private const val KEY_DEVICE_SECRET = "hb_device_secret"
    private const val KEY_API_BASE_URL = "hb_api_base_url"

    fun saveCredentials(context: Context, deviceId: String, deviceSecret: String?, apiBaseUrl: String) {
        val prefs = BlockRulesManager.getSafePrefs(context) ?: return
        val editor = prefs.edit()
            .putString(KEY_DEVICE_ID, deviceId)
            .putString(KEY_API_BASE_URL, apiBaseUrl)
        if (!deviceSecret.isNullOrBlank()) {
            editor.putString(KEY_DEVICE_SECRET, deviceSecret)
        }
        editor.apply()
        syncSchedule(context)
    }

    fun clearCredentials(context: Context) {
        BlockRulesManager.getSafePrefs(context)?.edit()
            ?.remove(KEY_DEVICE_ID)
            ?.remove(KEY_DEVICE_SECRET)
            ?.apply()
        cancel(context)
    }

    fun syncSchedule(context: Context) {
        val prefs = BlockRulesManager.getSafePrefs(context)
        val isCommitment = prefs?.getBoolean("is_commitment_mode", false) ?: false
        val deviceId = prefs?.getString(KEY_DEVICE_ID, null)
        val deviceSecret = prefs?.getString(KEY_DEVICE_SECRET, null)
        val apiBaseUrl = prefs?.getString(KEY_API_BASE_URL, null)

        if (!HeartbeatLogic.shouldSendHeartbeat(isCommitment, deviceId, deviceSecret, apiBaseUrl)) {
            cancel(context)
            return
        }

        try {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
            val existing = scheduler.getPendingJob(JOB_ID)
            if (existing != null) return // Already scheduled

            val job = JobInfo.Builder(JOB_ID, ComponentName(context, HeartbeatJobService::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(HeartbeatLogic.PERIOD_MILLIS)
                .setPersisted(true)
                .build()
            scheduler.schedule(job)
        } catch (e: Exception) {
            Log.w("JedaHeartbeat", "Failed scheduling heartbeat job: ${e.message}")
        }
    }

    fun cancel(context: Context) {
        try {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
            scheduler.cancel(JOB_ID)
        } catch (_: Exception) {}
    }

    internal fun sendHeartbeatSync(context: Context): Boolean {
        val prefs = BlockRulesManager.getSafePrefs(context) ?: return false
        val isCommitment = prefs.getBoolean("is_commitment_mode", false)
        val deviceId = prefs.getString(KEY_DEVICE_ID, null)
        val deviceSecret = prefs.getString(KEY_DEVICE_SECRET, null)
        val apiBaseUrl = prefs.getString(KEY_API_BASE_URL, null)

        if (!HeartbeatLogic.shouldSendHeartbeat(isCommitment, deviceId, deviceSecret, apiBaseUrl)) {
            return false
        }

        var conn: HttpURLConnection? = null
        return try {
            val url = URL(HeartbeatLogic.buildHeartbeatEndpoint(apiBaseUrl!!))
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = HeartbeatLogic.TIMEOUT_MILLIS
                readTimeout = HeartbeatLogic.TIMEOUT_MILLIS
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
            val body = HeartbeatLogic.buildHeartbeatPayload(deviceId!!, deviceSecret!!)
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(body)
                writer.flush()
            }
            val code = conn.responseCode
            code in 200..299
        } catch (e: Exception) {
            // No retry loop: JobScheduler will run naturally on next 4h window
            Log.w("JedaHeartbeat", "Heartbeat skipped/failed: ${e.javaClass.simpleName}")
            false
        } finally {
            conn?.disconnect()
        }
    }
}

/**
 * Battery-friendly periodic Android JobService (every 4h, network required, persisted across reboot).
 * Sends a tiny authenticated heartbeat ONLY when Mode Komitmen is active.
 */
class HeartbeatJobService : JobService() {
    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }

    override fun onStartJob(params: JobParameters?): Boolean {
        executor.execute {
            try {
                HeartbeatScheduler.sendHeartbeatSync(applicationContext)
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = false
}
