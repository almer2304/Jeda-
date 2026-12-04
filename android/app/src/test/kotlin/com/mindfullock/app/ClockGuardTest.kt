package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ClockGuardTest {

    private class FakeClockSource(
        var wallMs: Long,
        var elapsedMs: Long,
        var boot: Int = 1
    ) : ClockSource {
        override fun wallTimeUtcMs(): Long = wallMs
        override fun elapsedRealtimeMs(): Long = elapsedMs
        override fun bootCount(): Int = boot
    }

    private class InMemoryAnchorStore : ClockAnchorStore {
        var anchor: ClockAnchor? = null
        val tamperEvents = mutableListOf<Pair<String, Long>>()

        override fun load(): ClockAnchor? = anchor
        override fun save(anchor: ClockAnchor) {
            this.anchor = anchor
        }
        override fun recordTamperEvent(action: String, trustedNowUtc: Long) {
            tamperEvents.add(Pair(action, trustedNowUtc))
        }
    }

    @Test
    fun ignoresManualForwardAndBackwardClockJumpsWithinSameBoot() {
        val baseWall = 1_764_800_000_000L
        val clock = FakeClockSource(wallMs = baseWall, elapsedMs = 10_000L, boot = 5)
        val store = InMemoryAnchorStore()
        val guard = ClockGuardCore(clock, store)

        // Initial anchor
        assertEquals(baseWall, guard.trustedNowUtc())

        // User advances wall clock by +48 hours while only 60s actually elapsed
        clock.wallMs = baseWall + 48L * 3600_000L
        clock.elapsedMs = 70_000L
        guard.onClockChangeEvent("android.intent.action.TIME_SET")
        assertEquals(baseWall + 60_000L, guard.trustedNowUtc())
        assertEquals(1, store.tamperEvents.size)

        // User rewinds wall clock by -24 hours while another 30s elapsed
        clock.wallMs = baseWall - 24L * 3600_000L
        clock.elapsedMs = 100_000L
        guard.onClockChangeEvent("android.intent.action.DATE_CHANGED")
        assertEquals(baseWall + 90_000L, guard.trustedNowUtc())
        assertEquals(2, store.tamperEvents.size)
    }

    @Test
    fun timezoneChangeDoesNotAffectTrustedUtc() {
        val baseWall = 1_764_800_000_000L
        val clock = FakeClockSource(wallMs = baseWall, elapsedMs = 5_000L, boot = 2)
        val store = InMemoryAnchorStore()
        val guard = ClockGuardCore(clock, store)

        assertEquals(baseWall, guard.trustedNowUtc())
        clock.elapsedMs = 15_000L
        guard.onClockChangeEvent("android.intent.action.TIMEZONE_CHANGED")
        assertEquals(baseWall + 10_000L, guard.trustedNowUtc())
    }

    @Test
    fun afterRebootNeverMovesBackwardEvenIfWallClockRewound() {
        val baseWall = 1_764_800_000_000L
        val clock = FakeClockSource(wallMs = baseWall, elapsedMs = 50_000L, boot = 3)
        val store = InMemoryAnchorStore()
        val guard = ClockGuardCore(clock, store)

        assertEquals(baseWall, guard.trustedNowUtc())
        // Advance 2 minutes so lastTrustedUtc persists
        clock.elapsedMs = 170_000L
        val beforeReboot = guard.trustedNowUtc()
        assertEquals(baseWall + 120_000L, beforeReboot)

        // Reboot with wall clock rewound by 10 hours
        clock.boot = 4
        clock.elapsedMs = 5_000L
        clock.wallMs = baseWall - 10L * 3600_000L

        val afterReboot = guard.trustedNowUtc()
        assertEquals(beforeReboot, afterReboot)
    }

    @Test
    fun serverTimeSyncReanchorsWhenDriftExceedsFiveMinutes() {
        val baseWall = 1_764_800_000_000L
        val clock = FakeClockSource(wallMs = baseWall, elapsedMs = 10_000L, boot = 1)
        val store = InMemoryAnchorStore()
        val guard = ClockGuardCore(clock, store)

        assertEquals(baseWall, guard.trustedNowUtc())

        // Small drift (2 minutes) -> does not re-anchor
        assertFalse(guard.syncServerTimeUtc(baseWall + 2L * 60_000L))

        // Large drift (15 minutes) -> re-anchors to authoritative server UTC
        val serverUtc = baseWall - 15L * 60_000L
        assertTrue(guard.syncServerTimeUtc(serverUtc))
        assertEquals(serverUtc, guard.trustedNowUtc())
    }
}
