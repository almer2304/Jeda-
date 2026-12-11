package com.mindfullock.app

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.SystemClock
import android.os.UserManager
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

object BlockRulesManager {
    private const val PREFS_NAME = "JedaNativePrefs"
    private const val KEY_BLOCKED_RULES = "blocked_rules_json"
    private const val KEY_DEMO_MODE = "demo_mode_enabled"
    private const val KEY_SESSION_REMINDER_ENABLED = "session_reminder_enabled"

    private val blockedRules = mutableListOf<JSONObject>()
    @Volatile
    private var lastLoadedJson: String? = null
    @Volatile
    private var lastQuotaTickMillis: Long = 0L
    @Volatile
    private var dirtyQuotaSeconds: Int = 0
    @Volatile
    private var lastQuotaFlushElapsedMs: Long = 0L

    fun isUserUnlocked(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val um = context.getSystemService(Context.USER_SERVICE) as? UserManager
                um?.isUserUnlocked ?: true
            } else {
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun getDeviceProtectedPrefs(context: Context): SharedPreferences? {
        return try {
            val appCtx = context.applicationContext ?: context
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                appCtx.createDeviceProtectedStorageContext().getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            } else {
                appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun getCredentialPrefsOrNull(context: Context): SharedPreferences? {
        if (!isUserUnlocked(context)) return null
        return try {
            val appCtx = context.applicationContext ?: context
            appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        } catch (_: Exception) {
            null
        }
    }

    fun getSafePrefs(context: Context): SharedPreferences? {
        return getCredentialPrefsOrNull(context) ?: getDeviceProtectedPrefs(context)
    }

    @Synchronized
    fun saveBlockedRulesJson(context: Context, jsonString: String, sync: Boolean = false) {
        try {
            val editor = getCredentialPrefsOrNull(context)?.edit()?.putString(KEY_BLOCKED_RULES, jsonString)
            if (sync) editor?.commit() else editor?.apply()
        } catch (_: Exception) {}
        try {
            val editor = getDeviceProtectedPrefs(context)?.edit()?.putString(KEY_BLOCKED_RULES, jsonString)
            if (sync) editor?.commit() else editor?.apply()
        } catch (_: Exception) {}
    }

    @Synchronized
    fun getBlockedRulesJson(context: Context): String? {
        val cePrefs = getCredentialPrefsOrNull(context)
        val dpPrefs = getDeviceProtectedPrefs(context)

        val ceJson = try { cePrefs?.getString(KEY_BLOCKED_RULES, null) } catch (_: Exception) { null }
        val dpJson = try { dpPrefs?.getString(KEY_BLOCKED_RULES, null) } catch (_: Exception) { null }

        if (!ceJson.isNullOrEmpty() && ceJson != "[]") {
            if (dpJson != ceJson) {
                try {
                    dpPrefs?.edit()?.putString(KEY_BLOCKED_RULES, ceJson)?.commit()
                } catch (_: Exception) {}
            }
            return ceJson
        }

        if (!dpJson.isNullOrEmpty() && dpJson != "[]") {
            if (cePrefs != null && ceJson != dpJson) {
                try {
                    cePrefs.edit().putString(KEY_BLOCKED_RULES, dpJson).commit()
                } catch (_: Exception) {}
            }
            return dpJson
        }

        return ceJson ?: dpJson
    }

    fun saveDemoModeEnabled(context: Context, enabled: Boolean) {
        try {
            getCredentialPrefsOrNull(context)?.edit()?.putBoolean(KEY_DEMO_MODE, enabled)?.commit()
        } catch (_: Exception) {}
        try {
            getDeviceProtectedPrefs(context)?.edit()?.putBoolean(KEY_DEMO_MODE, enabled)?.commit()
        } catch (_: Exception) {}
    }

    fun isDemoModeEnabled(context: Context): Boolean {
        val cePrefs = getCredentialPrefsOrNull(context)
        val dpPrefs = getDeviceProtectedPrefs(context)
        val ceVal = try { cePrefs?.getBoolean(KEY_DEMO_MODE, false) } catch (_: Exception) { null }
        val dpVal = try { dpPrefs?.getBoolean(KEY_DEMO_MODE, false) } catch (_: Exception) { null }
        return (ceVal == true) || (dpVal == true)
    }

    fun saveSessionReminderEnabled(context: Context, enabled: Boolean) {
        try {
            getCredentialPrefsOrNull(context)?.edit()?.putBoolean(KEY_SESSION_REMINDER_ENABLED, enabled)?.commit()
        } catch (_: Exception) {}
        try {
            getDeviceProtectedPrefs(context)?.edit()?.putBoolean(KEY_SESSION_REMINDER_ENABLED, enabled)?.commit()
        } catch (_: Exception) {}
    }

    fun isSessionReminderEnabled(context: Context?): Boolean {
        if (context == null) return true
        val cePrefs = getCredentialPrefsOrNull(context)
        val dpPrefs = getDeviceProtectedPrefs(context)
        if (cePrefs != null && cePrefs.contains(KEY_SESSION_REMINDER_ENABLED)) {
            return try { cePrefs.getBoolean(KEY_SESSION_REMINDER_ENABLED, true) } catch (_: Exception) { true }
        }
        if (dpPrefs != null && dpPrefs.contains(KEY_SESSION_REMINDER_ENABLED)) {
            return try { dpPrefs.getBoolean(KEY_SESSION_REMINDER_ENABLED, true) } catch (_: Exception) { true }
        }
        return true // Default ON
    }

    /**
     * Returns true when [packageName] is registered under Jadwal Harian or Kuota Harian
     * and is currently NOT blocked (free time / remaining quota).
     */
    @Synchronized
    fun isEligibleForSessionReminder(packageName: String, context: Context? = null): Boolean {
        if (packageName.isEmpty()) return false
        if (context != null && !isCacheInitialized) {
            loadRules(context)
        }
        val hasScheduleOrQuota = blockedRules.any { rule ->
            rule.optString("packageName") == packageName &&
                (rule.optBoolean("isScheduled", false) || rule.optBoolean("isQuota", false))
        }
        if (!hasScheduleOrQuota) return false
        return !isAppBlocked(packageName, context)
    }

    private fun getTodayDateString(trustedNowUtc: Long): String {
        val calendar = Calendar.getInstance().apply { timeInMillis = trustedNowUtc }
        val year = calendar.get(Calendar.YEAR)
        val month = calendar.get(Calendar.MONTH) + 1
        val day = calendar.get(Calendar.DAY_OF_MONTH)
        return String.format("%04d-%02d-%02d", year, month, day)
    }

    @Synchronized
    fun checkAndResetDailyQuotas(context: Context? = null) {
        val todayStr = getTodayDateString(ClockGuard.trustedNowUtc(context))
        var updated = false
        for (rule in blockedRules) {
            if (rule.optBoolean("isQuota", false)) {
                val lastResetDate = rule.optString("lastResetDate", "")
                if (lastResetDate != todayStr) {
                    rule.put("usedTodaySeconds", 0)
                    rule.put("lastResetDate", todayStr)
                    updated = true
                }
            }
        }
        if (updated && context != null) {
            try {
                val jsonArray = JSONArray(blockedRules)
                val newJson = jsonArray.toString()
                lastLoadedJson = newJson
                saveBlockedRulesJson(context, newJson)

                val intent = Intent("QUOTA_RESET_EVENT")
                LocalBroadcastManager.getInstance(context).sendBroadcast(intent)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    @Synchronized
    fun loadRules(context: Context) {
        try {
            val jsonString = getBlockedRulesJson(context)
            if (jsonString != null) {
                if (jsonString != lastLoadedJson || blockedRules.isEmpty()) {
                    updateRules(jsonString)
                }
            }
            checkAndResetDailyQuotas(context)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    @Synchronized
    fun serializeRulesJson(): String {
        return JSONArray(blockedRules).toString()
    }

    @Synchronized
    fun updateRules(jsonString: String) {
        try {
            // Snapshot existing native quota usage so same-day updates never regress usedTodaySeconds
            val existingQuotas = HashMap<String, Pair<Int, String>>()
            for (existing in blockedRules) {
                if (existing.optBoolean("isQuota", false)) {
                    val key = existing.optString("quotaId").ifEmpty { existing.optString("packageName") }
                    if (key.isNotEmpty()) {
                        val used = existing.optInt("usedTodaySeconds", 0)
                        val resetDate = existing.optString("lastResetDate", "")
                        val prev = existingQuotas[key]
                        if (prev == null || used > prev.first) {
                            existingQuotas[key] = Pair(used, resetDate)
                        }
                    }
                }
            }

            val array = JSONArray(jsonString)
            blockedRules.clear()
            for (i in 0 until array.length()) {
                val obj = array.getJSONObject(i)
                if (obj.optBoolean("isQuota", false)) {
                    val key = obj.optString("quotaId").ifEmpty { obj.optString("packageName") }
                    val nativeSnap = existingQuotas[key]
                    if (nativeSnap != null) {
                        val merged = QuotaTracker.mergeUsedTodaySeconds(
                            nativeUsedSeconds = nativeSnap.first,
                            incomingUsedSeconds = obj.optInt("usedTodaySeconds", 0),
                            nativeResetDate = nativeSnap.second,
                            incomingResetDate = obj.optString("lastResetDate", "")
                        )
                        obj.put("usedTodaySeconds", merged)
                    }
                }
                blockedRules.add(obj)
            }
            lastLoadedJson = serializeRulesJson()
            isCacheInitialized = true
            checkAndResetDailyQuotas(null)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    @Volatile
    private var isCacheInitialized: Boolean = false

    @Synchronized
    fun hasCachedRules(): Boolean = blockedRules.isNotEmpty()

    /**
     * True if any cached rule requires active foreground polling right now:
     * any quota rule (needs usage tracking), any active direct lock, or any currently active scheduled lock.
     */
    @Synchronized
    fun hasActiveRuleNow(context: Context? = null): Boolean {
        val trustedNow = ClockGuard.trustedNowUtc(context)
        val reminderOn = isSessionReminderEnabled(context)
        for (rule in blockedRules) {
            if (rule.optBoolean("isQuota", false)) return true
            if (reminderOn && rule.optBoolean("isScheduled", false)) return true
            if (checkRuleBlocked(rule, trustedNow)) return true
        }
        return false
    }

    /**
     * Cheaply computes milliseconds until the earliest upcoming scheduled lock start.
     * Uses ClockGuard trustedNow so manual wall-clock tampering cannot skip schedules.
     */
    @Synchronized
    fun millisUntilNextScheduledStart(context: Context? = null): Long? {
        val now = Calendar.getInstance().apply { timeInMillis = ClockGuard.trustedNowUtc(context) }
        var earliest: Long? = null
        for (rule in blockedRules) {
            if (!rule.optBoolean("isScheduled", false)) continue
            val daysArray = rule.optJSONArray("days") ?: continue
            val days = HashSet<Int>()
            for (i in 0 until daysArray.length()) {
                days.add(daysArray.getInt(i))
            }
            val ms = ScheduleEvaluator.millisUntilNextStart(
                startHour = rule.optInt("startHour", -1),
                startMinute = rule.optInt("startMinute", -1),
                days = days,
                now = now
            )
            if (ms != null && (earliest == null || ms < earliest)) {
                earliest = ms
            }
        }
        return earliest
    }

    @Synchronized
    fun getTrackedPackages(): Set<String> {
        val packages = HashSet<String>()
        for (rule in blockedRules) {
            val pkg = rule.optString("packageName")
            if (pkg.isNotEmpty()) packages.add(pkg)
        }
        return packages
    }

    @Synchronized
    fun hasNonDemoRules(): Boolean {
        return blockedRules.any { !it.optBoolean("isDemo", false) }
    }

    @Synchronized
    fun hasStrictLockActive(): Boolean {
        for (rule in blockedRules) {
            // Strict mode applies ONLY when a real (non-demo) direct lock (detox penuh) is currently active
            if (rule.optBoolean("isDemo", false)) continue
            if (!rule.optBoolean("isQuota", false) && !rule.optBoolean("isScheduled", false)) {
                if (checkRuleBlocked(rule)) return true
            }
        }
        return false
    }

    @Synchronized
    fun invalidateCache(context: Context? = null) {
        isCacheInitialized = false
        lastLoadedJson = null
        if (context != null) {
            loadRules(context)
        }
    }

    @Synchronized
    fun getRuleForPackage(packageName: String): JSONObject? {
        var fallback: JSONObject? = null
        for (rule in blockedRules) {
            if (rule.optString("packageName") == packageName) {
                if (checkRuleBlocked(rule)) {
                    return rule
                }
                if (fallback == null) {
                    fallback = rule
                }
            }
        }
        return fallback
    }

    @Synchronized
    fun isAppBlocked(packageName: String, context: Context? = null): Boolean {
        if (context != null && !isCacheInitialized) {
            loadRules(context)
        } else {
            checkAndResetDailyQuotas(context)
        }

        val trustedNow = ClockGuard.trustedNowUtc(context)
        val hasTempPass = TemporaryPassManager.isPassActive(context, packageName, trustedNow)

        for (rule in blockedRules) {
            if (rule.optString("packageName") == packageName) {
                if (checkRuleBlocked(rule, trustedNow)) {
                    // Challenge-linked locks are NEVER bypassed by a temporary pass
                    if (rule.optBoolean("isChallenge", false)) {
                        return true
                    }
                    // Non-challenge Schedule, Quota, and Detox Penuh honor active 10-min TemporaryPass
                    if (!hasTempPass) {
                        return true
                    }
                }
            }
        }
        return false
    }

    @Synchronized
    fun hasAnyActiveRules(context: Context): Boolean {
        loadRules(context)
        return blockedRules.isNotEmpty()
    }

    private fun checkRuleBlocked(rule: JSONObject, trustedNowUtc: Long = System.currentTimeMillis()): Boolean {
        val isQuota = rule.optBoolean("isQuota", false)
        if (isQuota) {
            val emergencyUntilMillis = rule.optLong("emergencyUntilMillis", 0)
            if (trustedNowUtc < emergencyUntilMillis) {
                return false // Emergency pass active
            }
            val dailyQuotaSeconds = rule.optInt("dailyQuotaSeconds", 0)
            val usedTodaySeconds = rule.optInt("usedTodaySeconds", 0)
            return usedTodaySeconds >= dailyQuotaSeconds
        }

        val isScheduled = rule.optBoolean("isScheduled", false)
        if (isScheduled) {
            val calendar = Calendar.getInstance().apply { timeInMillis = trustedNowUtc }
            val daysArray = rule.optJSONArray("days") ?: JSONArray()
            val days = HashSet<Int>()
            for (i in 0 until daysArray.length()) {
                days.add(daysArray.getInt(i))
            }
            return ScheduleEvaluator.isScheduleActiveAt(
                startHour = rule.optInt("startHour"),
                startMinute = rule.optInt("startMinute"),
                endHour = rule.optInt("endHour"),
                endMinute = rule.optInt("endMinute"),
                days = days,
                dayOfWeek = calendar.get(Calendar.DAY_OF_WEEK),
                hourOfDay = calendar.get(Calendar.HOUR_OF_DAY),
                minute = calendar.get(Calendar.MINUTE)
            )
        } else {
            val endTime = rule.optLong("endTimeMillis", 0)
            if (endTime == 0L || trustedNowUtc < endTime) {
                return true
            }
        }
        return false
    }

    @Synchronized
    fun flushPendingQuotaUsage(context: Context?) {
        if (context == null || dirtyQuotaSeconds <= 0) return
        val nowElapsed = SystemClock.elapsedRealtime()
        if (!QuotaTracker.shouldFlushQuota(dirtyQuotaSeconds, lastQuotaFlushElapsedMs, nowElapsed, forceFlush = true)) {
            return
        }
        try {
            val newJson = serializeRulesJson()
            lastLoadedJson = newJson
            saveBlockedRulesJson(context, newJson, sync = false)
            dirtyQuotaSeconds = 0
            lastQuotaFlushElapsedMs = nowElapsed
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    @Synchronized
    fun incrementQuotaUsage(packageName: String, seconds: Int, context: Context? = null) {
        val now = System.currentTimeMillis()
        if (now - lastQuotaTickMillis < 850L) {
            return // Debounce rapid duplicate ticks
        }
        lastQuotaTickMillis = now

        if (context != null && !isCacheInitialized) {
            loadRules(context)
        } else {
            checkAndResetDailyQuotas(context)
        }

        var updated = false
        for (rule in blockedRules) {
            if (rule.optString("packageName") == packageName && rule.optBoolean("isQuota", false)) {
                val current = rule.optInt("usedTodaySeconds", 0)
                rule.put("usedTodaySeconds", current + seconds)
                updated = true
            }
        }
        if (updated && context != null) {
            dirtyQuotaSeconds += seconds
            val nowElapsed = SystemClock.elapsedRealtime()
            if (QuotaTracker.shouldFlushQuota(dirtyQuotaSeconds, lastQuotaFlushElapsedMs, nowElapsed)) {
                try {
                    val newJson = serializeRulesJson()
                    lastLoadedJson = newJson
                    saveBlockedRulesJson(context, newJson, sync = false)
                    dirtyQuotaSeconds = 0
                    lastQuotaFlushElapsedMs = nowElapsed
                } catch (e: Exception) {
                    e.printStackTrace()
                }
            }
            try {
                val intent = Intent("QUOTA_USAGE_TICK")
                intent.putExtra("package_name", packageName)
                intent.putExtra("seconds", seconds)
                LocalBroadcastManager.getInstance(context).sendBroadcast(intent)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }
}
