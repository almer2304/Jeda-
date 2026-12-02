package com.mindfullock.app

/**
 * Pure quota elapsed-time calculator using monotonic elapsedRealtime deltas.
 * Prevents drift from fixed "+1 per tick" counting and caps spikes (e.g., after Doze wakeup)
 * to [MAX_SECONDS_PER_TICK].
 */
object QuotaTracker {
    const val MAX_SECONDS_PER_TICK: Int = 3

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
}
