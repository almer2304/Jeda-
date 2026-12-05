import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/native_bridge_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';
import '../../core/widgets/vendor_autostart_guide_card.dart';
import '../auth/login_screen.dart';
import '../trusted/trusted_person_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isDemoMode = false;
  bool _isCloudRuleSyncEnabled = false;
  bool _autostartConfirmed = false;
  bool _recentsLockConfirmed = false;
  String _manufacturer = '';
  Future<Map<String, bool>>? _permissionsFuture;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final storage = ref.read(storageServiceProvider);
      final devInfo = await ref.read(nativeBridgeServiceProvider).getDeviceManufacturer();
      if (!mounted) return;
      setState(() {
        _isDemoMode = storage.isDemoMode();
        _isCloudRuleSyncEnabled = storage.isCloudRuleSyncEnabled();
        _autostartConfirmed = storage.isAutostartConfirmed();
        _recentsLockConfirmed = storage.isRecentsLockConfirmed();
        _manufacturer = devInfo['manufacturer'] ?? '';
      });
      _refreshPermissions();
      ref.read(authStateProvider.notifier).checkCurrentUser();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ref.read(authStateProvider.notifier).checkCurrentUser();
  }

  void _refreshPermissions() {
    setState(() {
      _permissionsFuture = ref.read(nativeBridgeServiceProvider).checkAllPermissions();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: const Text('Pengaturan', style: JedaTypography.heading2),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        children: [
          _buildSectionHeader('Akun & Sinkronisasi Cloud'),
          Consumer(
            builder: (context, ref, child) {
              final authState = ref.watch(authStateProvider);
              return authState.when(
                data: (user) {
                  if (user != null) {
                    return JedaCard(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 50,
                                height: 50,
                                decoration: const BoxDecoration(
                                  color: JedaColors.primarySoft,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    user.name.isNotEmpty ? user.name.substring(0, 1).toUpperCase() : 'U',
                                    style: JedaTypography.heading3.copyWith(color: JedaColors.primaryDark),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(user.name, style: JedaTypography.labelBold),
                                    Text(
                                      '@${user.username} • ${user.email}',
                                      style: JedaTypography.caption,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        JedaBadge(
                                          label: '${user.totalPoints} Poin',
                                          variant: JedaBadgeVariant.neutral,
                                        ),
                                        JedaBadge(
                                          label: '${user.currentStreakDays} Hari Streak',
                                          variant: JedaBadgeVariant.success,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              TextButton.icon(
                                onPressed: () {
                                  ref.read(authStateProvider.notifier).refreshProfile();
                                },
                                icon: const Icon(Icons.refresh, size: 16, color: JedaColors.primary),
                                label: const Text('Sinkron Profil'),
                              ),
                              TextButton.icon(
                                onPressed: () async {
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.borderR16),
                                      title: const Text('Keluar Akun', style: JedaTypography.heading3),
                                      content: const Text(
                                        'Apakah Anda yakin ingin keluar? Pengaturan lokal Anda tetap aman di perangkat ini.',
                                        style: JedaTypography.body,
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx, false),
                                          child: const Text('Batal'),
                                        ),
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx, true),
                                          style: TextButton.styleFrom(foregroundColor: JedaColors.error),
                                          child: const Text('Keluar'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirm == true) {
                                    await ref.read(authStateProvider.notifier).logout();
                                  }
                                },
                                icon: const Icon(Icons.logout, size: 16, color: JedaColors.error),
                                label: const Text('Keluar Akun', style: TextStyle(color: JedaColors.error)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  } else {
                    return JedaCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Mode Mandiri (Offline)', style: JedaTypography.labelBold),
                          const SizedBox(height: 4),
                          const Text(
                            'Data disimpan lokal di perangkat. Masuk akun bila ingin berpartisipasi dalam tantangan komunitas dan papan peringkat.',
                            style: JedaTypography.caption,
                          ),
                          const SizedBox(height: 14),
                          JedaButton(
                            label: 'Masuk / Daftar Akun',
                            height: 44,
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(builder: (context) => const LoginScreen()),
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  }
                },
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16.0),
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: JedaColors.primary),
                  ),
                ),
                error: (e, _) => JedaCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Gagal Memuat Akun Cloud', style: JedaTypography.labelBold),
                      const SizedBox(height: 4),
                      Text(
                        e.toString().replaceFirst('Exception: ', ''),
                        style: JedaTypography.caption,
                      ),
                      const SizedBox(height: 12),
                      JedaButton(
                        label: 'Coba Lagi',
                        height: 40,
                        variant: JedaButtonVariant.secondary,
                        onPressed: () => ref.read(authStateProvider.notifier).checkCurrentUser(),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 12),
          JedaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SwitchListTile(
              title: const Text('Sinkronkan aturan ke akun', style: JedaTypography.labelBold),
              subtitle: const Text(
                'Nonaktif default. Jika dinyalakan saat login, hanya package_name & status kunci aktif yang dikirim ke server untuk profil komunitas (tanpa nama aplikasi atau jadwal detail).',
                style: JedaTypography.caption,
              ),
              value: _isCloudRuleSyncEnabled,
              activeThumbColor: JedaColors.primary,
              onChanged: (val) async {
                final storage = ref.read(storageServiceProvider);
                await storage.setCloudRuleSyncEnabled(val);
                if (mounted) {
                  setState(() => _isCloudRuleSyncEnabled = val);
                }
              },
            ),
          ),

          const SizedBox(height: 24),
          _buildSectionHeader('Status Izin Sistem'),

          JedaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: FutureBuilder<Map<String, bool>>(
              future: _permissionsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: JedaColors.primary),
                    ),
                  );
                }
                final permissions = snapshot.data ?? {};
                return Column(
                  children: [
                    _buildPermissionItem(
                      'Akses Data Penggunaan',
                      permissions['usage'] ?? false,
                      'usage',
                    ),
                    const Divider(),
                    _buildPermissionItem(
                      'Tampil di Atas Aplikasi Lain',
                      permissions['overlay'] ?? false,
                      'overlay',
                    ),
                    const Divider(),
                    _buildPermissionItem(
                      'Pengecualian Penghemat Baterai',
                      permissions['battery'] ?? false,
                      'battery',
                    ),
                    const Divider(),
                    _buildPermissionItem(
                      'Layanan Aksesibilitas (Deteksi App)',
                      permissions['accessibility'] ?? false,
                      'accessibility',
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          _buildSectionHeader('Ketahanan Latar Belakang'),
          JedaCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: FutureBuilder<Map<String, bool>>(
              future: _permissionsFuture,
              builder: (context, snapshot) {
                final perms = snapshot.data ?? {};
                final batteryOk = perms['battery'] ?? false;
                final precisionOk = perms['accessibility'] ?? false;
                final strictOem = VendorAutostartGuideCard.isStrictOem(_manufacturer);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      dense: true,
                      leading: Icon(
                        batteryOk ? Icons.check_circle_outlined : Icons.info_outline,
                        color: batteryOk ? JedaColors.success : JedaColors.warning,
                        size: 20,
                      ),
                      title: const Text('Baterai tanpa batasan (terdeteksi)', style: JedaTypography.body),
                      trailing: batteryOk
                          ? const JedaBadge(
                              label: 'Aktif',
                              variant: JedaBadgeVariant.success,
                            )
                          : TextButton(
                              onPressed: () async {
                                await ref.read(nativeBridgeServiceProvider).openSettingsFor('battery');
                                Future.delayed(const Duration(seconds: 1), _refreshPermissions);
                              },
                              child: const Text(
                                'Aktifkan',
                                style: TextStyle(color: JedaColors.warning, fontWeight: FontWeight.w600),
                              ),
                            ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      dense: true,
                      leading: Icon(
                        precisionOk ? Icons.check_circle_outlined : Icons.bolt_outlined,
                        color: precisionOk ? JedaColors.success : JedaColors.textSecondary,
                        size: 20,
                      ),
                      title: const Text('Mode Presisi / Accessibility (terdeteksi)', style: JedaTypography.body),
                      subtitle: Text(
                        strictOem
                            ? 'Disarankan (opsional) untuk perangkat ${_manufacturer.toUpperCase()}: tidak membaca isi layar atau teks—hanya menerima event pergantian jendela untuk paket terkunci. Manfaat: sistem otomatis membangunkan proses Jeda pasca-reboot.'
                            : 'Opsional: tidak membaca isi layar, hanya event pergantian jendela untuk paket terkunci; membantu sistem membangunkan proses pasca-reboot.',
                        style: JedaTypography.caption,
                      ),
                      trailing: precisionOk
                          ? const JedaBadge(
                              label: 'Aktif',
                              variant: JedaBadgeVariant.success,
                            )
                          : TextButton(
                              onPressed: () async {
                                final confirm = await _showOptInPermissionDialog(
                                  title: 'Aktifkan Mode Presisi (Opsional)?',
                                  why: 'Mempercepat deteksi pembukaan aplikasi terkunci dan membantu sistem membangunkan Jeda pasca-reboot.',
                                  whatWeDo: 'Hanya menerima event perpindahan nama paket untuk aplikasi yang kamu kunci.',
                                  whatWeDont: 'Tidak membaca isi layar, teks, chat, atau sandi (canRetrieveWindowContent = false).',
                                );
                                if (confirm != true) return;
                                await ref.read(nativeBridgeServiceProvider).openSettingsFor('accessibility');
                                Future.delayed(const Duration(seconds: 1), _refreshPermissions);
                              },
                              child: const Text(
                                'Aktifkan',
                                style: TextStyle(color: JedaColors.primary, fontWeight: FontWeight.w600),
                              ),
                            ),
                    ),
                    const Divider(height: 1),
                    CheckboxListTile(
                      dense: true,
                      value: _autostartConfirmed,
                      activeColor: JedaColors.primary,
                      title: const Text('Autostart / Mulai Otomatis sudah dicek (manual)', style: JedaTypography.body),
                      onChanged: (val) async {
                        final v = val ?? false;
                        await ref.read(storageServiceProvider).setAutostartConfirmed(v);
                        if (mounted) setState(() => _autostartConfirmed = v);
                      },
                    ),
                    const Divider(height: 1),
                    CheckboxListTile(
                      dense: true,
                      value: _recentsLockConfirmed,
                      activeColor: JedaColors.primary,
                      title: const Text('Jeda dikunci di Recent Apps (manual)', style: JedaTypography.body),
                      onChanged: (val) async {
                        final v = val ?? false;
                        await ref.read(storageServiceProvider).setRecentsLockConfirmed(v);
                        if (mounted) setState(() => _recentsLockConfirmed = v);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          VendorAutostartGuideCard(detectedManufacturer: _manufacturer),

          const SizedBox(height: 24),
          _buildSectionHeader('Akuntabilitas Sosial'),
          JedaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined, color: JedaColors.primaryDark),
              title: const Text('Orang Terpercaya', style: JedaTypography.labelBold),
              subtitle: const Text(
                'Atur Mode Komitmen, undangan orang terpercaya, dan permintaan persetujuan.',
                style: JedaTypography.caption,
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: JedaColors.textTertiary),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TrustedPersonScreen()),
                );
              },
            ),
          ),

          const SizedBox(height: 24),
          _buildSectionHeader('Mode Demo (Evaluasi)'),
          JedaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SwitchListTile(
              title: const Text('Mode Demo', style: JedaTypography.labelBold),
              subtitle: const Text(
                'Hanya dapat dinyalakan saat tidak ada kunci aktif. Kunci yang dibuat selama Mode Demo ditandai terpisah (durasi 2 menit, selalu bisa dibatalkan) dan tidak mempengaruhi kunci nyata.',
                style: JedaTypography.caption,
              ),
              value: _isDemoMode,
              activeThumbColor: JedaColors.primary,
              onChanged: (val) async {
                final storage = ref.read(storageServiceProvider);
                if (val && storage.hasActiveNonDemoLocks()) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Mode Demo hanya bisa dinyalakan saat tidak ada kunci aktif.',
                      ),
                    ),
                  );
                  return;
                }
                await storage.setDemoMode(val);
                await ref.read(nativeBridgeServiceProvider).setDemoMode(val);
                ref.read(demoModeProvider.notifier).state = val;
                if (context.mounted) {
                  setState(() => _isDemoMode = val);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        val
                            ? 'Mode Demo aktif. Banner MODE DEMO ditampilkan permanen.'
                            : 'Mode Demo dinonaktifkan. Kunci non-demo tetap aman.',
                      ),
                    ),
                  );
                }
              },
            ),
          ),

          const SizedBox(height: 24),
          _buildSectionHeader('Tentang Aplikasi'),
          const JedaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Jeda v1.0.0', style: JedaTypography.labelBold),
                SizedBox(height: 6),
                Text(
                  'Pemrosesan pembatasan berjalan 100% lokal pada perangkat. Jeda menghormati privasi penuh Anda tanpa pelacak latar belakang.',
                  style: JedaTypography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: JedaTypography.labelBold.copyWith(color: JedaColors.textSecondary),
      ),
    );
  }

  Widget _buildPermissionItem(String title, bool isGranted, String type) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Icon(
        isGranted ? Icons.check_circle_outlined : Icons.warning_amber_rounded,
        color: isGranted ? JedaColors.success : JedaColors.warning,
        size: 20,
      ),
      title: Text(title, style: JedaTypography.body),
      trailing: isGranted
          ? const JedaBadge(
              label: 'Aktif',
              variant: JedaBadgeVariant.success,
            )
          : TextButton(
              onPressed: () async {
                if (type == 'accessibility') {
                  final confirm = await _showOptInPermissionDialog(
                    title: 'Aktifkan Mode Presisi (Opsional)?',
                    why: 'Mempercepat deteksi pembukaan aplikasi terkunci dibanding metode default.',
                    whatWeDo: 'Hanya menerima event perpindahan nama paket untuk aplikasi yang kamu kunci.',
                    whatWeDont: 'Tidak membaca isi layar, teks, chat, atau sandi (canRetrieveWindowContent = false).',
                  );
                  if (confirm != true) return;
                }
                await ref.read(nativeBridgeServiceProvider).openSettingsFor(type);
                Future.delayed(const Duration(seconds: 1), _refreshPermissions);
              },
              child: const Text('Aktifkan', style: TextStyle(color: JedaColors.warning, fontWeight: FontWeight.w600)),
            ),
    );
  }

  Future<bool?> _showOptInPermissionDialog({
    required String title,
    required String why,
    required String whatWeDo,
    required String whatWeDont,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: JedaRadii.borderR16),
        title: Text(title, style: JedaTypography.heading3),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Kenapa dibutuhkan:\n$why', style: JedaTypography.body),
            const SizedBox(height: 10),
            Text('Yang Jeda lakukan:\n$whatWeDo', style: JedaTypography.body),
            const SizedBox(height: 10),
            Text('Yang Jeda TIDAK lakukan:\n$whatWeDont', style: JedaTypography.body),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti Saja'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: JedaColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
  }
}
