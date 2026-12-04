import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/policy/streak_engine.dart';
import 'package:jeda/core/services/unlock_attempts_db.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Streak Stage 2 — StreakEngine pure deterministic rules', () {
    DailyLogRecord log(
      String date, {
      bool hasLock = true,
      int passes = 0,
      bool freeDay = false,
    }) {
      return DailyLogRecord(
        dateLocal: date,
        hasActiveLock: hasLock,
        passesUsed: passes,
        isFreeDay: freeDay,
        isCleanDay: StreakEngine.isDayClean(
          hasActiveLock: hasLock,
          passesUsed: passes,
          isFreeDay: freeDay,
        ),
        updatedAtUtc: DateTime.utc(2026, 12, 4).millisecondsSinceEpoch,
      );
    }

    test('Clean days (0, 1, 2 passes with active lock) increment streak idempotently', () {
      final logs = [
        log('2026-12-01', passes: 0),
        log('2026-12-02', passes: 1),
        log('2026-12-03', passes: 2),
        log('2026-12-04', passes: 2),
      ];

      final first = StreakEngine.compute(logs: logs, todayDateLocal: '2026-12-04');
      final second = StreakEngine.compute(logs: logs, todayDateLocal: '2026-12-04');

      expect(first.currentStreakDays, 4);
      expect(first.longestStreakDays, 4);
      expect(first.todayStatus, DailyStreakStatus.warning); // 2 passes -> next pass breaks
      expect(second.currentStreakDays, first.currentStreakDays);
      expect(second.longestStreakDays, first.longestStreakDays);
    });

    test('3rd pass today immediately breaks current streak to 0 while preserving longest', () {
      final logs = [
        log('2026-12-01', passes: 0),
        log('2026-12-02', passes: 1),
        log('2026-12-03', passes: 0),
        log('2026-12-04', passes: 3),
      ];

      final res = StreakEngine.compute(logs: logs, todayDateLocal: '2026-12-04');
      expect(res.currentStreakDays, 0);
      expect(res.longestStreakDays, 3);
      expect(res.todayStatus, DailyStreakStatus.broken);
    });

    test('No active lock today preserves yesterday streak without incrementing; past day without lock breaks streak', () {
      final todayNoLock = [
        log('2026-12-02', passes: 0),
        log('2026-12-03', passes: 0),
        log('2026-12-04', hasLock: false, passes: 0),
      ];
      final resToday = StreakEngine.compute(logs: todayNoLock, todayDateLocal: '2026-12-04');
      expect(resToday.currentStreakDays, 2);
      expect(resToday.todayStatus, DailyStreakStatus.noLock);

      // Next day (Dec 5), Dec 4 is now a completed day with no lock -> streak resets
      final nextDay = [
        ...todayNoLock,
        log('2026-12-05', hasLock: true, passes: 0),
      ];
      final resNext = StreakEngine.compute(logs: nextDay, todayDateLocal: '2026-12-05');
      expect(resNext.currentStreakDays, 1);
      expect(resNext.longestStreakDays, 2);
    });

    test('Free day bridges streak without incrementing', () {
      final logs = [
        log('2026-12-01', passes: 0),
        log('2026-12-02', hasLock: false, passes: 0, freeDay: true),
        log('2026-12-03', passes: 1),
      ];
      final res = StreakEngine.compute(logs: logs, todayDateLocal: '2026-12-03');
      expect(res.currentStreakDays, 2);
      expect(res.longestStreakDays, 2);
    });

    test('enumerateLocalDates generates exact missing calendar range for offline backfill', () {
      final days = StreakEngine.enumerateLocalDates('2026-11-29', '2026-12-02');
      expect(days, ['2026-11-29', '2026-11-30', '2026-12-01', '2026-12-02']);
    });
  });

  group('Streak Stage 2 — SQLite v1 -> v2 migration preserves unlock_attempts and adds daily_log', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jeda_streak_v2_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Upgrading existing v1 DB creates daily_log and preserves existing unlock_attempts', () async {
      final dbPath = p.join(tempDir.path, 'migrate_v1_to_v2.db');

      // 1. Create a v1 database manually with one unlock_attempts row
      final v1Db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE unlock_attempts (
                id TEXT PRIMARY KEY,
                package_name TEXT NOT NULL,
                app_label TEXT NOT NULL,
                lock_id TEXT NOT NULL,
                attempt_no INTEGER NOT NULL,
                ladder_level INTEGER NOT NULL,
                intent_text TEXT NOT NULL,
                requested_minutes INTEGER NOT NULL,
                granted_minutes INTEGER NOT NULL,
                outcome TEXT NOT NULL,
                created_at_utc INTEGER NOT NULL,
                local_hour INTEGER NOT NULL,
                local_dow INTEGER NOT NULL
              )
            ''');
          },
        ),
      );
      await v1Db.insert('unlock_attempts', {
        'id': 'legacy-1',
        'package_name': 'com.instagram.android',
        'app_label': 'Instagram',
        'lock_id': 'lock-1',
        'attempt_no': 1,
        'ladder_level': 1,
        'intent_text': 'Cek pesan penting dari dosen',
        'requested_minutes': 10,
        'granted_minutes': 10,
        'outcome': 'pass_granted',
        'created_at_utc': DateTime.utc(2026, 12, 4, 3, 0).millisecondsSinceEpoch,
        'local_hour': 10,
        'local_dow': 5,
      });
      await v1Db.close();

      // 2. Open with UnlockAttemptsDb (v2) — triggers _onUpgrade
      final v2Db = await UnlockAttemptsDb.open(
        dbPath: dbPath,
        factory: databaseFactoryFfi,
      );
      try {
        // Existing attempt preserved
        final count = await v2Db.countGrantedPassesInRange(
          DateTime.utc(2026, 12, 4, 0, 0).millisecondsSinceEpoch,
          DateTime.utc(2026, 12, 5, 0, 0).millisecondsSinceEpoch,
        );
        expect(count, 1);

        // daily_log works seamlessly
        await v2Db.upsertDailyLog(
          DailyLogRecord(
            dateLocal: '2026-12-04',
            hasActiveLock: true,
            passesUsed: 1,
            isCleanDay: true,
            updatedAtUtc: DateTime.utc(2026, 12, 4, 3, 5).millisecondsSinceEpoch,
          ),
        );
        final fetched = await v2Db.getDailyLog('2026-12-04');
        expect(fetched, isNotNull);
        expect(fetched!.passesUsed, 1);
        expect(fetched.isCleanDay, isTrue);
      } finally {
        await v2Db.close();
      }
    });
  });
}
