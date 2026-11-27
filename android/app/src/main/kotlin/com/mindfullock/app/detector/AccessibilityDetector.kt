package com.mindfullock.app.detector

/**
 * Event-driven foreground detector backed by JedaAccessibilityService (opt-in Level 3).
 * Receives TYPE_WINDOW_STATE_CHANGED package names without reading screen content.
 */
class AccessibilityDetector : ForegroundDetector {

    companion object {
        @Volatile
        private var listener: ((String) -> Unit)? = null

        @Volatile
        private var isActive: Boolean = false

        fun dispatchPackageChanged(packageName: String) {
            if (!isActive || packageName.isEmpty()) return
            listener?.invoke(packageName)
        }
    }

    override fun start(onForegroundChanged: (packageName: String) -> Unit) {
        listener = onForegroundChanged
        isActive = true
    }

    override fun stop() {
        isActive = false
        listener = null
    }
}
