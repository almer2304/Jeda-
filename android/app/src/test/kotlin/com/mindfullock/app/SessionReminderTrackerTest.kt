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
            assertNull(tracker.onTick("com.example.social", 1, nowMs))
        }

        // 20m 00s -> triggers 1200s (20 menit)
        nowMs += 1_000L
        assertEquals(1200, tracker.onTick("com.example.social", 1, nowMs))

        // Another 19m 59s -> no trigger
        for (i in 1..1199) {
            nowMs += 1_000L
            assertNull(tracker.onTick("com.example.social", 1, nowMs))
        }

        // 40m 00s -> triggers 2400s (40 menit)
        nowMs += 1_000L
        assertEquals(2400, tracker.onTick("com.example.social", 1, nowMs))
    }

    @Test
    fun normalMode_shortBreakUnder5MinContinuesSession_break5MinOrMoreResets() {
        val tracker = SessionReminderTracker()
        var nowMs = 10_000L

        // Use for 18 minutes (1080s)
        assertNull(tracker.onTick("com.example.social", 1080, nowMs))
        assertEquals(1080, tracker.getActiveSeconds("com.example.social"))

        // Brief 4-minute break (< 5 min): session MUST continue, not reset
        nowMs += 4L * 60L * 1000L
        assertEquals(1200, tracker.onTick("com.example.social", 120, nowMs))

        // Real 5-minute break (>= 5 min): session MUST reset to 0
        nowMs += 5L * 60L * 1000L
        assertNull(tracker.onTick("com.example.social", 60, nowMs))
        assertEquals(60, tracker.getActiveSeconds("com.example.social"))
    }

    @Test
    fun formatDurationLabel_formatsSecondsAndMinutesCleanly() {
        assertEquals("45 detik", SessionReminderTracker.formatDurationLabel(45))
        assertEquals("20 menit", SessionReminderTracker.formatDurationLabel(1200))
        assertEquals("40 menit", SessionReminderTracker.formatDurationLabel(2400))
    }
}
