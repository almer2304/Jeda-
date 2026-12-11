package com.mindfullock.app

/**
 * Pure, testable tracker for the 20-minute Mindful Session Reminder on
 * Jadwal Harian (during free time) and Kuota Harian (while quota remains).
 *
 * - Normal mode: triggers every 20 minutes (1200s); resets only after >= 5 minutes of break.
 * - Demo mode: triggers every 30 seconds; resets after >= 10 seconds of break.
 * - Uses monotonic elapsed milliseconds so manual wall-clock changes cannot cheat it.
 */
class SessionReminderTracker {

    data class SessionState(
        var activeSeconds: Int = 0,
        var lastSeenElapsedMs: Long = 0L,
        var nextMilestoneSeconds: Int = NORMAL_THRESHOLD_SECONDS,
        var lastDemoMode: Boolean = false
    )

    private val sessions = HashMap<String, SessionState>()

    @Synchronized
    fun onTick(
        packageName: String,
        deltaSeconds: Int,
        nowElapsedMs: Long,
        isDemoMode: Boolean
    ): Int? {
        if (packageName.isEmpty() || deltaSeconds <= 0) return null

        val threshold = if (isDemoMode) DEMO_THRESHOLD_SECONDS else NORMAL_THRESHOLD_SECONDS
        val breakResetMs = if (isDemoMode) DEMO_BREAK_RESET_MILLIS else NORMAL_BREAK_RESET_MILLIS

        val state = sessions.getOrPut(packageName) {
            SessionState(
                activeSeconds = 0,
                lastSeenElapsedMs = nowElapsedMs,
                nextMilestoneSeconds = threshold,
                lastDemoMode = isDemoMode
            )
        }

        // If Mode Demo was toggled between ticks, reset cleanly to the new scale
        if (state.lastDemoMode != isDemoMode) {
            state.activeSeconds = 0
            state.nextMilestoneSeconds = threshold
            state.lastDemoMode = isDemoMode
        } else if (state.lastSeenElapsedMs > 0L) {
            val gapMs = nowElapsedMs - state.lastSeenElapsedMs
            if (gapMs >= breakResetMs) {
                state.activeSeconds = 0
                state.nextMilestoneSeconds = threshold
            }
        }

        state.activeSeconds += deltaSeconds
        state.lastSeenElapsedMs = nowElapsedMs

        if (state.activeSeconds >= state.nextMilestoneSeconds) {
            val milestone = (state.activeSeconds / threshold) * threshold
            state.nextMilestoneSeconds = milestone + threshold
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

        const val DEMO_THRESHOLD_SECONDS = 30 // 30 seconds in Mode Demo
        const val DEMO_BREAK_RESET_MILLIS = 10L * 1000L // 10 seconds break in Mode Demo

        fun formatDurationLabel(seconds: Int, isDemoMode: Boolean): String {
            if (seconds < 60 || (isDemoMode && seconds % 60 != 0)) {
                return "$seconds detik"
            }
            val minutes = seconds / 60
            return "$minutes menit"
        }
    }
}
