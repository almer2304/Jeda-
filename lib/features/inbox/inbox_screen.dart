import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/api_models.dart';
import '../../core/models/trusted_models.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/inbox_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/native_bridge_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';
import '../auth/login_screen.dart';
import '../trusted/request_status_screen.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(inboxProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _refresh() => ref.read(inboxProvider.notifier).refresh();

  Future<void> _confirmAndDecideRequest(
    UnlockRequestModel req,
    String action,
  ) async {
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
              : 'Kamu akan menolak permintaan ${req.requesterDisplayName}. Penguncian tetap berlaku.',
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

    setState(() => _busyId = req.id);
    try {
      await ref.read(inboxProvider.notifier).decideUnlockRequest(req.id, action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isApprove
                  ? 'Permintaan disetujui. Pemilik akun akan menerima pemberitahuan.'
                  : 'Permintaan ditolak. Penguncian tetap berlaku.',
            ),
            backgroundColor:
                isApprove ? JedaColors.primaryDark : JedaColors.textPrimary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: JedaColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _respondInvite(TrustedRelation rel, String action) async {
    setState(() => _busyId = rel.id);
    try {
      await ref.read(inboxProvider.notifier).respondTrustedInvite(rel.id, action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'accept'
                  ? 'Undangan diterima! Kamu sekarang Orang Terpercaya bagi ${rel.displayLabel}.'
                  : 'Undangan ditolak.',
            ),
            backgroundColor: action == 'accept'
                ? JedaColors.primaryDark
                : JedaColors.textPrimary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: JedaColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _openRequestStatus(UnlockRequestModel req) async {
    final api = ref.read(apiServiceProvider);
    final storage = ref.read(storageServiceProvider);
    final nativeBridge = ref.read(nativeBridgeServiceProvider);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequestStatusScreen(
          initialRequest: req,
          apiOverride: api,
          onConsumed: (result) async {
            if (result.kind == 'loosen_rule') {
              final nowUtc = await nativeBridge.getTrustedNowUtc();
              await storage.applyConsumedCommitmentPendingChange(nowUtc);
            } else if (result.kind == 'uninstall_jeda') {
              await nativeBridge.grantUninstallApproval(
                durationMinutes: result.requestedMinutes,
              );
            }
          },
          onTerminalNotApproved: () {
            if (req.kind == 'loosen_rule') {
              storage.cancelActivePendingChange();
            }
          },
        ),
      ),
    );
    await _refresh();
  }

  Future<void> _handleNotificationTap(NotificationItemModel item) async {
    if (!item.isRead) {
      await ref.read(inboxProvider.notifier).markNotificationRead(item.id);
    }
    if (item.type == 'unlock_decision') {
      final requestId = item.data['request_id']?.toString();
      if (requestId != null && requestId.isNotEmpty) {
        try {
          final req =
              await ref.read(apiServiceProvider).getUnlockRequestDetail(requestId);
          if (mounted) {
            await _openRequestStatus(req);
          }
        } catch (_) {}
      }
    }
  }

  String _formatRelativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inSeconds < 60) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays < 7) return '${diff.inDays} hr lalu';
    final local = dt.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(inboxProvider);
    final authUser = ref.watch(authStateProvider).valueOrNull;

    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        backgroundColor: JedaColors.surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Inbox', style: JedaTypography.heading3),
            if (authUser != null)
              Text(
                '@${authUser.username}',
                style: JedaTypography.caption.copyWith(
                  color: JedaColors.textSecondary,
                  fontSize: 11.5,
                ),
              ),
          ],
        ),
        actions: [
          if (inbox.isLoggedIn && inbox.unreadNotificationsCount > 0)
            TextButton(
              onPressed: () =>
                  ref.read(inboxProvider.notifier).markAllNotificationsRead(),
              child: const Text(
                'Tandai dibaca',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          if (inbox.isLoggedIn)
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: inbox.isLoading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 22),
            ),
        ],
        bottom: inbox.isLoggedIn
            ? TabBar(
                controller: _tabController,
                labelColor: JedaColors.primaryDark,
                unselectedLabelColor: JedaColors.textSecondary,
                indicatorColor: JedaColors.primary,
                labelStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
                tabs: [
                  _buildTabWithBadge('Masuk', inbox.pendingIncomingCount),
                  _buildTabWithBadge('Izin Saya', inbox.activeMyRequestsCount),
                  _buildTabWithBadge(
                    'Notifikasi',
                    inbox.unreadNotificationsCount,
                  ),
                ],
              )
            : null,
      ),
      body: !inbox.isLoggedIn
          ? _buildLoggedOutView()
          : inbox.isLoading &&
                  inbox.incomingPendingRequests.isEmpty &&
                  inbox.myRequests.isEmpty &&
                  inbox.notifications.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildIncomingTab(inbox),
                    _buildMyRequestsTab(inbox),
                    _buildNotificationsTab(inbox),
                  ],
                ),
    );
  }

  Widget _buildTabWithBadge(String label, int count) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: JedaColors.error,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoggedOutView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: JedaCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(
                  color: JedaColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.inbox_outlined,
                  size: 30,
                  color: JedaColors.primaryDark,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Masuk untuk Melihat Inbox',
                style: JedaTypography.heading3,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Kelola permintaan verifikasi orang terpercaya, pantau izin pelonggaranmu, dan lihat pemberitahuan teman di sini.',
                style: JedaTypography.caption
                    .copyWith(color: JedaColors.textSecondary, height: 1.45),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              JedaButton(
                label: 'Masuk Akun',
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                  );
                  await _refresh();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIncomingTab(InboxState inbox) {
    final hasAny = inbox.incomingInvites.isNotEmpty ||
        inbox.incomingPendingRequests.isNotEmpty ||
        inbox.incomingHistoryRequests.isNotEmpty;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: !hasAny
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [
                const SizedBox(height: 48),
                const Icon(
                  Icons.mark_email_read_outlined,
                  size: 52,
                  color: JedaColors.textTertiary,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Belum ada permintaan masuk',
                  textAlign: TextAlign.center,
                  style: JedaTypography.labelBold,
                ),
                const SizedBox(height: 6),
                Text(
                  'Jika kamu menjadi Orang Terpercaya, permintaan izin buka atau pelonggaran dari pemilik akun akan muncul di sini.',
                  textAlign: TextAlign.center,
                  style: JedaTypography.caption
                      .copyWith(color: JedaColors.textSecondary, height: 1.4),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (inbox.incomingInvites.isNotEmpty) ...[
                  _buildSectionLabel(
                    'Undangan Orang Terpercaya (${inbox.incomingInvites.length})',
                  ),
                  const SizedBox(height: 8),
                  ...inbox.incomingInvites.map(_buildInviteCard),
                  const SizedBox(height: 16),
                ],
                if (inbox.incomingPendingRequests.isNotEmpty) ...[
                  _buildSectionLabel(
                    'Menunggu Verifikasimu (${inbox.incomingPendingRequests.length})',
                  ),
                  const SizedBox(height: 8),
                  ...inbox.incomingPendingRequests.map(_buildIncomingPendingCard),
                  const SizedBox(height: 16),
                ],
                if (inbox.incomingHistoryRequests.isNotEmpty) ...[
                  _buildSectionLabel('Riwayat Permintaan Masuk'),
                  const SizedBox(height: 8),
                  ...inbox.incomingHistoryRequests.map(_buildIncomingHistoryCard),
                ],
              ],
            ),
    );
  }

  Widget _buildInviteCard(TrustedRelation rel) {
    final busy = _busyId == rel.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: JedaCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: JedaColors.primaryDark,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rel.displayLabel,
                    style: JedaTypography.labelBold,
                  ),
                ),
                const JedaBadge(
                  label: 'Undangan',
                  variant: JedaBadgeVariant.warning,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Mengundangmu menjadi Orang Terpercaya untuk membantu memverifikasi izin buka & pelonggaran aturan.',
              style: JedaTypography.caption
                  .copyWith(color: JedaColors.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: JedaButton(
                    label: 'Tolak',
                    variant: JedaButtonVariant.secondary,
                    onPressed: busy ? null : () => _respondInvite(rel, 'decline'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: JedaButton(
                    label: busy ? 'Memproses...' : 'Terima',
                    onPressed: busy ? null : () => _respondInvite(rel, 'accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomingPendingCard(UnlockRequestModel req) {
    final remaining = req.expiresAtUtc.difference(DateTime.now().toUtc());
    final remMin = remaining.isNegative ? 0 : remaining.inMinutes;
    final busy = _busyId == req.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: JedaCard(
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
              style: JedaTypography.labelBold
                  .copyWith(color: JedaColors.primaryDark),
            ),
            if (req.changeSummary != null && req.changeSummary!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                req.changeSummary!,
                style: JedaTypography.caption
                    .copyWith(color: JedaColors.textSecondary),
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
                    onPressed: busy
                        ? null
                        : () => _confirmAndDecideRequest(req, 'deny'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: JedaButton(
                    label: busy ? 'Memproses...' : 'Setuju',
                    onPressed: busy
                        ? null
                        : () => _confirmAndDecideRequest(req, 'approve'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomingHistoryCard(UnlockRequestModel req) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: JedaCard(
        padding: const EdgeInsets.all(14),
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
                _buildStatusBadge(req.status),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${req.kind == 'loosen_rule' ? 'Pelonggaran aturan' : req.kind == 'uninstall_jeda' ? 'Izin hapus Jeda' : 'Izin buka ${req.requestedMinutes} mnt'} • ${req.appLabel}',
              style: JedaTypography.caption
                  .copyWith(color: JedaColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              '“${req.reason}”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: JedaTypography.caption
                  .copyWith(color: JedaColors.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              _formatRelativeTime(req.decidedAtUtc ?? req.createdAtUtc),
              style: JedaTypography.caption
                  .copyWith(color: JedaColors.textTertiary, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMyRequestsTab(InboxState inbox) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: inbox.myRequests.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [
                const SizedBox(height: 48),
                const Icon(
                  Icons.outbox_outlined,
                  size: 52,
                  color: JedaColors.textTertiary,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Belum ada izin yang dikirim',
                  textAlign: TextAlign.center,
                  style: JedaTypography.labelBold,
                ),
                const SizedBox(height: 6),
                Text(
                  'Permintaan izin buka atau pelonggaran aturan yang kamu kirim ke Orang Terpercaya akan tampil di sini beserta statusnya.',
                  textAlign: TextAlign.center,
                  style: JedaTypography.caption
                      .copyWith(color: JedaColors.textSecondary, height: 1.4),
                ),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: inbox.myRequests.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final req = inbox.myRequests[index];
                final trustedLabel = (req.trustedDisplayName != null &&
                        req.trustedDisplayName!.trim().isNotEmpty)
                    ? req.trustedDisplayName!.trim()
                    : (req.trustedUsername != null &&
                            req.trustedUsername!.trim().isNotEmpty)
                        ? '@${req.trustedUsername!.trim()}'
                        : 'Orang Terpercaya';
                final isActionable =
                    req.status == 'pending' || req.status == 'approved';

                return InkWell(
                  borderRadius: JedaRadii.borderR16,
                  onTap: () => _openRequestStatus(req),
                  child: JedaCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                req.kind == 'loosen_rule'
                                    ? 'Pelonggaran • ${req.appLabel}'
                                    : req.kind == 'uninstall_jeda'
                                        ? 'Izin hapus Jeda • ${req.appLabel}'
                                        : 'Izin ${req.requestedMinutes} mnt • ${req.appLabel}',
                                style: JedaTypography.labelBold,
                              ),
                            ),
                            _buildStatusBadge(req.status),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Ke: $trustedLabel • ${_formatRelativeTime(req.createdAtUtc)}',
                          style: JedaTypography.caption
                              .copyWith(color: JedaColors.textSecondary),
                        ),
                        if (req.changeSummary != null &&
                            req.changeSummary!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            req.changeSummary!,
                            style: JedaTypography.caption
                                .copyWith(color: JedaColors.textPrimary),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            color: JedaColors.surfaceSecondary,
                            borderRadius: JedaRadii.borderR12,
                          ),
                          child: Text(
                            'Alasan: “${req.reason}”',
                            style: JedaTypography.caption,
                          ),
                        ),
                        if (isActionable) ...[
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                req.status == 'approved'
                                    ? 'Ketuk untuk menerapkan persetujuan →'
                                    : 'Ketuk untuk pantau / batalkan →',
                                style: JedaTypography.caption.copyWith(
                                  color: JedaColors.primaryDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildNotificationsTab(InboxState inbox) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: inbox.notifications.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [
                const SizedBox(height: 48),
                const Icon(
                  Icons.notifications_none_rounded,
                  size: 52,
                  color: JedaColors.textTertiary,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Belum ada notifikasi',
                  textAlign: TextAlign.center,
                  style: JedaTypography.labelBold,
                ),
                const SizedBox(height: 6),
                Text(
                  'Info pengikut baru, follback jadi teman, tantangan, dan keputusan izin akan muncul di sini.',
                  textAlign: TextAlign.center,
                  style: JedaTypography.caption
                      .copyWith(color: JedaColors.textSecondary, height: 1.4),
                ),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: inbox.notifications.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = inbox.notifications[index];
                final iconMeta = _notificationIconMeta(item.type);

                return InkWell(
                  borderRadius: JedaRadii.borderR16,
                  onTap: () => _handleNotificationTap(item),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: item.isRead
                          ? JedaColors.surface
                          : JedaColors.primarySoft.withValues(alpha: 0.45),
                      borderRadius: JedaRadii.borderR16,
                      border: Border.all(
                        color: item.isRead
                            ? JedaColors.border
                            : JedaColors.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: iconMeta.$2.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(iconMeta.$1, color: iconMeta.$2, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      style: JedaTypography.labelBold,
                                    ),
                                  ),
                                  if (!item.isRead)
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: JedaColors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.body,
                                style: JedaTypography.caption.copyWith(
                                  color: JedaColors.textSecondary,
                                  height: 1.38,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _formatRelativeTime(item.createdAt),
                                style: JedaTypography.caption.copyWith(
                                  color: JedaColors.textTertiary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  (IconData, Color) _notificationIconMeta(String type) {
    switch (type) {
      case 'follow':
        return (Icons.person_add_alt_1_rounded, JedaColors.primaryDark);
      case 'follow_back':
        return (Icons.handshake_rounded, JedaColors.success);
      case 'unlock_decision':
        return (Icons.lock_open_rounded, JedaColors.warning);
      case 'trusted_accepted':
      case 'trusted_declined':
        return (Icons.verified_user_rounded, JedaColors.primaryDark);
      case 'challenge_invite':
      case 'challenge_accepted':
      case 'challenge_global':
        return (Icons.emoji_events_rounded, const Color(0xFFD9822B));
      default:
        return (Icons.notifications_rounded, JedaColors.primaryDark);
    }
  }

  Widget _buildSectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        text,
        style: JedaTypography.labelBold
            .copyWith(color: JedaColors.textSecondary, fontSize: 12.5),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    switch (status) {
      case 'pending':
        return const JedaBadge(
          label: 'Menunggu',
          variant: JedaBadgeVariant.warning,
        );
      case 'approved':
        return const JedaBadge(
          label: 'Disetujui',
          variant: JedaBadgeVariant.success,
        );
      case 'consumed':
        return const JedaBadge(
          label: 'Diterapkan',
          variant: JedaBadgeVariant.success,
        );
      case 'denied':
        return const JedaBadge(
          label: 'Ditolak',
          variant: JedaBadgeVariant.error,
        );
      case 'expired':
        return const JedaBadge(
          label: 'Kedaluwarsa',
          variant: JedaBadgeVariant.neutral,
        );
      case 'cancelled':
        return const JedaBadge(
          label: 'Dibatalkan',
          variant: JedaBadgeVariant.neutral,
        );
      default:
        return JedaBadge(label: status, variant: JedaBadgeVariant.neutral);
    }
  }
}
