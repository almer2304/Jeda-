package com.mindfullock.app

import android.content.Context
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt

/**
 * Pure, testable downtime-gap detection logic (zero Android framework dependency).
 */
data class DowntimeGap(
    val gapMinutes: Long,
    val reason: String,
    val detectedAtUtc: Long
)

object ResilienceLogic {
    fun shouldFlushLastAlive(
        lastFlushElapsedMs: Long,
        nowElapsedMs: Long,
        intervalMs: Long = PolicyConstants.LAST_ALIVE_FLUSH_INTERVAL_MS,
        force: Boolean = false
    ): Boolean {
        if (force) return true
        if (lastFlushElapsedMs <= 0L) return true
        return (nowElapsedMs - lastFlushElapsedMs) >= intervalMs
    }

    fun detectDowntimeGap(
        lastAliveUtc: Long,
        nowUtc: Long,
        hasActiveRules: Boolean,
        thresholdMinutes: Long = PolicyConstants.SERVICE_DOWNTIME_ALERT_THRESHOLD_MINUTES,
        lastStopReason: String = "unknown"
    ): DowntimeGap? {
        if (!hasActiveRules || lastAliveUtc <= 0L || nowUtc <= lastAliveUtc) return null
        val gapMinutes = (nowUtc - lastAliveUtc) / 60_000L
        if (gapMinutes < thresholdMinutes) return null
        return DowntimeGap(
            gapMinutes = gapMinutes,
            reason = lastStopReason.ifBlank { "unknown" },
            detectedAtUtc = nowUtc
        )
    }

    fun formatNeutralDowntimeMessage(gapMinutes: Long): String {
        return if (gapMinutes < 60L) {
            "Perlindungan sempat terhenti sekitar $gapMinutes menit."
        } else {
            val hours = (gapMinutes / 60.0).roundToInt().coerceAtLeast(1)
            "Perlindungan sempat terhenti sekitar $hours jam."
        }
    }
}

/**
 * Coarse (every 5 minutes) last_alive persistence and local downtime log for FIELD_TEST.
 * Uses only standard SharedPreferences; adds zero per-second I/O.
 */
object ResilienceTracker {
    private const val PREFS_NAME = "JedaResiliencePrefs"
    private const val KEY_LAST_ALIVE_UTC = "last_alive_utc"
    private const val KEY_LAST_STOP_REASON = "last_stop_reason"
    private const val KEY_DOWNTIME_LOGS = "downtime_logs_json"
    private const val MAX_LOG_ENTRIES = 30

    @Volatile
    private var lastFlushElapsedMs: Long = 0L

    @Synchronized
    fun recordAliveIfDue(context: Context, force: Boolean = false) {
        val nowElapsed = SystemClock.elapsedRealtime()
        if (!ResilienceLogic.shouldFlushLastAlive(lastFlushElapsedMs, nowElapsed, force = force)) {
            return
        }
        val appCtx = context.applicationContext ?: context
        val nowUtc = ClockGuard.trustedNowUtc(appCtx)
        try {
            val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putLong(KEY_LAST_ALIVE_UTC, nowUtc)
                .putString(KEY_LAST_STOP_REASON, "running")
                .apply()
            lastFlushElapsedMs = nowElapsed
        } catch (_: Exception) {}
    }

    @Synchronized
    fun recordStopReason(context: Context, reason: String) {
        val appCtx = context.applicationContext ?: context
        val nowUtc = ClockGuard.trustedNowUtc(appCtx)
        try {
            val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putLong(KEY_LAST_ALIVE_UTC, nowUtc)
                .putString(KEY_LAST_STOP_REASON, reason)
                .apply()
            lastFlushElapsedMs = SystemClock.elapsedRealtime()
        } catch (_: Exception) {}
    }

    @Synchronized
    fun checkAndConsumeDowntime(context: Context): Map<String, Any?> {
        val appCtx = context.applicationContext ?: context
        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val lastAlive = prefs.getLong(KEY_LAST_ALIVE_UTC, 0L)
        val lastReason = prefs.getString(KEY_LAST_STOP_REASON, "unknown") ?: "unknown"
        val nowUtc = ClockGuard.trustedNowUtc(appCtx)
        val hasRules = BlockRulesManager.hasAnyActiveRules(appCtx)

        val gap = ResilienceLogic.detectDowntimeGap(
            lastAliveUtc = lastAlive,
            nowUtc = nowUtc,
            hasActiveRules = hasRules,
            lastStopReason = lastReason
        )

        val logs = readLogs(prefs)
        if (gap != null) {
            val msg = ResilienceLogic.formatNeutralDowntimeMessage(gap.gapMinutes)
            val entry = JSONObject().apply {
                put("detected_at_utc", gap.detectedAtUtc)
                put("gap_minutes", gap.gapMinutes)
                put("reason", gap.reason)
                put("message", msg)
            }
            logs.add(0, entry)
            while (logs.size > MAX_LOG_ENTRIES) {
                logs.removeAt(logs.size - 1)
            }
            val arr = JSONArray()
            logs.forEach { arr.put(it) }
            prefs.edit()
                .putString(KEY_DOWNTIME_LOGS, arr.toString())
                .putLong(KEY_LAST_ALIVE_UTC, nowUtc)
                .putString(KEY_LAST_STOP_REASON, "running")
                .apply()
            lastFlushElapsedMs = SystemClock.elapsedRealtime()

            return mapOf(
                "detected" to true,
                "gapMinutes" to gap.gapMinutes.toInt(),
                "reason" to gap.reason,
                "message" to msg,
                "logCount" to logs.size
            )
        }

        if (hasRules && lastAlive == 0L) {
            recordAliveIfDue(appCtx, force = true)
        }

        return mapOf(
            "detected" to false,
            "gapMinutes" to 0,
            "reason" to lastReason,
            "message" to "",
            "logCount" to logs.size
        )
    }

    private fun readLogs(prefs: android.content.SharedPreferences): MutableList<JSONObject> {
        val list = mutableListOf<JSONObject>()
        val raw = prefs.getString(KEY_DOWNTIME_LOGS, null) ?: return list
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                list.add(arr.getJSONObject(i))
            }
        } catch (_: Exception) {}
        return list
    }
}
