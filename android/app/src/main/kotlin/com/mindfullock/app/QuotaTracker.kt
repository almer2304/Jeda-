package com.mindfullock.app

/**
 * Pure quota logic:
 * 1. Monotonic elapsed-time calculation (caps spikes to [MAX_SECONDS_PER_TICK]).
 * 2. Same-day quota merge preserving native as source of truth: max(native, incoming).
 * 3. Periodic flush decision so SharedPreferences I/O happens every ~8s or on lifecycle boundaries.
 */
object QuotaTracker {
    const val MAX_SECONDS_PER_TICK: Int = 3
    const val DEFAULT_FLUSH_INTERVAL_MS: Long = 8_000L

    fun calculateElapsedSeconds(
        lastTickElapsedMs: Long,
        nowElapsedMs: Long,
        isScreenOn: Boolean,
        isTargetForeground: Boolean,
        maxSecondsPerTick: Int = MAX_SECONDS_PER_TICK
    ): Int {
        if (!isScreenOn || !isTargetForeground) return 0
        if (lastTickElapsedMs <= 0L || nowElapsedMs <= lastTickElapsedMs) return 0

        val deltaSeconds = ((nowElapsedMs - lastTickElapsedMs) / 1000L).toInt()
        return deltaSeconds.coerceIn(0, maxSecondsPerTick)
    }

    /**
     * Native is the source of truth for [usedTodaySeconds] on the same calendar day.
     * When Flutter pushes an updated rule list, keep max(native, incoming) if both refer
     * to the same day; otherwise accept incoming (e.g., after a day rollover or fresh rule).
     */
    fun mergeUsedTodaySeconds(
        nativeUsedSeconds: Int,
        incomingUsedSeconds: Int,
        nativeResetDate: String,
        incomingResetDate: String
    ): Int {
        val safeNative = nativeUsedSeconds.coerceAtLeast(0)
        val safeIncoming = incomingUsedSeconds.coerceAtLeast(0)
        if (nativeResetDate.isNotEmpty() && nativeResetDate == incomingResetDate) {
            return maxOf(safeNative, safeIncoming)
        }
        return safeIncoming
    }

    /**
     * Pure decision for when accumulated in-memory quota seconds should be persisted.
     */
    fun shouldFlushQuota(
        dirtySeconds: Int,
        lastFlushElapsedMs: Long,
        nowElapsedMs: Long,
        flushIntervalMs: Long = DEFAULT_FLUSH_INTERVAL_MS,
        forceFlush: Boolean = false
    ): Boolean {
        if (dirtySeconds <= 0) return false
        if (forceFlush) return true
        if (lastFlushElapsedMs <= 0L) return true
        return (nowElapsedMs - lastFlushElapsedMs) >= flushIntervalMs
    }
}
