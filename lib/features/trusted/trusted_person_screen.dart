import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/api_models.dart';
import '../../core/models/trusted_models.dart';
import '../../core/policy/policy_constants.dart';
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
import 'incoming_requests_screen.dart';

/// Main T15c screen for managing Trusted Person relations (both as owner and as trusted person).
class TrustedPersonScreen extends ConsumerStatefulWidget {
  final TrustedMeSnapshot? initialSnapshot;
  final int? initialPendingIncomingCount;
  final String? currentUserIdOverride;
  final ApiService? apiOverride;

  const TrustedPersonScreen({
    super.key,
    this.initialSnapshot,
    this.initialPendingIncomingCount,
    this.currentUserIdOverride,
    this.apiOverride,
  });

  @override
  ConsumerState<TrustedPersonScreen> createState() => _TrustedPersonScreenState();
}

class _TrustedPersonScreenState extends ConsumerState<TrustedPersonScreen> {
  TrustedMeSnapshot? _snapshot;
  int _pendingIncomingCount = 0;
  String? _currentUserId;
  bool _loading = true;
  bool _isLoggedIn = true;
  bool _busy = false;
  String? _error;

  ApiService get _api => widget.apiOverride ?? ref.read(apiServiceProvider);

  @override
  void initState() {
    super.initState();
    _currentUserId = widget.currentUserIdOverride;
    if (widget.initialSnapshot != null) {
      _snapshot = widget.initialSnapshot;
      _pendingIncomingCount = widget.initialPendingIncomingCount ?? 0;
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
      final storage = ref.read(storageServiceProvider);
      final nativeBridge = ref.read(nativeBridgeServiceProvider);

      final loggedIn = await _api.isLoggedIn();
      if (!loggedIn) {
        if (mounted) {
          setState(() {
            _isLoggedIn = false;
            _loading = false;
          });
        }
        return;
      }
      _isLoggedIn = true;

      if (_currentUserId == null) {
        final me = await _api.getMe();
        _currentUserId = me?.id;
      }

      final snap = await _api.getTrustedMe();
      final modeState = await storage.saveCachedTrustedMe(snap);
      await nativeBridge.setCommitmentMode(modeState.isCommitmentMode);

      int pendingCount = 0;
      try {
        final incoming = await _api.getIncomingUnlockRequests(status: 'pending');
        pendingCount = incoming.length;
      } catch (_) {}

      if (mounted) {
        setState(() {
          _snapshot = snap;
          _pendingIncomingCount = pendingCount;
          _loading = false;
        });
      }
    } catch (e) {
      final storage = ref.read(storageServiceProvider);
      if (mounted) {
        setState(() {
          _snapshot = storage.getCachedTrustedMe();
          _error = 'Tidak dapat menyinkronkan ke server: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _openInviteMutualFriendSheet() async {
    setState(() => _busy = true);
    List<UserModel> friends = const [];
    try {
      friends = await _api.getFriends();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat daftar teman mutual: $e'), backgroundColor: JedaColors.error),
        );
      }
      setState(() => _busy = false);
      return;
    }
    setState(() => _busy = false);
    if (!mounted) return;

    UserModel? selected;
    bool consentChecked = false;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Undang Orang Terpercaya', style: JedaTypography.heading3),
                const SizedBox(height: 8),
                Text(
                  'Pilih seseorang yang kamu percaya (misalnya orang tua, wali, kakak, sahabat, atau guru BK) dari daftar teman yang saling follow denganmu. Jeda tidak memverifikasi identitas fisik akun tersebut.',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                ),
                const SizedBox(height: 12),
                if (friends.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Belum ada teman yang saling follow. Saling follow dulu lewat menu Komunitas agar bisa mengundang orang terpercaya.',
                      style: JedaTypography.body.copyWith(color: JedaColors.textSecondary),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: friends.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final f = friends[idx];
                        final isSel = selected?.id == f.id;
                        return ListTile(
                          dense: true,
                          selected: isSel,
                          selectedTileColor: JedaColors.primarySoft,
                          leading: Icon(
                            isSel ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: isSel ? JedaColors.primaryDark : JedaColors.textTertiary,
                          ),
                          title: Text(f.displayName ?? f.username, style: JedaTypography.labelBold),
                          subtitle: Text('@${f.username}', style: JedaTypography.caption),
                          onTap: () => setModalState(() => selected = f),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: consentChecked,
                  onChanged: (v) => setModalState(() => consentChecked = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Saya memahami bahwa orang terpercaya akan melihat nama aplikasi, durasi atau ringkasan perubahan, dan alasan permintaan saya, serta menerima pemberitahuan saat saya mengirim permintaan.',
                    style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: JedaButton(
                    label: 'Kirim Undangan',
                    onPressed: (selected != null && consentChecked)
                        ? () => Navigator.pop(ctx, true)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmed == true && selected != null) {
      await _runAction(() => _api.inviteTrustedPerson(selected!.id), 'Undangan terkirim.');
    }
  }

  Future<void> _openIncomingInviteRoleDialog(TrustedRelation invite) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Undangan dari ${invite.displayLabel}', style: JedaTypography.heading3),
              const SizedBox(height: 10),
              const Text(
                'Jika kamu menerima peran sebagai orang terpercaya:',
                style: JedaTypography.labelBold,
              ),
              const SizedBox(height: 8),
              _bullet('Yang akan terlihat: nama pemohon, nama aplikasi, durasi atau ringkasan perubahan, dan alasan permintaan.'),
              _bullet('Yang TIDAK terlihat: riwayat pemakaian HP, daftar seluruh aplikasi terkunci, dan detail jadwal lengkap.'),
              _bullet('Kamu tidak bisa mengubah aturan atau membuka kunci tanpa permintaan dari pemohon.'),
              _bullet('Jika suatu saat ingin mengakhiri hubungan, ada masa tunggu ${PolicyConstants.trustedRemovalCooldownHours} jam.'),
              _bullet('Setujui undangan ini hanya jika kamu bersedia dan yakin bisa membantu menjaga komitmennya.'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: JedaButton(
                      label: 'Tolak',
                      variant: JedaButtonVariant.secondary,
                      onPressed: () => Navigator.pop(ctx, 'decline'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: JedaButton(
                      label: 'Terima',
                      onPressed: () => Navigator.pop(ctx, 'accept'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'accept' || action == 'decline') {
      await _runAction(
        () => _api.respondTrustedInvite(invite.id, action!),
        action == 'accept' ? 'Kamu sekarang menjadi orang terpercaya.' : 'Undangan ditolak.',
      );
    }
  }

  Future<void> _confirmRequestRemoval(TrustedRelation rel, {required bool asOwner}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: JedaRadii.borderR16),
        title: const Text('Akhiri hubungan orang terpercaya?', style: JedaTypography.heading3),
        content: const Text(
          'Penghentian hubungan memerlukan masa tunggu ${PolicyConstants.trustedRemovalCooldownHours} jam. '
          'Selama masa tunggu, Mode Komitmen tetap aktif dan permintaan tetap memerlukan persetujuan. '
          'Pihak lain akan diberi tahu, dan pemohon dapat membatalkannya sebelum waktu selesai.',
          style: JedaTypography.body,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: JedaColors.error, foregroundColor: Colors.white),
            child: const Text('Ajukan Penghentian'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _runAction(
        () => _api.requestTrustedRemoval(rel.id, asOwner: asOwner),
        'Masa tunggu 72 jam penghentian hubungan dimulai.',
      );
    }
  }

  Future<void> _runAction(Future<dynamic> Function() fn, String successMsg) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(successMsg), backgroundColor: JedaColors.primaryDark),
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _bullet(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: JedaTypography.labelBold),
          Expanded(child: Text(text, style: JedaTypography.caption)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ownerRel = _snapshot?.asOwner;
    final asTrustedList = _snapshot?.asTrusted ?? const <TrustedRelation>[];

    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: const Text('Orang Terpercaya', style: JedaTypography.heading3),
      ),
      body: !_isLoggedIn
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: JedaCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 46,
                        color: JedaColors.primaryDark,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Masuk atau Buat Akun Terlebih Dahulu',
                        style: JedaTypography.heading3,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Untuk mengundang Orang Terpercaya, mengaktifkan Mode Komitmen, atau menerima undangan dari teman, kamu perlu masuk atau membuat akun Jeda terlebih dahulu.',
                        style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      JedaButton(
                        label: 'Masuk / Buat Akun',
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const LoginScreen()),
                          ).then((_) => _load());
                        },
                      ),
                    ],
                  ),
                ),
              ),
            )
          : RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: JedaColors.warningSoft,
                        borderRadius: JedaRadii.borderR12,
                      ),
                      child: Text(
                        '$_error\nMenampilkan status terakhir yang tersimpan (fail-closed).',
                        style: JedaTypography.caption.copyWith(color: JedaColors.warning),
                      ),
                    ),
                  ],
                  const Text('Orang Terpercayaku', style: JedaTypography.heading3),
                  const SizedBox(height: 10),
                  _buildOwnerSection(ownerRel),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Aku orang terpercaya bagi', style: JedaTypography.heading3),
                      ),
                      if (_pendingIncomingCount > 0)
                        JedaBadge(
                          label: '$_pendingIncomingCount menunggu',
                          variant: JedaBadgeVariant.warning,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  JedaButton(
                    label: _pendingIncomingCount > 0
                        ? 'Buka Permintaan Masuk ($_pendingIncomingCount)'
                        : 'Buka Permintaan Masuk',
                    variant: _pendingIncomingCount > 0
                        ? JedaButtonVariant.primary
                        : JedaButtonVariant.secondary,
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const IncomingRequestsScreen()),
                      );
                      _load();
                    },
                  ),
                  const SizedBox(height: 12),
                  if (asTrustedList.isEmpty)
                    JedaCard(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Belum ada undangan atau pemilik yang kamu jaga saat ini.',
                        style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                      ),
                    )
                  else
                    ...asTrustedList.map(_buildAsTrustedCard),
                ],
              ),
      ),
    );
  }

  Widget _buildOwnerSection(TrustedRelation? rel) {
    if (rel == null) {
      return JedaCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const JedaBadge(label: 'Mode Mandiri', variant: JedaBadgeVariant.neutral),
            const SizedBox(height: 10),
            const Text(
              'Tambah akuntabilitas sosial dengan menunjuk satu orang yang kamu percaya untuk menyetujui permintaan izin ke-4+ atau pelonggaran aturan.',
              style: JedaTypography.body,
            ),
            const SizedBox(height: 8),
            Text(
              'Catatan: Fitur ini bertujuan menambah friksi dan akuntabilitas, bukan keamanan mutlak. Jeda tidak memverifikasi identitas fisik orang terpercaya.',
              style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: JedaButton(
                label: _busy ? 'Memuat...' : 'Undang orang terpercaya',
                onPressed: _busy ? null : _openInviteMutualFriendSheet,
              ),
            ),
          ],
        ),
      );
    }

    if (rel.status == 'invited') {
      final remDays = rel.inviteExpiresAtUtc.difference(DateTime.now().toUtc()).inDays.clamp(0, 7);
      return JedaCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const JedaBadge(label: 'Undangan Terkirim', variant: JedaBadgeVariant.warning),
            const SizedBox(height: 10),
            Text('Menunggu jawaban dari ${rel.displayLabel}', style: JedaTypography.labelBold),
            const SizedBox(height: 4),
            Text(
              'Undangan berlaku sekitar $remDays hari lagi. Kamu masih berada di Mode Mandiri sampai undangan diterima.',
              style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
            ),
            const SizedBox(height: 14),
            JedaButton(
              label: 'Batalkan undangan',
              variant: JedaButtonVariant.secondary,
              onPressed: _busy
                  ? null
                  : () => _runAction(() => _api.cancelTrustedInvite(rel.id), 'Undangan dibatalkan.'),
            ),
          ],
        ),
      );
    }

    if (rel.status == 'pending_removal') {
      final rem = rel.removalEffectiveAtUtc?.difference(DateTime.now().toUtc()) ?? Duration.zero;
      final hoursLeft = rem.isNegative ? 0 : rem.inHours;
      final canCancel = _currentUserId != null && rel.removalRequestedBy == _currentUserId;

      return JedaCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const JedaBadge(label: 'Menunggu Penghentian (72 jam)', variant: JedaBadgeVariant.warning),
            const SizedBox(height: 10),
            Text('Orang terpercaya: ${rel.displayLabel}', style: JedaTypography.labelBold),
            const SizedBox(height: 6),
            Text(
              'Hubungan akan berakhir dalam ~$hoursLeft jam. Selama masa tunggu ini, Mode Komitmen tetap aktif.',
              style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
            ),
            if (canCancel) ...[
              const SizedBox(height: 14),
              JedaButton(
                label: 'Batalkan penghentian',
                variant: JedaButtonVariant.secondary,
                onPressed: _busy
                    ? null
                    : () => _runAction(
                          () => _api.cancelTrustedRemoval(rel.id, asOwner: true),
                          'Penghentian dibatalkan. Mode Komitmen tetap aktif.',
                        ),
              ),
            ],
          ],
        ),
      );
    }

    // Active relation
    return JedaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const JedaBadge(label: 'Mode Komitmen aktif', variant: JedaBadgeVariant.success),
          const SizedBox(height: 10),
          Text('Orang terpercaya: ${rel.displayLabel}', style: JedaTypography.labelBold),
          const SizedBox(height: 6),
          Text(
            'Permintaan izin ke-4+ dan pelonggaran aturan memerlukan persetujuan dari ${rel.displayLabel}.',
            style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
          ),
          const SizedBox(height: 14),
          JedaButton(
            label: 'Akhiri hubungan',
            variant: JedaButtonVariant.secondary,
            onPressed: _busy ? null : () => _confirmRequestRemoval(rel, asOwner: true),
          ),
        ],
      ),
    );
  }

  Widget _buildAsTrustedCard(TrustedRelation rel) {
    final isInvite = rel.status == 'invited';
    final isPendingRemoval = rel.status == 'pending_removal';
    final canCancelRemoval = isPendingRemoval && _currentUserId != null && rel.removalRequestedBy == _currentUserId;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: JedaCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(rel.displayLabel, style: JedaTypography.labelBold)),
                JedaBadge(
                  label: isInvite
                      ? 'Undangan Masuk'
                      : isPendingRemoval
                          ? 'Penghentian 72j'
                          : 'Aktif',
                  variant: isInvite
                      ? JedaBadgeVariant.warning
                      : isPendingRemoval
                          ? JedaBadgeVariant.warning
                          : JedaBadgeVariant.success,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isInvite)
              JedaButton(
                label: 'Lihat Detail & Jawab Undangan',
                onPressed: _busy ? null : () => _openIncomingInviteRoleDialog(rel),
              )
            else if (isPendingRemoval && canCancelRemoval)
              JedaButton(
                label: 'Batalkan Penghentian',
                variant: JedaButtonVariant.secondary,
                onPressed: _busy
                    ? null
                    : () => _runAction(
                          () => _api.cancelTrustedRemoval(rel.id, asOwner: false),
                          'Penghentian hubungan dibatalkan.',
                        ),
              )
            else if (rel.status == 'active')
              JedaButton(
                label: 'Akhiri Hubungan (72 jam)',
                variant: JedaButtonVariant.secondary,
                onPressed: _busy ? null : () => _confirmRequestRemoval(rel, asOwner: false),
              ),
          ],
        ),
      ),
    );
  }
}
