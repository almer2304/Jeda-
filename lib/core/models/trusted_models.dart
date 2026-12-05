class TrustedRelation {
  final String id;
  final String ownerId;
  final String trustedId;
  final String status; // invited | active | pending_removal | revoked | declined | expired | cancelled
  final DateTime invitedAtUtc;
  final DateTime inviteExpiresAtUtc;
  final DateTime? acceptedAtUtc;
  final String? removalRequestedBy;
  final DateTime? removalEffectiveAtUtc;
  final DateTime? endedAtUtc;
  final String? counterpartyUsername;
  final String? counterpartyDisplayName;
  final String? counterpartyAvatarUrl;

  const TrustedRelation({
    required this.id,
    required this.ownerId,
    required this.trustedId,
    required this.status,
    required this.invitedAtUtc,
    required this.inviteExpiresAtUtc,
    this.acceptedAtUtc,
    this.removalRequestedBy,
    this.removalEffectiveAtUtc,
    this.endedAtUtc,
    this.counterpartyUsername,
    this.counterpartyDisplayName,
    this.counterpartyAvatarUrl,
  });

  bool get isCommitmentActive => status == 'active' || status == 'pending_removal';

  String get displayLabel {
    if (counterpartyDisplayName != null && counterpartyDisplayName!.trim().isNotEmpty) {
      return counterpartyDisplayName!.trim();
    }
    if (counterpartyUsername != null && counterpartyUsername!.trim().isNotEmpty) {
      return '@${counterpartyUsername!.trim()}';
    }
    return 'Pengguna Jeda';
  }

  factory TrustedRelation.fromJson(Map<String, dynamic> m, {required bool asOwner}) {
    DateTime? parseOpt(dynamic v) => v == null ? null : DateTime.parse(v.toString()).toUtc();
    return TrustedRelation(
      id: m['id'].toString(),
      ownerId: m['owner_id'].toString(),
      trustedId: m['trusted_id'].toString(),
      status: (m['status'] ?? 'invited').toString(),
      invitedAtUtc: parseOpt(m['invited_at']) ?? DateTime.now().toUtc(),
      inviteExpiresAtUtc: parseOpt(m['invite_expires_at']) ?? DateTime.now().toUtc(),
      acceptedAtUtc: parseOpt(m['accepted_at']),
      removalRequestedBy: m['removal_requested_by']?.toString(),
      removalEffectiveAtUtc: parseOpt(m['removal_effective_at']),
      endedAtUtc: parseOpt(m['ended_at']),
      counterpartyUsername: (asOwner ? m['trusted_username'] : m['owner_username'])?.toString(),
      counterpartyDisplayName: (asOwner ? m['trusted_display_name'] : m['owner_display_name'])?.toString(),
      counterpartyAvatarUrl: (asOwner ? m['trusted_avatar_url'] : m['owner_avatar_url'])?.toString(),
    );
  }

  Map<String, dynamic> toJson({required bool asOwner}) => {
        'id': id,
        'owner_id': ownerId,
        'trusted_id': trustedId,
        'status': status,
        'invited_at': invitedAtUtc.toIso8601String(),
        'invite_expires_at': inviteExpiresAtUtc.toIso8601String(),
        'accepted_at': acceptedAtUtc?.toIso8601String(),
        'removal_requested_by': removalRequestedBy,
        'removal_effective_at': removalEffectiveAtUtc?.toIso8601String(),
        'ended_at': endedAtUtc?.toIso8601String(),
        if (asOwner) 'trusted_username': counterpartyUsername else 'owner_username': counterpartyUsername,
        if (asOwner) 'trusted_display_name': counterpartyDisplayName else 'owner_display_name': counterpartyDisplayName,
        if (asOwner) 'trusted_avatar_url': counterpartyAvatarUrl else 'owner_avatar_url': counterpartyAvatarUrl,
      };
}

class TrustedMeSnapshot {
  final TrustedRelation? asOwner;
  final List<TrustedRelation> asTrusted;
  final DateTime serverTimeUtc;
  final DateTime fetchedAtUtc;

  const TrustedMeSnapshot({
    required this.asOwner,
    required this.asTrusted,
    required this.serverTimeUtc,
    required this.fetchedAtUtc,
  });

  factory TrustedMeSnapshot.fromJson(Map<String, dynamic> m, {DateTime? fetchedAtUtc}) {
    final asOwnerRaw = m['as_owner'] as Map<String, dynamic>?;
    final asTrustedRaw = (m['as_trusted'] as List?) ?? const [];
    return TrustedMeSnapshot(
      asOwner: asOwnerRaw != null ? TrustedRelation.fromJson(asOwnerRaw, asOwner: true) : null,
      asTrusted: asTrustedRaw
          .whereType<Map<String, dynamic>>()
          .map((e) => TrustedRelation.fromJson(e, asOwner: false))
          .toList(),
      serverTimeUtc: m['server_time'] != null
          ? DateTime.parse(m['server_time'].toString()).toUtc()
          : DateTime.now().toUtc(),
      fetchedAtUtc: fetchedAtUtc ??
          (m['fetched_at_utc'] != null
              ? DateTime.parse(m['fetched_at_utc'].toString()).toUtc()
              : DateTime.now().toUtc()),
    );
  }

  Map<String, dynamic> toJson() => {
        'as_owner': asOwner?.toJson(asOwner: true),
        'as_trusted': asTrusted.map((e) => e.toJson(asOwner: false)).toList(),
        'server_time': serverTimeUtc.toIso8601String(),
        'fetched_at_utc': fetchedAtUtc.toIso8601String(),
      };
}

class UnlockRequestModel {
  final String id;
  final String ownerId;
  final String trustedId;
  final String relationId;
  final String kind; // 'temp_pass' | 'loosen_rule'
  final String appLabel;
  final int requestedMinutes;
  final String? changeSummary;
  final String reason;
  final String status; // pending | approved | denied | expired | cancelled | consumed
  final DateTime createdAtUtc;
  final DateTime expiresAtUtc;
  final DateTime? decidedAtUtc;
  final DateTime? consumeDeadlineUtc;
  final DateTime? consumedAtUtc;
  final String? ownerUsername;
  final String? ownerDisplayName;
  final String? trustedUsername;
  final String? trustedDisplayName;

  const UnlockRequestModel({
    required this.id,
    required this.ownerId,
    required this.trustedId,
    required this.relationId,
    required this.kind,
    required this.appLabel,
    required this.requestedMinutes,
    this.changeSummary,
    required this.reason,
    required this.status,
    required this.createdAtUtc,
    required this.expiresAtUtc,
    this.decidedAtUtc,
    this.consumeDeadlineUtc,
    this.consumedAtUtc,
    this.ownerUsername,
    this.ownerDisplayName,
    this.trustedUsername,
    this.trustedDisplayName,
  });

  bool get isFinalForPolling =>
      status == 'denied' || status == 'expired' || status == 'cancelled' || status == 'consumed';

  String get requesterDisplayName {
    if (ownerDisplayName != null && ownerDisplayName!.trim().isNotEmpty) {
      return ownerDisplayName!.trim();
    }
    if (ownerUsername != null && ownerUsername!.trim().isNotEmpty) {
      return '@${ownerUsername!.trim()}';
    }
    return 'Pemohon';
  }

  factory UnlockRequestModel.fromJson(Map<String, dynamic> m) {
    DateTime? parseOpt(dynamic v) => v == null ? null : DateTime.parse(v.toString()).toUtc();
    return UnlockRequestModel(
      id: m['id'].toString(),
      ownerId: m['owner_id'].toString(),
      trustedId: m['trusted_id'].toString(),
      relationId: m['relation_id'].toString(),
      kind: (m['kind'] ?? 'temp_pass').toString(),
      appLabel: (m['app_label'] ?? 'Aplikasi').toString(),
      requestedMinutes: (m['requested_minutes'] as num?)?.toInt() ?? 10,
      changeSummary: m['change_summary']?.toString(),
      reason: (m['reason'] ?? '').toString(),
      status: (m['status'] ?? 'pending').toString(),
      createdAtUtc: parseOpt(m['created_at']) ?? DateTime.now().toUtc(),
      expiresAtUtc: parseOpt(m['expires_at']) ?? DateTime.now().toUtc(),
      decidedAtUtc: parseOpt(m['decided_at']),
      consumeDeadlineUtc: parseOpt(m['consume_deadline']),
      consumedAtUtc: parseOpt(m['consumed_at']),
      ownerUsername: m['owner_username']?.toString(),
      ownerDisplayName: m['owner_display_name']?.toString(),
      trustedUsername: m['trusted_username']?.toString(),
      trustedDisplayName: m['trusted_display_name']?.toString(),
    );
  }
}

class ConsumeResult {
  final String id;
  final String status;
  final String kind;
  final int requestedMinutes;
  final String? changeSummary;
  final DateTime? consumedAtUtc;
  final bool idempotentReplay;

  const ConsumeResult({
    required this.id,
    required this.status,
    required this.kind,
    required this.requestedMinutes,
    this.changeSummary,
    this.consumedAtUtc,
    required this.idempotentReplay,
  });

  factory ConsumeResult.fromJson(Map<String, dynamic> m) {
    return ConsumeResult(
      id: m['id'].toString(),
      status: (m['status'] ?? 'consumed').toString(),
      kind: (m['kind'] ?? 'temp_pass').toString(),
      requestedMinutes: (m['requested_minutes'] as num?)?.toInt() ?? 10,
      changeSummary: m['change_summary']?.toString(),
      consumedAtUtc: m['consumed_at'] != null ? DateTime.parse(m['consumed_at'].toString()).toUtc() : null,
      idempotentReplay: m['idempotent_replay'] == true,
    );
  }
}
