import 'dart:typed_data';
import '../models/lock_entry.dart';
import '../models/quota_entry.dart';
import '../models/schedule_interval.dart';
import 'policy_constants.dart';

enum RuleType { detox, schedule, quota }

enum LoosenSeverity { small, big }

enum RuleChangeAction {
  /// Tightening, no-op, demo rule, or within 5-minute grace period -> apply immediately.
  applyImmediate,

  /// Loosening in Mode Mandiri -> requires written reason + pending wait (24h/72h) + confirm.
  requirePendingMandiri,

  /// Loosening in Mode Komitmen -> requires written reason + Trusted Person approval (T15).
  requireTrustedApproval,

  /// Blocked because rule is linked to an active challenge (must use surrender path).
  blockedByChallenge,

  /// Blocked because another PendingChange is already active (only 1 at a time).
  blockedByExistingPending,

  /// Blocked because last approved loosening was < 4 days ago.
  blockedByCooldown,
}

/// Pure, immutable snapshot of either a LockEntry (detox/schedule) or QuotaEntry.
class RuleSnapshot {
  final String id;
  final RuleType ruleType;
  final Set<String> packageNames;
  final bool isActive;
  final bool isDemo;
  final bool isChallengeLinked;
  final DateTime? createdAtUtc;
  final DateTime? detoxEndUtc;
  final int? dailyQuotaMinutes;
  final List<ScheduleInterval> scheduleIntervals;

  const RuleSnapshot({
    required this.id,
    required this.ruleType,
    required this.packageNames,
    this.isActive = true,
    this.isDemo = false,
    this.isChallengeLinked = false,
    this.createdAtUtc,
    this.detoxEndUtc,
    this.dailyQuotaMinutes,
    this.scheduleIntervals = const [],
  });

  factory RuleSnapshot.fromLockEntry(
    LockEntry entry, {
    required bool isDemo,
    bool isChallengeLinked = false,
  }) {
    return RuleSnapshot(
      id: entry.id,
      ruleType: entry.isScheduled ? RuleType.schedule : RuleType.detox,
      packageNames: {entry.packageName},
      isActive: entry.isActive,
      isDemo: isDemo,
      isChallengeLinked: isChallengeLinked,
      createdAtUtc: entry.startTime.toUtc(),
      detoxEndUtc: entry.isScheduled ? null : entry.endTime.toUtc(),
      scheduleIntervals: entry.isScheduled ? entry.allIntervals : const [],
    );
  }

  factory RuleSnapshot.fromQuotaEntry(
    QuotaEntry entry, {
    required bool isDemo,
    bool isChallengeLinked = false,
  }) {
    return RuleSnapshot(
      id: entry.id,
      ruleType: RuleType.quota,
      packageNames: entry.packageNames.toSet(),
      isActive: true,
      isDemo: isDemo,
      isChallengeLinked: isChallengeLinked,
      createdAtUtc: entry.createdAt?.toUtc(),
      dailyQuotaMinutes: entry.dailyQuotaMinutes,
    );
  }
}

class LoosenEvaluation {
  final bool isLooser;
  final double reduction;
  final LoosenSeverity? severity;
  final String summary;

  const LoosenEvaluation({
    required this.isLooser,
    required this.reduction,
    this.severity,
    required this.summary,
  });
}

class RuleChangeDecision {
  final RuleChangeAction action;
  final LoosenEvaluation loosenEvaluation;
  final DateTime? effectiveAtUtc;
  final DateTime? confirmDeadlineUtc;
  final Duration? remainingCooldown;
  final String message;

  const RuleChangeDecision({
    required this.action,
    required this.loosenEvaluation,
    this.effectiveAtUtc,
    this.confirmDeadlineUtc,
    this.remainingCooldown,
    required this.message,
  });
}

/// Pure policy engine for asymmetric rule changes (T13a & T13b).
/// All edit and delete flows MUST pass through [evaluateRuleChange].
class RulePolicy {
  RulePolicy._();

  static const int minutesPerDay = 1440;
  static const int minutesPerWeek = 7 * minutesPerDay; // 10,080

  static int _parseMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length < 2) return 0;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return (h.clamp(0, 23) * 60) + m.clamp(0, 59);
  }

  /// Builds a 7 x 1440 = 10,080 minute bitset (0 = free, 1 = blocked) for [intervals].
  /// Supports midnight-crossing intervals (e.g. 19:00-16:00 spills into next weekday).
  static Uint8List buildWeeklyScheduleBitset(List<ScheduleInterval> intervals) {
    final bits = Uint8List(minutesPerWeek);
    for (final interval in intervals) {
      final startMin = _parseMinutes(interval.start);
      final endMin = _parseMinutes(interval.end);
      if (startMin == endMin) continue;

      for (final day in interval.days) {
        if (day < 1 || day > 7) continue;
        final dayOffset = (day - 1) * minutesPerDay;
        if (startMin < endMin) {
          for (int m = startMin; m < endMin; m++) {
            bits[dayOffset + m] = 1;
          }
        } else {
          // Midnight-crossing: [startMin, 1440) on day + [0, endMin) on nextDay
          for (int m = startMin; m < minutesPerDay; m++) {
            bits[dayOffset + m] = 1;
          }
          final nextDay = day == 7 ? 1 : day + 1;
          final nextDayOffset = (nextDay - 1) * minutesPerDay;
          for (int m = 0; m < endMin; m++) {
            bits[nextDayOffset + m] = 1;
          }
        }
      }
    }
    return bits;
  }

  /// Pure function comparing [oldRule] against [newRule] (null = delete).
  /// Returns whether the change is looser, its reduction ratio in [0, 1], and severity.
  static LoosenEvaluation evaluateLoosening(
    RuleSnapshot oldRule,
    RuleSnapshot? newRule,
  ) {
    // 1. Deleting an active rule is always BIG loosening
    if (newRule == null) {
      return const LoosenEvaluation(
        isLooser: true,
        reduction: 1.0,
        severity: LoosenSeverity.big,
        summary: 'Hapus aturan kunci',
      );
    }

    // 2. Disabling an active rule is always BIG loosening
    if (oldRule.isActive && !newRule.isActive) {
      return const LoosenEvaluation(
        isLooser: true,
        reduction: 1.0,
        severity: LoosenSeverity.big,
        summary: 'Menonaktifkan aturan kunci',
      );
    }

    // 3. Changing rule type (e.g. detox -> schedule/quota) is always BIG loosening
    if (oldRule.ruleType != newRule.ruleType) {
      return const LoosenEvaluation(
        isLooser: true,
        reduction: 1.0,
        severity: LoosenSeverity.big,
        summary: 'Mengubah tipe aturan kunci',
      );
    }

    // 4. Removing any previously locked app is always BIG loosening
    final removedApps = oldRule.packageNames.difference(newRule.packageNames);
    if (removedApps.isNotEmpty) {
      return const LoosenEvaluation(
        isLooser: true,
        reduction: 1.0,
        severity: LoosenSeverity.big,
        summary: 'Menghapus aplikasi dari aturan kunci',
      );
    }

    // 5. Type-specific evaluation
    switch (oldRule.ruleType) {
      case RuleType.detox:
        final oldEnd = oldRule.detoxEndUtc;
        final newEnd = newRule.detoxEndUtc;
        if (oldEnd != null && newEnd != null && newEnd.isBefore(oldEnd)) {
          return const LoosenEvaluation(
            isLooser: true,
            reduction: 1.0,
            severity: LoosenSeverity.big,
            summary: 'Memperpendek durasi Detox Penuh',
          );
        }
        return const LoosenEvaluation(
          isLooser: false,
          reduction: 0.0,
          summary: 'Mengetatkan atau tidak mengubah Detox Penuh',
        );

      case RuleType.quota:
        final oldQuota = oldRule.dailyQuotaMinutes ?? 0;
        final newQuota = newRule.dailyQuotaMinutes ?? 0;
        if (newQuota > oldQuota && newQuota > 0) {
          final reduction = ((newQuota - oldQuota) / newQuota).clamp(0.0, 1.0);
          final severity = reduction <= PolicyConstants.loosenBigThreshold
              ? LoosenSeverity.small
              : LoosenSeverity.big;
          return LoosenEvaluation(
            isLooser: true,
            reduction: reduction,
            severity: severity,
            summary: 'Menaikkan kuota harian ($oldQuota → $newQuota menit)',
          );
        }
        return const LoosenEvaluation(
          isLooser: false,
          reduction: 0.0,
          summary: 'Mengetatkan atau tidak mengubah kuota harian',
        );

      case RuleType.schedule:
        final oldBits = buildWeeklyScheduleBitset(oldRule.scheduleIntervals);
        final newBits = buildWeeklyScheduleBitset(newRule.scheduleIntervals);
        int oldTotal = 0;
        int missing = 0;
        for (int i = 0; i < minutesPerWeek; i++) {
          if (oldBits[i] == 1) {
            oldTotal++;
            if (newBits[i] == 0) {
              missing++;
            }
          }
        }
        if (oldTotal > 0 && missing > 0) {
          final reduction = (missing / oldTotal).clamp(0.0, 1.0);
          final severity = reduction <= PolicyConstants.loosenBigThreshold
              ? LoosenSeverity.small
              : LoosenSeverity.big;
          return LoosenEvaluation(
            isLooser: true,
            reduction: reduction,
            severity: severity,
            summary: 'Mengurangi jadwal terblokir (${(reduction * 100).toStringAsFixed(0)}%)',
          );
        }
        return const LoosenEvaluation(
          isLooser: false,
          reduction: 0.0,
          summary: 'Mengetatkan atau tidak mengubah jadwal',
        );
    }
  }

  /// Single unified policy gate for all edits and deletions (replaces standalone 4-day delete check).
  static RuleChangeDecision evaluateRuleChange({
    required RuleSnapshot oldRule,
    required RuleSnapshot? newRule,
    required DateTime nowUtc,
    bool isDemoMode = false,
    bool isCommitmentMode = false,
    DateTime? activeWindowEndUtc,
    DateTime? lastApprovedLoosenUtc,
    bool hasActivePendingChange = false,
  }) {
    final loosen = evaluateLoosening(oldRule, newRule);

    // Tightening or no-op applies immediately (even for challenge locks)
    if (!loosen.isLooser) {
      return RuleChangeDecision(
        action: RuleChangeAction.applyImmediate,
        loosenEvaluation: loosen,
        message: 'Perubahan memperketat aturan dan langsung berlaku.',
      );
    }

    // Challenge-linked locks can NEVER be loosened (only surrender path allowed)
    if (oldRule.isChallengeLinked) {
      return RuleChangeDecision(
        action: RuleChangeAction.blockedByChallenge,
        loosenEvaluation: loosen,
        message: 'Kunci yang terhubung ke tantangan tidak dapat dilonggarkan atau dihapus. Gunakan jalur Menyerah pada layar tantangan.',
      );
    }

    // Demo locks: deleting is always immediate so evaluators are never stuck,
    // while loosening edits go through shortened Mode Demo PendingChange (1m small / 2m big)
    // without waiting 5-min grace or 4-day cooldown so T13 can be tested end-to-end.
    if (oldRule.isDemo && newRule == null) {
      return RuleChangeDecision(
        action: RuleChangeAction.applyImmediate,
        loosenEvaluation: loosen,
        message: 'Aturan Mode Demo dapat dihapus langsung kapan saja.',
      );
    }

    // Grace period: changes within 5 minutes of creation apply immediately in Mode Mandiri only
    // (0-minute grace in Mode Komitmen; null createdAt on legacy QuotaEntry means no grace period)
    if (!oldRule.isDemo && !isCommitmentMode && oldRule.createdAtUtc != null) {
      final age = nowUtc.difference(oldRule.createdAtUtc!);
      if (!age.isNegative &&
          age < const Duration(minutes: PolicyConstants.gracePeriodMinutes)) {
        return RuleChangeDecision(
          action: RuleChangeAction.applyImmediate,
          loosenEvaluation: loosen,
          message: 'Masih dalam masa tenggang ${PolicyConstants.gracePeriodMinutes} menit sejak dibuat — perubahan langsung berlaku.',
        );
      }
    }

    // Only one active PendingChange at a time
    if (hasActivePendingChange) {
      return RuleChangeDecision(
        action: RuleChangeAction.blockedByExistingPending,
        loosenEvaluation: loosen,
        message: 'Sudah ada permintaan pelonggaran yang sedang menunggu. Batalkan atau selesaikan permintaan tersebut terlebih dahulu.',
      );
    }

    // Unified 4-day cooldown between approved/applied loosenings (non-demo only)
    if (!oldRule.isDemo && lastApprovedLoosenUtc != null) {
      const minGap = Duration(days: PolicyConstants.loosenMinDaysBetweenApproved);
      final elapsed = nowUtc.difference(lastApprovedLoosenUtc);
      if (elapsed < minGap) {
        final remaining = minGap - elapsed;
        return RuleChangeDecision(
          action: RuleChangeAction.blockedByCooldown,
          loosenEvaluation: loosen,
          remainingCooldown: remaining,
          message: 'Maksimal 1 pelonggaran atau penghapusan aturan setiap ${PolicyConstants.loosenMinDaysBetweenApproved} hari.',
        );
      }
    }

    final isBig = loosen.severity == LoosenSeverity.big;
    final effectiveDemoMode = isDemoMode || oldRule.isDemo;
    final waitDuration = PolicyConstants.loosenWaitDuration(
      isBig: isBig,
      isDemoMode: effectiveDemoMode,
    );
    final candidateEffective = nowUtc.add(waitDuration);
    final effectiveAtUtc = (activeWindowEndUtc != null && activeWindowEndUtc.isAfter(candidateEffective))
        ? activeWindowEndUtc
        : candidateEffective;
    final confirmDeadlineUtc = effectiveAtUtc.add(
      const Duration(hours: PolicyConstants.loosenConfirmWindowHours),
    );

    if (isCommitmentMode && !oldRule.isDemo) {
      return RuleChangeDecision(
        action: RuleChangeAction.requireTrustedApproval,
        loosenEvaluation: loosen,
        effectiveAtUtc: effectiveAtUtc,
        confirmDeadlineUtc: confirmDeadlineUtc,
        message: 'Mode Komitmen aktif: pelonggaran ini membutuhkan persetujuan Orang Terpercaya.',
      );
    }

    return RuleChangeDecision(
      action: RuleChangeAction.requirePendingMandiri,
      loosenEvaluation: loosen,
      effectiveAtUtc: effectiveAtUtc,
      confirmDeadlineUtc: confirmDeadlineUtc,
      message: isBig
          ? 'Pelonggaran besar: memerlukan alasan tertulis dan masa tunggu ${isDemoMode ? "${PolicyConstants.demoLoosenBigWaitMinutes} menit (Demo)" : "${PolicyConstants.loosenBigWaitHours} jam"}.'
          : 'Pelonggaran kecil: memerlukan alasan tertulis dan masa tunggu ${isDemoMode ? "${PolicyConstants.demoLoosenSmallWaitMinutes} menit (Demo)" : "${PolicyConstants.loosenSmallWaitHours} jam"}.',
    );
  }

  /// Validates written reason for loosening/deleting a rule.
  static bool isValidReason(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length < PolicyConstants.intentMinChars) return false;
    final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length < PolicyConstants.intentMinWords) return false;
    // Reject trivial repetitive text like "aaaaaaa" or "tes tes tes"
    final uniqueWords = words.map((w) => w.toLowerCase()).toSet();
    if (uniqueWords.length < 2) return false;
    final uniqueChars = trimmed.replaceAll(RegExp(r'\s+'), '').toLowerCase().split('').toSet();
    if (uniqueChars.length < 4) return false;
    return true;
  }
}
