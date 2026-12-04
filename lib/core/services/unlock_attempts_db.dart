import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Allowed outcomes for an unlock attempt record (T14c).
enum UnlockAttemptOutcome {
  passGranted('pass_granted'),
  cancelled('cancelled'),
  blocked('blocked'),
  approvalRequested('approval_requested');

  final String dbValue;
  const UnlockAttemptOutcome(this.dbValue);

  static UnlockAttemptOutcome fromDb(String value) {
    return UnlockAttemptOutcome.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => UnlockAttemptOutcome.blocked,
    );
  }
}

class UnlockAttemptRecord {
  final String id;
  final String packageName;
  final String appLabel;
  final String lockId;
  final int attemptNo;
  final int ladderLevel;
  final String intentText;
  final int requestedMinutes;
  final int grantedMinutes;
  final UnlockAttemptOutcome outcome;
  final int createdAtUtc; // epoch milliseconds UTC
  final int localHour; // 0..23
  final int localDow; // 1 (Mon)..7 (Sun)

  const UnlockAttemptRecord({
    required this.id,
    required this.packageName,
    required this.appLabel,
    required this.lockId,
    required this.attemptNo,
    required this.ladderLevel,
    required this.intentText,
    required this.requestedMinutes,
    required this.grantedMinutes,
    required this.outcome,
    required this.createdAtUtc,
    required this.localHour,
    required this.localDow,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'package_name': packageName,
        'app_label': appLabel,
        'lock_id': lockId,
        'attempt_no': attemptNo,
        'ladder_level': ladderLevel,
        'intent_text': intentText,
        'requested_minutes': requestedMinutes,
        'granted_minutes': grantedMinutes,
        'outcome': outcome.dbValue,
        'created_at_utc': createdAtUtc,
        'local_hour': localHour,
        'local_dow': localDow,
      };

  factory UnlockAttemptRecord.fromMap(Map<String, Object?> m) {
    return UnlockAttemptRecord(
      id: m['id'] as String,
      packageName: m['package_name'] as String,
      appLabel: m['app_label'] as String,
      lockId: m['lock_id'] as String,
      attemptNo: (m['attempt_no'] as num).toInt(),
      ladderLevel: (m['ladder_level'] as num).toInt(),
      intentText: m['intent_text'] as String,
      requestedMinutes: (m['requested_minutes'] as num).toInt(),
      grantedMinutes: (m['granted_minutes'] as num).toInt(),
      outcome: UnlockAttemptOutcome.fromDb(m['outcome'] as String),
      createdAtUtc: (m['created_at_utc'] as num).toInt(),
      localHour: (m['local_hour'] as num).toInt(),
      localDow: (m['local_dow'] as num).toInt(),
    );
  }
}

/// Daily streak log row persisted in SQLite (`daily_log`, schema v2 — Streak Stage 2).
class DailyLogRecord {
  final String dateLocal; // YYYY-MM-DD in device local timezone (anchored to ClockGuard)
  final bool hasActiveLock;
  final int passesUsed;
  final bool isFreeDay;
  final bool isCleanDay;
  final int updatedAtUtc;

  const DailyLogRecord({
    required this.dateLocal,
    required this.hasActiveLock,
    required this.passesUsed,
    this.isFreeDay = false,
    required this.isCleanDay,
    required this.updatedAtUtc,
  });

  Map<String, Object?> toMap() => {
        'date_local': dateLocal,
        'has_active_lock': hasActiveLock ? 1 : 0,
        'passes_used': passesUsed,
        'is_free_day': isFreeDay ? 1 : 0,
        'is_clean_day': isCleanDay ? 1 : 0,
        'updated_at_utc': updatedAtUtc,
      };

  factory DailyLogRecord.fromMap(Map<String, Object?> m) {
    return DailyLogRecord(
      dateLocal: m['date_local'] as String,
      hasActiveLock: ((m['has_active_lock'] as num?)?.toInt() ?? 0) == 1,
      passesUsed: (m['passes_used'] as num?)?.toInt() ?? 0,
      isFreeDay: ((m['is_free_day'] as num?)?.toInt() ?? 0) == 1,
      isCleanDay: ((m['is_clean_day'] as num?)?.toInt() ?? 0) == 1,
      updatedAtUtc: (m['updated_at_utc'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Versioned local SQLite DAO for `unlock_attempts` (T14c) and `daily_log` (Streak Stage 2).
/// All written intents stay strictly on-device unless explicitly sent in a T15 approval request.
class UnlockAttemptsDb {
  static const int databaseVersion = 2;
  static const String databaseName = 'jeda_unlock_attempts.db';
  static const String tableName = 'unlock_attempts';
  static const String dailyLogTableName = 'daily_log';

  final Database _db;

  UnlockAttemptsDb._(this._db);

  /// Opens the default on-device SQLite database (or custom [dbPath] / [factory] for tests).
  static Future<UnlockAttemptsDb> open({
    String? dbPath,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final resolvedPath = dbPath ?? p.join(await dbFactory.getDatabasesPath(), databaseName);
    final db = await dbFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: databaseVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return UnlockAttemptsDb._(db);
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $tableName (
        id TEXT PRIMARY KEY,
        package_name TEXT NOT NULL,
        app_label TEXT NOT NULL,
        lock_id TEXT NOT NULL,
        attempt_no INTEGER NOT NULL,
        ladder_level INTEGER NOT NULL,
        intent_text TEXT NOT NULL,
        requested_minutes INTEGER NOT NULL,
        granted_minutes INTEGER NOT NULL,
        outcome TEXT NOT NULL CHECK(outcome IN ('pass_granted', 'cancelled', 'blocked', 'approval_requested')),
        created_at_utc INTEGER NOT NULL,
        local_hour INTEGER NOT NULL,
        local_dow INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_unlock_attempts_created_at_utc ON $tableName(created_at_utc)');
    await db.execute('CREATE INDEX idx_unlock_attempts_package_name ON $tableName(package_name)');
    await db.execute('CREATE INDEX idx_unlock_attempts_local_hour ON $tableName(local_hour)');
    await _createDailyLogTable(db);
  }

  static Future<void> _createDailyLogTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $dailyLogTableName (
        date_local TEXT PRIMARY KEY,
        has_active_lock INTEGER NOT NULL DEFAULT 0,
        passes_used INTEGER NOT NULL DEFAULT 0,
        is_free_day INTEGER NOT NULL DEFAULT 0,
        is_clean_day INTEGER NOT NULL DEFAULT 0,
        updated_at_utc INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createDailyLogTable(db);
    }
  }

  Future<void> upsertDailyLog(DailyLogRecord record) async {
    await _db.insert(
      dailyLogTableName,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<DailyLogRecord?> getDailyLog(String dateLocal) async {
    final rows = await _db.query(
      dailyLogTableName,
      where: 'date_local = ?',
      whereArgs: [dateLocal],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DailyLogRecord.fromMap(rows.first);
  }

  Future<List<DailyLogRecord>> getDailyLogsOrdered() async {
    final rows = await _db.query(
      dailyLogTableName,
      orderBy: 'date_local ASC',
    );
    return rows.map(DailyLogRecord.fromMap).toList();
  }

  Future<void> insertAttempt(UnlockAttemptRecord record) async {
    await _db.insert(
      tableName,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Counts granted passes across ALL apps within `[dayStartUtcMs, dayEndUtcMs)`.
  Future<int> countGrantedPassesInRange(int dayStartUtcMs, int dayEndUtcMs) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COUNT(*) AS cnt
      FROM $tableName
      WHERE outcome = 'pass_granted'
        AND created_at_utc >= ?
        AND created_at_utc < ?
      ''',
      [dayStartUtcMs, dayEndUtcMs],
    );
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  /// Returns previous written intents granted today (ordered oldest -> newest).
  Future<List<String>> getPreviousIntentsInRange(int dayStartUtcMs, int dayEndUtcMs) async {
    final rows = await _db.rawQuery(
      '''
      SELECT intent_text
      FROM $tableName
      WHERE outcome = 'pass_granted'
        AND created_at_utc >= ?
        AND created_at_utc < ?
      ORDER BY created_at_utc ASC
      ''',
      [dayStartUtcMs, dayEndUtcMs],
    );
    return rows.map((r) => r['intent_text'] as String).toList();
  }

  /// Returns full records of granted passes within `[dayStartUtcMs, dayEndUtcMs)` (newest -> oldest).
  Future<List<UnlockAttemptRecord>> getGrantedPassesInRange(int dayStartUtcMs, int dayEndUtcMs) async {
    final rows = await _db.rawQuery(
      '''
      SELECT *
      FROM $tableName
      WHERE outcome = 'pass_granted'
        AND created_at_utc >= ?
        AND created_at_utc < ?
      ORDER BY created_at_utc DESC
      ''',
      [dayStartUtcMs, dayEndUtcMs],
    );
    return rows.map(UnlockAttemptRecord.fromMap).toList();
  }

  /// Query 1 (docs/QUERIES.md): Request count grouped by local hour over the last 7 days.
  Future<List<Map<String, Object?>>> getRequestsByHourLast7Days(int nowUtcMs) async {
    final sevenDaysAgoMs = nowUtcMs - const Duration(days: 7).inMilliseconds;
    return _db.rawQuery(
      '''
      SELECT local_hour, COUNT(*) AS request_count
      FROM $tableName
      WHERE created_at_utc >= ?
      GROUP BY local_hour
      ORDER BY local_hour ASC
      ''',
      [sevenDaysAgoMs],
    );
  }

  /// Query 2 (docs/QUERIES.md): Top 5 most-requested apps.
  Future<List<Map<String, Object?>>> getTop5RequestedApps() async {
    return _db.rawQuery(
      '''
      SELECT package_name, app_label, COUNT(*) AS request_count
      FROM $tableName
      GROUP BY package_name, app_label
      ORDER BY request_count DESC, package_name ASC
      LIMIT 5
      ''',
    );
  }

  /// Query 3 (docs/QUERIES.md): Daily trend over the last [days] days (bucketed by UTC day or shifted local day).
  Future<List<Map<String, Object?>>> getDailyTrend(
    int nowUtcMs, {
    int days = 7,
    int localOffsetMs = 0,
  }) async {
    final cutoffMs = nowUtcMs - Duration(days: days).inMilliseconds;
    return _db.rawQuery(
      '''
      SELECT
        date((created_at_utc + ?) / 1000, 'unixepoch') AS day_local,
        COUNT(*) AS total_requests,
        SUM(CASE WHEN outcome = 'pass_granted' THEN 1 ELSE 0 END) AS granted_count,
        SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_count
      FROM $tableName
      WHERE created_at_utc >= ?
      GROUP BY day_local
      ORDER BY day_local ASC
      ''',
      [localOffsetMs, cutoffMs],
    );
  }

  /// Query 4 (docs/QUERIES.md): Ratio of cancelled requests (user paused & decided not to open).
  Future<Map<String, Object?>> getCancellationRatio() async {
    final rows = await _db.rawQuery(
      '''
      SELECT
        COUNT(*) AS total_requests,
        SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_count,
        CASE
          WHEN COUNT(*) = 0 THEN 0.0
          ELSE CAST(SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS REAL) / COUNT(*)
        END AS cancellation_ratio
      FROM $tableName
      ''',
    );
    return rows.first;
  }

  Future<void> close() async {
    await _db.close();
  }
}
