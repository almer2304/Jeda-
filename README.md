# Jeda (MindfulLock) 🌿
> **Teman sadar, bukan penjara digital.**  
> Aplikasi digital wellbeing & fokus berbasis Android yang dirancang dengan pendekatan mindful, non-punitif, dan tangguh secara offline.

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](https://android.com)
[![Architecture](https://img.shields.io/badge/Architecture-Clean%20%2B%20Riverpod-6C5CE7)](#arsitektur--state-management)
[![License](https://img.shields.io/badge/License-Proprietary-red)](#lisensi)

---

## 📖 Tentang Jeda

Sebagian besar aplikasi *app blocker* konvensional bertindak seperti sipir penjara: dingin, kaku, dan mudah diabaikan begitu rasa jenuh muncul. **Jeda** hadir dengan filosofi berbeda:

1. **Mindful Friction**: Memberikan ruang jeda sadar (napas, refleksi singkat) sebelum Anda membuka aplikasi adiktif, bukan sekadar memblokir secara agresif.
2. **Offline-First by Design**: Seluruh fungsi krusial (penguncian, batas waktu layar, jadwal, dan edukasi) berjalan 100% lokal di perangkat tanpa memerlukan koneksi internet.
3. **Komunitas Positif**: Papan peringkat ramah, tantangan fokus bersama teman, dan lencana pencapaian untuk merayakan kebiasaan digital yang sehat.
4. **Kunci Ketat (Friksi & Akuntabilitas)**: Menahan akses Pengaturan sistem selama sesi Detox Penuh aktif dan memberi peringatan lokal jika izin inti dicabut, tanpa menggunakan izin Administrator Perangkat.

---

## ✨ Fitur Utama

### 1. 🛡️ Penguncian & Detoks Aplikasi
* **Penguncian Terjadwal**: Jadwalkan penguncian otomatis (misal: Hari Kerja, Akhir Pekan, atau Jam Tidur).
* **Batas Kuota Harian**: Tentukan batas durasi harian per aplikasi (misal: Instagram maks. 30 menit/hari).
* **Mode Fokus Instan**: Kunci aplikasi pengalih perhatian seketika saat Anda butuh waktu untuk berkarya.
* **Emergency Ticket**: Fitur tiket darurat terbatas saat Anda benar-benar membutuhkan akses mendesak.

### 2. ⚡ Offline-First Architecture
* Database lokal berbasis **Hive** yang sangat cepat dan hemat memori.
* Aturan penguncian langsung dikirim ke layer Android Native (Accessibility Service & Overlay), sehingga proteksi aktif instan bahkan saat mode pesawat (*airplane mode*).
* UI Beranda, daftar aplikasi, dan artikel edukasi tetap dapat dibuka normal kapan saja tanpa internet.

### 3. 👥 Gamifikasi & Komunitas (Cloud Sync)
* **Peringkat Global & Teman**: Bandingkan konsistensi fokus (*streak*) dan poin mindful Anda.
* **Tantangan 1v1 & Publik**: Buat atau ikuti tantangan detoks digital bersama teman.
* **Lencana Kebiasaan**: Kumpulkan *badges* unik saat Anda mencapai milestone waktu bebas layar.
* **Validasi Offline Terpadu**: Memberikan notifikasi informatif yang ramah jika jaringan terputus pada tab komunitas.

### 4. 📚 Modul Edukasi & Mindfulness
* Artikel komprehensif seputar psikologi atensi, neurosains dopamin, dan manajemen stres digital.
* Latihan pernapasan interaktif (*Box Breathing*) di dalam aplikasi.

---

## 🏗️ Arsitektur & Teknologi

```
D:/Jeda/
├── android/                         # Layer Native Android (Kotlin/Java)
│   ├── app/src/main/kotlin/         # AppMonitorService, UsageStatsDetector, OverlayManager, StrictModeGuard
│   └── app/build.gradle             # Konfigurasi SDK & Build
├── lib/
│   ├── core/                        # Core Layer (Shared Across Features)
│   │   ├── models/                  # Hive Entities (LockEntry, QuotaEntry, BlockedDomain)
│   │   ├── providers/               # Global Riverpod State (Auth, Sync, Settings)
│   │   ├── services/                # Native Bridge, StorageService (Hive), ApiService (Dio)
│   │   ├── theme/                   # Jeda Design Tokens (Colors, Typography, Spacing, Radii)
│   │   └── widgets/                 # Atomic Reusable Widgets (Button, Card, Badge, BottomSheet)
│   ├── features/                    # Feature-Driven Modules
│   │   ├── dashboard/               # Beranda utama, Ringkasan Waktu, Statistik
│   │   ├── lock_manager/            # Tambah Kunci, Tambah Kuota, Pemilihan Aplikasi
│   │   ├── gamification/            # Peringkat, Teman, Tantangan, Lencana
│   │   ├── education/               # Artikel Edukasi & Latihan Napas
│   │   ├── settings/                # Preferensi, Profil, Izin, & Mode Demo
│   │   └── onboarding/              # Feature Walkthrough & Panduan Izin
│   └── main.dart                    # Entry Point & Global Fallback Handling
└── pubspec.yaml                     # Dependencies & Asset Registry
```

### Dependencies Utama

| Kategori | Paket | Fungsi |
|---|---|---|
| **State Management** | `flutter_riverpod: ^2.5.1` | Manajemen state reaktif & dependency injection |
| **Penyimpanan Lokal** | `hive_flutter: ^1.1.0` | Database NoSQL lokal berkecepatan tinggi |
| **Jaringan & API** | `dio: ^5.7.0` | HTTP Client dengan interceptor token JWT |
| **Keamanan** | `flutter_secure_storage: ^9.2.2` | Penyimpanan aman access/refresh token |
| **Autentikasi** | `google_sign_in: ^6.2.2` | OAuth Google Native |
| **Format & Waktu** | `intl: ^0.19.0` | Lokalisasi tanggal, jam, dan kalender |

---

## 🚀 Cara Instal dan Setup (Untuk Juri & Pengguna)

### 1. Instalasi Cepat via APK (GitHub Releases)
1. Unduh file APK rilis universal (`jeda.apk`, **53.4 MB** — mendukung `arm64-v8a`, `armeabi-v7a`, & `x86_64`):
   * **Tautan Unduh (GitHub Releases):** `https://github.com/almer2304/Jeda-/releases/latest/download/jeda.apk`
   * **Build Source Commit:** `891d685`
   * **SHA-256 (`jeda.apk`):** `8a87a3e4d9be3bac6836d534734d93c176d171f67d6eee2a2c73e796cd2381f3`
2. Pasang APK di perangkat Android 8.0+ (API 26+). *(Catatan migrasi: penguji yang memakai build lama dengan izin Administrator Perangkat aktif harus menonaktifkannya lewat Pengaturan Android terlebih dahulu sebelum memperbarui.)*
3. Buka **Jeda** dan ikuti **Wizard Izin Bertingkat**:
   * **Level 1 (Wajib, < 1 menit):** Aktifkan 3 izin inti (**Akses Penggunaan**, **Tampil di Atas Aplikasi Lain**, dan **Notifikasi**). Status tiap izin otomatis diperbarui begitu Anda kembali dari layar Pengaturan.
   * **Level 2 (Opsional):** Pengecualian Baterai & panduan Autostart per vendor (Xiaomi, Oppo/Realme, Vivo, Samsung, Transsion). Boleh dilewati.
   * **Level 3 (Opt-in per fitur):** Mode Presisi (Accessibility) **tidak** diminta di awal dan bersifat opsional sepenuhnya.

### 2. Mode Demo (Khusus Juri / Evaluasi)
Agar perangkat juri tidak pernah "terkunci" tanpa jalan keluar saat menguji aplikasi (tanpa tombol rahasia yang bisa membypass kunci nyata):
1. Buka tab **Pengaturan** > bagian **Mode Demo (Evaluasi)** > aktifkan sakelar **Mode Demo**.
2. **Aturan Keamanan Mode Demo:**
   * Hanya dapat dinyalakan saat **tidak ada kunci nyata yang aktif**.
   * Menampilkan banner permanen **`MODE DEMO`** di bagian atas aplikasi selama aktif.
   * Kunci yang dibuat saat Mode Demo ditandai terpisah: durasi kunci langsung **2 menit**, tanpa Kunci Ketat, dan **selalu dapat dibatalkan kapan saja**.
   * Mematikan Mode Demo **tidak mempengaruhi kunci non-demo**.

---

## 🔒 Transparansi Izin & Dokumentasi Audit

* Lihat [**`PERMISSIONS.md`**](./PERMISSIONS.md) untuk tabel lengkap setiap izin, level prioritas, perilaku jika ditolak, dan jaminan privasi offline.
* Lihat [**`AUDIT.md`**](./AUDIT.md) untuk laporan audit teknis kode, jaringan, dan arsitektur detektor.

---

## 🛠️ Memulai Pengembangan Lokal

### Prasyarat
1. **Flutter SDK** versi `>=3.2.0 <4.0.0`
2. **Android SDK** (API Level 21+) dengan **Android Studio** atau CLI Tools
3. **JDK 17** terkonfigurasi pada `JAVA_HOME`

### Langkah Instalasi

1. **Clone & Masuk ke Direktori**:
   ```bash
   cd D:/Jeda
   ```

2. **Unduh Dependensi**:
   ```bash
   flutter pub get
   ```

3. **Jalankan Code Generation (Hive & Model Adapters)**:
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```

4. **Jalankan Aplikasi (Mode Debug)**:
   ```bash
   flutter run
   ```

5. **Build APK Rilis (Produksi)**:
   ```bash
   flutter build apk --release
   ```
   *Output APK akan berada di:* `build/app/outputs/flutter-apk/app-release.apk`

---

## 🔒 Izin Sistem Android (Native Permissions)

Aplikasi Jeda memerlukan beberapa izin khusus Android untuk menjalankan proteksi tingkat tinggi:
* `BIND_ACCESSIBILITY_SERVICE`: Mendeteksi peluncuran aplikasi target secara real-time.
* `PACKAGE_USAGE_STATS`: Membaca agregat durasi layar per aplikasi.
* `SYSTEM_ALERT_WINDOW`: Menampilkan layar pengingat/jeda di atas aplikasi target.
* `POST_NOTIFICATIONS`: Mengirim pengingat kuota dan tantangan teman.

---

## 📄 Lisensi
Hak Cipta © 2026 Jeda App Team. Seluruh hak cipta dilindungi undang-undang.
