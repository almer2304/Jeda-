import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../core/models/trusted_models.dart';
import '../../core/policy/policy_constants.dart';
import '../../core/policy/trusted_mode_resolver.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';

/// Owner-side status screen for an unlock/loosen approval request (T15c §6.2 #4).
/// - Polls `GET /unlock-requests/:id` every [PolicyConstants.pollIntervalSeconds] while `pending`.
/// - Persists an `idempotency_key` BEFORE calling `POST /unlock-requests/:id/consume`.
/// - Stops polling on screen close or terminal state; fail-closed on deny/expire/cancel/offline.
class RequestStatusScreen extends ConsumerStatefulWidget {
  final UnlockRequestModel initialRequest;
  final Future<void> Function(ConsumeResult result)? onConsumed;
  final VoidCallback? onTerminalNotApproved;
  final ApiService? apiOverride;

  const RequestStatusScreen({
    super.key,
    required this.initialRequest,
    this.onConsumed,
    this.onTerminalNotApproved,
    this.apiOverride,
  });

  @override
  ConsumerState<RequestStatusScreen> createState() => _RequestStatusScreenState();
}

class _RequestStatusScreenState extends ConsumerState<RequestStatusScreen> {
  late UnlockRequestModel _request;
  RequestPollingCoordinator? _poller;
  bool _consuming = false;
  bool _cancelling = false;
  bool _appliedCallbackDone = false;
  String? _errorMessage;

  ApiService get _api => widget.apiOverride ?? ref.read(apiServiceProvider);

  @override
  void initState() {
    super.initState();
    _request = widget.initialRequest;
    _poller = RequestPollingCoordinator(
      interval: const Duration(seconds: PolicyConstants.pollIntervalSeconds),
      fetchRequest: () => _api.getUnlockRequestDetail(_request.id),
      onUpdate: (updated) {
        if (!mounted) return;
        setState(() {
          _request = updated;
          _errorMessage = null;
        });
        final action = mapRequestStatusToAction(updated.status);
        if (action == ClientRequestAction.keepLockDenied ||
            action == ClientRequestAction.keepLockExpired ||
            action == ClientRequestAction.keepLockCancelled) {
          widget.onTerminalNotApproved?.call();
        }
      },
      onApprovedConsume: _consumeApprovedRequest,
    );

    if (mapRequestStatusToAction(_request.status) == ClientRequestAction.consumeOnce) {
      _consumeApprovedRequest(_request);
    } else if (mapRequestStatusToAction(_request.status) == ClientRequestAction.keepPolling) {
      _poller!.start();
      _poller!.pollOnce();
    }
  }

  Future<String> _getOrCreatePersistedConsumeKey(String requestId) async {
    final prefs = await SharedPreferences.getInstance();
    final keyName = 't15_consume_key_$requestId';
    final existing = prefs.getString(keyName);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = const Uuid().v4();
    await prefs.setString(keyName, generated);
    return generated;
  }

  Future<void> _clearPersistedConsumeKey(String requestId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('t15_consume_key_$requestId');
  }

  Future<void> _consumeApprovedRequest(UnlockRequestModel req) async {
    if (_consuming || _appliedCallbackDone) return;
    if (mounted) {
      setState(() {
        _consuming = true;
        _errorMessage = null;
      });
    }
    try {
      final idempotencyKey = await _getOrCreatePersistedConsumeKey(req.id);
      final result = await _api.consumeUnlockRequest(req.id, idempotencyKey);
      _appliedCallbackDone = true;
      await _clearPersistedConsumeKey(req.id);
      if (mounted) {
        setState(() {
          _request = UnlockRequestModel(
            id: _request.id,
            ownerId: _request.ownerId,
            trustedId: _request.trustedId,
            relationId: _request.relationId,
            kind: _request.kind,
            appLabel: _request.appLabel,
            requestedMinutes: result.requestedMinutes,
            changeSummary: result.changeSummary ?? _request.changeSummary,
            reason: _request.reason,
            status: 'consumed',
            createdAtUtc: _request.createdAtUtc,
            expiresAtUtc: _request.expiresAtUtc,
            decidedAtUtc: _request.decidedAtUtc,
            consumeDeadlineUtc: _request.consumeDeadlineUtc,
            consumedAtUtc: result.consumedAtUtc ?? DateTime.now().toUtc(),
          );
          _consuming = false;
        });
      }
      if (widget.onConsumed != null) {
        await widget.onConsumed!(result);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _consuming = false;
          _errorMessage = 'Gagal menerapkan persetujuan: $e. Kunci tetap berlaku sampai berhasil diterapkan.';
        });
      }
    }
  }

  Future<void> _cancelRequest() async {
    if (_cancelling) return;
    setState(() {
      _cancelling = true;
      _errorMessage = null;
    });
    try {
      final updated = await _api.cancelUnlockRequest(_request.id);
      _poller?.stop();
      if (mounted) {
        setState(() {
          _request = updated;
          _cancelling = false;
        });
      }
      widget.onTerminalNotApproved?.call();
    } catch (e) {
      if (mounted) {
        setState(() {
          _cancelling = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _poller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _request.status;
    final remaining = _request.expiresAtUtc.difference(DateTime.now().toUtc());
    final remainingMin = remaining.isNegative ? 0 : remaining.inMinutes;
    final remainingSec = remaining.isNegative ? 0 : remaining.inSeconds % 60;

    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: const Text('Status Permintaan', style: JedaTypography.heading3),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              JedaCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _request.kind == 'loosen_rule'
                                ? 'Pelonggaran Aturan'
                                : _request.kind == 'uninstall_jeda'
                                    ? 'Izin Hapus Aplikasi Jeda'
                                    : 'Izin Buka Sementara (${_request.requestedMinutes} mnt)',
                            style: JedaTypography.heading3,
                          ),
                        ),
                        _buildStatusBadge(status),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Aplikasi: ${_request.appLabel}',
                      style: JedaTypography.labelBold,
                    ),
                    if (_request.changeSummary != null && _request.changeSummary!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        _request.changeSummary!,
                        style: JedaTypography.body.copyWith(color: JedaColors.textSecondary),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: JedaColors.surfaceSecondary,
                        borderRadius: JedaRadii.borderR12,
                      ),
                      child: Text(
                        'Alasan: “${_request.reason}”',
                        style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildStatusExplanation(status, remainingMin, remainingSec),
                  ],
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    color: JedaColors.errorSoft,
                    borderRadius: JedaRadii.borderR12,
                  ),
                  child: Text(
                    _errorMessage!,
                    style: JedaTypography.caption.copyWith(color: JedaColors.error),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (status == 'pending') ...[
                JedaButton(
                  label: _cancelling ? 'Membatalkan...' : 'Batalkan permintaan',
                  variant: JedaButtonVariant.secondary,
                  onPressed: _cancelling ? null : _cancelRequest,
                ),
              ] else if (status == 'approved') ...[
                JedaButton(
                  label: _consuming ? 'Menerapkan persetujuan...' : 'Coba terapkan persetujuan',
                  onPressed: _consuming ? null : () => _consumeApprovedRequest(_request),
                ),
              ] else ...[
                JedaButton(
                  label: 'Tutup',
                  onPressed: () => Navigator.of(context).pop(_request),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    switch (status) {
      case 'pending':
        return const JedaBadge(label: 'Menunggu', variant: JedaBadgeVariant.warning);
      case 'approved':
        return const JedaBadge(label: 'Disetujui', variant: JedaBadgeVariant.success);
      case 'consumed':
        return const JedaBadge(label: 'Diterapkan', variant: JedaBadgeVariant.success);
      case 'denied':
        return const JedaBadge(label: 'Ditolak', variant: JedaBadgeVariant.error);
      case 'expired':
        return const JedaBadge(label: 'Kedaluwarsa', variant: JedaBadgeVariant.neutral);
      case 'cancelled':
        return const JedaBadge(label: 'Dibatalkan', variant: JedaBadgeVariant.neutral);
      default:
        return JedaBadge(label: status, variant: JedaBadgeVariant.neutral);
    }
  }

  Widget _buildStatusExplanation(String status, int remMin, int remSec) {
    switch (status) {
      case 'pending':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Permintaan sudah dikirim, menunggu respons dari orang yang kamu percaya (sisa waktu ~${remMin}m ${remSec}d).',
                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Kamu boleh menutup layar ini — pantau status permintaan kapan saja lewat ikon status di Beranda.',
              style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
            ),
          ],
        );
      case 'approved':
        return Text(
          'Permintaan disetujui! Sedang menerapkan perubahan secara otomatis...',
          style: JedaTypography.caption.copyWith(color: JedaColors.primaryDark, fontWeight: FontWeight.w600),
        );
      case 'consumed':
        return Text(
          'Persetujuan berhasil diterapkan.',
          style: JedaTypography.caption.copyWith(color: JedaColors.primaryDark, fontWeight: FontWeight.w600),
        );
      case 'denied':
        return Text(
          'Permintaan ditolak oleh orang terpercaya. Kunci tetap berlaku.',
          style: JedaTypography.caption.copyWith(color: JedaColors.error, fontWeight: FontWeight.w600),
        );
      case 'expired':
        return Text(
          'Permintaan sudah kedaluwarsa tanpa persetujuan. Kunci tetap berlaku.',
          style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary, fontWeight: FontWeight.w600),
        );
      case 'cancelled':
        return Text(
          'Permintaan telah dibatalkan. Kunci tetap berlaku.',
          style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary, fontWeight: FontWeight.w600),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
