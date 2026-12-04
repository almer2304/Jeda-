import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/models/pending_change.dart';
import 'package:jeda/core/models/schedule_interval.dart';
import 'package:jeda/core/policy/policy_constants.dart';
import 'package:jeda/core/policy/rule_policy.dart';

void main() {
  final allDays = [1, 2, 3, 4, 5, 6, 7];
  final baseNow = DateTime.utc(2026, 12, 4, 10, 0);
  final oldCreated = DateTime.utc(2026, 12, 1, 10, 0); // > 5 min grace period

  RuleSnapshot makeSchedule(String start, String end, {List<int>? days, Set<String>? pkgs}) {
    return RuleSnapshot(
      id: 'sched-1',
      ruleType: RuleType.schedule,
      packageNames: pkgs ?? {'com.instagram.android'},
      createdAtUtc: oldCreated,
      scheduleIntervals: [
        ScheduleInterval(id: 'iv-1', start: start, end: end, days: days ?? allDays),
      ],
    );
  }

  RuleSnapshot makeQuota(int minutes, {DateTime? createdAtUtc, Set<String>? pkgs}) {
    return RuleSnapshot(
      id: 'quota-1',
      ruleType: RuleType.quota,
      packageNames: pkgs ?? {'com.instagram.android', 'com.zhiliaoapp.musically'},
      createdAtUtc: createdAtUtc,
      dailyQuotaMinutes: minutes,
    );
  }

  group('T13b — isLooser & severity (Master Prompt required examples)', () {
    test('Schedule 19:00-16:00 (21h) -> 22:00-04:00 (6h): ~71.4% lost -> BIG (72h)', () {
      final oldRule = makeSchedule('19:00', '16:00');
      final newRule = makeSchedule('22:00', '04:00');

      final res = RulePolicy.evaluateLoosening(oldRule, newRule);
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(15 / 21, 0.001)); // ~0.714
      expect(res.severity, LoosenSeverity.big);
    });

    test('Schedule 19:00-16:00 -> 19:00-20:00: ~95.2% lost -> BIG (72h)', () {
      final oldRule = makeSchedule('19:00', '16:00');
      final newRule = makeSchedule('19:00', '20:00');

      final res = RulePolicy.evaluateLoosening(oldRule, newRule);
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(20 / 21, 0.001)); // ~0.952
      expect(res.severity, LoosenSeverity.big);
    });

    test('Schedule 19:00-16:00 -> 20:00-16:00: ~4.8% lost -> SMALL (24h)', () {
      final oldRule = makeSchedule('19:00', '16:00');
      final newRule = makeSchedule('20:00', '16:00');

      final res = RulePolicy.evaluateLoosening(oldRule, newRule);
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(1 / 21, 0.001)); // ~0.048
      expect(res.severity, LoosenSeverity.small);
    });

    test('Quota 60 -> 70 min: (70-60)/70 ≈ 14.3% -> SMALL (24h)', () {
      final res = RulePolicy.evaluateLoosening(makeQuota(60), makeQuota(70));
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(10 / 70, 0.001));
      expect(res.severity, LoosenSeverity.small);
    });

    test('Quota 60 -> 180 min: (180-60)/180 ≈ 66.7% -> BIG (72h)', () {
      final res = RulePolicy.evaluateLoosening(makeQuota(60), makeQuota(180));
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(120 / 180, 0.001));
      expect(res.severity, LoosenSeverity.big);
    });

    test('Quota tightened 60 -> 30 min applies immediately (not looser)', () {
      final res = RulePolicy.evaluateLoosening(makeQuota(60), makeQuota(30));
      expect(res.isLooser, isFalse);
      expect(res.reduction, 0.0);
    });

    test('Detox shortened -> always BIG; Detox extended -> immediate', () {
      final oldDetox = RuleSnapshot(
        id: 'detox-1',
        ruleType: RuleType.detox,
        packageNames: const {'com.instagram.android'},
        createdAtUtc: oldCreated,
        detoxEndUtc: DateTime.utc(2026, 12, 6, 10, 0),
      );
      final shorter = RuleSnapshot(
        id: 'detox-1',
        ruleType: RuleType.detox,
        packageNames: const {'com.instagram.android'},
        createdAtUtc: oldCreated,
        detoxEndUtc: DateTime.utc(2026, 12, 5, 10, 0),
      );
      final longer = RuleSnapshot(
        id: 'detox-1',
        ruleType: RuleType.detox,
        packageNames: const {'com.instagram.android'},
        createdAtUtc: oldCreated,
        detoxEndUtc: DateTime.utc(2026, 12, 8, 10, 0),
      );

      final resShort = RulePolicy.evaluateLoosening(oldDetox, shorter);
      expect(resShort.isLooser, isTrue);
      expect(resShort.severity, LoosenSeverity.big);

      final resLong = RulePolicy.evaluateLoosening(oldDetox, longer);
      expect(resLong.isLooser, isFalse);
    });

    test('Delete rule, remove app, disable rule, or change rule type -> always BIG', () {
      final sched = makeSchedule('09:00', '17:00');
      expect(RulePolicy.evaluateLoosening(sched, null).severity, LoosenSeverity.big);

      final quota2Apps = makeQuota(60);
      final quota1App = makeQuota(60, pkgs: {'com.instagram.android'});
      expect(RulePolicy.evaluateLoosening(quota2Apps, quota1App).severity, LoosenSeverity.big);

      final disabled = RuleSnapshot(
        id: sched.id,
        ruleType: RuleType.schedule,
        packageNames: sched.packageNames,
        isActive: false,
        scheduleIntervals: sched.scheduleIntervals,
      );
      expect(RulePolicy.evaluateLoosening(sched, disabled).severity, LoosenSeverity.big);

      final typeChanged = RuleSnapshot(
        id: sched.id,
        ruleType: RuleType.quota,
        packageNames: sched.packageNames,
        dailyQuotaMinutes: 10,
      );
      expect(RulePolicy.evaluateLoosening(sched, typeChanged).severity, LoosenSeverity.big);
    });

    test('Mixed schedule change (adds hours AND removes 1h) is still looser', () {
      final oldRule = makeSchedule('09:00', '17:00'); // 8h
      final mixed = makeSchedule('10:00', '20:00'); // removes 09-10 (1h), adds 17-20 (3h)
      final res = RulePolicy.evaluateLoosening(oldRule, mixed);
      expect(res.isLooser, isTrue);
      expect(res.reduction, closeTo(1 / 8, 0.001));
      expect(res.severity, LoosenSeverity.small);
    });
  });

  group('T13c — Single policy gate, effective_at, cooldown, grace, demo, & commitment', () {
    test('effective_at = max(now + wait, activeWindowEndUtc) & confirm window = +24h', () {
      final oldRule = makeSchedule('19:00', '16:00');
      final newRule = makeSchedule('20:00', '16:00'); // SMALL -> 24h
      final longWindowEnd = baseNow.add(const Duration(hours: 36));

      final decision = RulePolicy.evaluateRuleChange(
        oldRule: oldRule,
        newRule: newRule,
        nowUtc: baseNow,
        activeWindowEndUtc: longWindowEnd,
      );
      expect(decision.action, RuleChangeAction.requirePendingMandiri);
      expect(decision.effectiveAtUtc, longWindowEnd);
      expect(
        decision.confirmDeadlineUtc,
        longWindowEnd.add(const Duration(hours: PolicyConstants.loosenConfirmWindowHours)),
      );
    });

    test('Only one PendingChange allowed at a time', () {
      final decision = RulePolicy.evaluateRuleChange(
        oldRule: makeQuota(60, createdAtUtc: oldCreated),
        newRule: makeQuota(70, createdAtUtc: oldCreated),
        nowUtc: baseNow,
        hasActivePendingChange: true,
      );
      expect(decision.action, RuleChangeAction.blockedByExistingPending);
    });

    test('Unified 4-day cooldown blocks loosening within 4 days and allows after 4 days', () {
      final twoDaysAgo = baseNow.subtract(const Duration(days: 2));
      final blocked = RulePolicy.evaluateRuleChange(
        oldRule: makeQuota(60, createdAtUtc: oldCreated),
        newRule: null,
        nowUtc: baseNow,
        lastApprovedLoosenUtc: twoDaysAgo,
      );
      expect(blocked.action, RuleChangeAction.blockedByCooldown);
      expect(blocked.remainingCooldown, const Duration(days: 2));

      final fiveDaysAgo = baseNow.subtract(const Duration(days: 5));
      final allowed = RulePolicy.evaluateRuleChange(
        oldRule: makeQuota(60, createdAtUtc: oldCreated),
        newRule: null,
        nowUtc: baseNow,
        lastApprovedLoosenUtc: fiveDaysAgo,
      );
      expect(allowed.action, RuleChangeAction.requirePendingMandiri);
    });

    test('Grace period (5 min): immediate when created < 5m ago; null createdAt has no grace', () {
      final freshQuota = makeQuota(60, createdAtUtc: baseNow.subtract(const Duration(minutes: 3)));
      final immediate = RulePolicy.evaluateRuleChange(
        oldRule: freshQuota,
        newRule: null,
        nowUtc: baseNow,
      );
      expect(immediate.action, RuleChangeAction.applyImmediate);

      final legacyQuota = makeQuota(60, createdAtUtc: null);
      final pending = RulePolicy.evaluateRuleChange(
        oldRule: legacyQuota,
        newRule: null,
        nowUtc: baseNow,
      );
      expect(pending.action, RuleChangeAction.requirePendingMandiri);
    });

    test('Challenge-linked lock cannot be loosened or deleted', () {
      final challengeLock = RuleSnapshot(
        id: 'ch-1',
        ruleType: RuleType.detox,
        packageNames: const {'com.instagram.android'},
        isChallengeLinked: true,
        createdAtUtc: oldCreated,
        detoxEndUtc: baseNow.add(const Duration(days: 2)),
      );
      final decision = RulePolicy.evaluateRuleChange(
        oldRule: challengeLock,
        newRule: null,
        nowUtc: baseNow,
      );
      expect(decision.action, RuleChangeAction.blockedByChallenge);
    });

    test('Mode Demo shortens 24h -> 1m and 72h -> 2m for edits, while demo delete stays immediate', () {
      final demoQuota = RuleSnapshot(
        id: 'demo-q1',
        ruleType: RuleType.quota,
        packageNames: const {'com.instagram.android'},
        isDemo: true,
        createdAtUtc: baseNow, // freshly created still tests PendingChange in demo
        dailyQuotaMinutes: 60,
      );
      final smallEdit = RuleSnapshot(
        id: 'demo-q1',
        ruleType: RuleType.quota,
        packageNames: const {'com.instagram.android'},
        isDemo: true,
        createdAtUtc: baseNow,
        dailyQuotaMinutes: 70, // ~14% -> SMALL (1 min)
      );
      final bigEdit = RuleSnapshot(
        id: 'demo-q1',
        ruleType: RuleType.quota,
        packageNames: const {'com.instagram.android'},
        isDemo: true,
        createdAtUtc: baseNow,
        dailyQuotaMinutes: 180, // ~67% -> BIG (2 min)
      );

      final smallDemo = RulePolicy.evaluateRuleChange(
        oldRule: demoQuota,
        newRule: smallEdit,
        nowUtc: baseNow,
        isDemoMode: true,
      );
      expect(smallDemo.action, RuleChangeAction.requirePendingMandiri);
      expect(smallDemo.effectiveAtUtc, baseNow.add(const Duration(minutes: 1)));

      final bigDemo = RulePolicy.evaluateRuleChange(
        oldRule: demoQuota,
        newRule: bigEdit,
        nowUtc: baseNow,
        isDemoMode: true,
      );
      expect(bigDemo.action, RuleChangeAction.requirePendingMandiri);
      expect(bigDemo.effectiveAtUtc, baseNow.add(const Duration(minutes: 2)));

      final demoDelete = RulePolicy.evaluateRuleChange(
        oldRule: demoQuota,
        newRule: null,
        nowUtc: baseNow,
        isDemoMode: true,
      );
      expect(demoDelete.action, RuleChangeAction.applyImmediate);
    });

    test('Mode Komitmen requires trusted approval instead of Mandiri pending', () {
      final decision = RulePolicy.evaluateRuleChange(
        oldRule: makeQuota(60, createdAtUtc: oldCreated),
        newRule: makeQuota(70, createdAtUtc: oldCreated),
        nowUtc: baseNow,
        isCommitmentMode: true,
      );
      expect(decision.action, RuleChangeAction.requireTrustedApproval);
    });

    test('Written reason validation enforces >=15 chars, >=3 words, non-repetitive', () {
      expect(RulePolicy.isValidReason('pendek'), isFalse);
      expect(RulePolicy.isValidReason('aaaaaaaaaaaaaaaaaaaa'), isFalse);
      expect(RulePolicy.isValidReason('tes tes tes tes tes'), isFalse);
      expect(RulePolicy.isValidReason('Saya perlu cek pesan penting kantor'), isTrue);
    });

    test('PendingChange transitions: pending -> awaitingConfirmation -> expired (fail-closed)', () {
      final pending = PendingChange(
        id: 'pc-1',
        lockId: 'quota-1',
        targetLabel: 'Sosmed',
        kind: PendingChangeKind.editQuota,
        oldJson: '{}',
        newJson: '{}',
        reason: 'Saya butuh waktu lebih untuk tugas',
        severity: LoosenSeverity.small,
        requestedAtUtc: baseNow,
        effectiveAtUtc: baseNow.add(const Duration(hours: 24)),
        confirmDeadlineUtc: baseNow.add(const Duration(hours: 48)),
        status: PendingChangeStatus.pending,
        modeAtRequest: 'mandiri',
      );

      // Before effective_at -> still pending
      expect(pending.statusAt(baseNow.add(const Duration(hours: 12))), PendingChangeStatus.pending);
      // Inside 24h confirmation window -> awaitingConfirmation
      expect(pending.statusAt(baseNow.add(const Duration(hours: 25))), PendingChangeStatus.awaitingConfirmation);
      // Past confirm_deadline -> expired (fail-closed, never auto-applied)
      expect(pending.statusAt(baseNow.add(const Duration(hours: 49))), PendingChangeStatus.expired);
    });
  });
}
