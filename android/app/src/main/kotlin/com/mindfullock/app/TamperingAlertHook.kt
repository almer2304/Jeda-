package com.mindfullock.app

/**
 * Local tampering event types for Level 1 permission revocations or unexpected service stops.
 */
enum class TamperingEventType {
    OVERLAY_REVOKED,
    USAGE_ACCESS_REVOKED,
    NOTIFICATIONS_REVOKED,
    SERVICE_STOPPED_UNEXPECTEDLY
}

/**
 * Extension hook for future Trusted Person alerting.
 * Intentionally no-op in this refactor; no network transmission is performed.
 */
interface TamperingAlertHook {
    fun onTamperingDetected(eventType: TamperingEventType, timestampMillis: Long)
}

object NoOpTamperingAlertHook : TamperingAlertHook {
    override fun onTamperingDetected(eventType: TamperingEventType, timestampMillis: Long) {
        // Reserved for future Trusted Person feature (local-only for now)
    }
}
