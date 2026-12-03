package com.mindfullock.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StrictModeGuardTest {

    private val protectedSystemPkgs = setOf(
        "com.android.settings",
        "com.google.android.packageinstaller"
    )

    @Test
    fun strictModeActivatesOnlyForNonDemoActiveDirectLock() {
        val realDirect = StrictModePolicy.RuleSummary(
            isDemo = false, isQuota = false, isScheduled = false, isCurrentlyBlocked = true
        )
        val expiredDirect = StrictModePolicy.RuleSummary(
            isDemo = false, isQuota = false, isScheduled = false, isCurrentlyBlocked = false
        )
        val scheduled = StrictModePolicy.RuleSummary(
            isDemo = false, isQuota = false, isScheduled = true, isCurrentlyBlocked = true
        )
        val quota = StrictModePolicy.RuleSummary(
            isDemo = false, isQuota = true, isScheduled = false, isCurrentlyBlocked = true
        )

        assertTrue(StrictModePolicy.isStrictModeActive(listOf(realDirect)))
        assertFalse(StrictModePolicy.isStrictModeActive(listOf(expiredDirect)))
        assertFalse(StrictModePolicy.isStrictModeActive(listOf(scheduled, quota)))
        assertFalse(StrictModePolicy.isStrictModeActive(emptyList()))
    }

    @Test
    fun demoDirectLockNeverTriggersStrictModeEvenWhenBlocked() {
        val demoDirect = StrictModePolicy.RuleSummary(
            isDemo = true, isQuota = false, isScheduled = false, isCurrentlyBlocked = true
        )
        val realDirect = StrictModePolicy.RuleSummary(
            isDemo = false, isQuota = false, isScheduled = false, isCurrentlyBlocked = true
        )

        assertFalse(StrictModePolicy.isStrictModeActive(listOf(demoDirect)))
        // Real lock mixed with demo lock still keeps strict mode active
        assertTrue(StrictModePolicy.isStrictModeActive(listOf(demoDirect, realDirect)))
    }

    @Test
    fun shouldBlockPackage_blocksProtectedOnlyWhenStrictActive() {
        assertTrue(StrictModePolicy.shouldBlockPackage("com.android.settings", true, protectedSystemPkgs))
        assertTrue(StrictModePolicy.shouldBlockPackage("com.google.android.packageinstaller", true, protectedSystemPkgs))
        assertFalse(StrictModePolicy.shouldBlockPackage("com.instagram.android", true, protectedSystemPkgs))
        assertFalse(StrictModePolicy.shouldBlockPackage("com.android.settings", false, protectedSystemPkgs))
        assertFalse(StrictModePolicy.shouldBlockPackage("", true, protectedSystemPkgs))
    }
}
