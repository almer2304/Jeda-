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
    fun strictModeActivatesOnlyForActiveDirectLock() {
        val realDirect = StrictModePolicy.RuleSummary(
            isQuota = false, isScheduled = false, isCurrentlyBlocked = true
        )
        val expiredDirect = StrictModePolicy.RuleSummary(
            isQuota = false, isScheduled = false, isCurrentlyBlocked = false
        )
        val scheduled = StrictModePolicy.RuleSummary(
            isQuota = false, isScheduled = true, isCurrentlyBlocked = true
        )
        val quota = StrictModePolicy.RuleSummary(
            isQuota = true, isScheduled = false, isCurrentlyBlocked = true
        )

        assertTrue(StrictModePolicy.isStrictModeActive(listOf(realDirect)))
        assertFalse(StrictModePolicy.isStrictModeActive(listOf(expiredDirect)))
        assertFalse(StrictModePolicy.isStrictModeActive(listOf(scheduled, quota)))
        assertFalse(StrictModePolicy.isStrictModeActive(emptyList()))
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
