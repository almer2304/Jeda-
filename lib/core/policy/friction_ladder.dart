import 'policy_constants.dart';

enum EnforcementMode { mandiri, komitmen }

enum LockRestrictionKind { detox, schedule, quota }

/// Result of evaluating the T14 friction ladder for a temporary unlock pass request.
class LadderStep {
  final int attemptNoToday;
  final int ladderLevel;
  final int pauseSeconds;
  final int durationMinutes;
  final bool requiresApproval;
  final bool blocked;
  final bool warnStreakBreak;
  final bool showPreviousIntent;
  final int waitGapRemainingMinutes;
  final String? message;

  const LadderStep({
    required this.attemptNoToday,
    required this.ladderLevel,
    required this.pauseSeconds,
    required this.durationMinutes,
    required this.requiresApproval,
    required this.blocked,
    required this.warnStreakBreak,
    required this.showPreviousIntent,
    this.waitGapRemainingMinutes = 0,
    this.message,
  });
}

/// Pure friction ladder engine for temporary unlock passes (T14a).
/// - Max 3 passes/day total across all apps, 10 minutes each, no extensions.
/// - Breath pause: 10s / 30s / 60s (3s in Mode Demo).
/// - Pass #3 warns that it breaks the streak BEFORE the breath pause starts.
/// - Pass #4+: blocked in Mode Mandiri; requires Trusted Person approval in Mode Komitmen.
/// - Detox penuh & challenge-linked locks: never eligible for passes.
class FrictionLadder {
  FrictionLadder._();

  /// Computes local calendar date key (`YYYY-MM-DD`) from monotonic [trustedNowUtc] + [localOffset].
  static String localDayKey(DateTime trustedNowUtc, Duration localOffset) {
    final local = trustedNowUtc.toUtc().add(localOffset);
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Pure function returning the [LadderStep] for 1-indexed [attemptNoToday]
  /// (i.e., `grantedPassesToday + 1`).
  static LadderStep ladderFor({
    required int attemptNoToday,
    required EnforcementMode mode,
    LockRestrictionKind restrictionKind = LockRestrictionKind.schedule,
    bool isChallengeLinked = false,
    bool isDemo = false,
    int? minutesSinceLastPassEnded,
  }) {
    final safeAttempt = attemptNoToday < 1 ? 1 : attemptNoToday;

    // Detox penuh & challenge-linked locks never allow temporary passes
    if (restrictionKind == LockRestrictionKind.detox) {
      return LadderStep(
        attemptNoToday: safeAttempt,
        ladderLevel: 0,
        pauseSeconds: 0,
        durationMinutes: 0,
        requiresApproval: false,
        blocked: true,
        warnStreakBreak: false,
        showPreviousIntent: false,
        message: 'Detox penuh tidak menyediakan izin buka sementara.',
      );
    }

    if (isChallengeLinked) {
      return LadderStep(
        attemptNoToday: safeAttempt,
        ladderLevel: 0,
        pauseSeconds: 0,
        durationMinutes: 0,
        requiresApproval: false,
        blocked: true,
        warnStreakBreak: false,
        showPreviousIntent: false,
        message: 'Kunci yang terhubung ke tantangan tidak menyediakan izin buka sementara.',
      );
    }

    // 4th+ pass today
    if (safeAttempt > PolicyConstants.maxPassesPerDay) {
      if (mode == EnforcementMode.komitmen) {
        return LadderStep(
          attemptNoToday: safeAttempt,
          ladderLevel: 4,
          pauseSeconds: 0,
          durationMinutes: PolicyConstants.passDurationMinutes,
          requiresApproval: true,
          blocked: false,
          warnStreakBreak: false,
          showPreviousIntent: true,
          message: 'Batas 3 izin harian tercapai. Membutuhkan persetujuan Orang Terpercaya.',
        );
      }
      return LadderStep(
        attemptNoToday: safeAttempt,
        ladderLevel: 4,
        pauseSeconds: 0,
        durationMinutes: 0,
        requiresApproval: false,
        blocked: true,
        warnStreakBreak: false,
        showPreviousIntent: true,
        message: 'Batas maksimal ${PolicyConstants.maxPassesPerDay} izin hari ini sudah terpakai.',
      );
    }

    // Minimum gap check between consecutive passes (skipped in Mode Demo or when disabled = 0)
    const minGap = PolicyConstants.minGapBetweenPassesMinutes;
    if (!isDemo &&
        minGap > 0 &&
        safeAttempt >= 2 &&
        minutesSinceLastPassEnded != null &&
        minutesSinceLastPassEnded < minGap) {
      final remaining = (minGap - minutesSinceLastPassEnded).clamp(1, minGap);
      return LadderStep(
        attemptNoToday: safeAttempt,
        ladderLevel: safeAttempt,
        pauseSeconds: 0,
        durationMinutes: 0,
        requiresApproval: false,
        blocked: true,
        warnStreakBreak: false,
        showPreviousIntent: true,
        waitGapRemainingMinutes: remaining,
        message: 'Tunggu $remaining menit lagi sebelum meminta izin berikutnya.',
      );
    }

    final pauseIdx = (safeAttempt - 1).clamp(0, PolicyConstants.breathPauseSeconds.length - 1);
    final pauseSec = isDemo
        ? PolicyConstants.demoBreathPauseSeconds
        : PolicyConstants.breathPauseSeconds[pauseIdx];

    final isSecond = safeAttempt == 2;
    final isThird = safeAttempt == PolicyConstants.maxPassesPerDay;

    return LadderStep(
      attemptNoToday: safeAttempt,
      ladderLevel: safeAttempt,
      pauseSeconds: pauseSec,
      durationMinutes: PolicyConstants.passDurationMinutes,
      requiresApproval: false,
      blocked: false,
      warnStreakBreak: isThird,
      showPreviousIntent: isSecond || isThird,
      message: isThird
          ? 'Izin ini memutus streak.'
          : isSecond
              ? 'Sisa 1 izin sebelum streak terputus.'
              : null,
    );
  }
}
