package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SessionReminderTrackerTest {

    @Test
    fun normalMode_triggersAt20MinutesAndRepeatsAt40Minutes() {
        val tracker = SessionReminderTracker()
        var nowMs = 1_000L

        // 19m 59s -> no trigger yet
        for (i in 1..1199) {
            nowMs += 1_000L
            assertNull(tracker.onTick("com.example.social", 1, nowMs, isDemoMode = false))
        }

        // 20m 00s -> triggers 1200s (20 menit)
        nowMs += 1_000L
        assertEquals(1200, tracker.onTick("com.example.social", 1, nowMs, isDemoMode = false))

        // Another 19m 59s -> no trigger
        for (i in 1..1199) {
            nowMs += 1_000L
            assertNull(tracker.onTick("com.example.social", 1, nowMs, isDemoMode = false))
        }

        // 40m 00s -> triggers 2400s (40 menit)
        nowMs += 1_000L
        assertEquals(2400, tracker.onTick("com.example.social", 1, nowMs, isDemoMode = false))
    }

    @Test
    fun normalMode_shortBreakUnder5MinContinuesSession_break5MinOrMoreResets() {
        val tracker = SessionReminderTracker()
        var nowMs = 10_000L

        // Use for 18 minutes (1080s)
        assertNull(tracker.onTick("com.example.social", 1080, nowMs, isDemoMode = false))
        assertEquals(1080, tracker.getActiveSeconds("com.example.social"))

        // Brief 4-minute break (< 5 min): session MUST continue, not reset
        nowMs += 4L * 60L * 1000L
        assertEquals(1200, tracker.onTick("com.example.social", 120, nowMs, isDemoMode = false))

        // Real 5-minute break (>= 5 min): session MUST reset to 0
        nowMs += 5L * 60L * 1000L
        assertNull(tracker.onTick("com.example.social", 60, nowMs, isDemoMode = false))
        assertEquals(60, tracker.getActiveSeconds("com.example.social"))
    }

    @Test
    fun demoMode_triggersAt30SecondsAndResetsAfter10SecondBreak() {
        val tracker = SessionReminderTracker()
        var nowMs = 5_000L

        assertNull(tracker.onTick("com.example.demo", 20, nowMs, isDemoMode = true))

        // 5-second break (< 10s) -> continues and triggers at 30s
        nowMs += 5_000L
        assertEquals(30, tracker.onTick("com.example.demo", 10, nowMs, isDemoMode = true))

        // 10-second break (>= 10s) -> resets
        nowMs += 10_000L
        assertNull(tracker.onTick("com.example.demo", 15, nowMs, isDemoMode = true))
        assertEquals(15, tracker.getActiveSeconds("com.example.demo"))
    }

    @Test
    fun formatDurationLabel_formatsSecondsAndMinutesCleanly() {
        assertEquals("30 detik", SessionReminderTracker.formatDurationLabel(30, isDemoMode = true))
        assertEquals("1 menit", SessionReminderTracker.formatDurationLabel(60, isDemoMode = true))
        assertEquals("90 detik", SessionReminderTracker.formatDurationLabel(90, isDemoMode = true))
        assertEquals("20 menit", SessionReminderTracker.formatDurationLabel(1200, isDemoMode = false))
        assertEquals("40 menit", SessionReminderTracker.formatDurationLabel(2400, isDemoMode = false))
    }
}
