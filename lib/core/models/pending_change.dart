import 'dart:convert';
import '../policy/rule_policy.dart';

enum PendingChangeKind { editLock, deleteLock, editQuota, deleteQuota }

enum PendingChangeStatus {
  pending,
  awaitingApproval,
  awaitingConfirmation,
  applied,
  cancelled,
  expired,
  rejected,
}

/// Local model for asymmetric rule-loosening requests (T13c).
/// Persisted as JSON in Hive `user_stats` so binary schema stays stable across updates.
class PendingChange {
  final String id;
  final String lockId;
  final String targetLabel;
  final PendingChangeKind kind;
  final String oldJson;
  final String? newJson;
  final String reason;
  final LoosenSeverity severity;
  final DateTime requestedAtUtc;
  final DateTime effectiveAtUtc;
  final DateTime confirmDeadlineUtc;
  final PendingChangeStatus status;
  final String modeAtRequest; // 'mandiri' | 'komitmen'
  final String? requestId; // T15 server unlock_request ID when awaitingApproval
  final String? consumeIdempotencyKey; // T15 persisted idempotency key for consume retry
  final DateTime? activeWindowEndUtc; // T15 active lock window end for komitmen loosen apply

  const PendingChange({
    required this.id,
    required this.lockId,
    required this.targetLabel,
    required this.kind,
    required this.oldJson,
    this.newJson,
    required this.reason,
    required this.severity,
    required this.requestedAtUtc,
    required this.effectiveAtUtc,
    required this.confirmDeadlineUtc,
    required this.status,
    required this.modeAtRequest,
    this.requestId,
    this.consumeIdempotencyKey,
    this.activeWindowEndUtc,
  });

  bool get isTerminal =>
      status == PendingChangeStatus.applied ||
      status == PendingChangeStatus.cancelled ||
      status == PendingChangeStatus.expired ||
      status == PendingChangeStatus.rejected;

  bool get isActive => !isTerminal;

  /// Pure status transition at [nowUtc] (fail-closed: never auto-applies without confirmation).
  PendingChangeStatus statusAt(DateTime nowUtc) {
    if (isTerminal) return status;
    // Commitment mode stays awaitingApproval until trusted person approves & client consumes (T15)
    if (status == PendingChangeStatus.awaitingApproval) return status;
    if (modeAtRequest == 'komitmen' && status == PendingChangeStatus.pending) {
      // After consume, if active window has ended, ready to apply
      if (!nowUtc.isBefore(effectiveAtUtc)) {
        return PendingChangeStatus.awaitingConfirmation;
      }
      return PendingChangeStatus.pending;
    }
    if (!nowUtc.isBefore(confirmDeadlineUtc)) {
      return PendingChangeStatus.expired;
    }
    if (!nowUtc.isBefore(effectiveAtUtc)) {
      return PendingChangeStatus.awaitingConfirmation;
    }
    return PendingChangeStatus.pending;
  }

  PendingChange copyWith({
    PendingChangeStatus? status,
    DateTime? effectiveAtUtc,
    String? requestId,
    String? consumeIdempotencyKey,
  }) {
    return PendingChange(
      id: id,
      lockId: lockId,
      targetLabel: targetLabel,
      kind: kind,
      oldJson: oldJson,
      newJson: newJson,
      reason: reason,
      severity: severity,
      requestedAtUtc: requestedAtUtc,
      effectiveAtUtc: effectiveAtUtc ?? this.effectiveAtUtc,
      confirmDeadlineUtc: confirmDeadlineUtc,
      status: status ?? this.status,
      modeAtRequest: modeAtRequest,
      requestId: requestId ?? this.requestId,
      consumeIdempotencyKey: consumeIdempotencyKey ?? this.consumeIdempotencyKey,
      activeWindowEndUtc: activeWindowEndUtc,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'lock_id': lockId,
        'target_label': targetLabel,
        'kind': kind.name,
        'old_json': oldJson,
        'new_json': newJson,
        'reason': reason,
        'severity': severity.name,
        'requested_at_utc': requestedAtUtc.toUtc().toIso8601String(),
        'effective_at_utc': effectiveAtUtc.toUtc().toIso8601String(),
        'confirm_deadline_utc': confirmDeadlineUtc.toUtc().toIso8601String(),
        'status': status.name,
        'mode_at_request': modeAtRequest,
        if (requestId != null) 'request_id': requestId,
        if (consumeIdempotencyKey != null) 'consume_idempotency_key': consumeIdempotencyKey,
        if (activeWindowEndUtc != null) 'active_window_end_utc': activeWindowEndUtc!.toUtc().toIso8601String(),
      };

  factory PendingChange.fromJson(Map<String, dynamic> map) {
    return PendingChange(
      id: map['id'] as String,
      lockId: map['lock_id'] as String,
      targetLabel: (map['target_label'] as String?) ?? 'Aturan',
      kind: PendingChangeKind.values.firstWhere(
        (e) => e.name == map['kind'],
        orElse: () => PendingChangeKind.editLock,
      ),
      oldJson: (map['old_json'] as String?) ?? '{}',
      newJson: map['new_json'] as String?,
      reason: (map['reason'] as String?) ?? '',
      severity: LoosenSeverity.values.firstWhere(
        (e) => e.name == map['severity'],
        orElse: () => LoosenSeverity.big,
      ),
      requestedAtUtc: DateTime.parse(map['requested_at_utc'] as String).toUtc(),
      effectiveAtUtc: DateTime.parse(map['effective_at_utc'] as String).toUtc(),
      confirmDeadlineUtc: DateTime.parse(map['confirm_deadline_utc'] as String).toUtc(),
      status: PendingChangeStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => PendingChangeStatus.pending,
      ),
      modeAtRequest: (map['mode_at_request'] as String?) ?? 'mandiri',
      requestId: map['request_id'] as String?,
      consumeIdempotencyKey: map['consume_idempotency_key'] as String?,
      activeWindowEndUtc: map['active_window_end_utc'] != null
          ? DateTime.parse(map['active_window_end_utc'] as String).toUtc()
          : null,
    );
  }

  String encode() => jsonEncode(toJson());

  static PendingChange? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return PendingChange.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
