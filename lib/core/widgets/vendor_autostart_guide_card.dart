import 'package:flutter/material.dart';

/// Collapsible vendor-specific autostart and background-stability help card
/// for Level 2 onboarding and Settings.
class VendorAutostartGuideCard extends StatelessWidget {
  final String? detectedManufacturer;

  const VendorAutostartGuideCard({super.key, this.detectedManufacturer});

  static bool isStrictOem(String? manufacturer) {
    final m = (manufacturer ?? '').toLowerCase();
    return m.contains('itel') ||
        m.contains('infinix') ||
        m.contains('tecno') ||
        m.contains('transsion') ||
        m.contains('xiaomi') ||
        m.contains('redmi') ||
        m.contains('poco') ||
        m.contains('oppo') ||
        m.contains('realme') ||
        m.contains('vivo') ||
        m.contains('iqoo');
  }

  static bool _matchesVendor(String vendorName, String? manufacturer) {
    final m = (manufacturer ?? '').toLowerCase();
    if (m.isEmpty) return false;
    final lower = vendorName.toLowerCase();
    if (m.contains('itel') || m.contains('infinix') || m.contains('tecno') || m.contains('transsion')) {
      return lower.contains('transsion');
    }
    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return lower.contains('xiaomi');
    }
    if (m.contains('oppo') || m.contains('realme')) return lower.contains('oppo');
    if (m.contains('vivo') || m.contains('iqoo')) return lower.contains('vivo');
    if (m.contains('samsung')) return lower.contains('samsung');
    return false;
  }

  static const List<Map<String, String>> _vendors = [
    {
      'name': 'Xiaomi / Redmi / Poco (MIUI & HyperOS)',
      'steps':
          '1. Buka Info Aplikasi Jeda > aktifkan "Mulai otomatis di latar belakang" (Autostart).\n'
          '2. Pilih "Penghemat baterai" > ubah ke "Tidak ada pembatasan" (No restrictions).',
    },
    {
      'name': 'Oppo / Realme (ColorOS / Realme UI)',
      'steps':
          '1. Buka Info Aplikasi Jeda > Penggunaan baterai.\n'
          '2. Aktifkan "Izinkan aktivitas latar belakang" dan "Izinkan peluncuran otomatis" (Auto-launch).',
    },
    {
      'name': 'Vivo / iQOO (FuntouchOS)',
      'steps':
          '1. Buka Pengaturan > Baterai > Konsumsi daya latar belakang.\n'
          '2. Cari Jeda > aktifkan "Izinkan penggunaan daya latar belakang tinggi" dan Autostart di iManager.',
    },
    {
      'name': 'Samsung (One UI)',
      'steps':
          '1. Buka Info Aplikasi Jeda > Baterai > pilih "Tidak dibatasi" (Unrestricted).\n'
          '2. Di Perawatan Perangkat > Baterai > Batas penggunaan latar belakang, masukkan Jeda ke "Aplikasi yang tidak pernah tidur".',
    },
    {
      'name': 'Transsion: Infinix / Tecno / itel (XOS / HiOS / itelOS)',
      'steps':
          '1. Buka Phone Master / Pengaturan > Pengelolaan Aplikasi > Manajemen Mulai Otomatis (Auto-start).\n'
          '2. Aktifkan Jeda, lalu pada Pengaturan Baterai ubah Jeda menjadi "Tidak Dibatasi" agar Griffin Smart Manager tidak mematikan layanan.',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          leading: const Icon(Icons.phone_android_rounded, color: Color(0xFF4A6B3D)),
          title: const Text(
            'Panduan Autostart per Merek HP',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Color(0xFF2D2D2D),
            ),
          ),
          subtitle: Text(
            'Xiaomi, Oppo/Realme, Vivo, Samsung, Infinix/Tecno/itel',
            style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
          ),
          children: _vendors.map((v) {
            final isDetected = _matchesVendor(v['name']!, detectedManufacturer);
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDetected ? const Color(0xFFE7F0E2) : const Color(0xFFF5F0E8),
                  borderRadius: BorderRadius.circular(12),
                  border: isDetected ? Border.all(color: const Color(0xFF4A6B3D), width: 1.2) : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDetected ? '${v['name']!} (Perangkatmu)' : v['name']!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2D2D2D),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      v['steps']!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey[800],
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
