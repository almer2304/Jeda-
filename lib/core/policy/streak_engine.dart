import '../services/unlock_attempts_db.dart';
import 'policy_constants.dart';

enum DailyStreakStatus {
  /// >= 1 active lock and 0..1 passes used today.
  safe,

  /// >= 1 active lock and 2 passes used today (next pass breaks streak).
  warning,

  /// >= 3 passes used today — streak broken.
  broken,

  /// No active lock today (streak cannot advance today).
  noLock,
}

class StreakComputationResult {
  final int currentStreakDays;
  final int longestStreakDays;
  final DailyStreakStatus todayStatus;
  final int passesUsedToday;
  final String todayDateLocal;

  const StreakComputationResult({
    required this.currentStreakDays,
    required this.longestStreakDays,
    required this.todayStatus,
    required this.passesUsedToday,
    required this.todayDateLocal,
  });
}

/// Pure, deterministic, idempotent local streak engine (Streak Stage 2).
///
/// Rules (aligned with STREAK_AUDIT.md & T14 PolicyConstants):
/// - Day key is local calendar date `YYYY-MM-DD` derived from `ClockGuard.trustedNowUtc().toLocal()`.
/// - A day is CLEAN iff `hasActiveLock && passesUsed <= PolicyConstants.cleanDayMaxPasses` (<= 2).
/// - A day with `passesUsed > PolicyConstants.cleanDayMaxPasses` (>= 3) BREAKS the streak (`0`).
/// - A `freeDay` preserves the streak without incrementing it.
/// - Days without an active lock (and not a free day) do NOT increment the streak; once a full
///   past day has no active lock, the streak resets.
class StreakEngine {
  const StreakEngine._();

  static String formatDateLocal(DateTime localDate) {
    final y = localDate.year.toString().padLeft(4, '0');
    final m = localDate.month.toString().padLeft(2, '0');
    final d = localDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime parseDateLocal(String dateLocal) {
    final parts = dateLocal.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  static bool isDayClean({
    required bool hasActiveLock,
    required int passesUsed,
    bool isFreeDay = false,
  }) {
    if (passesUsed > PolicyConstants.cleanDayMaxPasses) return false;
    if (isFreeDay) return true;
    return hasActiveLock;
  }

  static DailyStreakStatus evaluateTodayStatus({
    required bool hasActiveLock,
    required int passesUsed,
  }) {
    if (passesUsed > PolicyConstants.cleanDayMaxPasses) {
      return DailyStreakStatus.broken;
    }
    if (!hasActiveLock) {
      return DailyStreakStatus.noLock;
    }
    if (passesUsed == PolicyConstants.cleanDayMaxPasses) {
      return DailyStreakStatus.warning;
    }
    return DailyStreakStatus.safe;
  }

  /// Generates missing local date strings strictly between [startDateLocal] and [endDateLocal]
  /// (inclusive of both endpoints), capped to at most [maxDays] days to keep backfill bounded.
  static List<String> enumerateLocalDates(
    String startDateLocal,
    String endDateLocal, {
    int maxDays = 90,
  }) {
    final start = parseDateLocal(startDateLocal);
    final end = parseDateLocal(endDateLocal);
    if (end.isBefore(start)) return const [];

    final diffDays = end.difference(start).inDays;
    final effectiveStart = diffDays >= maxDays
        ? DateTime(end.year, end.month, end.day - (maxDays - 1))
        : start;

    final result = <String>[];
    var cursor = effectiveStart;
    while (!cursor.isAfter(end)) {
      result.add(formatDateLocal(cursor));
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
    }
    return result;
  }

  /// Computes `currentStreakDays` and `longestStreakDays` purely from [logs] up to [todayDateLocal].
  /// Completely idempotent: repeated evaluations on the same logs always yield identical results.
  static StreakComputationResult compute({
    required List<DailyLogRecord> logs,
    required String todayDateLocal,
  }) {
    final byDate = <String, DailyLogRecord>{};
    for (final rec in logs) {
      if (rec.dateLocal.compareTo(todayDateLocal) <= 0) {
        byDate[rec.dateLocal] = rec;
      }
    }

    final todayRec = byDate[todayDateLocal];
    final todayPasses = todayRec?.passesUsed ?? 0;
    final todayHasLock = todayRec?.hasActiveLock ?? false;
    final todayStatus = evaluateTodayStatus(
      hasActiveLock: todayHasLock,
      passesUsed: todayPasses,
    );

    // 1. Compute longest streak across all contiguous calendar days in history
    int longest = 0;
    if (byDate.isNotEmpty) {
      final sortedDates = byDate.keys.toList()..sort();
      int running = 0;
      DateTime? prevDate;

      for (final dStr in sortedDates) {
        final currDate = parseDateLocal(dStr);
        final rec = byDate[dStr]!;

        if (prevDate != null && currDate.difference(prevDate).inDays > 1) {
          running = 0;
        }

        if (rec.passesUsed > PolicyConstants.cleanDayMaxPasses) {
          running = 0;
        } else if (rec.hasActiveLock && rec.isCleanDay) {
          running += 1;
          if (running > longest) longest = running;
        } else if (rec.isFreeDay) {
          // Free day preserves running streak without incrementing
        } else {
          // Past day with no active lock resets streak (except if it's today, which hasn't ended)
          if (dStr != todayDateLocal) {
            running = 0;
          }
        }
        prevDate = currDate;
      }
    }

    // 2. Compute current streak walking backwards from todayDateLocal
    int current = 0;
    if (todayStatus == DailyStreakStatus.broken) {
      current = 0;
    } else {
      final todayDt = parseDateLocal(todayDateLocal);
      var cursor = todayDt;

      if (todayRec != null && todayRec.hasActiveLock && todayRec.isCleanDay) {
        current += 1;
      }
      // Always walk backwards from yesterday
      cursor = DateTime(todayDt.year, todayDt.month, todayDt.day - 1);

      while (true) {
        final key = formatDateLocal(cursor);
        final rec = byDate[key];
        if (rec == null) break;
        if (rec.passesUsed > PolicyConstants.cleanDayMaxPasses) break;

        if (rec.hasActiveLock && rec.isCleanDay) {
          current += 1;
        } else if (rec.isFreeDay) {
          // Bridges without incrementing
        } else {
          break;
        }
        cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
      }
    }

    if (current > longest) longest = current;

    return StreakComputationResult(
      currentStreakDays: current,
      longestStreakDays: longest,
      todayStatus: todayStatus,
      passesUsedToday: todayPasses,
      todayDateLocal: todayDateLocal,
    );
  }
}
