package com.mindfullock.app

/**
 * Single source of truth for Jeda behavioral policy constants (Kotlin native side).
 * Keep in sync with `lib/core/policy/policy_constants.dart`.
 */
object PolicyConstants {
    // T14 — Temporary unlock pass ladder
    const val MAX_PASSES_PER_DAY: Int = 3
    const val PASS_DURATION_MINUTES: Int = 10
    val BREATH_PAUSE_SECONDS: IntArray = intArrayOf(10, 30, 60)
    const val DEMO_BREATH_PAUSE_SECONDS: Int = 3
    const val CLEAN_DAY_MAX_PASSES: Int = 2
    const val MIN_GAP_BETWEEN_PASSES_MINUTES: Int = 10

    // Written intent validation
    const val INTENT_MIN_CHARS: Int = 15
    const val INTENT_MIN_WORDS: Int = 3

    // T13 — Asymmetric rule loosening & cooldowns
    const val LOOSEN_SMALL_WAIT_HOURS: Int = 24
    const val LOOSEN_BIG_WAIT_HOURS: Int = 72
    const val DEMO_LOOSEN_SMALL_WAIT_MINUTES: Int = 1
    const val DEMO_LOOSEN_BIG_WAIT_MINUTES: Int = 2
    const val LOOSEN_BIG_THRESHOLD: Double = 0.5
    const val LOOSEN_CONFIRM_WINDOW_HOURS: Int = 24
    const val LOOSEN_MIN_DAYS_BETWEEN_APPROVED: Int = 4
    const val GRACE_PERIOD_MINUTES: Int = 5

    // T15 — Trusted person & heartbeat
    const val TRUSTED_REMOVAL_COOLDOWN_HOURS: Int = 72
    const val DEMO_TRUSTED_REMOVAL_COOLDOWN_MINUTES: Int = 2
    const val UNLOCK_REQUEST_TTL_MINUTES: Int = 15
    const val UNLOCK_REQUESTS_PER_DAY: Int = 5
    const val HEARTBEAT_STALE_HOURS: Int = 8

    // ClockGuard server-time drift threshold
    const val CLOCK_DRIFT_THRESHOLD_MS: Long = 5 * 60 * 1000L

    // Service resilience & downtime detection
    const val SERVICE_DOWNTIME_ALERT_THRESHOLD_MINUTES: Long = 15L
    const val LAST_ALIVE_FLUSH_INTERVAL_MS: Long = 5 * 60 * 1000L
}
