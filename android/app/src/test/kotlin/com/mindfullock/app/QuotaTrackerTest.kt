package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class QuotaTrackerTest {

    @Test
    fun calculatesExactSecondsWithinCapWhenScreenOnAndForeground() {
        assertEquals(1, QuotaTracker.calculateElapsedSeconds(10_000L, 11_050L, isScreenOn = true, isTargetForeground = true))
        assertEquals(2, QuotaTracker.calculateElapsedSeconds(10_000L, 12_400L, isScreenOn = true, isTargetForeground = true))
        assertEquals(3, QuotaTracker.calculateElapsedSeconds(10_000L, 13_000L, isScreenOn = true, isTargetForeground = true))
    }

    @Test
    fun capsLargeElapsedDeltaAtMaxThreeSecondsPerTick() {
        assertEquals(3, QuotaTracker.calculateElapsedSeconds(10_000L, 25_000L, isScreenOn = true, isTargetForeground = true))
    }

    @Test
    fun returnsZeroWhenScreenOffOrNotInForeground() {
        assertEquals(0, QuotaTracker.calculateElapsedSeconds(10_000L, 12_000L, isScreenOn = false, isTargetForeground = true))
        assertEquals(0, QuotaTracker.calculateElapsedSeconds(10_000L, 12_000L, isScreenOn = true, isTargetForeground = false))
    }

    @Test
    fun returnsZeroOnUninitializedOrNonAdvancingTimestamp() {
        assertEquals(0, QuotaTracker.calculateElapsedSeconds(0L, 12_000L, isScreenOn = true, isTargetForeground = true))
        assertEquals(0, QuotaTracker.calculateElapsedSeconds(12_000L, 12_000L, isScreenOn = true, isTargetForeground = true))
        assertEquals(0, QuotaTracker.calculateElapsedSeconds(12_000L, 11_000L, isScreenOn = true, isTargetForeground = true))
    }

    @Test
    fun mergeUsedTodaySeconds_preservesMaxOnSameDayAndResetsOnNewDay() {
        // Same day: native ahead of Flutter -> keep native
        assertEquals(180, QuotaTracker.mergeUsedTodaySeconds(180, 120, "2026-12-03", "2026-12-03"))
        // Same day: Flutter ahead of native -> keep incoming
        assertEquals(240, QuotaTracker.mergeUsedTodaySeconds(180, 240, "2026-12-03", "2026-12-03"))
        // Day rolled over -> accept incoming (0)
        assertEquals(0, QuotaTracker.mergeUsedTodaySeconds(180, 0, "2026-12-02", "2026-12-03"))
        // Native uninitialized -> accept incoming
        assertEquals(45, QuotaTracker.mergeUsedTodaySeconds(0, 45, "", "2026-12-03"))
    }

    @Test
    fun shouldFlushQuota_respectsIntervalAndForceBoundaries() {
        // Nothing dirty -> never flush
        assertFalse(QuotaTracker.shouldFlushQuota(0, 1_000L, 20_000L, forceFlush = true))
        // Dirty + forceFlush (app switch / screen off / destroy) -> always flush
        assertTrue(QuotaTracker.shouldFlushQuota(2, 10_000L, 11_000L, forceFlush = true))
        // Initial flush (lastFlushElapsedMs == 0) -> flush
        assertTrue(QuotaTracker.shouldFlushQuota(1, 0L, 5_000L))
        // Before 8s interval -> defer flush
        assertFalse(QuotaTracker.shouldFlushQuota(5, 10_000L, 17_999L, flushIntervalMs = 8_000L))
        // At/after 8s interval -> flush
        assertTrue(QuotaTracker.shouldFlushQuota(8, 10_000L, 18_000L, flushIntervalMs = 8_000L))
    }
}
