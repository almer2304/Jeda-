import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/models/schedule_interval.dart';

void main() {
  group('ScheduleInterval evaluation', () {
    test('same-day schedule activates strictly within start..end on selected days', () {
      // Monday (1) to Friday (5), 09:00 - 17:00
      final interval = ScheduleInterval(
        id: 'workdays',
        start: '09:00',
        end: '17:00',
        days: const [1, 2, 3, 4, 5],
      );

      // 2026-11-30 is a Monday (weekday == 1)
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 30, 8, 59)), isFalse);
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 30, 9, 0)), isTrue);
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 30, 13, 30)), isTrue);
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 30, 17, 0)), isTrue);
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 30, 17, 1)), isFalse);

      // 2026-11-29 is a Sunday (weekday == 7) — not in [1..5]
      expect(interval.isCurrentlyActive(DateTime(2026, 11, 29, 12, 0)), isFalse);
    });

    test('midnight-crossing schedule activates before midnight and spills into next morning', () {
      // Monday (1) night 22:00 -> Tuesday morning 06:00
      final bedtime = ScheduleInterval(
        id: 'bedtime-mon',
        start: '22:00',
        end: '06:00',
        days: const [1],
      );

      expect(bedtime.isMidnightCrossing, isTrue);

      // Monday 2026-11-30
      expect(bedtime.isCurrentlyActive(DateTime(2026, 11, 30, 5, 0)), isFalse); // Sunday not scheduled
      expect(bedtime.isCurrentlyActive(DateTime(2026, 11, 30, 21, 59)), isFalse);
      expect(bedtime.isCurrentlyActive(DateTime(2026, 11, 30, 22, 0)), isTrue);
      expect(bedtime.isCurrentlyActive(DateTime(2026, 11, 30, 23, 59)), isTrue);

      // Tuesday 2026-12-01 (spillover from Monday night)
      expect(bedtime.isCurrentlyActive(DateTime(2026, 12, 1, 0, 0)), isTrue);
      expect(bedtime.isCurrentlyActive(DateTime(2026, 12, 1, 5, 59)), isTrue);
      expect(bedtime.isCurrentlyActive(DateTime(2026, 12, 1, 6, 0)), isTrue);
      expect(bedtime.isCurrentlyActive(DateTime(2026, 12, 1, 6, 1)), isFalse);
    });

    test('Sunday-to-Monday midnight-crossing wraps around weekday 7 -> 1 properly', () {
      // Sunday (7) 23:00 -> Monday (1) 05:00
      final sundayNight = ScheduleInterval(
        id: 'sunday-night',
        start: '23:00',
        end: '05:00',
        days: const [7],
      );

      // Sunday 2026-11-29 23:15 -> active
      expect(sundayNight.isCurrentlyActive(DateTime(2026, 11, 29, 23, 15)), isTrue);
      // Monday 2026-11-30 02:30 -> active (prevDay == 7)
      expect(sundayNight.isCurrentlyActive(DateTime(2026, 11, 30, 2, 30)), isTrue);
      // Monday 2026-11-30 05:01 -> inactive
      expect(sundayNight.isCurrentlyActive(DateTime(2026, 11, 30, 5, 1)), isFalse);
      // Tuesday 2026-12-01 02:30 -> inactive (prevDay == 1, not 7)
      expect(sundayNight.isCurrentlyActive(DateTime(2026, 12, 1, 2, 30)), isFalse);
    });

    test('detects overlap across midnight spillover into next day', () {
      final monNight = ScheduleInterval(
        id: 'mon-night',
        start: '22:00',
        end: '07:00',
        days: const [1],
      );
      final tueEarly = ScheduleInterval(
        id: 'tue-early',
        start: '06:00',
        end: '09:00',
        days: const [2],
      );
      final tueLate = ScheduleInterval(
        id: 'tue-late',
        start: '08:00',
        end: '10:00',
        days: const [2],
      );

      expect(monNight.overlapsWith(tueEarly), isTrue);
      expect(monNight.overlapsWith(tueLate), isFalse);
    });
  });
}
