import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import '../models/lock_entry.dart';
import '../models/pending_change.dart';
import '../models/quota_entry.dart';
import '../models/trusted_models.dart';
import '../policy/rule_change_gate.dart';
import '../policy/policy_constants.dart';
import '../policy/trusted_mode_resolver.dart';

final storageServiceProvider = Provider<StorageService>((ref) {
  return StorageService();
});

final demoModeProvider = StateProvider<bool>((ref) {
  return ref.read(storageServiceProvider).isDemoMode();
});

class StorageService {
  static const String _lockBoxName = 'lock_entries';
  static const String _statsBoxName = 'user_stats';
  static const String _quotaBoxName = 'quota_entries';

  late Box<LockEntry> _lockBox;
  late Box _statsBox;
  late Box<QuotaEntry> _quotaBox;

  static const int currentSchemaVersion = 2;

  Future<void> init() async {
    _lockBox = await Hive.openBox<LockEntry>(_lockBoxName);
    _statsBox = await Hive.openBox(_statsBoxName);
    _quotaBox = await Hive.openBox<QuotaEntry>(_quotaBoxName);
    await _runSchemaMigrationIfNeeded();
  }

  /// Simple versioned Hive schema migration hook (T13c).
  Future<void> _runSchemaMigrationIfNeeded() async {
    final storedVersion = (_statsBox.get('schema_version') as int?) ?? 1;
    if (storedVersion < currentSchemaVersion) {
      // v1 -> v2: QuotaEntry.createdAt added as nullable HiveField(12) (null = legacy, no grace period)
      await _statsBox.put('schema_version', currentSchemaVersion);
    }
  }

  Future<void> addLock(LockEntry entry) async {
    await _lockBox.put(entry.id, entry);
    if (isDemoMode()) {
      await markItemAsDemo(entry.id);
    }
  }

  Future<void> removeLock(String id) async {
    await _lockBox.delete(id);
    await unmarkDemoItem(id);
  }

  Future<List<LockEntry>> getActiveLocks({DateTime? nowUtc}) async {
    return getActiveLocksSync(nowUtc: nowUtc);
  }

  List<LockEntry> getActiveLocksSync({DateTime? nowUtc}) {
    try {
      final now = (nowUtc ?? DateTime.now().toUtc()).toUtc();
      return _lockBox.values.where((entry) => entry.isActive && !entry.isExpiredAt(now)).toList();
    } catch (_) {
      return [];
    }
  }

  List<QuotaEntry> getAllQuotasSync() {
    try {
      return _quotaBox.values.toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> cleanExpiredLocks({DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now().toUtc()).toUtc();
    final expiredLocks = _lockBox.values
        .where((entry) => entry.isActive && !entry.isScheduled && entry.isExpiredAt(now))
        .toList();
    for (var lock in expiredLocks) {
      lock.isActive = false;
      await _lockBox.put(lock.id, lock);
      await incrementHoursSaved(lock.durationHours);
    }
  }

  // Quota Entry Methods
  Future<void> addQuota(QuotaEntry entry) async {
    await _quotaBox.put(entry.id, entry);
    if (isDemoMode()) {
      await markItemAsDemo(entry.id);
    }
  }

  Future<void> removeQuota(String id) async {
    await _quotaBox.delete(id);
    await unmarkDemoItem(id);
  }

  Future<List<QuotaEntry>> getAllQuotas({DateTime? nowUtc}) async {
    final list = _quotaBox.values.toList();
    for (var entry in list) {
      await _checkAndResetQuota(entry, nowUtc: nowUtc);
    }
    return list;
  }

  Future<bool> _checkAndResetQuota(QuotaEntry entry, {DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now().toUtc()).toLocal();
    bool needsSave = false;
    bool wasReset = false;

    // Reset daily quota if new day
    if (entry.lastResetDate.year != now.year ||
        entry.lastResetDate.month != now.month ||
        entry.lastResetDate.day != now.day) {
      entry.usedTodaySeconds = 0;
      entry.lastResetDate = now;
      needsSave = true;
      wasReset = true;
    }

    // Reset weekly emergency tickets (every 7 days)
    if (now.difference(entry.lastTicketResetDate).inDays >= 7) {
      entry.emergencyTickets = 2;
      entry.lastTicketResetDate = now;
      needsSave = true;
    }

    if (needsSave) {
      await _quotaBox.put(entry.id, entry);
    }
    return wasReset;
  }

  Future<void> addQuotaUsage(String packageName, int seconds) async {
    for (var entry in _quotaBox.values) {
      if (entry.packageNames.contains(packageName)) {
        await _checkAndResetQuota(entry);
        entry.usedTodaySeconds += seconds;
        await _quotaBox.put(entry.id, entry);
      }
    }
  }

  Future<void> syncNativeQuotaUsage(Map<String, int> nativeUsage, {DateTime? nowUtc}) async {
    for (var entry in _quotaBox.values) {
      final wasReset = await _checkAndResetQuota(entry, nowUtc: nowUtc);
      if (wasReset) {
        // If quota was reset for the new day in Flutter, keep usedTodaySeconds at 0
        continue;
      }
      int maxUsed = entry.usedTodaySeconds;
      for (var pkg in entry.packageNames) {
        if (nativeUsage.containsKey(pkg)) {
          final nativeSec = nativeUsage[pkg] ?? 0;
          if (nativeSec > maxUsed) {
            maxUsed = nativeSec;
          }
        }
      }
      if (maxUsed != entry.usedTodaySeconds) {
        entry.usedTodaySeconds = maxUsed;
        await _quotaBox.put(entry.id, entry);
      }
    }
  }

  Future<bool> useEmergencyTicket(String quotaId, int durationMinutes) async {
    final entry = _quotaBox.get(quotaId);
    if (entry != null && entry.emergencyTickets > 0) {
      entry.emergencyTickets -= 1;
      entry.activeEmergencyUntil = DateTime.now().add(Duration(minutes: durationMinutes));
      await _quotaBox.put(quotaId, entry);
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> getActiveRules({DateTime? nowUtc}) {
    final rules = <Map<String, dynamic>>[];
    final trustedUtc = (nowUtc ?? DateTime.now().toUtc()).toUtc();

    // 1. LockEntry rules
    for (final entry in _lockBox.values.where((entry) => entry.isActive && !entry.isExpiredAt(trustedUtc))) {
      if (entry.isScheduled) {
        for (final interval in entry.allIntervals) {
          final javaDays = interval.days.map((d) => d == 7 ? 1 : d + 1).toList();
          final startParts = interval.start.split(':');
          final endParts = interval.end.split(':');
          rules.add({
            "packageName": entry.packageName,
            "groupName": entry.appName,
            "isScheduled": true,
            "intervalId": interval.id,
            "startHour": int.parse(startParts[0]),
            "startMinute": int.parse(startParts[1]),
            "endHour": int.parse(endParts[0]),
            "endMinute": int.parse(endParts[1]),
            "days": javaDays,
            if (entry.focusGoal != null && entry.focusGoal!.isNotEmpty) "focusGoal": entry.focusGoal!,
            if (entry.description != null && entry.description!.isNotEmpty) "description": entry.description!,
          });
        }
      } else {
        final isDemoItem = isDemoLock(entry.id);
        final effectiveEndMillis = isDemoItem
            ? entry.startTime.add(const Duration(minutes: 2)).millisecondsSinceEpoch
            : entry.endTime.millisecondsSinceEpoch;
        rules.add({
          "packageName": entry.packageName,
          "groupName": entry.appName,
          "isScheduled": false,
          "isDemo": isDemoItem,
          "endTimeMillis": effectiveEndMillis,
          if (entry.focusGoal != null && entry.focusGoal!.isNotEmpty) "focusGoal": entry.focusGoal!,
          if (entry.description != null && entry.description!.isNotEmpty) "description": entry.description!,
        });
      }
    }

    // 2. QuotaEntry rules
    final now = trustedUtc.toLocal();
    final todayStr = "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    for (var entry in _quotaBox.values) {
      _checkAndResetQuota(entry, nowUtc: trustedUtc);
      for (var pkg in entry.packageNames) {
        rules.add({
          "packageName": pkg,
          "isScheduled": false,
          "isQuota": true,
          "quotaId": entry.id,
          "groupName": entry.groupName,
          "dailyQuotaSeconds": entry.dailyQuotaMinutes * 60,
          "usedTodaySeconds": entry.usedTodaySeconds,
          "lastResetDate": todayStr,
          "emergencyTickets": entry.emergencyTickets,
          "isEmergencyActive": entry.isEmergencyActive,
          "emergencyUntilMillis": entry.activeEmergencyUntil?.millisecondsSinceEpoch ?? 0,
          if (entry.focusGoal != null && entry.focusGoal!.isNotEmpty) "focusGoal": entry.focusGoal!,
          if (entry.description != null && entry.description!.isNotEmpty) "description": entry.description!,
        });
      }
    }

    return rules;
  }

  Future<void> incrementHoursSaved(int hours) async {
    final currentHours = _statsBox.get('hours_saved', defaultValue: 0) as int;
    await _statsBox.put('hours_saved', currentHours + hours);
  }

  int getTotalHoursSavedSync() {
    try {
      return _statsBox.get('hours_saved', defaultValue: 0) as int;
    } catch (_) {
      return 0;
    }
  }

  Future<int> getTotalHoursSaved() async {
    return getTotalHoursSavedSync();
  }

  int getStreakDaysSync() {
    try {
      return _statsBox.get('streak_days', defaultValue: 0) as int;
    } catch (_) {
      return 0;
    }
  }

  bool isSessionReminderEnabled() {
    try {
      return _statsBox.get('session_reminder_enabled', defaultValue: true) as bool;
    } catch (_) {
      return true;
    }
  }

  Future<void> setSessionReminderEnabled(bool enabled) async {
    await _statsBox.put('session_reminder_enabled', enabled);
  }

  Future<int> getStreakDays() async {
    return getStreakDaysSync();
  }

  Future<void> saveStreakDays(int days) async {
    await _statsBox.put('streak_days', days);
  }

  int getLongestStreakDaysSync() {
    try {
      return _statsBox.get('longest_streak_days', defaultValue: 0) as int;
    } catch (_) {
      return 0;
    }
  }

  Future<void> saveLongestStreakDays(int days) async {
    await _statsBox.put('longest_streak_days', days);
  }

  bool isOnboardingDone() {
    try {
      return _statsBox.get('onboarding_done', defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  Future<void> setOnboardingDone(bool done) async {
    await _statsBox.put('onboarding_done', done);
  }

  // =========================================================================
  // UNIFIED POLICY STATE (T13c): PENDING CHANGE & 4-DAY LOOSEN COOLDOWN
  // =========================================================================
  static const Duration deletionCooldownDuration =
      Duration(days: PolicyConstants.loosenMinDaysBetweenApproved);

  DateTime? getLastApprovedLoosenUtc() {
    try {
      final millis = _statsBox.get('last_lock_deletion_millis') as int?;
      if (millis == null || millis <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> recordApprovedLoosen(DateTime nowUtc) async {
    await _statsBox.put('last_lock_deletion_millis', nowUtc.toUtc().millisecondsSinceEpoch);
  }

  bool isCommitmentMode() {
    try {
      final cached = getCachedTrustedMe();
      if (cached != null) {
        return TrustedModeResolver.resolve(cachedSnapshot: cached).isCommitmentMode;
      }
      return _statsBox.get('commitment_mode_enabled', defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  Future<void> setCommitmentMode(bool enabled) async {
    await _statsBox.put('commitment_mode_enabled', enabled);
  }

  /// Random per-install UUID persisted locally for `POST /devices/register` (T15b).
  Future<String> getOrCreateDeviceId() async {
    final existing = _statsBox.get('device_id') as String?;
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = const Uuid().v4();
    await _statsBox.put('device_id', generated);
    return generated;
  }

  TrustedMeSnapshot? getCachedTrustedMe() {
    try {
      final raw = _statsBox.get('trusted_me_cache_json') as String?;
      if (raw == null || raw.isEmpty) return null;
      return TrustedMeSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<TrustedModeState> saveCachedTrustedMe(TrustedMeSnapshot snapshot) async {
    await _statsBox.put('trusted_me_cache_json', jsonEncode(snapshot.toJson()));
    final modeState = TrustedModeResolver.resolve(serverSnapshot: snapshot);
    await setCommitmentMode(modeState.isCommitmentMode);
    return modeState;
  }

  Future<void> clearTrustedCacheOnLogout() async {
    await _statsBox.delete('trusted_me_cache_json');
    await setCommitmentMode(false);
  }

  bool hasSeenCoachMark(String key) {
    try {
      return (_statsBox.get('coach_mark_$key', defaultValue: false) as bool?) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> markCoachMarkSeen(String key) async {
    await _statsBox.put('coach_mark_$key', true);
  }

  /// Persists an idempotency key BEFORE calling `POST /unlock-requests/:id/consume`
  /// so crash/network retries reuse the exact same key (T15c §6.4).
  Future<String> getOrCreateConsumeKey(String requestId) async {
    final storageKey = 'consume_key_$requestId';
    final existing = _statsBox.get(storageKey) as String?;
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await _statsBox.put(storageKey, created);
    return created;
  }

  Future<void> clearConsumeKey(String requestId) async {
    await _statsBox.delete('consume_key_$requestId');
  }

  /// Applies a Mode Komitmen `loosen_rule` PendingChange after server `consume` succeeds.
  /// Effective at `max(consumeTimeUtc + KOMITMEN_LOOSEN_EXTRA_WAIT_HOURS, activeWindowEndUtc)`.
  Future<bool> applyConsumedCommitmentPendingChange(DateTime consumeTimeUtc) async {
    final current = getActivePendingChange();
    if (current == null) return false;
    final effectiveAt = TrustedModeResolver.computeCommitmentLoosenEffectiveAt(
      consumeTimeUtc: consumeTimeUtc,
      activeWindowEndUtc: current.activeWindowEndUtc,
    );
    if (effectiveAt.isAfter(consumeTimeUtc)) {
      await savePendingChange(
        current.copyWith(
          status: PendingChangeStatus.pending,
          effectiveAtUtc: effectiveAt,
        ),
      );
      return false;
    }

    await _applyPendingChangeMutation(current);
    await savePendingChange(current.copyWith(status: PendingChangeStatus.applied));
    await recordApprovedLoosen(consumeTimeUtc);
    if (current.requestId != null) {
      await clearConsumeKey(current.requestId!);
    }
    return true;
  }

  Future<void> _applyPendingChangeMutation(PendingChange current) async {
    switch (current.kind) {
      case PendingChangeKind.deleteLock:
        await removeLock(current.lockId);
        break;
      case PendingChangeKind.editLock:
        if (current.newJson != null) {
          final updatedLock = RulePayloadCodec.decodeLock(current.newJson!);
          await _lockBox.put(updatedLock.id, updatedLock);
        }
        break;
      case PendingChangeKind.deleteQuota:
        await removeQuota(current.lockId);
        break;
      case PendingChangeKind.editQuota:
        if (current.newJson != null) {
          final updatedQuota = RulePayloadCodec.decodeQuota(current.newJson!);
          await _quotaBox.put(updatedQuota.id, updatedQuota);
        }
        break;
    }
  }

  PendingChange? getActivePendingChange() {
    try {
      final raw = _statsBox.get('active_pending_change_json') as String?;
      final parsed = PendingChange.decode(raw);
      if (parsed == null || parsed.isTerminal) return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> savePendingChange(PendingChange change) async {
    await _statsBox.put('active_pending_change_json', change.encode());
  }

  /// Fail-closed status refresh at [nowUtc]. Transitions pending -> awaitingConfirmation or expired.
  Future<PendingChange?> refreshPendingChangeStatus(DateTime nowUtc) async {
    final current = getActivePendingChange();
    if (current == null) return null;
    final nextStatus = current.statusAt(nowUtc);
    if (nextStatus != current.status) {
      final updated = current.copyWith(status: nextStatus);
      await savePendingChange(updated);
      return updated.isTerminal ? null : updated;
    }
    return current;
  }

  Future<void> cancelActivePendingChange() async {
    final current = getActivePendingChange();
    if (current == null) return;
    await savePendingChange(current.copyWith(status: PendingChangeStatus.cancelled));
  }

  /// Applies an `awaitingConfirmation` PendingChange after explicit user confirmation.
  Future<bool> applyConfirmedPendingChange(DateTime nowUtc) async {
    final current = await refreshPendingChangeStatus(nowUtc);
    if (current == null || current.status != PendingChangeStatus.awaitingConfirmation) {
      return false;
    }
    if (current.modeAtRequest == 'komitmen') {
      // Commitment mode requires Trusted Person approval (T15); never self-apply
      return false;
    }

    switch (current.kind) {
      case PendingChangeKind.deleteLock:
        await removeLock(current.lockId);
        break;
      case PendingChangeKind.editLock:
        if (current.newJson != null) {
          final updatedLock = RulePayloadCodec.decodeLock(current.newJson!);
          await _lockBox.put(updatedLock.id, updatedLock);
        }
        break;
      case PendingChangeKind.deleteQuota:
        await removeQuota(current.lockId);
        break;
      case PendingChangeKind.editQuota:
        if (current.newJson != null) {
          final updatedQuota = RulePayloadCodec.decodeQuota(current.newJson!);
          await _quotaBox.put(updatedQuota.id, updatedQuota);
        }
        break;
    }

    await savePendingChange(current.copyWith(status: PendingChangeStatus.applied));
    await recordApprovedLoosen(nowUtc);
    return true;
  }

  DateTime? getLastDeletionTime() => getLastApprovedLoosenUtc()?.toLocal();

  bool isDemoMode() {
    try {
      return _statsBox.get('demo_mode_enabled', defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  Future<void> setDemoMode(bool enabled) async {
    await _statsBox.put('demo_mode_enabled', enabled);
  }

  Set<String> getDemoItemIds() {
    try {
      final raw = _statsBox.get('demo_item_ids', defaultValue: <dynamic>[]) as List<dynamic>;
      return raw.map((e) => e.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  bool isDemoLock(String id) => getDemoItemIds().contains(id);

  Future<void> markItemAsDemo(String id) async {
    final ids = getDemoItemIds()..add(id);
    await _statsBox.put('demo_item_ids', ids.toList());
  }

  Future<void> unmarkDemoItem(String id) async {
    final ids = getDemoItemIds()..remove(id);
    await _statsBox.put('demo_item_ids', ids.toList());
  }

  /// True if there is any active non-demo lock or quota rule.
  /// Demo Mode cannot be enabled while real rules are active.
  bool hasActiveNonDemoLocks() {
    final demoIds = getDemoItemIds();
    final hasRealLock = getActiveLocksSync().any((l) => !demoIds.contains(l.id));
    final hasRealQuota = getAllQuotasSync().any((q) => !demoIds.contains(q.id));
    return hasRealLock || hasRealQuota;
  }

  /// Opt-in cloud sync for active lock rules (default OFF for privacy).
  bool isCloudRuleSyncEnabled() {
    try {
      return _statsBox.get('cloud_rule_sync_enabled', defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  Future<void> setCloudRuleSyncEnabled(bool enabled) async {
    await _statsBox.put('cloud_rule_sync_enabled', enabled);
  }

  /// Manual resilience checklist confirmations (Panel Ketahanan).
  bool isAutostartConfirmed() =>
      (_statsBox.get('resilience_autostart_confirmed', defaultValue: false) as bool?) ?? false;

  Future<void> setAutostartConfirmed(bool value) async {
    await _statsBox.put('resilience_autostart_confirmed', value);
  }

  bool isRecentsLockConfirmed() =>
      (_statsBox.get('resilience_recents_lock_confirmed', defaultValue: false) as bool?) ?? false;

  Future<void> setRecentsLockConfirmed(bool value) async {
    await _statsBox.put('resilience_recents_lock_confirmed', value);
  }

  bool canDeleteLockNow({String? itemId}) {
    // Only locks explicitly created in Demo Mode bypass cooldown; real locks are never affected
    if (itemId != null && isDemoLock(itemId)) return true;
    final lastDeletion = getLastDeletionTime();
    if (lastDeletion == null) return true;
    return DateTime.now().difference(lastDeletion) >= deletionCooldownDuration;
  }

  Duration getRemainingDeletionCooldown() {
    final lastDeletion = getLastDeletionTime();
    if (lastDeletion == null) return Duration.zero;
    final unlockTime = lastDeletion.add(deletionCooldownDuration);
    final diff = unlockTime.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  Future<void> recordLockDeletion() async {
    await _statsBox.put('last_lock_deletion_millis', DateTime.now().millisecondsSinceEpoch);
  }
}
