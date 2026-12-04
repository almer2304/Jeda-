import '../models/lock_entry.dart';
import '../models/quota_entry.dart';
import '../policy/streak_engine.dart';
import 'api_service.dart';
import 'storage_service.dart';
import 'unlock_attempts_db.dart';

/// Orchestrates local SQLite `daily_log` reconciliation, Hive cache updates,
/// and optional background sync of the local streak snapshot to the backend (Streak Stage 2).
class StreakService {
  const StreakService._();

  /// Reconciles `daily_log` from the last recorded day (or earliest active rule) up to
  /// [trustedNowUtc] in local time, computes the deterministic streak, and persists
  /// `streak_days` + `longest_streak_days` into Hive.
  ///
  /// Completely idempotent and offline-first.
  static Future<StreakComputationResult> reconcileLocalStreak({
    required DateTime trustedNowUtc,
    required List<LockEntry> activeLocks,
    required List<QuotaEntry> activeQuotas,
    required StorageService storage,
    UnlockAttemptsDb? existingDb,
  }) async {
    final nowUtc = trustedNowUtc.toUtc();
    final nowLocal = nowUtc.toLocal();
    final todayStr = StreakEngine.formatDateLocal(nowLocal);
    final nowUtcMs = nowUtc.millisecondsSinceEpoch;

    final db = existingDb ?? await UnlockAttemptsDb.open();
    final ownsDb = existingDb == null;

    try {
      final existingLogs = await db.getDailyLogsOrdered();
      final byDate = {for (final l in existingLogs) l.dateLocal: l};

      // Determine backfill start date:
      // - If we already have logs, start from the latest logged date so any skipped offline days
      //   between then and today get evaluated accurately.
      // - Otherwise, start from today (avoid retroactively inventing history before Streak Stage 2).
      final String startDateStr = existingLogs.isNotEmpty ? existingLogs.last.dateLocal : todayStr;
      final datesToEvaluate = StreakEngine.enumerateLocalDates(startDateStr, todayStr);

      for (final dStr in datesToEvaluate) {
        final existing = byDate[dStr];
        final dayLocal = StreakEngine.parseDateLocal(dStr);
        final dayStartUtcMs = DateTime(dayLocal.year, dayLocal.month, dayLocal.day)
            .toUtc()
            .millisecondsSinceEpoch;
        final dayEndUtcMs = DateTime(dayLocal.year, dayLocal.month, dayLocal.day + 1)
            .toUtc()
            .millisecondsSinceEpoch;

        final passesUsed = await db.countGrantedPassesInRange(dayStartUtcMs, dayEndUtcMs);
        final hasLockOnDay = _hadActiveRuleOnLocalDay(
          dayStartUtcMs: dayStartUtcMs,
          dayEndUtcMs: dayEndUtcMs,
          isToday: dStr == todayStr,
          activeLocks: activeLocks,
          activeQuotas: activeQuotas,
        );
        final isFreeDay = existing?.isFreeDay ?? false;
        final isClean = StreakEngine.isDayClean(
          hasActiveLock: hasLockOnDay,
          passesUsed: passesUsed,
          isFreeDay: isFreeDay,
        );

        final updated = DailyLogRecord(
          dateLocal: dStr,
          hasActiveLock: hasLockOnDay,
          passesUsed: passesUsed,
          isFreeDay: isFreeDay,
          isCleanDay: isClean,
          updatedAtUtc: nowUtcMs,
        );
        await db.upsertDailyLog(updated);
        byDate[dStr] = updated;
      }

      final allLogs = byDate.values.toList()
        ..sort((a, b) => a.dateLocal.compareTo(b.dateLocal));
      final result = StreakEngine.compute(
        logs: allLogs,
        todayDateLocal: todayStr,
      );

      await storage.saveStreakDays(result.currentStreakDays);
      final prevLongest = storage.getLongestStreakDaysSync();
      final bestLongest = result.longestStreakDays > prevLongest
          ? result.longestStreakDays
          : prevLongest;
      await storage.saveLongestStreakDays(bestLongest);

      return StreakComputationResult(
        currentStreakDays: result.currentStreakDays,
        longestStreakDays: bestLongest,
        todayStatus: result.todayStatus,
        passesUsedToday: result.passesUsedToday,
        todayDateLocal: result.todayDateLocal,
      );
    } finally {
      if (ownsDb) {
        await db.close();
      }
    }
  }

  /// Updates today's `daily_log` row immediately after a temporary pass is granted
  /// (called from isolated `UnlockRequestScreen` where Hive lock lists aren't loaded).
  static Future<void> recordPassGrantedToday({
    required DateTime trustedNowUtc,
    required UnlockAttemptsDb db,
  }) async {
    final nowUtc = trustedNowUtc.toUtc();
    final nowLocal = nowUtc.toLocal();
    final todayStr = StreakEngine.formatDateLocal(nowLocal);
    final dayStartUtcMs = DateTime(nowLocal.year, nowLocal.month, nowLocal.day)
        .toUtc()
        .millisecondsSinceEpoch;
    final dayEndUtcMs = DateTime(nowLocal.year, nowLocal.month, nowLocal.day + 1)
        .toUtc()
        .millisecondsSinceEpoch;

    final passesUsed = await db.countGrantedPassesInRange(dayStartUtcMs, dayEndUtcMs);
    final existing = await db.getDailyLog(todayStr);
    final isFreeDay = existing?.isFreeDay ?? false;
    // A pass can only be granted when an active lock/quota triggered the overlay.
    const hasActiveLock = true;
    final isClean = StreakEngine.isDayClean(
      hasActiveLock: hasActiveLock,
      passesUsed: passesUsed,
      isFreeDay: isFreeDay,
    );

    await db.upsertDailyLog(
      DailyLogRecord(
        dateLocal: todayStr,
        hasActiveLock: hasActiveLock,
        passesUsed: passesUsed,
        isFreeDay: isFreeDay,
        isCleanDay: isClean,
        updatedAtUtc: nowUtc.millisecondsSinceEpoch,
      ),
    );
  }

  /// Best-effort background sync of local streak snapshot to server (for leaderboard & badges).
  static Future<void> syncToServerIfLoggedIn({
    required ApiService api,
    required StreakComputationResult result,
  }) async {
    try {
      if (await api.isLoggedIn()) {
        await api.syncStreak(
          currentStreakDays: result.currentStreakDays,
          longestStreakDays: result.longestStreakDays,
          dateLocal: result.todayDateLocal,
        );
      }
    } catch (_) {
      // Offline-first: never block UI if backend is unreachable.
    }
  }

  static bool _hadActiveRuleOnLocalDay({
    required int dayStartUtcMs,
    required int dayEndUtcMs,
    required bool isToday,
    required List<LockEntry> activeLocks,
    required List<QuotaEntry> activeQuotas,
  }) {
    if (isToday) {
      return activeLocks.any((l) => l.isActive) || activeQuotas.isNotEmpty;
    }

    // For backfilled past days: check if any active rule was already created before dayEndUtcMs
    // and (for Detox) hadn't expired before dayStartUtcMs.
    for (final lock in activeLocks) {
      if (!lock.isActive) continue;
      final startMs = lock.startTime.toUtc().millisecondsSinceEpoch;
      if (startMs >= dayEndUtcMs) continue;
      if (!lock.isScheduled) {
        final endMs = lock.endTime.toUtc().millisecondsSinceEpoch;
        if (endMs <= dayStartUtcMs) continue;
      }
      return true;
    }

    for (final quota in activeQuotas) {
      final createdMs = (quota.createdAt ?? quota.lastResetDate).toUtc().millisecondsSinceEpoch;
      if (createdMs < dayEndUtcMs) {
        return true;
      }
    }

    return false;
  }
}
