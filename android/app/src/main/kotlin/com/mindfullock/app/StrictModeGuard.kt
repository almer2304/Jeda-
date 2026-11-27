package com.mindfullock.app

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Dynamic anti-bypass guard for strict focus sessions (detox penuh / Bodyguard).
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
     * Strict mode is active when a direct lock (detox penuh) is currently active
     * OR Bodyguard (Device Admin) is enabled alongside at least one active rule,
     * AND demo mode is NOT enabled.
     */
    fun isStrictModeActive(context: Context): Boolean {
        if (BlockRulesManager.isDemoModeEnabled(context)) return false
        if (BlockRulesManager.hasStrictLockActive()) return true

        return try {
            val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            val compName = ComponentName(context, JedaDeviceAdminReceiver::class.java)
            val isAdmin = dpm?.isAdminActive(compName) == true
            isAdmin && BlockRulesManager.hasCachedRules()
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Returns true if [packageName] should be blocked as an anti-bypass target right now.
     */
    fun shouldBlockSystemPackage(context: Context, packageName: String): Boolean {
        if (!isStrictModeActive(context)) return false
        return getProtectedSystemPackages(context).contains(packageName)
    }
}
