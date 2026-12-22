package com.mindfullock.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Pure, framework-free decision logic for Kunci Ketat (StrictModeGuard).
 * Easily unit-tested without Android mocks.
 */
object StrictModePolicy {
    data class RuleSummary(
        val isQuota: Boolean,
        val isScheduled: Boolean,
        val isCurrentlyBlocked: Boolean
    )

    /**
     * Kunci Ketat is active ONLY when at least one direct lock (detox penuh)
     * is currently blocking. Schedules and quotas never trigger Kunci Ketat.
     */
    fun isStrictModeActive(rules: List<RuleSummary>): Boolean {
        return rules.any { !it.isQuota && !it.isScheduled && it.isCurrentlyBlocked }
    }

    /**
     * Returns true iff Kunci Ketat is active and [packageName] is in the protected system set.
     */
    fun shouldBlockPackage(
        packageName: String,
        isStrictActive: Boolean,
        protectedPackages: Set<String>
    ): Boolean {
        if (!isStrictActive || packageName.isEmpty()) return false
        return protectedPackages.contains(packageName)
    }
}

/**
 * Dynamic anti-bypass guard for strict focus sessions (Kunci Ketat / detox penuh).
 * Works WITHOUT AccessibilityService by dynamically resolving the vendor-specific
 * Settings and package uninstaller activities via PackageManager.
 *
 * Active ONLY while strict mode is running (never permanent).
 */
object StrictModeGuard {

    @Volatile
    private var cachedProtectedPackages: Set<String>? = null

    /**
     * Dynamically resolves the device's Settings and Uninstaller packages without hard-coding.
     */
    fun getProtectedSystemPackages(context: Context): Set<String> {
        cachedProtectedPackages?.let { return it }

        val resolved = HashSet<String>()
        val pm = context.packageManager

        val intents = listOf(
            Intent(Settings.ACTION_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)),
            Intent(Intent.ACTION_DELETE, Uri.fromParts("package", context.packageName, null)),
            @Suppress("DEPRECATION")
            Intent(Intent.ACTION_UNINSTALL_PACKAGE, Uri.fromParts("package", context.packageName, null))
        )

        for (intent in intents) {
            try {
                val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pm.resolveActivity(intent, PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()))
                } else {
                    @Suppress("DEPRECATION")
                    pm.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
                }
                val pkg = info?.activityInfo?.packageName
                if (!pkg.isNullOrEmpty() && pkg != context.packageName && pkg != "android") {
                    resolved.add(pkg)
                }
            } catch (_: Exception) {}
        }

        cachedProtectedPackages = resolved
        return resolved
    }

    /**
     * Strict mode is active when a direct lock (Kunci Ketat / detox penuh) is active.
     */
    fun isStrictModeActive(@Suppress("UNUSED_PARAMETER") context: Context): Boolean {
        return BlockRulesManager.hasStrictLockActive()
    }

    /**
     * True while Mode Komitmen (Orang Terpercaya) is active on this device.
     */
    fun isCommitmentModeActive(context: Context): Boolean {
        return BlockRulesManager.getSafePrefs(context)
            ?.getBoolean("is_commitment_mode", false) ?: false
    }

    /**
     * Returns true if [packageName] should be blocked as an anti-bypass target right now.
     * Lifted temporarily when the Trusted Person has approved uninstalling Jeda.
     */
    fun shouldBlockSystemPackage(context: Context, packageName: String): Boolean {
        if (TemporaryPassManager.isUninstallApprovalActive(context)) {
            return false
        }
        return StrictModePolicy.shouldBlockPackage(
            packageName = packageName,
            isStrictActive = isStrictModeActive(context) || isCommitmentModeActive(context),
            protectedPackages = getProtectedSystemPackages(context)
        )
    }
}
