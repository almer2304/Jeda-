package com.mindfullock.app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Dedicated isolated FlutterActivity for T14b unlock requests ("Minta izin buka").
 *
 * Security & UX guarantees:
 * - Launched separately from MainActivity with initialRoute "/unlock-request".
 * - Back button ALWAYS sends user to Home (never to Dashboard or rule-edit screens).
 * - Measures and logs cold-start latency (launchElapsedMs -> first Flutter frame/call).
 */
class UnlockRequestActivity : FlutterActivity() {

    companion object {
        const val CHANNEL = "com.mindfullock/unlock_request"
        const val EXTRA_PACKAGE_NAME = "package_name"
        const val EXTRA_APP_LABEL = "app_label"
        const val EXTRA_LOCK_ID = "lock_id"
        const val EXTRA_RESTRICTION_KIND = "restriction_kind"
        const val EXTRA_IS_CHALLENGE = "is_challenge"
        const val EXTRA_IS_COMMITMENT = "is_commitment"
        const val EXTRA_LAUNCH_ELAPSED_MS = "launch_elapsed_ms"
    }

    private var activityCreatedElapsedMs: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        activityCreatedElapsedMs = SystemClock.elapsedRealtime()
        super.onCreate(savedInstanceState)
    }

    override fun getInitialRoute(): String = "/unlock-request"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getUnlockContext" -> {
                        val launchElapsed = intent?.getLongExtra(EXTRA_LAUNCH_ELAPSED_MS, activityCreatedElapsedMs)
                            ?: activityCreatedElapsedMs
                        val coldStartMs = (SystemClock.elapsedRealtime() - launchElapsed).coerceAtLeast(0L)
                        Log.i("JedaUnlockLatency", "UnlockRequestActivity ready in ${coldStartMs}ms")

                        val pkg = intent?.getStringExtra(EXTRA_PACKAGE_NAME) ?: ""
                        val appLabel = intent?.getStringExtra(EXTRA_APP_LABEL) ?: pkg
                        val lockId = intent?.getStringExtra(EXTRA_LOCK_ID) ?: ""
                        val kind = intent?.getStringExtra(EXTRA_RESTRICTION_KIND) ?: "schedule"
                        val isChallenge = intent?.getBooleanExtra(EXTRA_IS_CHALLENGE, false) ?: false
                        val isCommitment = intent?.getBooleanExtra(EXTRA_IS_COMMITMENT, false)
                            ?: (BlockRulesManager.getSafePrefs(this)?.getBoolean("is_commitment_mode", false) ?: false)

                        result.success(
                            mapOf(
                                "packageName" to pkg,
                                "appLabel" to appLabel,
                                "lockId" to lockId,
                                "restrictionKind" to kind,
                                "isChallenge" to isChallenge,
                                "isCommitmentMode" to isCommitment,
                                "coldStartMs" to coldStartMs,
                                "grantedPassesToday" to TemporaryPassManager.getGrantedPassesToday(this),
                                "lastPassEndedUtc" to TemporaryPassManager.getLastPassEndedUtc(this),
                                "trustedNowUtc" to ClockGuard.trustedNowUtc(this)
                            )
                        )
                    }
                    "grantTemporaryPass" -> {
                        val pkg = call.argument<String>("packageName")
                            ?: intent?.getStringExtra(EXTRA_PACKAGE_NAME)
                            ?: ""
                        val intentText = call.argument<String>("intentText") ?: ""
                        val durationMinutes = call.argument<Int>("durationMinutes")
                            ?: PolicyConstants.PASS_DURATION_MINUTES

                        val expiresAtUtc = TemporaryPassManager.grantPass(
                            context = this,
                            packageName = pkg,
                            intentText = intentText,
                            durationMinutes = durationMinutes
                        )
                        OverlayManager.getInstance(this).hideOverlay()
                        result.success(expiresAtUtc)

                        // Launch target app directly so user lands smoothly in the unlocked app
                        if (pkg.isNotEmpty()) {
                            try {
                                val launch = packageManager.getLaunchIntentForPackage(pkg)?.apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                if (launch != null) startActivity(launch)
                            } catch (_: Exception) {}
                        }
                        finishAndRemoveTask()
                    }
                    "grantUninstallApproval" -> {
                        val durationMinutes = call.argument<Int>("durationMinutes")
                            ?: PolicyConstants.PASS_DURATION_MINUTES
                        val expiresAtUtc = TemporaryPassManager.grantUninstallApproval(
                            context = this,
                            durationMinutes = durationMinutes
                        )
                        OverlayManager.getInstance(this).hideOverlay()
                        result.success(expiresAtUtc)

                        try {
                            val uninstallIntent = Intent(
                                Intent.ACTION_DELETE,
                                Uri.fromParts("package", packageName, null)
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(uninstallIntent)
                        } catch (_: Exception) {
                            try {
                                val appSettings = Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null)
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(appSettings)
                            } catch (_: Exception) {}
                        }
                        finishAndRemoveTask()
                    }
                    "cancelAndGoHome" -> {
                        result.success(null)
                        goHomeAndFinish()
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                e.printStackTrace()
                result.error("UNLOCK_ERROR", e.message, null)
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        goHomeAndFinish()
    }

    private fun goHomeAndFinish() {
        try {
            if (!JedaAccessibilityService.sendUserToHome()) {
                val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                    addCategory(Intent.CATEGORY_HOME)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                }
                startActivity(homeIntent)
            }
        } catch (_: Exception) {}
        finishAndRemoveTask()
    }
}
