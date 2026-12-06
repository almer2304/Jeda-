import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../features/trusted/request_status_screen.dart';
import '../models/lock_entry.dart';
import '../models/pending_change.dart';
import '../models/quota_entry.dart';
import '../services/api_service.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/jeda_colors.dart';
import '../theme/jeda_radii.dart';
import '../theme/jeda_typography.dart';
import '../widgets/jeda_button.dart';
import 'policy_constants.dart';
import 'rule_policy.dart';
import 'trusted_mode_resolver.dart';

/// Serialization helpers for applying PendingChange payloads back to Hive.
class RulePayloadCodec {
  RulePayloadCodec._();

  static String encodeLock(LockEntry e) => jsonEncode({
        'id': e.id,
        'packageName': e.packageName,
        'appName': e.appName,
        'startTime': e.startTime.toUtc().toIso8601String(),
        'durationHours': e.durationHours,
        'isActive': e.isActive,
        'isScheduled': e.isScheduled,
        'scheduledStart': e.scheduledStart,
        'scheduledEnd': e.scheduledEnd,
        'scheduledDays': e.scheduledDays,
        'intervalsJson': e.intervalsJson,
        'focusGoal': e.focusGoal,
        'description': e.description,
      });

  static LockEntry decodeLock(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return LockEntry(
      id: m['id'] as String,
      packageName: m['packageName'] as String,
      appName: m['appName'] as String,
      appIconBytes: const [],
      startTime: DateTime.parse(m['startTime'] as String).toLocal(),
      durationHours: (m['durationHours'] as num).toInt(),
      isActive: (m['isActive'] as bool?) ?? true,
      isScheduled: (m['isScheduled'] as bool?) ?? false,
      scheduledStart: m['scheduledStart'] as String?,
      scheduledEnd: m['scheduledEnd'] as String?,
      scheduledDays: (m['scheduledDays'] as List?)?.map((e) => (e as num).toInt()).toList() ?? const [],
      intervalsJson: (m['intervalsJson'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      focusGoal: m['focusGoal'] as String?,
      description: m['description'] as String?,
    );
  }

  static String encodeQuota(QuotaEntry q) => jsonEncode({
        'id': q.id,
        'groupName': q.groupName,
        'packageNames': q.packageNames,
        'appNames': q.appNames,
        'dailyQuotaMinutes': q.dailyQuotaMinutes,
        'usedTodaySeconds': q.usedTodaySeconds,
        'lastResetDate': q.lastResetDate.toUtc().toIso8601String(),
        'emergencyTickets': q.emergencyTickets,
        'lastTicketResetDate': q.lastTicketResetDate.toUtc().toIso8601String(),
        'activeEmergencyUntil': q.activeEmergencyUntil?.toUtc().toIso8601String(),
        'focusGoal': q.focusGoal,
        'description': q.description,
        'createdAt': q.createdAt?.toUtc().toIso8601String(),
      });

  static QuotaEntry decodeQuota(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    return QuotaEntry(
      id: m['id'] as String,
      groupName: m['groupName'] as String,
      packageNames: (m['packageNames'] as List).map((e) => e.toString()).toList(),
      appNames: (m['appNames'] as List).map((e) => e.toString()).toList(),
      dailyQuotaMinutes: (m['dailyQuotaMinutes'] as num).toInt(),
      usedTodaySeconds: (m['usedTodaySeconds'] as num?)?.toInt() ?? 0,
      lastResetDate: DateTime.parse(m['lastResetDate'] as String).toLocal(),
      emergencyTickets: (m['emergencyTickets'] as num?)?.toInt() ?? 2,
      lastTicketResetDate: DateTime.parse(m['lastTicketResetDate'] as String).toLocal(),
      activeEmergencyUntil: m['activeEmergencyUntil'] != null
          ? DateTime.parse(m['activeEmergencyUntil'] as String).toLocal()
          : null,
      focusGoal: m['focusGoal'] as String?,
      description: m['description'] as String?,
      createdAt: m['createdAt'] != null ? DateTime.parse(m['createdAt'] as String).toUtc() : null,
    );
  }
}

/// Single UI + storage policy gate for ALL edit & delete flows (T13a/T13c).
/// Returns `true` if caller should apply the change immediately, `false` if blocked or queued as PendingChange.
class RuleChangeGate {
  RuleChangeGate._();

  static Future<bool> requestChange({
    required BuildContext context,
    required StorageService storage,
    required NativeBridgeService nativeBridge,
    required RuleSnapshot oldRule,
    required RuleSnapshot? newRule,
    required PendingChangeKind kind,
    required String targetLabel,
    required String oldJson,
    String? newJson,
    DateTime? activeWindowEndUtc,
  }) async {
    final nowUtc = await nativeBridge.getTrustedNowUtc();
    // Refresh active pending status fail-closed before checking
    await storage.refreshPendingChangeStatus(nowUtc);
    final activePending = storage.getActivePendingChange();

    final decision = RulePolicy.evaluateRuleChange(
      oldRule: oldRule,
      newRule: newRule,
      nowUtc: nowUtc,
      isDemoMode: storage.isDemoMode(),
      isCommitmentMode: storage.isCommitmentMode(),
      activeWindowEndUtc: activeWindowEndUtc,
      lastApprovedLoosenUtc: storage.getLastApprovedLoosenUtc(),
      hasActivePendingChange: activePending != null,
    );

    if (!context.mounted) return false;

    switch (decision.action) {
      case RuleChangeAction.applyImmediate:
        return true;

      case RuleChangeAction.blockedByChallenge:
      case RuleChangeAction.blockedByExistingPending:
      case RuleChangeAction.blockedByCooldown:
        await _showBlockedDialog(
          context: context,
          title: decision.action == RuleChangeAction.blockedByCooldown
              ? 'Masa Tunggu 4 Hari Aktif'
              : decision.action == RuleChangeAction.blockedByChallenge
                  ? 'Kunci Terhubung Tantangan'
                  : 'Ada Permintaan Pending Aktif',
          message: _formatBlockedMessage(decision),
        );
        return false;

      case RuleChangeAction.requireTrustedApproval:
        final reason = await _promptWrittenReason(
          context: context,
          targetLabel: targetLabel,
          decision: decision,
        );
        if (reason == null || !context.mounted) return false;

        final summary = buildChangeSummary(
          kind: kind,
          targetLabel: targetLabel,
          oldRule: oldRule,
          newRule: newRule,
        );

        try {
          final api = ApiService();
          final req = await api.createUnlockRequest(
            kind: 'loosen_rule',
            appLabel: targetLabel,
            changeSummary: summary,
            reason: reason,
          );

          final pending = PendingChange(
            id: const Uuid().v4(),
            lockId: oldRule.id,
            targetLabel: targetLabel,
            kind: kind,
            oldJson: oldJson,
            newJson: newJson,
            reason: reason,
            severity: decision.loosenEvaluation.severity ?? LoosenSeverity.big,
            requestedAtUtc: nowUtc,
            effectiveAtUtc: activeWindowEndUtc ?? nowUtc,
            confirmDeadlineUtc: req.expiresAtUtc,
            status: PendingChangeStatus.awaitingApproval,
            modeAtRequest: 'komitmen',
            requestId: req.id,
            activeWindowEndUtc: activeWindowEndUtc,
          );
          await storage.savePendingChange(pending);

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Permintaan sudah dikirim, menunggu respons dari orang yang kamu percaya.'),
                backgroundColor: JedaColors.primaryDark,
              ),
            );
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RequestStatusScreen(
                  initialRequest: req,
                  apiOverride: api,
                  onConsumed: (_) async {
                    final consumeNow = await nativeBridge.getTrustedNowUtc();
                    await storage.applyConsumedCommitmentPendingChange(consumeNow);
                  },
                  onTerminalNotApproved: () {
                    storage.cancelActivePendingChange();
                  },
                ),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            await _showBlockedDialog(
              context: context,
              title: 'Butuh Internet untuk Persetujuan',
              message:
                  'Gagal mengirim permintaan ke orang terpercaya ($e). Kunci tetap berlaku sampai permintaan disetujui.',
            );
          }
        }
        return false;

      case RuleChangeAction.requirePendingMandiri:
        final reason = await _promptWrittenReason(
          context: context,
          targetLabel: targetLabel,
          decision: decision,
        );
        if (reason == null) return false;

        final pending = PendingChange(
          id: const Uuid().v4(),
          lockId: oldRule.id,
          targetLabel: targetLabel,
          kind: kind,
          oldJson: oldJson,
          newJson: newJson,
          reason: reason,
          severity: decision.loosenEvaluation.severity ?? LoosenSeverity.big,
          requestedAtUtc: nowUtc,
          effectiveAtUtc: decision.effectiveAtUtc!,
          confirmDeadlineUtc: decision.confirmDeadlineUtc!,
          status: PendingChangeStatus.pending,
          modeAtRequest: 'mandiri',
        );
        await storage.savePendingChange(pending);

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Permintaan pelonggaran disimpan. Aturan lama tetap berlaku sampai masa tunggu selesai.',
              ),
              backgroundColor: JedaColors.primaryDark,
            ),
          );
        }
        return false;
    }
  }

  static String _formatBlockedMessage(RuleChangeDecision d) {
    if (d.action == RuleChangeAction.blockedByCooldown && d.remainingCooldown != null) {
      final days = d.remainingCooldown!.inDays;
      final hours = d.remainingCooldown!.inHours % 24;
      return '${d.message}\n\nSisa waktu tunggu: $days hari $hours jam.';
    }
    return d.message;
  }

  static Future<void> _showBlockedDialog({
    required BuildContext context,
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: JedaRadii.borderR16),
        title: Text(title, style: JedaTypography.heading3),
        content: Text(message, style: JedaTypography.body),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: JedaColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  static Future<String?> _promptWrittenReason({
    required BuildContext context,
    required String targetLabel,
    required RuleChangeDecision decision,
  }) async {
    final controller = TextEditingController();
    String? errorText;

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                20,
                24,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Alasan Pelonggaran — $targetLabel',
                    style: JedaTypography.heading3,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    decision.message,
                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Tulis alasan jujur minimal ${PolicyConstants.intentMinChars} karakter dan ${PolicyConstants.intentMinWords} kata...',
                      errorText: errorText,
                      border: const OutlineInputBorder(borderRadius: JedaRadii.borderR12),
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setModalState(() => errorText = null);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Catatan: Alasan ini hanya disimpan lokal di perangkatmu (tanpa layar tunggu aktif; bisa dibatalkan kapan saja).',
                    style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                  ),
                  const SizedBox(height: 16),
                  JedaButton(
                    label: 'Ajukan Permintaan Pending',
                    onPressed: () {
                      final text = controller.text.trim();
                      if (!RulePolicy.isValidReason(text)) {
                        setModalState(() {
                          errorText =
                              'Minimal ${PolicyConstants.intentMinChars} karakter & ${PolicyConstants.intentMinWords} kata yang bermakna.';
                        });
                        return;
                      }
                      Navigator.pop(ctx, text);
                    },
                    variant: JedaButtonVariant.primary,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
