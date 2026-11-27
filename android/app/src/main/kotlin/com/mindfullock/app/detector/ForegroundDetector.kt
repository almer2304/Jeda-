package com.mindfullock.app.detector

/**
 * Strategy interface for detecting the currently active foreground application.
 * Allows switching seamlessly between UsageStats polling (default, Level 1)
 * and Accessibility events (opt-in precision mode, Level 3).
 */
interface ForegroundDetector {
    fun start(onForegroundChanged: (packageName: String) -> Unit)
    fun stop()
}
