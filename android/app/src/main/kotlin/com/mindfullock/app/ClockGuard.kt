package com.mindfullock.app

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import kotlin.math.abs

/**
 * Pure, testable core for monotonic wall-clock protection (T13d).
 *
 * - Within the same boot: `anchorWallUtc + (elapsedNow - anchorElapsedMs)` — immune to
 *   both forward and backward manual clock/timezone changes.
 * - Across reboots: `max(wallNow, lastTrustedUtc)` — never moves backward.
 * - Online server-time sync: if drift exceeds [PolicyConstants.CLOCK_DRIFT_THRESHOLD_MS],
 *   re-anchors to authoritative server UTC time.
 */
data class ClockAnchor(
    val anchorWallUtc: Long,
    val anchorElapsedMs: Long,
    val bootCount: Int,
    val lastTrustedUtc: Long
)

interface ClockSource {
    fun wallTimeUtcMs(): Long
    fun elapsedRealtimeMs(): Long
    fun bootCount(): Int
}

interface ClockAnchorStore {
    fun load(): ClockAnchor?
    fun save(anchor: ClockAnchor)
    fun recordTamperEvent(action: String, trustedNowUtc: Long)
}

class ClockGuardCore(
    private val source: ClockSource,
    private val store: ClockAnchorStore
) {
    @Synchronized
    fun trustedNowUtc(): Long {
        val wallNow = source.wallTimeUtcMs()
        val elapsedNow = source.elapsedRealtimeMs()
        val currentBoot = source.bootCount()
        val existing = store.load()

        if (existing == null) {
            val initAnchor = ClockAnchor(
                anchorWallUtc = wallNow,
                anchorElapsedMs = elapsedNow,
                bootCount = currentBoot,
                lastTrustedUtc = wallNow
            )
            store.save(initAnchor)
            return wallNow
        }

        val sameBoot = existing.bootCount == currentBoot && elapsedNow >= existing.anchorElapsedMs
        return if (sameBoot) {
            val computed = existing.anchorWallUtc + (elapsedNow - existing.anchorElapsedMs)
            val trusted = maxOf(computed, existing.lastTrustedUtc)
            // Persist periodically (>= 30s advance) to avoid excessive I/O while keeping lastTrusted fresh
            if (trusted - existing.lastTrustedUtc >= 30_000L) {
                store.save(existing.copy(lastTrustedUtc = trusted))
            }
            trusted
        } else {
            // Post-reboot: never move backward past lastTrustedUtc
            val trusted = maxOf(wallNow, existing.lastTrustedUtc)
            val reanchored = ClockAnchor(
                anchorWallUtc = trusted,
                anchorElapsedMs = elapsedNow,
                bootCount = currentBoot,
                lastTrustedUtc = trusted
            )
            store.save(reanchored)
            trusted
        }
    }

    @Synchronized
    fun onClockChangeEvent(action: String): Long {
        val trusted = trustedNowUtc()
        store.recordTamperEvent(action, trusted)
        return trusted
    }

    @Synchronized
    fun syncServerTimeUtc(serverUtcMs: Long): Boolean {
        if (serverUtcMs <= 0L) return false
        val currentTrusted = trustedNowUtc()
        val wallNow = source.wallTimeUtcMs()
        val elapsedNow = source.elapsedRealtimeMs()
        val currentBoot = source.bootCount()

        val trustedDrift = abs(serverUtcMs - currentTrusted)
        val wallDrift = abs(serverUtcMs - wallNow)
        if (trustedDrift > PolicyConstants.CLOCK_DRIFT_THRESHOLD_MS ||
            wallDrift > PolicyConstants.CLOCK_DRIFT_THRESHOLD_MS
        ) {
            store.save(
                ClockAnchor(
                    anchorWallUtc = serverUtcMs,
                    anchorElapsedMs = elapsedNow,
                    bootCount = currentBoot,
                    lastTrustedUtc = serverUtcMs
                )
            )
            return true
        }
        return false
    }
}

/**
 * Android singleton facade for [ClockGuardCore], persisted to both CE and DP SharedPreferences.
 */
object ClockGuard {
    private const val PREFS_NAME = "JedaClockGuardPrefs"
    private const val KEY_ANCHOR_WALL = "anchor_wall_utc"
    private const val KEY_ANCHOR_ELAPSED = "anchor_elapsed_ms"
    private const val KEY_BOOT_COUNT = "boot_count"
    private const val KEY_LAST_TRUSTED = "last_trusted_utc"
    private const val KEY_TAMPER_COUNT = "tamper_event_count"
    private const val KEY_LAST_TAMPER_ACTION = "last_tamper_action"
    private const val KEY_LAST_TAMPER_UTC = "last_tamper_utc"

    @Volatile
    private var core: ClockGuardCore? = null

    private fun getCore(context: Context): ClockGuardCore {
        val existing = core
        if (existing != null) return existing
        val appCtx = context.applicationContext ?: context
        val created = ClockGuardCore(
            source = AndroidClockSource(appCtx),
            store = PrefsClockAnchorStore(appCtx)
        )
        core = created
        return created
    }

    fun trustedNowUtc(context: Context?): Long {
        if (context == null) return System.currentTimeMillis()
        return try {
            getCore(context).trustedNowUtc()
        } catch (_: Exception) {
            System.currentTimeMillis()
        }
    }

    fun onClockChangeEvent(context: Context, action: String): Long {
        return try {
            getCore(context).onClockChangeEvent(action)
        } catch (_: Exception) {
            System.currentTimeMillis()
        }
    }

    fun syncServerTimeUtc(context: Context, serverUtcMs: Long): Boolean {
        return try {
            getCore(context).syncServerTimeUtc(serverUtcMs)
        } catch (_: Exception) {
            false
        }
    }

    private class AndroidClockSource(private val appCtx: Context) : ClockSource {
        override fun wallTimeUtcMs(): Long = System.currentTimeMillis()
        override fun elapsedRealtimeMs(): Long = SystemClock.elapsedRealtime()
        override fun bootCount(): Int {
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    Settings.Global.getInt(appCtx.contentResolver, Settings.Global.BOOT_COUNT, 0)
                } else {
                    0
                }
            } catch (_: Exception) {
                0
            }
        }
    }

    private class PrefsClockAnchorStore(private val appCtx: Context) : ClockAnchorStore {
        private fun getDpPrefs(): SharedPreferences? {
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    appCtx.createDeviceProtectedStorageContext()
                        .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                } else {
                    appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                }
            } catch (_: Exception) {
                null
            }
        }

        private fun getCePrefs(): SharedPreferences? {
            if (!BlockRulesManager.isUserUnlocked(appCtx)) return null
            return try {
                appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            } catch (_: Exception) {
                null
            }
        }

        override fun load(): ClockAnchor? {
            val prefs = getCePrefs() ?: getDpPrefs() ?: return null
            val wall = prefs.getLong(KEY_ANCHOR_WALL, -1L)
            if (wall <= 0L) return null
            return ClockAnchor(
                anchorWallUtc = wall,
                anchorElapsedMs = prefs.getLong(KEY_ANCHOR_ELAPSED, 0L),
                bootCount = prefs.getInt(KEY_BOOT_COUNT, 0),
                lastTrustedUtc = prefs.getLong(KEY_LAST_TRUSTED, wall)
            )
        }

        override fun save(anchor: ClockAnchor) {
            val write: (SharedPreferences?) -> Unit = { p ->
                p?.edit()
                    ?.putLong(KEY_ANCHOR_WALL, anchor.anchorWallUtc)
                    ?.putLong(KEY_ANCHOR_ELAPSED, anchor.anchorElapsedMs)
                    ?.putInt(KEY_BOOT_COUNT, anchor.bootCount)
                    ?.putLong(KEY_LAST_TRUSTED, anchor.lastTrustedUtc)
                    ?.apply()
            }
            write(getCePrefs())
            write(getDpPrefs())
        }

        override fun recordTamperEvent(action: String, trustedNowUtc: Long) {
            val write: (SharedPreferences?) -> Unit = { p ->
                if (p != null) {
                    val count = p.getInt(KEY_TAMPER_COUNT, 0) + 1
                    p.edit()
                        .putInt(KEY_TAMPER_COUNT, count)
                        .putString(KEY_LAST_TAMPER_ACTION, action)
                        .putLong(KEY_LAST_TAMPER_UTC, trustedNowUtc)
                        .apply()
                }
            }
            write(getCePrefs())
            write(getDpPrefs())
        }
    }
}
