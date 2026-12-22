package com.mindfullock.app

import android.content.Context
import org.json.JSONObject
import java.util.Calendar

/**
 * Pure, framework-free logic for T14b TemporaryPass (10-minute non-extendable unlock pass).
 */
data class TemporaryPassState(
    val packageName: String,
    val expiresAtUtc: Long,
    val intentText: String,
    val grantedMinutes: Int,
    val expiredNoticeConsumed: Boolean = false
)

object TemporaryPassLogic {
    fun isPassActive(pass: TemporaryPassState?, nowUtc: Long): Boolean {
        if (pass == null) return false
        return nowUtc < pass.expiresAtUtc
    }

    fun hasUnconsumedExpiredNotice(pass: TemporaryPassState?, nowUtc: Long): Boolean {
        if (pass == null) return false
        return nowUtc >= pass.expiresAtUtc && !pass.expiredNoticeConsumed && pass.intentText.isNotBlank()
    }

    fun localDayKey(trustedNowUtc: Long): String {
        val cal = Calendar.getInstance().apply { timeInMillis = trustedNowUtc }
        return String.format(
            "%04d-%02d-%02d",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH)
        )
    }

    fun remainingPassesToday(grantedToday: Int, maxPerDay: Int = PolicyConstants.MAX_PASSES_PER_DAY): Int {
        return (maxPerDay - grantedToday).coerceAtLeast(0)
    }

    fun streakStatusLabel(grantedToday: Int): String {
        return when {
            grantedToday < PolicyConstants.CLEAN_DAY_MAX_PASSES -> "Streak aman"
            grantedToday == PolicyConstants.CLEAN_DAY_MAX_PASSES -> "Izin berikutnya memutus streak"
            else -> "Streak hari ini terputus"
        }
    }
}

/**
 * Persisted native store for active TemporaryPasses and daily granted pass counters,
 * anchored to [ClockGuard.trustedNowUtc].
 */
object TemporaryPassManager {
    private const val PREFS_NAME = "JedaTemporaryPassPrefs"
    private const val KEY_PASSES_JSON = "active_passes_json"
    private const val KEY_DAILY_DAY = "daily_pass_day"
    private const val KEY_DAILY_COUNT = "daily_pass_count"
    private const val KEY_LAST_PASS_ENDED_UTC = "last_pass_ended_utc"
    private const val KEY_UNINSTALL_ALLOWED_UNTIL_UTC = "uninstall_allowed_until_utc"

    private fun getPrefs(context: Context) =
        (context.applicationContext ?: context).getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    @Synchronized
    fun grantPass(
        context: Context,
        packageName: String,
        intentText: String,
        durationMinutes: Int = PolicyConstants.PASS_DURATION_MINUTES
    ): Long {
        val nowUtc = ClockGuard.trustedNowUtc(context)
        val expiresAtUtc = nowUtc + durationMinutes * 60_000L
        val prefs = getPrefs(context)

        val root = loadPassMap(prefs)
        val passObj = JSONObject().apply {
            put("packageName", packageName)
            put("expiresAtUtc", expiresAtUtc)
            put("intentText", intentText)
            put("grantedMinutes", durationMinutes)
            put("expiredNoticeConsumed", false)
        }
        root.put(packageName, passObj)

        val todayKey = TemporaryPassLogic.localDayKey(nowUtc)
        val savedDay = prefs.getString(KEY_DAILY_DAY, "") ?: ""
        val currentCount = if (savedDay == todayKey) prefs.getInt(KEY_DAILY_COUNT, 0) else 0

        prefs.edit()
            .putString(KEY_PASSES_JSON, root.toString())
            .putString(KEY_DAILY_DAY, todayKey)
            .putInt(KEY_DAILY_COUNT, currentCount + 1)
            .putLong(KEY_LAST_PASS_ENDED_UTC, expiresAtUtc)
            .commit()

        return expiresAtUtc
    }

    @Synchronized
    fun isPassActive(context: Context?, packageName: String, nowUtc: Long): Boolean {
        if (context == null || packageName.isEmpty()) return false
        val pass = getPassState(context, packageName)
        return TemporaryPassLogic.isPassActive(pass, nowUtc)
    }

    @Synchronized
    fun grantUninstallApproval(
        context: Context,
        durationMinutes: Int = PolicyConstants.PASS_DURATION_MINUTES
    ): Long {
        val nowUtc = ClockGuard.trustedNowUtc(context)
        val expiresAtUtc = nowUtc + durationMinutes * 60_000L
        getPrefs(context).edit()
            .putLong(KEY_UNINSTALL_ALLOWED_UNTIL_UTC, expiresAtUtc)
            .commit()
        return expiresAtUtc
    }

    @Synchronized
    fun isUninstallApprovalActive(context: Context?): Boolean {
        if (context == null) return false
        val untilUtc = getPrefs(context).getLong(KEY_UNINSTALL_ALLOWED_UNTIL_UTC, 0L)
        if (untilUtc <= 0L) return false
        return ClockGuard.trustedNowUtc(context) < untilUtc
    }

    @Synchronized
    fun consumeExpiredPassIntent(context: Context, packageName: String): String? {
        val nowUtc = ClockGuard.trustedNowUtc(context)
        val prefs = getPrefs(context)
        val root = loadPassMap(prefs)
        val obj = root.optJSONObject(packageName) ?: return null
        val state = parseState(packageName, obj)
        if (!TemporaryPassLogic.hasUnconsumedExpiredNotice(state, nowUtc)) return null

        obj.put("expiredNoticeConsumed", true)
        root.put(packageName, obj)
        prefs.edit().putString(KEY_PASSES_JSON, root.toString()).apply()
        return state.intentText
    }

    @Synchronized
    fun getGrantedPassesToday(context: Context): Int {
        val nowUtc = ClockGuard.trustedNowUtc(context)
        val todayKey = TemporaryPassLogic.localDayKey(nowUtc)
        val prefs = getPrefs(context)
        val savedDay = prefs.getString(KEY_DAILY_DAY, "") ?: ""
        return if (savedDay == todayKey) prefs.getInt(KEY_DAILY_COUNT, 0) else 0
    }

    @Synchronized
    fun getLastPassEndedUtc(context: Context): Long {
        val nowUtc = ClockGuard.trustedNowUtc(context)
        val todayKey = TemporaryPassLogic.localDayKey(nowUtc)
        val prefs = getPrefs(context)
        val savedDay = prefs.getString(KEY_DAILY_DAY, "") ?: ""
        return if (savedDay == todayKey) prefs.getLong(KEY_LAST_PASS_ENDED_UTC, 0L) else 0L
    }

    private fun getPassState(context: Context, packageName: String): TemporaryPassState? {
        val prefs = getPrefs(context)
        val obj = loadPassMap(prefs).optJSONObject(packageName) ?: return null
        return parseState(packageName, obj)
    }

    private fun parseState(packageName: String, obj: JSONObject): TemporaryPassState {
        return TemporaryPassState(
            packageName = packageName,
            expiresAtUtc = obj.optLong("expiresAtUtc", 0L),
            intentText = obj.optString("intentText", ""),
            grantedMinutes = obj.optInt("grantedMinutes", PolicyConstants.PASS_DURATION_MINUTES),
            expiredNoticeConsumed = obj.optBoolean("expiredNoticeConsumed", false)
        )
    }

    private fun loadPassMap(prefs: android.content.SharedPreferences): JSONObject {
        val raw = prefs.getString(KEY_PASSES_JSON, null) ?: return JSONObject()
        return try {
            JSONObject(raw)
        } catch (_: Exception) {
            JSONObject()
        }
    }
}
