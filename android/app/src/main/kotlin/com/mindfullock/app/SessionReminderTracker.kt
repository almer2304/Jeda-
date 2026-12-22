package com.mindfullock.app

/**
 * Pure, testable tracker for the 20-minute Mindful Session Reminder on
 * Jadwal Harian (during free time) and Kuota Harian (while quota remains).
 *
 * - Triggers every 20 minutes (1200s); resets only after >= 5 minutes of break.
 * - Uses monotonic elapsed milliseconds so manual wall-clock changes cannot cheat it.
 */
class SessionReminderTracker {

    data class SessionState(
        var activeSeconds: Int = 0,
        var lastSeenElapsedMs: Long = 0L,
        var nextMilestoneSeconds: Int = NORMAL_THRESHOLD_SECONDS
    )

    private val sessions = HashMap<String, SessionState>()

    @Synchronized
    fun onTick(
        packageName: String,
        deltaSeconds: Int,
        nowElapsedMs: Long
    ): Int? {
        if (packageName.isEmpty() || deltaSeconds <= 0) return null

        val state = sessions.getOrPut(packageName) {
            SessionState(
                activeSeconds = 0,
                lastSeenElapsedMs = nowElapsedMs,
                nextMilestoneSeconds = NORMAL_THRESHOLD_SECONDS
            )
        }

        if (state.lastSeenElapsedMs > 0L) {
            val gapMs = nowElapsedMs - state.lastSeenElapsedMs
            if (gapMs >= NORMAL_BREAK_RESET_MILLIS) {
                state.activeSeconds = 0
                state.nextMilestoneSeconds = NORMAL_THRESHOLD_SECONDS
            }
        }

        state.activeSeconds += deltaSeconds
        state.lastSeenElapsedMs = nowElapsedMs

        if (state.activeSeconds >= state.nextMilestoneSeconds) {
            val milestone = (state.activeSeconds / NORMAL_THRESHOLD_SECONDS) * NORMAL_THRESHOLD_SECONDS
            state.nextMilestoneSeconds = milestone + NORMAL_THRESHOLD_SECONDS
            return milestone
        }
        return null
    }

    @Synchronized
    fun getActiveSeconds(packageName: String): Int = sessions[packageName]?.activeSeconds ?: 0

    @Synchronized
    fun resetPackage(packageName: String) {
        sessions.remove(packageName)
    }

    @Synchronized
    fun resetAll() {
        sessions.clear()
    }

    companion object {
        const val NORMAL_THRESHOLD_SECONDS = 20 * 60 // 20 minutes
        const val NORMAL_BREAK_RESET_MILLIS = 5L * 60L * 1000L // 5 minutes break to reset

        fun formatDurationLabel(seconds: Int): String {
            if (seconds < 60) {
                return "$seconds detik"
            }
            val minutes = seconds / 60
            return "$minutes menit"
        }
    }
}
