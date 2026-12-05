import 'dart:async';
import '../models/pending_change.dart';
import '../models/trusted_models.dart';
import 'policy_constants.dart';
import 'rule_policy.dart';

enum JedaCommitmentMode { mandiri, komitmen }

class TrustedModeState {
  final JedaCommitmentMode mode;
  final DateTime? pendingRemovalEndsAtUtc;
  final TrustedRelation? ownerRelation;

  const TrustedModeState({
    required this.mode,
    this.pendingRemovalEndsAtUtc,
    this.ownerRelation,
  });

  bool get isCommitmentMode => mode == JedaCommitmentMode.komitmen;
  bool get isPendingRemoval =>
      ownerRelation != null && ownerRelation!.status == 'pending_removal';
}

/// Pure, fail-closed mode resolver (T15c §6.1).
///
/// Rules:
/// - If [serverSnapshot] is available: `komitmen` iff `asOwner.status` is `active` or `pending_removal`.
///   Otherwise `mandiri` (transition to Mandiri ONLY happens when server confirms `revoked` or `null`).
/// - If [serverSnapshot] is null (offline / sync error): fail-closed — if [cachedSnapshot] says
///   `komitmen`, stay `komitmen` even if local clock passed `removalEffectiveAtUtc`, until server confirms.
/// - If never synced (`cachedSnapshot == null` && `serverSnapshot == null`): `mandiri`.
class TrustedModeResolver {
  const TrustedModeResolver._();

  static TrustedModeState resolve({
    TrustedMeSnapshot? cachedSnapshot,
    TrustedMeSnapshot? serverSnapshot,
  }) {
    final effective = serverSnapshot ?? cachedSnapshot;
    if (effective == null || effective.asOwner == null) {
      return const TrustedModeState(mode: JedaCommitmentMode.mandiri);
    }

    final rel = effective.asOwner!;
    if (rel.status == 'active' || rel.status == 'pending_removal') {
      return TrustedModeState(
        mode: JedaCommitmentMode.komitmen,
        pendingRemovalEndsAtUtc: rel.status == 'pending_removal' ? rel.removalEffectiveAtUtc : null,
        ownerRelation: rel,
      );
    }

    return const TrustedModeState(mode: JedaCommitmentMode.mandiri);
  }

  /// Pure computation of effective apply time for a consumed `loosen_rule` approval in Mode Komitmen:
  /// `max(consumeTimeUtc + KOMITMEN_LOOSEN_EXTRA_WAIT_HOURS, activeWindowEndUtc)`.
  static DateTime computeCommitmentLoosenEffectiveAt({
    required DateTime consumeTimeUtc,
    DateTime? activeWindowEndUtc,
  }) {
    final base = consumeTimeUtc.toUtc().add(
          const Duration(hours: PolicyConstants.komitmenLoosenExtraWaitHours),
        );
    if (activeWindowEndUtc != null && activeWindowEndUtc.toUtc().isAfter(base)) {
      return activeWindowEndUtc.toUtc();
    }
    return base;
  }
}

/// Pure human-readable change summary generator for `loosen_rule` requests (<= 300 chars).
String buildChangeSummary({
  required PendingChangeKind kind,
  required String targetLabel,
  required RuleSnapshot oldRule,
  RuleSnapshot? newRule,
}) {
  String raw;
  switch (kind) {
    case PendingChangeKind.deleteLock:
      raw = 'Menghapus aturan penguncian $targetLabel';
      break;
    case PendingChangeKind.deleteQuota:
      raw = 'Menghapus kuota harian $targetLabel';
      break;
    case PendingChangeKind.editQuota:
      final oldMin = oldRule.dailyQuotaMinutes ?? 0;
      final newMin = newRule?.dailyQuotaMinutes ?? oldMin;
      raw = 'Mengubah kuota harian $targetLabel: $oldMin mnt → $newMin mnt';
      break;
    case PendingChangeKind.editLock:
      if (oldRule.ruleType == RuleType.detox) {
        raw = 'Memperpendek durasi Detoks Penuh $targetLabel';
      } else {
        final oldStr = _formatIntervalsBrief(oldRule);
        final newStr = newRule != null ? _formatIntervalsBrief(newRule) : '-';
        raw = 'Mengubah jadwal $targetLabel: $oldStr → $newStr';
      }
      break;
  }
  if (raw.length <= 300) return raw;
  return '${raw.substring(0, 297)}...';
}

String _formatIntervalsBrief(RuleSnapshot rule) {
  if (rule.scheduleIntervals.isEmpty) return 'tanpa jadwal';
  return rule.scheduleIntervals.map((i) => '${i.start}–${i.end}').join(', ');
}

enum ClientRequestAction {
  keepPolling,
  consumeOnce,
  keepLockDenied,
  keepLockExpired,
  keepLockCancelled,
  alreadyConsumed,
}

/// Pure mapper from server `unlock_requests.status` to deterministic client action (T15c §6.4).
ClientRequestAction mapRequestStatusToAction(String status) {
  switch (status) {
    case 'pending':
      return ClientRequestAction.keepPolling;
    case 'approved':
      return ClientRequestAction.consumeOnce;
    case 'consumed':
      return ClientRequestAction.alreadyConsumed;
    case 'denied':
      return ClientRequestAction.keepLockDenied;
    case 'expired':
      return ClientRequestAction.keepLockExpired;
    case 'cancelled':
      return ClientRequestAction.keepLockCancelled;
    default:
      return ClientRequestAction.keepLockExpired;
  }
}

/// Testable polling coordinator with single-flight consume guard (T15b & T15c §6.4).
class RequestPollingCoordinator {
  final Duration interval;
  final Future<UnlockRequestModel> Function() fetchRequest;
  final Future<void> Function(UnlockRequestModel req) onApprovedConsume;
  final void Function(UnlockRequestModel req) onUpdate;

  Timer? _timer;
  bool _disposed = false;
  bool _polling = false;
  bool _consumeTriggered = false;

  RequestPollingCoordinator({
    this.interval = const Duration(seconds: PolicyConstants.pollIntervalSeconds),
    required this.fetchRequest,
    required this.onApprovedConsume,
    required this.onUpdate,
  });

  bool get isRunning => _timer != null && _timer!.isActive;

  void start() {
    if (_disposed || isRunning) return;
    _timer = Timer.periodic(interval, (_) => pollOnce());
  }

  Future<void> pollOnce() async {
    if (_disposed || _polling) return;
    _polling = true;
    try {
      final req = await fetchRequest();
      if (_disposed) return;
      onUpdate(req);

      final action = mapRequestStatusToAction(req.status);
      if (action == ClientRequestAction.consumeOnce) {
        stop();
        if (!_consumeTriggered) {
          _consumeTriggered = true;
          await onApprovedConsume(req);
        }
      } else if (action != ClientRequestAction.keepPolling) {
        stop();
      }
    } catch (_) {
      // Transient network error while polling: keep polling until user cancels or screen closes.
    } finally {
      _polling = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
