package com.mindfullock.app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import com.mindfullock.app.detector.AccessibilityDetector

/**
 * Optional (Level 3) precision foreground detector backed by AccessibilityService.
 *
 * Privacy guarantees:
 * - canRetrieveWindowContent="false" (never reads screen text or view hierarchy).
 * - Only listens to TYPE_WINDOW_STATE_CHANGED.
 * - Dynamically scopes serviceInfo.packageNames to tracked/locked packages (+ strict mode targets).
 */
class JedaAccessibilityService : AccessibilityService() {

    companion object {
        const val ACTION_ACCESSIBILITY_STATE_CHANGED = "com.mindfullock.app.ACCESSIBILITY_STATE_CHANGED"

        @Volatile
        var isServiceRunning: Boolean = false
            private set

        @Volatile
        private var activeService: JedaAccessibilityService? = null

        fun sendUserToHome(): Boolean {
            return activeService?.performGlobalAction(GLOBAL_ACTION_HOME) ?: false
        }

        /**
         * Dynamically restricts AccessibilityService events to the currently tracked
         * packages (and Settings/installer packages if strict mode is active).
         */
        fun refreshScopedPackages(extraPackages: Set<String> = emptySet()) {
            val svc = activeService ?: return
            try {
                val tracked = HashSet<String>()
                tracked.addAll(BlockRulesManager.getTrackedPackages())
                tracked.addAll(extraPackages)

                val info = svc.serviceInfo ?: AccessibilityServiceInfo()
                info.eventTypes = AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED
                info.feedbackType = AccessibilityServiceInfo.FEEDBACK_GENERIC
                info.flags = AccessibilityServiceInfo.DEFAULT
                info.notificationTimeout = 50L
                // If there are tracked packages, restrict events strictly to them;
                // otherwise leave empty array so no unnecessary events are delivered.
                info.packageNames = tracked.toTypedArray()
                svc.serviceInfo = info
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        isServiceRunning = true
        activeService = this
        BlockRulesManager.loadRules(this)
        // Wake AppMonitorService automatically when OS binds AccessibilityService after boot/kill
        if (BlockRulesManager.hasCachedRules() && !AppMonitorService.isServiceRunning) {
            BootReceiver.ensureServicesRunning(this, isBootOrUnlockEvent = true)
        }
        val extras = if (StrictModeGuard.isStrictModeActive(this)) {
            StrictModeGuard.getProtectedSystemPackages(this)
        } else {
            emptySet()
        }
        refreshScopedPackages(extras)
        notifyStateChanged()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return
        }
        val pkg = event.packageName?.toString() ?: return
        if (pkg.isEmpty() || pkg == this.packageName || LauncherHelper.isSystemUi(pkg)) {
            return
        }
        AccessibilityDetector.dispatchPackageChanged(pkg)
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        isServiceRunning = false
        activeService = null
        notifyStateChanged()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        isServiceRunning = false
        activeService = null
        notifyStateChanged()
        super.onDestroy()
    }

    private fun notifyStateChanged() {
        try {
            LocalBroadcastManager.getInstance(this)
                .sendBroadcast(Intent(ACTION_ACCESSIBILITY_STATE_CHANGED))
        } catch (_: Exception) {}
    }
}
