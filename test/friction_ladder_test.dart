import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/policy/friction_ladder.dart';
import 'package:jeda/core/policy/intent_validator.dart';
import 'package:jeda/core/policy/policy_constants.dart';

void main() {
  group('T14a — FrictionLadder.ladderFor', () {
    test('Mandiri levels 1, 2, 3 escalate breath pause 10/30/60s and warn streak on #3', () {
      final step1 = FrictionLadder.ladderFor(
        attemptNoToday: 1,
        mode: EnforcementMode.mandiri,
      );
      expect(step1.blocked, isFalse);
      expect(step1.requiresApproval, isFalse);
      expect(step1.pauseSeconds, 10);
      expect(step1.durationMinutes, PolicyConstants.passDurationMinutes);
      expect(step1.showPreviousIntent, isFalse);
      expect(step1.warnStreakBreak, isFalse);

      final step2 = FrictionLadder.ladderFor(
        attemptNoToday: 2,
        mode: EnforcementMode.mandiri,
        minutesSinceLastPassEnded: 15,
      );
      expect(step2.blocked, isFalse);
      expect(step2.pauseSeconds, 30);
      expect(step2.durationMinutes, 10);
      expect(step2.showPreviousIntent, isTrue);
      expect(step2.warnStreakBreak, isFalse);
      expect(step2.message, contains('Sisa 1 izin'));

      final step3 = FrictionLadder.ladderFor(
        attemptNoToday: 3,
        mode: EnforcementMode.mandiri,
        minutesSinceLastPassEnded: 12,
      );
      expect(step3.blocked, isFalse);
      expect(step3.pauseSeconds, 60);
      expect(step3.durationMinutes, 10);
      expect(step3.showPreviousIntent, isTrue);
      expect(step3.warnStreakBreak, isTrue);
      expect(step3.message, contains('memutus streak'));
    });

    test('Mode Komitmen requiresApproval from attempt #1; 4th+ pass blocked in Mandiri', () {
      final mandiri4 = FrictionLadder.ladderFor(
        attemptNoToday: 4,
        mode: EnforcementMode.mandiri,
      );
      expect(mandiri4.blocked, isTrue);
      expect(mandiri4.requiresApproval, isFalse);

      for (final attempt in [1, 2, 3, 4]) {
        final komitmen = FrictionLadder.ladderFor(
          attemptNoToday: attempt,
          mode: EnforcementMode.komitmen,
        );
        expect(komitmen.blocked, isFalse);
        expect(komitmen.requiresApproval, isTrue);
        expect(komitmen.durationMinutes, 10);
      }
    });

    test('Minimum gap between passes blocks when elapsed < 10 min (unless Mode Demo)', () {
      final tooSoon = FrictionLadder.ladderFor(
        attemptNoToday: 2,
        mode: EnforcementMode.mandiri,
        minutesSinceLastPassEnded: 4,
      );
      expect(tooSoon.blocked, isTrue);
      expect(tooSoon.waitGapRemainingMinutes, 6);
      expect(tooSoon.pauseSeconds, 0);

      final demoAllowed = FrictionLadder.ladderFor(
        attemptNoToday: 2,
        mode: EnforcementMode.mandiri,
        isDemo: true,
        minutesSinceLastPassEnded: 1,
      );
      expect(demoAllowed.blocked, isFalse);
      expect(demoAllowed.pauseSeconds, PolicyConstants.demoBreathPauseSeconds);
    });

    test('Detox penuh allows emergency pass (Komitmen via approval, Mandiri via ladder); challenge-linked always blocked', () {
      final detoxKomitmen = FrictionLadder.ladderFor(
        attemptNoToday: 1,
        mode: EnforcementMode.komitmen,
        restrictionKind: LockRestrictionKind.detox,
      );
      expect(detoxKomitmen.blocked, isFalse);
      expect(detoxKomitmen.requiresApproval, isTrue);

      final detoxMandiri = FrictionLadder.ladderFor(
        attemptNoToday: 1,
        mode: EnforcementMode.mandiri,
        restrictionKind: LockRestrictionKind.detox,
      );
      expect(detoxMandiri.blocked, isFalse);
      expect(detoxMandiri.requiresApproval, isFalse);
      expect(detoxMandiri.pauseSeconds, 10);

      final challenge = FrictionLadder.ladderFor(
        attemptNoToday: 1,
        mode: EnforcementMode.komitmen,
        restrictionKind: LockRestrictionKind.schedule,
        isChallengeLinked: true,
      );
      expect(challenge.blocked, isTrue);
      expect(challenge.requiresApproval, isFalse);
    });

    test('Mode Demo shortens breath pause to 3 seconds across levels 1-3', () {
      for (final level in [1, 2, 3]) {
        final step = FrictionLadder.ladderFor(
          attemptNoToday: level,
          mode: EnforcementMode.mandiri,
          isDemo: true,
        );
        expect(step.blocked, isFalse);
        expect(step.pauseSeconds, 3);
      }
    });

    test('localDayKey rolls over at local midnight (WIB UTC+7), not UTC midnight', () {
      const wib = Duration(hours: 7);
      // 2026-12-04 16:59 UTC = 2026-12-04 23:59 WIB
      final beforeMidnightWib = DateTime.utc(2026, 12, 4, 16, 59);
      // 2026-12-04 17:00 UTC = 2026-12-05 00:00 WIB
      final afterMidnightWib = DateTime.utc(2026, 12, 4, 17, 0);

      expect(FrictionLadder.localDayKey(beforeMidnightWib, wib), '2026-12-04');
      expect(FrictionLadder.localDayKey(afterMidnightWib, wib), '2026-12-05');
    });
  });

  group('T14a — IntentValidator', () {
    test('rejects too short, <3 words, and repetitive filler text', () {
      expect(IntentValidator.validate('buka bentar').isValid, isFalse);
      expect(IntentValidator.validate('satu dua').isValid, isFalse);
      expect(IntentValidator.validate('aaaaaaaaaaaaaaaaaaaa').isValid, isFalse);
      expect(IntentValidator.validate('tes tes tes tes tes').isValid, isFalse);
      expect(IntentValidator.validate('aa aa aa aa aa aa').isValid, isFalse);
    });

    test('accepts meaningful written intent >=15 chars and >=3 words', () {
      expect(IntentValidator.validate('Balas chat dosen soal revisi').isValid, isTrue);
      expect(IntentValidator.validate('Cek alamat pengiriman paket kurir').isValid, isTrue);
    });
  });
}
