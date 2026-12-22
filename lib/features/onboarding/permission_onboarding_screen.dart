import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/native_bridge_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/widgets/vendor_autostart_guide_card.dart';
import '../dashboard/dashboard_screen.dart';

/// Tiered permission onboarding wizard (Level 1 Required, Level 2 Stability Optional,
/// Level 3 Opt-in per Feature). Automatically refreshes status on app resume.
class PermissionOnboardingScreen extends ConsumerStatefulWidget {
  const PermissionOnboardingScreen({super.key});

  @override
  ConsumerState<PermissionOnboardingScreen> createState() =>
      _PermissionOnboardingScreenState();
}

class _PermissionOnboardingScreenState
    extends ConsumerState<PermissionOnboardingScreen>
    with WidgetsBindingObserver {
  Map<String, bool> _permissions = {
    'usage': false,
    'overlay': false,
    'notification': false,
    'battery': false,
  };
  Timer? _pollingTimer;
  bool _isChecking = false;

  bool get _isLevel1Complete =>
      (_permissions['usage'] ?? false) &&
      (_permissions['overlay'] ?? false) &&
      (_permissions['notification'] ?? false);

  int get _level1GrantedCount =>
      ((_permissions['usage'] ?? false) ? 1 : 0) +
      ((_permissions['overlay'] ?? false) ? 1 : 0) +
      ((_permissions['notification'] ?? false) ? 1 : 0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
    _pollingTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _refreshPermissions(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissions();
    }
  }

  Future<void> _refreshPermissions() async {
    if (_isChecking || !mounted) return;
    _isChecking = true;
    try {
      final perms =
          await ref.read(nativeBridgeServiceProvider).checkAllPermissions();
      if (mounted) {
        setState(() {
          _permissions = perms;
        });
      }
    } finally {
      _isChecking = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    super.dispose();
  }

  Future<void> _openWithListGuidance(String type, String label) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Aktifkan $label', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: const Text(
          "Cari 'Jeda' di daftar, lalu aktifkan.\n\nSetelah aktif, tekan tombol Kembali untuk melanjutkan.",
          style: TextStyle(fontSize: 14, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4A6B3D),
              foregroundColor: Colors.white,
            ),
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
    if (proceed == true) {
      await ref.read(nativeBridgeServiceProvider).openSettingsFor(type);
    }
  }

  Future<void> _finishOnboarding() async {
    _pollingTimer?.cancel();
    final storage = ref.read(storageServiceProvider);
    await storage.setOnboardingDone(true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const DashboardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F0E8),
      body: SafeArea(
        child: Column(
          children: [
            // Header & Level 1 Progress
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Persiapan Izin Jeda',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2D2D2D),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _isLevel1Complete
                              ? const Color(0xFF87A878).withValues(alpha: 0.2)
                              : Colors.orange.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Wajib: $_level1GrantedCount / 3',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _isLevel1Complete
                                ? const Color(0xFF4A6B3D)
                                : Colors.orange[800],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Cukup aktifkan 3 izin inti (Level 1) untuk mulai mengunci aplikasi. Izin lanjutan bersifat opsional.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[700],
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _level1GrantedCount / 3.0,
                      backgroundColor: Colors.grey[300],
                      valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF87A878)),
                      minHeight: 6,
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Tiered List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  _buildLevelHeader(
                    badge: 'LEVEL 1 • WAJIB',
                    title: 'Izin Inti Penguncian',
                    badgeColor: const Color(0xFF4A6B3D),
                  ),
                  const SizedBox(height: 10),
                  _buildPermissionCard(
                    icon: Icons.bar_chart_rounded,
                    title: 'Akses Penggunaan',
                    isGranted: _permissions['usage'] ?? false,
                    why: 'Mengetahui aplikasi mana yang sedang dibuka dan berapa lama.',
                    whatWeDo: 'Memproses deteksi dan kuota harian secara lokal di HP-mu.',
                    whatWeDont: 'Tidak mengirim riwayat pemakaian atau daftar semua aplikasimu ke server.',
                    hint: "Cari 'Jeda' di daftar, lalu aktifkan.",
                    onAction: () => _openWithListGuidance('usage', 'Akses Penggunaan'),
                  ),
                  const SizedBox(height: 12),
                  _buildPermissionCard(
                    icon: Icons.layers_outlined,
                    title: 'Tampil di Atas Aplikasi Lain',
                    isGranted: _permissions['overlay'] ?? false,
                    why: 'Memunculkan layar jeda bernapas di atas aplikasi terkunci.',
                    whatWeDo: 'Menampilkan layar jeda saat aplikasi yang kamu pilih dibuka.',
                    whatWeDont: 'Tidak membaca isi layar, teks, atau sandi aplikasi lain.',
                    hint: "Cari 'Jeda' di daftar, lalu aktifkan.",
                    onAction: () => _openWithListGuidance('overlay', 'Tampil di Atas Aplikasi Lain'),
                  ),
                  const SizedBox(height: 12),
                  _buildPermissionCard(
                    icon: Icons.notifications_active_outlined,
                    title: 'Notifikasi',
                    isGranted: _permissions['notification'] ?? false,
                    why: 'Menjaga layanan pemantau tetap berjalan dan memberi peringatan jika izin dicabut.',
                    whatWeDo: 'Menampilkan notifikasi status fokus lokal yang senyap.',
                    whatWeDont: 'Tidak mengirim iklan atau notifikasi promosi.',
                    onAction: () => ref
                        .read(nativeBridgeServiceProvider)
                        .openSettingsFor('notification'),
                  ),

                  const SizedBox(height: 22),
                  _buildLevelHeader(
                    badge: 'LEVEL 2 • DISARANKAN (BOLEH DILEWATI)',
                    title: 'Stabilitas Latar Belakang',
                    badgeColor: const Color(0xFF8C6D1F),
                  ),
                  const SizedBox(height: 10),
                  _buildPermissionCard(
                    icon: Icons.battery_charging_full_rounded,
                    title: 'Pengecualian Baterai',
                    isGranted: _permissions['battery'] ?? false,
                    isOptional: true,
                    why: 'Mencegah sistem Android mematikan pemantau Jeda secara otomatis di latar belakang.',
                    whatWeDo: 'Menjalankan pemantauan hemat daya hanya saat layar menyala.',
                    whatWeDont: 'Tidak menahan wake lock terus-menerus saat layar mati.',
                    onAction: () => ref
                        .read(nativeBridgeServiceProvider)
                        .openSettingsFor('battery'),
                  ),
                  const SizedBox(height: 12),
                  const VendorAutostartGuideCard(),

                  const SizedBox(height: 22),
                  _buildLevelHeader(
                    badge: 'LEVEL 3 • OPSIONAL PER FITUR',
                    title: 'Izin Lanjutan (Diminta Saat Dibutuhkan)',
                    badgeColor: Colors.grey[700]!,
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Aplikasi tetap berfungsi penuh tanpa izin di bawah ini. Kamu dapat mengaktifkannya nanti sesuai kebutuhan di Pengaturan:',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.grey[800],
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildOptInBullet('Mode Presisi (Accessibility)',
                            'Deteksi lebih cepat tanpa membaca isi layar/teks.'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Continue Bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F0E8),
                border: Border(
                  top: BorderSide(color: Colors.grey[300]!),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isLevel1Complete ? _finishOnboarding : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A6B3D),
                    disabledBackgroundColor: Colors.grey[350],
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _isLevel1Complete
                        ? 'Selesai & Mulai Gunakan Jeda'
                        : 'Aktifkan 3 Izin Level 1 untuk Melanjutkan',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLevelHeader({
    required String badge,
    required String title,
    required Color badgeColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          badge,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: badgeColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF2D2D2D),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionCard({
    required IconData icon,
    required String title,
    required bool isGranted,
    required String why,
    required String whatWeDo,
    required String whatWeDont,
    required VoidCallback onAction,
    String? hint,
    bool isOptional = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isGranted
              ? const Color(0xFF87A878).withValues(alpha: 0.6)
              : Colors.grey[300]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isGranted
                      ? const Color(0xFF87A878).withValues(alpha: 0.15)
                      : const Color(0xFFF5F0E8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isGranted ? Icons.check_circle_rounded : icon,
                  color: isGranted
                      ? const Color(0xFF4A6B3D)
                      : const Color(0xFF5A5F56),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF2D2D2D),
                  ),
                ),
              ),
              if (isGranted)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF87A878).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Aktif',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4A6B3D),
                    ),
                  ),
                )
              else
                ElevatedButton(
                  onPressed: onAction,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isOptional
                        ? const Color(0xFFF5F0E8)
                        : const Color(0xFF87A878),
                    foregroundColor:
                        isOptional ? const Color(0xFF4A6B3D) : Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Aktifkan',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInfoLine('Kenapa dibutuhkan', why),
          const SizedBox(height: 4),
          _buildInfoLine('Yang Jeda lakukan', whatWeDo),
          const SizedBox(height: 4),
          _buildInfoLine('Yang Jeda TIDAK lakukan', whatWeDont),
          if (!isGranted && hint != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F0E8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '💡 $hint',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.grey[800],
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoLine(String label, String text) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: 12,
          color: Colors.grey[700],
          height: 1.4,
        ),
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFF2D2D2D),
            ),
          ),
          TextSpan(text: text),
        ],
      ),
    );
  }

  Widget _buildOptInBullet(String name, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('• ',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: Color(0xFF4A6B3D))),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                  fontSize: 12, color: Colors.grey[700], height: 1.35),
              children: [
                TextSpan(
                  text: '$name — ',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: Color(0xFF2D2D2D)),
                ),
                TextSpan(text: desc),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
