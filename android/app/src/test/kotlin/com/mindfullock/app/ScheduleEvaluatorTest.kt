package com.mindfullock.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class ScheduleEvaluatorTest {

    @Test
    fun sameDaySchedule_activatesStrictlyWithinWindowOnSelectedDays() {
        val workdays = setOf(
            Calendar.MONDAY,
            Calendar.TUESDAY,
            Calendar.WEDNESDAY,
            Calendar.THURSDAY,
            Calendar.FRIDAY
        )

        assertFalse(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.MONDAY, 8, 59))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.MONDAY, 9, 0))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.MONDAY, 13, 30))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.MONDAY, 17, 0))
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.MONDAY, 17, 1))
        // Sunday is not selected
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(9, 0, 17, 0, workdays, Calendar.SUNDAY, 12, 0))
    }

    @Test
    fun midnightCrossingSchedule_activatesBeforeMidnightAndSpillsToNextMorning() {
        val mondayOnly = setOf(Calendar.MONDAY)

        // Monday morning should NOT be active (Sunday not scheduled)
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.MONDAY, 5, 0))
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.MONDAY, 21, 59))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.MONDAY, 22, 0))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.MONDAY, 23, 59))

        // Tuesday early morning spillover from Monday night
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.TUESDAY, 0, 0))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.TUESDAY, 5, 59))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.TUESDAY, 6, 0))
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(22, 0, 6, 0, mondayOnly, Calendar.TUESDAY, 6, 1))
    }

    @Test
    fun sundayToMondayMidnightCrossing_wrapsCalendarDayCorrectly() {
        val sundayOnly = setOf(Calendar.SUNDAY)

        assertTrue(ScheduleEvaluator.isScheduleActiveAt(23, 0, 5, 0, sundayOnly, Calendar.SUNDAY, 23, 15))
        assertTrue(ScheduleEvaluator.isScheduleActiveAt(23, 0, 5, 0, sundayOnly, Calendar.MONDAY, 2, 30))
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(23, 0, 5, 0, sundayOnly, Calendar.MONDAY, 5, 1))
        assertFalse(ScheduleEvaluator.isScheduleActiveAt(23, 0, 5, 0, sundayOnly, Calendar.TUESDAY, 2, 30))
    }

    @Test
    fun millisUntilNextStart_calculatesExactWakeupDelay() {
        // 2026-11-30 is Monday
        val mondayAt1355 = Calendar.getInstance().apply {
            set(2026, Calendar.NOVEMBER, 30, 13, 55, 0)
            set(Calendar.MILLISECOND, 0)
        }

        // Same day 14:00 -> exactly 5 minutes (300,000 ms)
        val fiveMin = ScheduleEvaluator.millisUntilNextStart(14, 0, setOf(Calendar.MONDAY), mondayAt1355)
        assertEquals(5 * 60 * 1000L, fiveMin)

        // Next day (Tuesday 09:00) -> 19 hours 5 minutes
        val nextDay = ScheduleEvaluator.millisUntilNextStart(9, 0, setOf(Calendar.TUESDAY), mondayAt1355)
        assertEquals((19 * 60 + 5) * 60 * 1000L, nextDay)

        // Empty days -> null
        assertNull(ScheduleEvaluator.millisUntilNextStart(9, 0, emptySet(), mondayAt1355))
    }
}
