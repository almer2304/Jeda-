/// Single source of truth for all Jeda behavioral policy constants (Dart side).
/// Keep in sync with `PolicyConstants.kt` on Android native.
class PolicyConstants {
  PolicyConstants._();

  // T14 — Temporary unlock pass ladder
  static const int maxPassesPerDay = 3;
  static const int passDurationMinutes = 10;
  static const List<int> breathPauseSeconds = [10, 30, 60];
  static const int demoBreathPauseSeconds = 3;
  static const int cleanDayMaxPasses = 2;
  static const int minGapBetweenPassesMinutes = 10;

  // Written intent validation
  static const int intentMinChars = 15;
  static const int intentMinWords = 3;

  // T13 — Asymmetric rule loosening & cooldowns
  static const int loosenSmallWaitHours = 24;
  static const int loosenBigWaitHours = 72;
  static const int demoLoosenSmallWaitMinutes = 1;
  static const int demoLoosenBigWaitMinutes = 2;
  static const double loosenBigThreshold = 0.5;
  static const int loosenConfirmWindowHours = 24;
  static const int loosenMinDaysBetweenApproved = 4;
  static const int gracePeriodMinutes = 5;

  // T15 — Trusted person, approval flow, & notifications (mirrors backend src/config/policy.js)
  static const int trustedInviteTtlDays = 7;
  static const int trustedRemovalCooldownHours = 72;
  static const int trustedInvitesPerDay = 5;
  static const int maxOwnersPerTrusted = 5;
  static const int unlockRequestTtlMinutes = 15;
  static const int approvalConsumeWindowMinutes = 10;
  static const int unlockRequestsPerDay = 5;
  static const int reasonMinChars = 15;
  static const int reasonMaxChars = 280;
  static const int pollIntervalSeconds = 3;
  static const int komitmenLoosenExtraWaitHours = 0;
  static const int unlockRequestRetentionDays = 30;
  static const int tamperAlertMinIntervalMinutes = 30;

  // ClockGuard server-time drift threshold
  static const int clockDriftThresholdMinutes = 5;

  // Service resilience & downtime detection
  static const int serviceDowntimeAlertThresholdMinutes = 15;

  static Duration loosenWaitDuration({
    required bool isBig,
    required bool isDemoMode,
  }) {
    if (isDemoMode) {
      return Duration(
        minutes: isBig ? demoLoosenBigWaitMinutes : demoLoosenSmallWaitMinutes,
      );
    }
    return Duration(
      hours: isBig ? loosenBigWaitHours : loosenSmallWaitHours,
    );
  }
}
