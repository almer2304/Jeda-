package com.mindfullock.app

import org.junit.Assert.assertEquals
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
}
