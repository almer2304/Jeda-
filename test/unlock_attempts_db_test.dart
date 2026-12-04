import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/services/unlock_attempts_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('T14c — SQLite unlock_attempts migration, DAO, and all 4 aggregate queries', () async {
    final db = await UnlockAttemptsDb.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );

    final baseNow = DateTime.utc(2026, 12, 4, 14, 0).millisecondsSinceEpoch;
    const oneHourMs = 3600 * 1000;
    const oneDayMs = 24 * oneHourMs;
    const wibOffsetMs = 7 * oneHourMs;

    final samples = [
      // Today (day 0): 2 granted, 1 cancelled on Instagram & TikTok
      UnlockAttemptRecord(
        id: 'a1',
        packageName: 'com.instagram.android',
        appLabel: 'Instagram',
        lockId: 'lock-1',
        attemptNo: 1,
        ladderLevel: 1,
        intentText: 'Balas pesan penting dari teman kuliah',
        requestedMinutes: 10,
        grantedMinutes: 10,
        outcome: UnlockAttemptOutcome.passGranted,
        createdAtUtc: baseNow - 2 * oneHourMs,
        localHour: 19,
        localDow: 5,
      ),
      UnlockAttemptRecord(
        id: 'a2',
        packageName: 'com.instagram.android',
        appLabel: 'Instagram',
        lockId: 'lock-1',
        attemptNo: 2,
        ladderLevel: 2,
        intentText: 'Cek jadwal acara komunitas malam ini',
        requestedMinutes: 10,
        grantedMinutes: 0,
        outcome: UnlockAttemptOutcome.cancelled,
        createdAtUtc: baseNow - oneHourMs,
        localHour: 20,
        localDow: 5,
      ),
      UnlockAttemptRecord(
        id: 'a3',
        packageName: 'com.zhiliaoapp.musically',
        appLabel: 'TikTok',
        lockId: 'lock-2',
        attemptNo: 2,
        ladderLevel: 2,
        intentText: 'Cari resep masakan singkat untuk makan malam',
        requestedMinutes: 10,
        grantedMinutes: 10,
        outcome: UnlockAttemptOutcome.passGranted,
        createdAtUtc: baseNow - 30 * 60 * 1000,
        localHour: 20,
        localDow: 5,
      ),
      // Yesterday (day -1): 1 cancelled on YouTube
      UnlockAttemptRecord(
        id: 'a4',
        packageName: 'com.google.android.youtube',
        appLabel: 'YouTube',
        lockId: 'lock-3',
        attemptNo: 1,
        ladderLevel: 1,
        intentText: 'Nonton tutorial singkat perbaikan kode Flutter',
        requestedMinutes: 10,
        grantedMinutes: 0,
        outcome: UnlockAttemptOutcome.cancelled,
        createdAtUtc: baseNow - oneDayMs,
        localHour: 20,
        localDow: 4,
      ),
      // 10 days ago (outside 7-day window): 1 blocked on X
      UnlockAttemptRecord(
        id: 'a5',
        packageName: 'com.twitter.android',
        appLabel: 'X',
        lockId: 'lock-4',
        attemptNo: 4,
        ladderLevel: 4,
        intentText: 'Cek berita terkini soal jadwal kereta',
        requestedMinutes: 10,
        grantedMinutes: 0,
        outcome: UnlockAttemptOutcome.blocked,
        createdAtUtc: baseNow - 10 * oneDayMs,
        localHour: 9,
        localDow: 1,
      ),
    ];

    for (final s in samples) {
      await db.insertAttempt(s);
    }

    // Daily granted count & previous intents
    final dayStart = baseNow - 5 * oneHourMs;
    final dayEnd = baseNow + oneHourMs;
    expect(await db.countGrantedPassesInRange(dayStart, dayEnd), 2);
    final intents = await db.getPreviousIntentsInRange(dayStart, dayEnd);
    expect(intents.length, 2);
    expect(intents.first, contains('Balas pesan penting'));

    // Query 1: Requests by local hour over last 7 days (excludes a5 from 10 days ago)
    final byHour = await db.getRequestsByHourLast7Days(baseNow);
    expect(byHour.length, 2); // hour 19 (1x), hour 20 (3x)
    expect(byHour[0]['local_hour'], 19);
    expect(byHour[0]['request_count'], 1);
    expect(byHour[1]['local_hour'], 20);
    expect(byHour[1]['request_count'], 3);

    // Query 2: Top 5 most-requested apps
    final topApps = await db.getTop5RequestedApps();
    expect(topApps.length, 4);
    expect(topApps.first['package_name'], 'com.instagram.android');
    expect(topApps.first['request_count'], 2);

    // Query 3: Daily trend (last 7 days -> 2 days)
    final trend = await db.getDailyTrend(baseNow, days: 7, localOffsetMs: wibOffsetMs);
    expect(trend.length, 2);
    expect(trend.last['total_requests'], 3);
    expect(trend.last['granted_count'], 2);
    expect(trend.last['cancelled_count'], 1);

    // Query 4: Cancellation ratio (2 cancelled out of 5 total = 0.4)
    final ratio = await db.getCancellationRatio();
    expect(ratio['total_requests'], 5);
    expect(ratio['cancelled_count'], 2);
    expect((ratio['cancellation_ratio'] as num).toDouble(), closeTo(0.4, 0.0001));

    await db.close();
  });
}
