package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TemporaryPassTest {

    @Test
    fun activePassUnblocksUntilExpiresAtUtcThenTriggersNoticeOnce() {
        val base = 1_764_800_000_000L
        val pass = TemporaryPassState(
            packageName = "com.instagram.android",
            expiresAtUtc = base + 10 * 60_000L,
            intentText = "Balas pesan penting dari kampus",
            grantedMinutes = 10,
            expiredNoticeConsumed = false
        )

        // Active at +5 minutes
        assertTrue(TemporaryPassLogic.isPassActive(pass, base + 5 * 60_000L))
        assertFalse(TemporaryPassLogic.hasUnconsumedExpiredNotice(pass, base + 5 * 60_000L))

        // Expired at +10 minutes -> blocks again and shows intent notice
        assertFalse(TemporaryPassLogic.isPassActive(pass, base + 10 * 60_000L))
        assertTrue(TemporaryPassLogic.hasUnconsumedExpiredNotice(pass, base + 10 * 60_000L))

        // Once consumed, notice does not repeat
        val consumed = pass.copy(expiredNoticeConsumed = true)
        assertFalse(TemporaryPassLogic.hasUnconsumedExpiredNotice(consumed, base + 11 * 60_000L))
    }

    @Test
    fun remainingPassesAndStreakStatusMatchThreePassPolicy() {
        assertEquals(3, TemporaryPassLogic.remainingPassesToday(0))
        assertEquals("Streak aman", TemporaryPassLogic.streakStatusLabel(0))
        assertEquals("Streak aman", TemporaryPassLogic.streakStatusLabel(1))
        assertEquals("Izin berikutnya memutus streak", TemporaryPassLogic.streakStatusLabel(2))
        assertEquals("Streak hari ini terputus", TemporaryPassLogic.streakStatusLabel(3))
        assertEquals(0, TemporaryPassLogic.remainingPassesToday(3))
        assertEquals(0, TemporaryPassLogic.remainingPassesToday(5))
    }
}
