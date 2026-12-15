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

1. **Mindful Friction (Bukan Hukuman):** Ruang jeda sadar (napas 10/30/60 detik & niat tertulis) sebelum membuka aplikasi yang dibatasi, ditambah **Pengingat Jeda 20 Menit** saat memakai aplikasi di waktu luang.
2. **Offline-First & Langsung ke Beranda:** Pengguna baru langsung diarahkan ke **Beranda** tanpa dipaksa login. Ketiga mode penguncian, kuota harian, riwayat niat (`unlock_attempts`), dan perhitungan streak (`daily_log`) berjalan **100% lokal** di perangkat. Akun hanya diminta saat membuka fitur sosial (Inbox, Komunitas, Tantangan, atau Orang Terpercaya).
3. **Aturan Asimetris & `ClockGuard`:** Memperketat kunci langsung berlaku; melonggarkan atau menghapus melewati gerbang kebijakan tunggal (`RulePolicy`) dengan waktu monotonik (`ClockGuard`) yang kebal ubah jam lokal.
4. **Akuntabilitas Sosial (Orang Terpercaya / Mode Komitmen):** Opsi menunjuk satu orang yang dipercaya (orang tua, wali, kakak, sahabat, atau guru BK) untuk menyetujui permintaan izin buka sementara maupun pelonggaran aturan, dilengkapi deteksi uninstall/offline lewat **Heartbeat + Silent FCM Probe**.
5. **Kunci Ketat Tanpa Device Admin:** Tidak memakai `BIND_DEVICE_ADMIN` maupun VPN DNS pihak ketiga; proteksi bergantung pada `StrictModeGuard`, `TamperingGuard`, dan *Panel Ketahanan* berbasis API resmi Android.

---

## ✨ Fitur Utama

### 1. 🛡️ Tiga Mode Penguncian, Pengingat 20 Menit, & Aturan Asimetris (T13)
* **Detoks Penuh:** Mengunci aplikasi untuk durasi tertentu dengan dukungan **Kunci Ketat**.
* **Jadwal Jam Multi-Interval:** Mengatur beberapa blok waktu per hari termasuk lintas tengah malam (mis. `22:00–02:00`) dengan pemilih jam *wheel drum* (`ScheduleTimeWheelPicker`).
* **Kuota Waktu Harian:** Membatasi total durasi pemakaian harian per grup aplikasi (dihitung monotonik via `SystemClock.elapsedRealtime()` saat layar menyala).
* **Pengingat Jeda 20 Menit (Waktu Luang):** Khusus aplikasi di **Jadwal Harian** (di luar jam kunci) dan **Kuota Harian** (selama kuota tersisa), `SessionReminderTracker` menampilkan overlay peringatan lembut tiap **20 menit** (30 detik di Mode Demo) dengan tombol *Tutup Aplikasi* / *Lanjut Pakai*. Hitungan hanya reset bila berhenti memakai aplikasi ≥ **5 menit** (10 detik di Mode Demo). Default **AKTIF** dan dapat diatur di Pengaturan.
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

### 4. 🤝 Orang Terpercaya, Mode Komitmen, Inbox, & Heartbeat (T15a–d)
* **Pairing Saling Follow:** Pemilik dapat mengundang 1 pengguna Jeda yang sudah saling follow sebagai **Orang Terpercaya** (undangan berlaku 7 hari; penghentian hubungan memerlukan masa tunggu **72 jam** dan dapat dibatalkan oleh pemohon).
* **Mode Komitmen Aktif:**
  * **Masa tenggang edit/hapus = 0 menit.** Semua pelonggaran/hapus (`loosen_rule`) langsung meminta persetujuan orang terpercaya (menggantikan masa tunggu 24/72 jam Mandiri).
  * **Semua permintaan izin sementara (`temp_pass` 10 menit)** sejak percobaan ke-1 (termasuk Detoks Penuh non-tantangan) langsung meminta persetujuan orang terpercaya (maks 5 permintaan/hari).
  * **Fail-Closed:** Jika offline, ditolak, kedaluwarsa (15 menit), atau gagal *consume*, kunci tetap berlaku; cache Mode Komitmen tidak turun ke Mandiri sampai server memastikan.
* **Inbox 3 Tab & Notifikasi In-App Instan:** Tab **Inbox** (*Masuk*, *Izin Saya*, *Notifikasi*) menampilkan seluruh permintaan, undangan, dan pemberitahuan. Push FCM menggunakan teks netral + `InAppNotificationBanner` yang otomatis hilang setelah 4 detik (kebal terhadap bug `SnackBar` saat Aksesibilitas aktif).
* **Badge Status di AppBar Beranda:** Menampilkan ikon Mode (Mandiri/Komitmen) bagi pemohon, **badge khusus Orang Terpercaya** (menyebutkan nama pemilik yang dijaga) bagi pengawas, serta ikon Status Permintaan aktif — dilengkapi *SpotlightCoachMark* berbasis `showGeneralDialog` yang selalu responsif.
* **Deteksi Uninstall / Offline (`HeartbeatJobService` — T15d):** Saat Mode Komitmen aktif, `JobScheduler` native mengirim sinyal heartbeat terautentikasi (`device_secret` terhash SHA-256) tiap 4 jam tanpa dependency tambahan. Jika perangkat diam > 8 jam, backend mengirim **Silent FCM Probe** untuk membedakan uninstall (`device_uninstalled`) vs offline (`device_offline`) dan mengirim notifikasi netral ke Orang Terpercaya.
* **Batasan Jujur:** Fitur Orang Terpercaya bertujuan menambah **friksi dan akuntabilitas sosial, bukan keamanan mutlak**. Jeda tidak memverifikasi identitas fisik akun orang terpercaya, dan uninstall saat *offline* baru terdeteksi setelah perangkat kembali terhubung ke internet.

### 5. 👥 Komunitas, Edukasi, & Ketahanan Latar Belakang
* Papan peringkat, tantangan 1v1/global (kunci tantangan tidak dapat dilonggarkan atau diberi izin buka sementara), lencana kebiasaan, artikel edukasi, dan latihan napas (*Box Breathing*).
* **Panel Ketahanan (Pengaturan):** Deteksi status optimasi baterai, sakelar opsional **Mode Presisi** (*Accessibility* tanpa membaca isi layar), panduan resmi per merek HP, serta deteksi *downtime* (`ResilienceTracker`).

---

## 🏗️ Arsitektur & Teknologi

```
D:/Jeda/
├── android/app/src/main/kotlin/com/mindfullock/app/
│   ├── AppMonitorService.kt          # Foreground service, quota & session reminder loop, watchdog
│   ├── BlockRulesManager.kt          # Evaluasi aturan, kuota, eligibility reminder, & TemporaryPass
│   ├── ClockGuard.kt                 # Waktu monotonik anti-curang jam + HTTP Date sync
│   ├── HeartbeatJobService.kt        # JobScheduler periodik 4 jam (Mode Komitmen, T15d)
│   ├── OverlayManager.kt             # Overlay blokir terpadu & overlay Pengingat Jeda 20 Menit
│   ├── ResilienceTracker.kt          # Pelacakan uptime/downtime service (5 mnt)
│   ├── SessionReminderTracker.kt     # Pelacak sesi 20 mnt / reset istirahat 5 mnt (30 dtk / 10 dtk Demo)
│   ├── StrictModeGuard.kt            # Kunci Ketat selama Detox Penuh aktif
│   ├── TemporaryPassManager.kt       # Izin sementara 10 menit berbasis ClockGuard
│   └── UnlockRequestActivity.kt      # Activity terisolasi untuk permintaan izin
├── android/app/src/test/kotlin/      # 30 Android Kotlin JUnit tests
├── lib/
│   ├── core/
│   │   ├── models/                   # LockEntry, QuotaEntry, PendingChange, TrustedModels
│   │   ├── policy/                   # PolicyConstants, RulePolicy, RuleChangeGate,
│   │   │                             # FrictionLadder, IntentValidator, StreakEngine, TrustedModeResolver
│   │   ├── providers/                # AuthProvider, InboxProvider
│   │   ├── services/                 # StorageService (Hive), UnlockAttemptsDb (SQLite v2),
│   │   │                             # StreakService, ApiService (Dio), FcmService, NativeBridgeService
│   │   └── widgets/                  # Design system, SpotlightCoachMark, InAppNotificationBanner,
│   │                                 # ScheduleTimeWheelPicker
│   └── features/
│       ├── dashboard/                # Beranda, detail modal + riwayat izin, AppBar Mode & Guardian badges
│       ├── inbox/                    # InboxScreen (Masuk, Izin Saya, Notifikasi)
│       ├── lock_manager/             # AddLock, AddQuota, UnlockRequestScreen
│       ├── trusted/                  # TrustedPersonScreen, IncomingRequestsScreen, RequestStatusScreen
│       ├── gamification/             # Leaderboard, tantangan, lencana (dengan prompt login)
│       ├── education/                # Artikel & latihan napas
│       └── settings/                 # Pengaturan, Pengingat 20 Mnt, Panel Ketahanan, Mode Demo 2-Akun
├── test/                             # 71 Dart unit & widget tests
└── Jeda_Pitch_Deck.pdf               # Pitch deck 12 halaman terbaru
```

### Dependencies Utama

| Kategori | Paket | Fungsi |
|---|---|---|
| **State Management** | `flutter_riverpod` | Manajemen state reaktif & dependency injection |
| **Penyimpanan Lokal** | `hive_flutter`, `sqflite`, `shared_preferences` | Aturan kunci (Hive), log izin & streak `daily_log` (SQLite v2), & state ringan |
| **Jaringan & Keamanan** | `dio`, `flutter_secure_storage`, `google_sign_in` | HTTP client + HTTP `Date` sync, penyimpanan token JWT, OAuth Google |
| **Notifikasi Push** | `firebase_messaging`, `firebase_core` | Push netral FCM & Silent Probe (dengan fallback polling 3 detik) |
| **Utilitas** | `intl`, `uuid`, `path` | Format tanggal/waktu, ID unik & `idempotency_key`, path SQLite |

---

## 🚀 Cara Instal, Uji, & Mode Demo

### 1. Instalasi APK (Landing Page)
1. Unduh APK rilis universal (`jeda.apk`, mendukung `arm64-v8a`, `armeabi-v7a`, `x86_64`) langsung dari halaman Jeda:
   * **Tautan:** `https://jeda-landing-page.vercel.app/jeda.apk`
2. Pasang di Android 8.0+ (API 26+). Pengguna baru akan langsung masuk ke **Beranda**.
3. Berikan izin inti saat mengatur penguncian:
   * **Level 1 (Wajib):** Akses Penggunaan (*Usage Access*), Tampil di Atas Aplikasi Lain (*Overlay*), dan Notifikasi.
   * **Level 2 (Opsional):** Pengecualian Baterai & panduan Autostart per vendor.
   * **Level 3 (Opt-in):** Mode Presisi (*Accessibility*, tidak membaca isi layar).

### 2. Mode Demo (Khusus Evaluasi Juri — Uji Lengkap di 1 HP)
* Aktifkan di **Pengaturan > Mode Demo (Evaluasi)** (hanya dapat dinyalakan saat tidak ada kunci nyata yang aktif).
* Menampilkan banner permanen **`MODE DEMO`**, mempercepat jeda napas menjadi **3 detik**, pengingat waktu luang menjadi **30 detik** (reset 10 detik), dan masa tunggu edit pelonggaran menjadi **1–2 menit**, serta selalu mengizinkan penghapusan kunci demo.
* **Tombol 1-Tap Ganti 2 Akun Demo (`Pemilik` ↔ `Orang Terpercaya`):** Muncul otomatis di bawah switch Mode Demo. Kedua akun sudah terverifikasi dan saling follow otomatis (dikontrol feature flag backend `ENABLE_DEMO_ACCOUNTS`, tanpa password di kode APK/GitHub) sehingga penguji dapat mengetes seluruh siklus Mode Komitmen hanya menggunakan **1 HP**.

---

## 🛠️ Pengembangan & Pengujian Lokal

Total **116 tes otomatis lulus** across client & backend (`71` Flutter/Dart + `30` Android Kotlin JUnit + `15` Backend supertest & skema DB).

```powershell
cd D:\Jeda
flutter pub get
flutter analyze
flutter test
cd android; .\gradlew.bat :app:testDebugUnitTest --no-daemon
```

Dokumentasi audit & presentasi:
* [PERMISSIONS.md](./PERMISSIONS.md) — transparansi izin termasuk hasil audit *merged manifest* FCM
* [AUDIT.md](./AUDIT.md) — ringkasan audit keamanan, privasi, dan keterbatasan yang diketahui
* [Jeda_Pitch_Deck.pdf](./Jeda_Pitch_Deck.pdf) — pitch deck 12 slide terbaru

---

## 📄 Lisensi
Hak Cipta © 2026 Jeda App Team. Seluruh hak cipta dilindungi undang-undang.
