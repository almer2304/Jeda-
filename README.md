# Jeda (MindfulLock) 🌿
> **Teman sadar, bukan penjara digital.**  
> Aplikasi *digital wellbeing* & fokus berbasis Android yang dirancang dengan pendekatan *mindful friction*, akuntabilitas sosial, privasi offline-first, dan anti-manipulasi jam.

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](https://android.com)
[![Architecture](https://img.shields.io/badge/Architecture-Clean%20%2B%20Riverpod-6C5CE7)](#arsitektur--teknologi)
[![License](https://img.shields.io/badge/License-Proprietary-red)](#lisensi)

---

## 📖 Tentang Jeda

Sebagian besar aplikasi *app blocker* bertindak seperti sipir penjara: dingin, mudah diakali lewat ubah jam, atau terlalu agresif meminta izin sensitif. **Jeda** mengambil pendekatan berbeda:

1. **Mindful Friction (Bukan Hukuman):** Ruang jeda sadar (napas 10/30/60 detik & niat tertulis) sebelum membuka aplikasi yang dibatasi.
2. **Offline-First & Privasi Default:** Ketiga mode penguncian, kuota harian, riwayat niat (`unlock_attempts`), dan perhitungan streak (`daily_log`) berjalan **100% lokal** di perangkat. Tidak ada daftar aplikasi atau riwayat pemakaian yang dikirim ke server secara default.
3. **Aturan Asimetris & `ClockGuard`:** Memperketat kunci langsung berlaku; melonggarkan atau menghapus melewati gerbang kebijakan tunggal (`RulePolicy`) dengan waktu monotonik (`ClockGuard`) yang kebal ubah jam lokal.
4. **Akuntabilitas Sosial (Orang Terpercaya / Mode Komitmen):** Opsi menunjuk satu orang yang dipercaya (orang tua, wali, kakak, sahabat, atau guru BK) untuk menyetujui permintaan izin buka sementara maupun pelonggaran aturan.
5. **Kunci Ketat Tanpa Device Admin:** Tidak memakai `BIND_DEVICE_ADMIN` maupun VPN DNS pihak ketiga; proteksi bergantung pada `StrictModeGuard`, `TamperingGuard`, dan *Panel Ketahanan* berbasis API resmi Android.

---

## ✨ Fitur Utama

### 1. 🛡️ Tiga Mode Penguncian & Aturan Asimetris (T13)
* **Detoks Penuh:** Mengunci aplikasi untuk durasi tertentu dengan dukungan **Kunci Ketat**.
* **Jadwal Jam Multi-Interval:** Mengatur beberapa blok waktu per hari termasuk lintas tengah malam (mis. `22:00–02:00`).
* **Kuota Waktu Harian:** Membatasi total durasi pemakaian harian per grup aplikasi (dihitung monotonik via `SystemClock.elapsedRealtime()` saat layar menyala).
* **Aturan Asimetris (`RulePolicy` & `RuleChangeGate`):**
  * Memperketat aturan langsung berlaku.
  * Di **Mode Mandiri**, melonggarkan/menghapus memerlukan alasan tertulis (≥15 karakter, ≥3 kata), masa tunggu **24 jam** (pelonggaran kecil ≤50%) atau **72 jam** (pelonggaran besar >50% / hapus), konfirmasi eksplisit dalam 24 jam (*fail-closed*), dan *cooldown* 4 hari (masa tenggang 5 menit setelah baru dibuat).
  * **`ClockGuard`:** Menggunakan jam monotonik + `BOOT_COUNT` + sinkronisasi header HTTP `Date` untuk mencegah kecurangan ubah tanggal/jam perangkat.

### 2. 🌿 Tangga Izin Sementara & `UnlockRequestActivity` Terisolasi (T14)
* **Mode Mandiri:** Maksimal **3 izin sementara/hari × 10 menit** (tanpa perpanjangan) di seluruh aplikasi, berlaku untuk Jadwal, Kuota Harian, dan Detoks Penuh (non-tantangan). Jeda napas bertingkat **10 / 30 / 60 detik** (3 detik di Mode Demo), jarak minimum 10 menit, dan niat tertulis lokal di SQLite (`unlock_attempts`).
* **Isolasi Layar (`UnlockRequestActivity`):** Layar permintaan izin berjalan di `FlutterActivity` terpisah (`excludeFromRecents`), tombol *Back* selalu kembali ke Beranda HP (tidak ada jalur pintas ke Dashboard/Edit). Saat izin 10 menit habis, overlay mengingatkan: *"Kamu bilang: [niat]. Waktunya selesai."*
* **Pengecualian Darurat:** Aplikasi Telepon/Dialer dan Jeda dikecualikan otomatis dari daftar penguncian.
* **Riwayat Izin di Detail Aturan:** Detail penguncian & kuota menampilkan pemakaian izin hari ini (`X / 3`) beserta riwayat niat dan jamnya.

### 3. 🔥 Streak Lokal Berbasis Hari Bersih (Streak Tahap 2)
* Sumber kebenaran tunggal berada di SQLite lokal (`daily_log`) berdasarkan tanggal lokal `ClockGuard` (bukan UTC server).
* **Hari bersih** = memiliki ≥1 aturan aktif **dan** memakai `≤ 2` izin di hari tersebut; izin ke-3 memutus streak hari itu.
* **Idempoten & Tahan Offline:** Hari-hari saat pengguna patuh tanpa membuka UI aplikasi tetap dihitung otomatis (*backfill*), lalu snapshot disinkronkan ke backend (`POST /api/users/me/sync-streak`) saat online untuk leaderboard & lencana.

### 4. 🤝 Orang Terpercaya & Mode Komitmen (T15)
* **Pairing Saling Follow:** Pemilik dapat mengundang 1 pengguna Jeda yang sudah saling follow sebagai **Orang Terpercaya** (undangan berlaku 7 hari; penghentian hubungan memerlukan masa tunggu **72 jam** dan dapat dibatalkan oleh pemohon).
* **Mode Komitmen Aktif:**
  * **Masa tenggang edit/hapus = 0 menit.** Semua pelonggaran/hapus (`loosen_rule`) langsung meminta persetujuan orang terpercaya (menggantikan masa tunggu 24/72 jam Mandiri).
  * **Semua permintaan izin sementara (`temp_pass` 10 menit)** sejak percobaan ke-1 (termasuk Detoks Penuh non-tantangan) langsung meminta persetujuan orang terpercaya (maks 5 permintaan/hari).
  * **Fail-Closed:** Jika offline, ditolak, kedaluwarsa (15 menit), atau gagal *consume*, kunci tetap berlaku; cache Mode Komitmen tidak turun ke Mandiri sampai server memastikan.
* **Privasi & Notifikasi Netral:** Orang terpercaya hanya melihat nama pemohon, nama aplikasi (`app_label`), durasi/ringkasan perubahan, dan alasan — **tidak** melihat riwayat pemakaian, daftar aplikasi terkunci, maupun jadwal lengkap. Push FCM & notifikasi memakai teks netral (fallback polling 3 detik + notifikasi dalam aplikasi).
* **Ikon Status Ringkas di AppBar:** Ikon Mode (Mandiri/Komitmen) & ikon Status Permintaan aktif tampil di kanan judul **Jeda** lengkap dengan *spotlight* panah sekali tampil dan lembar penjelasan singkat saat diketuk.
* **Batasan Jujur:** Fitur Orang Terpercaya bertujuan menambah **friksi dan akuntabilitas sosial, bukan keamanan mutlak**. Jeda tidak memverifikasi identitas fisik akun orang terpercaya.

### 5. 👥 Komunitas, Edukasi, & Ketahanan Latar Belakang
* Papan peringkat, tantangan 1v1/global (kunci tantangan tidak dapat dilonggarkan atau diberi izin buka sementara), lencana kebiasaan, artikel edukasi, dan latihan napas (*Box Breathing*).
* **Panel Ketahanan (Pengaturan):** Deteksi status optimasi baterai, sakelar opsional **Mode Presisi** (*Accessibility* tanpa membaca isi layar), panduan resmi per merek HP, serta deteksi *downtime* (`ResilienceTracker`).

---

## 🏗️ Arsitektur & Teknologi

```
D:/Jeda/
├── android/app/src/main/kotlin/com/mindfullock/app/
│   ├── AppMonitorService.kt          # Foreground service, quota tracking, watchdog
│   ├── BlockRulesManager.kt          # Evaluasi aturan, kuota, & TemporaryPass
│   ├── ClockGuard.kt                 # Waktu monotonik anti-curang jam + HTTP Date sync
│   ├── OverlayManager.kt             # Overlay blokir terpadu & pengingat niat habis
│   ├── ResilienceTracker.kt          # Pelacakan uptime/downtime service (5 mnt)
│   ├── StrictModeGuard.kt            # Kunci Ketat selama Detox Penuh aktif
│   ├── TemporaryPassManager.kt       # Izin sementara 10 menit berbasis ClockGuard
│   └── UnlockRequestActivity.kt      # Activity terisolasi untuk permintaan izin
├── lib/
│   ├── core/
│   │   ├── models/                   # LockEntry, QuotaEntry, PendingChange, TrustedModels
│   │   ├── policy/                   # PolicyConstants, RulePolicy, RuleChangeGate,
│   │   │                             # FrictionLadder, IntentValidator, StreakEngine, TrustedModeResolver
│   │   ├── services/                 # StorageService (Hive), UnlockAttemptsDb (SQLite v2),
│   │   │                             # StreakService, ApiService (Dio), FcmService, NativeBridgeService
│   │   └── widgets/                  # Design system + SpotlightCoachMark
│   └── features/
│       ├── dashboard/                # Beranda, detail modal + riwayat izin, AppBar status icons
│       ├── lock_manager/             # AddLock, AddQuota, UnlockRequestScreen
│       ├── trusted/                  # TrustedPersonScreen, IncomingRequestsScreen, RequestStatusScreen
│       ├── gamification/             # Leaderboard, tantangan, lencana
│       ├── education/                # Artikel & latihan napas
│       ├── settings/                 # Pengaturan, Panel Ketahanan, Mode Demo
│       └── onboarding/               # Walkthrough & Wizard Izin Bertingkat
├── test/                             # 71 Dart unit & widget tests
└── docs/                             # FIELD_TEST.md, QUERIES.md, MANUAL_TEST_S0/T13/T14/T15.md
```

### Dependencies Utama

| Kategori | Paket | Fungsi |
|---|---|---|
| **State Management** | `flutter_riverpod` | Manajemen state reaktif & dependency injection |
| **Penyimpanan Lokal** | `hive_flutter`, `sqflite`, `shared_preferences` | Aturan kunci (Hive), log izin & streak `daily_log` (SQLite v2), & state ringan |
| **Jaringan & Keamanan** | `dio`, `flutter_secure_storage`, `google_sign_in` | HTTP client + HTTP `Date` sync, penyimpanan token JWT, OAuth Google |
| **Notifikasi Push** | `firebase_messaging`, `firebase_core` | Push netral FCM untuk membangunkan HP Orang Terpercaya (dengan fallback polling) |
| **Utilitas** | `intl`, `uuid`, `path` | Format tanggal/waktu, ID unik & `idempotency_key`, path SQLite |

---

## 🚀 Cara Instal, Uji, & Mode Demo

### 1. Instalasi APK (GitHub Releases)
1. Unduh APK rilis universal (`jeda.apk`, mendukung `arm64-v8a`, `armeabi-v7a`, `x86_64`):
   * **Tautan:** `https://github.com/almer2304/Jeda-/releases/latest/download/jeda.apk`
   * **Build Source Commit (rilis terakhir):** `891d685` *(SHA-256: `8a87a3e4d9be3bac6836d534734d93c176d171f67d6eee2a2c73e796cd2381f3`)*
2. Pasang di Android 8.0+ (API 26+). *(Catatan migrasi: jika sebelumnya memasang build lama dengan izin Administrator Perangkat aktif, nonaktifkan dulu di Pengaturan Android sebelum memperbarui.)*
3. Ikuti **Wizard Izin Bertingkat**:
   * **Level 1 (Wajib):** Akses Penggunaan, Tampil di Atas Aplikasi Lain, dan Notifikasi.
   * **Level 2 (Opsional):** Pengecualian Baterai & panduan Autostart per vendor.
   * **Level 3 (Opt-in):** Mode Presisi (*Accessibility*, tidak membaca isi layar).

### 2. Mode Demo (Khusus Evaluasi)
* Aktifkan di **Pengaturan > Mode Demo** (hanya dapat dinyalakan saat tidak ada kunci nyata yang aktif).
* Menampilkan banner permanen **`MODE DEMO`**, memperpendek jeda napas menjadi **3 detik** dan masa tunggu pelonggaran menjadi **1–2 menit**, serta selalu mengizinkan penghapusan kunci demo tanpa mempengaruhi kunci nyata maupun Mode Komitmen.

---

## 🛠️ Pengembangan & Pengujian Lokal

```powershell
cd D:\Jeda
flutter pub get
flutter analyze
flutter test
cd android; .\gradlew.bat :app:testDebugUnitTest --no-daemon
```

Panduan uji perangkat fisik tersedia di:
* [PERMISSIONS.md](./PERMISSIONS.md) — transparansi izin termasuk hasil audit *merged manifest* FCM
* [AUDIT.md](./AUDIT.md) — ringkasan audit keamanan, privasi, dan keterbatasan yang diketahui
* [STREAK_AUDIT.md](./STREAK_AUDIT.md) — audit sistem streak sebelum redesain
* [docs/MANUAL_TEST_T13.md](./docs/MANUAL_TEST_T13.md), [docs/MANUAL_TEST_T14.md](./docs/MANUAL_TEST_T14.md), [docs/MANUAL_TEST_T15.md](./docs/MANUAL_TEST_T15.md), & [docs/FIELD_TEST.md](./docs/FIELD_TEST.md)

---

## 📄 Lisensi
Hak Cipta © 2026 Jeda App Team. Seluruh hak cipta dilindungi undang-undang.
