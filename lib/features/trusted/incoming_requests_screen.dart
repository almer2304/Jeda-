import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/trusted_models.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';

/// Trusted-person screen listing incoming pending unlock/loosen requests (T15c §6.2 #3).
/// Shows ONLY requester name, app_label, duration or change_summary, and reason.
class IncomingRequestsScreen extends ConsumerStatefulWidget {
  final List<UnlockRequestModel>? initialRequests;
  final ApiService? apiOverride;

  const IncomingRequestsScreen({
    super.key,
    this.initialRequests,
    this.apiOverride,
  });

  @override
  ConsumerState<IncomingRequestsScreen> createState() => _IncomingRequestsScreenState();
}

class _IncomingRequestsScreenState extends ConsumerState<IncomingRequestsScreen> {
  List<UnlockRequestModel> _requests = const [];
  bool _loading = true;
  String? _error;
  String? _decidingId;

  ApiService get _api => widget.apiOverride ?? ref.read(apiServiceProvider);

  @override
  void initState() {
    super.initState();
    if (widget.initialRequests != null) {
      _requests = widget.initialRequests!;
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _api.getIncomingUnlockRequests(status: 'pending');
      if (mounted) {
        setState(() {
          _requests = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _confirmAndDecide(UnlockRequestModel req, String action) async {
    final isApprove = action == 'approve';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: JedaRadii.borderR16),
        title: Text(
          isApprove ? 'Setujui permintaan ini?' : 'Tolak permintaan ini?',
          style: JedaTypography.heading3,
        ),
        content: Text(
          isApprove
              ? 'Kamu akan menyetujui permintaan ${req.requesterDisplayName} untuk ${req.appLabel}.'
              : 'Kamu akan menolak permintaan ${req.requesterDisplayName}. Kunci tetap berlaku.',
          style: JedaTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: isApprove ? JedaColors.primary : JedaColors.error,
              foregroundColor: Colors.white,
            ),
            child: Text(isApprove ? 'Ya, Setujui' : 'Ya, Tolak'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _decidingId = req.id);
    try {
      await _api.decideUnlockRequest(req.id, action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isApprove
                  ? 'Permintaan disetujui. Pemohon akan menerima pemberitahuan.'
                  : 'Permintaan ditolak. Kunci pemohon tetap berlaku.',
            ),
            backgroundColor: isApprove ? JedaColors.primaryDark : JedaColors.textPrimary,
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: JedaColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _decidingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: const Text('Permintaan Masuk', style: JedaTypography.heading3),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text(_error!, style: JedaTypography.body.copyWith(color: JedaColors.error)),
                      const SizedBox(height: 12),
                      JedaButton(label: 'Coba lagi', onPressed: _load),
                    ],
                  )
                : _requests.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(28),
                        children: [
                          const SizedBox(height: 40),
                          const Icon(Icons.inbox_outlined, size: 48, color: JedaColors.textTertiary),
                          const SizedBox(height: 12),
                          Text(
                            'Belum ada permintaan yang menunggu persetujuanmu.',
                            textAlign: TextAlign.center,
                            style: JedaTypography.body.copyWith(color: JedaColors.textSecondary),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(20),
                        itemCount: _requests.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 14),
                        itemBuilder: (context, idx) {
                          final req = _requests[idx];
                          final remaining = req.expiresAtUtc.difference(DateTime.now().toUtc());
                          final remMin = remaining.isNegative ? 0 : remaining.inMinutes;
                          final busy = _decidingId == req.id;

                          return JedaCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        req.requesterDisplayName,
                                        style: JedaTypography.labelBold,
                                      ),
                                    ),
                                    JedaBadge(
                                      label: 'Sisa $remMin mnt',
                                      variant: JedaBadgeVariant.warning,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  req.kind == 'loosen_rule'
                                      ? 'Pelonggaran aturan • ${req.appLabel}'
                                      : req.kind == 'uninstall_jeda'
                                          ? 'Izin hapus Jeda • ${req.appLabel}'
                                          : 'Izin buka ${req.requestedMinutes} menit • ${req.appLabel}',
                                  style: JedaTypography.labelBold.copyWith(color: JedaColors.primaryDark),
                                ),
                                if (req.changeSummary != null && req.changeSummary!.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    req.changeSummary!,
                                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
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
                                    '“${req.reason}”',
                                    style: JedaTypography.body,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: JedaButton(
                                        label: 'Tolak',
                                        variant: JedaButtonVariant.secondary,
                                        onPressed: busy ? null : () => _confirmAndDecide(req, 'deny'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: JedaButton(
                                        label: busy ? 'Memproses...' : 'Setuju',
                                        onPressed: busy ? null : () => _confirmAndDecide(req, 'approve'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}
