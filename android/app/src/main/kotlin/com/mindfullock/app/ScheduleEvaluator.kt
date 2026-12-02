package com.mindfullock.app

import java.util.Calendar

/**
 * Pure, deterministic evaluator for scheduled lock intervals (including midnight-crossing
 * schedules) and cheap next-boundary wakeup calculation.
 */
object ScheduleEvaluator {

    /**
     * Evaluates whether a scheduled lock interval is active at the given [dayOfWeek]
     * (Calendar.SUNDAY=1 .. Calendar.SATURDAY=7), [hourOfDay] (0..23), and [minute] (0..59).
     */
    fun isScheduleActiveAt(
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int,
        days: Set<Int>,
        dayOfWeek: Int,
        hourOfDay: Int,
        minute: Int
    ): Boolean {
        if (days.isEmpty()) return false

        val currentMin = hourOfDay * 60 + minute
        val startMin = startHour * 60 + startMinute
        val endMin = endHour * 60 + endMinute

        return if (startMin <= endMin) {
            // Standard same-day window (e.g. 09:00..17:00)
            days.contains(dayOfWeek) && currentMin in startMin..endMin
        } else {
            // Midnight-crossing window (e.g. 22:00..06:00)
            // Part A: Started today before midnight
            if (days.contains(dayOfWeek) && currentMin >= startMin) {
                true
            } else {
                // Part B: Started yesterday and ends today after midnight
                val prevDay = if (dayOfWeek == Calendar.SUNDAY) Calendar.SATURDAY else dayOfWeek - 1
                days.contains(prevDay) && currentMin <= endMin
            }
        }
    }

    /**
     * Computes milliseconds until the next scheduled start time from [now],
     * searching up to 7 days ahead. Returns null if [days] is empty.
     */
    fun millisUntilNextStart(
        startHour: Int,
        startMinute: Int,
        days: Set<Int>,
        now: Calendar
    ): Long? {
        if (days.isEmpty() || startHour !in 0..23 || startMinute !in 0..59) return null

        val nowMillis = now.timeInMillis
        for (dayOffset in 0..7) {
            val candidate = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, dayOffset)
                set(Calendar.HOUR_OF_DAY, startHour)
                set(Calendar.MINUTE, startMinute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (days.contains(candidate.get(Calendar.DAY_OF_WEEK)) && candidate.timeInMillis > nowMillis) {
                return candidate.timeInMillis - nowMillis
            }
        }
        return null
    }
}
