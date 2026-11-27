package com.mindfullock.app.detector

import android.content.Context
import com.mindfullock.app.JedaAccessibilityService

/**
 * Selects the optimal active ForegroundDetector:
 * - Uses AccessibilityDetector when the opt-in AccessibilityService is connected.
 * - Falls back automatically to UsageStatsDetector when Accessibility is disabled.
 *
 * Ensures only one detector drives overlay triggering at any time.
 */
class DetectorSelector(context: Context) {

    private val usageStatsDetector = UsageStatsDetector(context)
    private val accessibilityDetector = AccessibilityDetector()

    @Volatile
    private var activeDetector: ForegroundDetector? = null

    @Volatile
    private var currentCallback: ((String) -> Unit)? = null

    @Synchronized
    fun start(onForegroundChanged: (packageName: String) -> Unit) {
        currentCallback = onForegroundChanged
        refreshActiveDetector()
    }

    @Synchronized
    fun refreshActiveDetector() {
        val cb = currentCallback ?: return
        val desired: ForegroundDetector = if (JedaAccessibilityService.isServiceRunning) {
            accessibilityDetector
        } else {
            usageStatsDetector
        }

        if (activeDetector === desired) {
            if (desired === usageStatsDetector) {
                usageStatsDetector.onRulesUpdated()
            }
            return
        }

        activeDetector?.stop()
        activeDetector = desired
        desired.start(cb)
    }

    fun isUsingAccessibility(): Boolean = activeDetector === accessibilityDetector

    @Synchronized
    fun stop() {
        activeDetector?.stop()
        activeDetector = null
        currentCallback = null
    }
}
