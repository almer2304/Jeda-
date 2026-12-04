package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ResilienceTrackerTest {

    @Test
    fun detectDowntimeGap_returnsNullWhenBelowThresholdOrNoActiveRules() {
        val base = 1_764_800_000_000L

        // Below 15-minute threshold (14 min)
        assertNull(
            ResilienceLogic.detectDowntimeGap(
                lastAliveUtc = base,
                nowUtc = base + 14 * 60_000L,
                hasActiveRules = true,
                thresholdMinutes = 15L
            )
        )

        // Above threshold, but no active rules -> no alert
        assertNull(
            ResilienceLogic.detectDowntimeGap(
                lastAliveUtc = base,
                nowUtc = base + 120 * 60_000L,
                hasActiveRules = false,
                thresholdMinutes = 15L
            )
        )

        // Uninitialized or backward timestamp -> null
        assertNull(ResilienceLogic.detectDowntimeGap(0L, base, true, 15L))
        assertNull(ResilienceLogic.detectDowntimeGap(base, base - 60_000L, true, 15L))
    }

    @Test
    fun detectDowntimeGap_detectsGapAtAndAboveThresholdWithStopReason() {
        val base = 1_764_800_000_000L

        val gap = ResilienceLogic.detectDowntimeGap(
            lastAliveUtc = base,
            nowUtc = base + 125 * 60_000L,
            hasActiveRules = true,
            thresholdMinutes = 15L,
            lastStopReason = "onTaskRemoved"
        )
        assertNotNull(gap)
        assertEquals(125L, gap!!.gapMinutes)
        assertEquals("onTaskRemoved", gap.reason)
    }

    @Test
    fun formatNeutralDowntimeMessage_formatsMinutesAndRoundedHours() {
        assertEquals(
            "Perlindungan sempat terhenti sekitar 15 menit.",
            ResilienceLogic.formatNeutralDowntimeMessage(15L)
        )
        assertEquals(
            "Perlindungan sempat terhenti sekitar 59 menit.",
            ResilienceLogic.formatNeutralDowntimeMessage(59L)
        )
        assertEquals(
            "Perlindungan sempat terhenti sekitar 1 jam.",
            ResilienceLogic.formatNeutralDowntimeMessage(60L)
        )
        assertEquals(
            "Perlindungan sempat terhenti sekitar 2 jam.",
            ResilienceLogic.formatNeutralDowntimeMessage(125L)
        )
        assertEquals(
            "Perlindungan sempat terhenti sekitar 3 jam.",
            ResilienceLogic.formatNeutralDowntimeMessage(165L)
        )
    }

    @Test
    fun shouldFlushLastAlive_flushesEveryFiveMinutesOrWhenForced() {
        assertTrue(ResilienceLogic.shouldFlushLastAlive(0L, 1_000L))
        assertFalse(ResilienceLogic.shouldFlushLastAlive(10_000L, 10_000L + 4 * 60_000L))
        assertTrue(ResilienceLogic.shouldFlushLastAlive(10_000L, 10_000L + 5 * 60_000L))
        assertTrue(ResilienceLogic.shouldFlushLastAlive(10_000L, 11_000L, force = true))
    }
}
