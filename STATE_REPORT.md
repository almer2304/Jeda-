# STATE_REPORT.md — Laporan Kondisi Proyek Jeda (Read-Only Audit)

**Tanggal Audit:** 2026-12-03  
**Cakupan:** `D:\Jeda` (Flutter/Dart + Android Native Kotlin) dan `D:\jeda-backend` (Node.js + Express + PostgreSQL/Supabase, disajikan terpisah di bagian backend).  
**Status Working Tree saat Audit (FAKTA):**
- `D:\Jeda` berada di commit `02d376a` (`main`), **dengan perubahan belum di-commit (uncommitted) dari awal pengerjaan T12a yang dihentikan sesuai instruksi**: penghapusan `JedaDeviceAdminReceiver.kt` dan `res/xml/device_admin.xml`, serta modifikasi `AndroidManifest.xml`, `MainActivity.kt`, dan `StrictModeGuard.kt` (ditambah `app-icon.png` terhapus sebelumnya). Laporan ini mengaudit kondisi **persis pada working tree saat ini** tanpa mengubah kode apa pun.
- `D:\jeda-backend` bersih di commit `052c631` (`main`), tersinkron dengan `origin/main`.
- **Konvensi:** Setiap klaim faktual bertanda **FAKTA** disertai bukti (`file:baris` atau keluaran perintah). Penilaian/rekomendasi bertanda **PENDAPAT**. Item yang tidak dapat dibuktikan dari analisis statis/host bertanda **TIDAK DIVERIFIKASI** atau **BUTUH HP**.

---

## Ringkasan Satu Halaman

### Kondisi Umum (FAKTA + PENDAPAT)
- **FAKTA:** Aplikasi inti penguncian lokal (Detox Penuh, Jadwal Multi-Interval, Kuota Harian) berfungsi mandiri secara offline dengan 26/26 tes Dart lulus, 8/8 tes JUnit Kotlin lulus, 5/5 tes backend lulus, dan `flutter analyze` melaporkan `No issues found!`.
- **FAKTA:** Backend telah melalui pengerasan keamanan (IDOR protection, OTP SHA-256 + batas 5 percobaan, DB rate limit, JWT 7 hari + `token_version`, pembatasan CORS, validasi `express-validator`), namun `npm audit --omit=dev` masih mencatat **15 kerentanan** (2 critical, 4 high, 9 moderate) pada dependency/transitif.
- **PENDAPAT:** Fondasi arsitektur pasca T0–T11 sudah jauh lebih sehat, tetapi **belum siap produksi penuh** sebelum: (1) menyelesaikan pembersihan T12 secara tuntas (karena native sudah menghapus Device Admin sementara UI Flutter masih memanggilnya), (2) mengaktifkan R8/obfuscation & `allowBackup="false"`, (3) memperbaiki sinkronisasi dua sumber kebenaran (Hive vs `SharedPreferences`), dan (4) menguji seluruh skenario di perangkat Android fisik (**BUTUH HP**).

### 5 Risiko Teratas (PENDAPAT berdasarkan FAKTA)
1. **[P0] Keadaan setengah-jalan T12 pada working tree `D:\Jeda`:** `MainActivity.kt` sudah menghapus handler `checkDeviceAdminPermission`/`requestDeviceAdminPermission`/`removeDeviceAdmin`, sementara `native_bridge_service.dart:64,103,119` dan `uninstall_friction_screen.dart` masih memanggilnya (`MissingPluginException` jika tidak tertangkap atau fitur mati diam-diam).
2. **[P0] Build rilis tanpa R8/minify/obfuscation & `android:allowBackup` default aktif:** `android/app/build.gradle.kts:56-65` tidak mengaktifkan `isMinifyEnabled`, dan `AndroidManifest.xml:15-18` tidak menyetel `android:allowBackup="false"`. Kode Kotlin/Java mudah direkayasa balik dan backup ADB berpotensi menyalin aturan lokal.
3. **[P0] Bypass jam perangkat & `force stop` / hapus data / cabut izin:** `BlockRulesManager.kt:332,360` dan `StorageService.dart:373` memakai `System.currentTimeMillis()` / `DateTime.now()` (mudah diakali dengan memajukan jam sistem). `force stop` mematikan seluruh alarm/job di Android.
4. **[P1] 15 kerentanan `npm audit` (2 critical, 4 high) termasuk `multer` tak terpakai & `nodemailer`/`body-parser`/`firebase-admin`:** Berisiko DoS pada server Vercel.
5. **[P1] Dua sumber kebenaran aturan (Hive vs `SharedPreferences` native) & `ErrorWidget.builder` menyesatkan:** Jika `MethodChannel` gagal, Dart diam-diam menelan `PlatformException` (`native_bridge_service.dart:35-37,53-55`), sehingga UI dan pemblokir native tidak sinkron. Selain itu `main.dart:18-55` membungkus *semua* error build widget sebagai layar *"Pastikan Anda Terhubung dengan Internet"*, menyembunyikan bug UI nyata.

### 5 Hal yang Paling Menjamin Jeda Stabil Saat Demo (PENDAPAT)
1. **Jalankan demo utama dalam mode offline-first (Detox, Jadwal, Kuota, Mode Demo):** Fitur inti tidak bergantung pada Vercel cold start atau internet (`auth_provider.dart:31-34`).
2. **Selesaikan T12b sebelum build APK demo** agar tidak ada panggilan `MethodChannel` Device Admin yatim dari UI Pengaturan/Onboarding.
3. **Berikan izin Level 1 + Level 2 sebelum demo** (`Usage Access`, `Overlay`, `Notifications`, pengecualian baterai, dan Autostart vendor) — **BUTUH HP** untuk memverifikasi latensi deteksi dan pemulihan setelah swipe task.
4. **Panaskan backend Vercel (`GET /api/health`) 30 detik sebelum mendemokan Login/Tantangan/Leaderboard** agar terhindar dari cold start >5 detik atau timeout Dio 15 detik (`api_service.dart:26-27`).
5. **Gunakan akun uji terverifikasi email (`is_email_verified = true`)** dan pastikan migrasi `003_security_hardening.sql` + `004_fix_otp_column.sql` sudah dijalankan di Supabase sebelum demo OTP/login.

---

# BAGIAN I — APLIKASI ANDROID / FLUTTER (`D:\Jeda`)

## A. Inventaris (FAKTA)

### A.1 Jumlah File & Baris Kode (tanpa file generate `*.g.dart`, `build/`, `.dart_tool/`, `.gradle/`)
Keluaran skrip PowerShell `Measure-Object -Line`:
| Direktori | Bahasa | Jumlah File | Total Baris |
|---|---|---:|---:|
| `D:\Jeda\lib` | Dart | 40 | 15.024 |
| `D:\Jeda\test` | Dart (test) | 5 | 825 |
| `D:\Jeda\android\app\src` | Kotlin (main + test) | 21 | 2.971 |
| **Total Aplikasi (`D:\Jeda`)** | **Dart + Kotlin** | **66** | **18.820** |

### A.2 Daftar Dependency & Pemeriksaan Outdated
- **`pubspec.yaml:9-31` (Flutter):**
  - Direct: `flutter_riverpod ^2.5.1`, `hive_flutter ^1.1.0`, `hive ^2.2.3`, `flutter_inappwebview ^6.0.0` (**tidak dipakai di `lib/`**), `permission_handler ^11.3.1` (**tidak dipakai di `lib/`**), `path_provider ^2.1.3` (**tidak dipakai di `lib/`**), `uuid ^4.4.0`, `shared_preferences ^2.5.5`, `dio ^5.7.0`, `flutter_secure_storage ^9.2.2`, `intl ^0.19.0`, `google_sign_in ^6.2.2`.
  - Dev: `flutter_test`, `flutter_lints ^3.0.0`, `build_runner ^2.4.9`, `hive_generator ^2.0.1`, `flutter_launcher_icons ^0.14.4`.
- **Hasil `flutter pub outdated --no-transitive` (dipotong):**
  - 3 paket dapat di-upgrade dalam constraint `pubspec.lock`: `path_provider` (2.1.5→2.1.6), `shared_preferences` (2.5.5→2.5.6), `uuid` (4.5.3→4.6.0).
  - 5 paket tertahan constraint major: `flutter_secure_storage` (9.2.4→11.2.0), `google_sign_in` (6.3.0→7.2.0), `intl` (0.19.0→0.20.3), `permission_handler` (11.4.0→13.0.2), `flutter_lints` (3.0.2→6.0.0).
  - Paket transitif/platform *discontinued*: `flutter_secure_storage_macos`, `js`, `build_resolvers`, `build_runner_core`.
- **`android/app/build.gradle.kts:72-77` (Gradle):**
  - `org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3`
  - `androidx.localbroadcastmanager:localbroadcastmanager:1.1.0` (*deprecated* oleh AndroidX; peringatan muncul di kompilasi Kotlin)
  - `junit:junit:4.13.2` (`testImplementation`)
  - Pemeriksaan dependency outdated Gradle otomatis (plugin Gradle Versions): **TIDAK DIVERIFIKASI** (plugin belum terpasang di `build.gradle.kts`).

### A.3 Git & CI
- **Jumlah commit di `main`:** `38` (`git -C D:\Jeda rev-list --count HEAD`).
- **Branch:** `main` (aktif), `legacy/dns-filter`, `legacy/transsion-keepalive` (lokal & `origin`).
- **10 commit terakhir (`git -C D:\Jeda log -n 10 --oneline`):**
  1. `02d376a` docs: add approved PLAN_T12_T15.md with user adjustments
  2. `a637c4f` docs(readme): remove stale VPN reference from Level 3 list (5)
  3. `a1a3019` fix(auth): call POST /auth/logout, handle 401 session reset, align public profile & global challenge join UI (2)
  4. `18b66a4` docs(audit): update Status Sekarang with quota, DNS archive, GitHub Releases, and backend hardening (5)
  5. `2ad3406` chore(release): ignore *.apk and point README download link to GitHub Releases with SHA-256 (4)
  6. `28c70b4` refactor(manifest): archive DnsFilterService to legacy/dns-filter and remove BIND_VPN_SERVICE from main (3)
  7. `18cc941` feat(quota): compute quota delta via elapsedRealtime (max 3s/tick) with pure function & unit tests (2)
  8. `ec7b4a4` docs(readme): update universal APK SHA-256 for commit 498a6a6 (D.11)
  9. `498a6a6` chore(debug): add debug-only detection and overlay latency logs (D.10)
  10. `9a79e13` test(schedule): add Kotlin JUnit unit tests for ScheduleEvaluator (D.9)
- **CI (`.github/workflows`):** **Tidak ada** (`Get-ChildItem D:\Jeda\.github` kosong).

### A.4 Semua Tes, Hasil Terakhir, Cakupan, dan Logika Inti Tanpa Tes
| Berkas Tes | Yang Diuji | Jumlah Kasus | Hasil Terakhir |
|---|---|---:|---|
| `test/lock_rules_and_lifecycle_test.dart` | Ekspirasi `LockEntry`, `QuotaEntry` & pas darurat | 4 | **PASS** (`flutter test`) |
| `test/multi_interval_schedule_test.dart` | 10 skenario multi-interval, konflik, lintas tengah malam, ekspansi aturan native | 10 | **PASS** |
| `test/restriction_mode_matrix_test.dart` | Interaksi 3 mode (Detox, Jadwal, Kuota + Tiket Darurat + Pause) | 7 | **PASS** |
| `test/schedule_evaluation_test.dart` | Evaluasi `ScheduleInterval` harian, lintas tengah malam, wrap Minggu→Senin | 4 | **PASS** |
| `test/widget_test.dart` | Smoke test instansiasi `JedaApp` | 1 | **PASS** |
| `android/app/src/test/.../ScheduleEvaluatorTest.kt` | `ScheduleEvaluator.isScheduleActiveAt` & `millisUntilNextStart` | 4 | **PASS** (`:app:testDebugUnitTest`) |
| `android/app/src/test/.../QuotaTrackerTest.kt` | `QuotaTracker.calculateElapsedSeconds` (cap 3 dtk, screen off, non-advancing) | 4 | **PASS** |
| **Total `D:\Jeda`** | **Dart (26) + Kotlin JUnit (8)** | **34** | **34/34 PASS** |

- **Cakupan tes (code coverage):** **TIDAK DIVERIFIKASI** (belum dijalankan `flutter test --coverage` / JaCoCo).
- **Bagian logika inti yang TIDAK punya tes otomatis:**
  - `StorageService` (CRUD Hive, cooldown hapus 4 hari, isolasi Mode Demo, `syncNativeQuotaUsage`, `getActiveRules`).
  - `ApiService` & `AuthNotifier` (interceptor 401, logout, offline fallback).
  - `BlockRulesManager.kt` (load/save CE+DP `SharedPreferences`, `checkRuleBlocked`, `incrementQuotaUsage` debounce 850 ms, `hasStrictLockActive`).
  - `AppMonitorService.kt`, `UsageStatsDetector.kt`, `DetectorSelector.kt`, `StrictModeGuard.kt`, `OverlayManager.kt`, `BootReceiver.kt`, `TamperingGuard.kt`, `OverlayPermissionGuard.kt`.
  - Seluruh layar UI Flutter (hanya 1 smoke test).

### A.5 Analisis Statis, Lint Kotlin, dan Grep Kualitas Kode
- **`flutter analyze`:** `No issues found! (ran in 73.6s)`.
- **Kompilasi Kotlin (`:app:compileDebugKotlin`):** Tidak ada error; **10 peringatan**:
  - `LocalBroadcastManager` deprecated di `AppMonitorService.kt:20,98,164,349` dan `MainActivity.kt:14,97,196,431`.
  - Unchecked cast `Any?` → `List<Map<String, Any>>` di `MainActivity.kt:134,174`.
  - Android Lint penuh (`:app:lint`): **TIDAK DIVERIFIKASI** (tidak dijalankan pada audit ini).
- **Grep `TODO|FIXME|HACK|XXX`:** **0 temuan** di `lib/` dan `android/app/src/`.
- **Grep `!!` di Kotlin (`android/app/src/main/kotlin/`):** **0 temuan**.
- **Grep `catch (...) {}` kosong:** **31 temuan** (14 di Kotlin: `BlockRulesManager.kt` 8x, `AppMonitorService.kt:352`, `JedaAccessibilityService.kt:109`, `MainActivity.kt:429`, `StrictModeGuard.kt:51`, `TamperingGuard.kt:144`, `UsageStatsDetector.kt:102`; 17 di Dart: `gamification_screen.dart` 7x, `dashboard_screen.dart` 5x, `auth_provider.dart` 2x, `challenge_detail_screen.dart` 2x, `education_screen.dart` 2x, `lock_entry.dart:88`).
- **Grep `print()`/`debugPrint()`/`Log.*` dengan kata kunci sensitif (`token|pass|otp|secret|key|auth|email|bearer|cookie|jwt`):** **0 temuan** di `D:\Jeda`.

---

## B. Matriks Kelengkapan Fitur (FAKTA)

| Fitur | Status | File Utama | Pengujian | Bug / Catatan Diketahui |
|---|---|---|---|---|
| **Detox Penuh (Direct Lock)** | Lengkap | `add_lock_screen.dart`, `storage_service.dart`, `BlockRulesManager.kt`, `AppMonitorService.kt`, `OverlayManager.kt` | Unit (parsial) + **BUTUH HP** | Bergantung pada `System.currentTimeMillis()` (rentan ubah jam, P0). |
| **Jadwal (Multi-Interval)** | Lengkap | `schedule_interval.dart`, `add_lock_screen.dart`, `ScheduleEvaluator.kt`, `UsageStatsDetector.kt:137-146` | Unit (Dart 14 + Kotlin 4) + **BUTUH HP** | Evaluasi memakai `Calendar.getInstance()` (rentan ubah jam/zona waktu). |
| **Kuota Harian + Tiket Darurat** | Lengkap | `quota_entry.dart`, `add_quota_screen.dart`, `QuotaTracker.kt`, `AppMonitorService.kt:197-239`, `OverlayManager.kt:280-360` | Unit (Dart 5 + Kotlin 4) + **BUTUH HP** | `incrementQuotaUsage` menulis CE+DP `SharedPreferences.commit()` tiap 1 detik saat aplikasi kuota dibuka (I/O berat, P2). |
| **Tantangan Teman (Private/Global)** | Lengkap | `create_challenge_screen.dart`, `challenge_detail_screen.dart`, `gamification_screen.dart`, `challenge.service.js` | Backend supertest (IDOR) + **BUTUH HP** | Membutuhkan backend online; private challenge hanya bisa diakses anggota/undangan (`404` untuk non-anggota). |
| **Follow / Teman Mutual** | Lengkap | `friends_screen.dart`, `follow.service.js` | Tidak ada | Tidak ada unit test; butuh backend online. |
| **Leaderboard** | Lengkap | `gamification_screen.dart`, `leaderboard.service.js` | Tidak ada | Query `ORDER BY total_points DESC`; tidak ada paginasi di UI. |
| **Badge & Poin** | Lengkap | `gamification_screen.dart`, `badge.service.js`, `badge-checker.js`, `points-calculator.js` | Tidak ada | 16 badge di-seed lewat `SUPABASE_FULL_SETUP.sql` / `badges.seed.sql`. |
| **Login Manual + OTP** | Lengkap | `register_screen.dart`, `otp_verification_screen.dart`, `login_screen.dart`, `auth.service.js` | Backend supertest (3 kasus) | Tidak ada alur **Lupa Password** dan **Hapus Akun** (F.4). |
| **Login Google** | Sebagian (**BUTUH HP**) | `login_screen.dart`, `auth_provider.dart`, `src/config/firebase.js` | Tidak ada | Bergantung pada SHA-1 keystore di Firebase Console + `googleServerClientId` di `api_constants.dart:6`. |
| **Notifikasi In-App** | Sebagian | `gamification_screen.dart`, `notification.service.js` | Tidak ada | Hanya polling manual / pull-to-refresh; belum ada push FCM. |
| **Statistik / Screen Time** | Lengkap | `app_usage_comparison_card.dart`, `UsageStatsHelper.kt` | Tidak ada (**BUTUH HP**) | Membutuhkan izin `PACKAGE_USAGE_STATS`. |
| **Onboarding Izin (Level 1–3)** | Rusak parsial (efek T12a) | `feature_walkthrough_screen.dart`, `permission_onboarding_screen.dart`, `vendor_autostart_guide_card.dart` | Tidak ada (**BUTUH HP**) | Masih mereferensikan "Bodyguard"/Device Admin yang sudah dihapus di `MainActivity.kt` (P0). |
| **Mode Demo** | Lengkap | `storage_service.dart:313-353`, `settings_screen.dart`, `BlockRulesManager.kt:121-136,263-271` | Tidak ada | Terisolasi: tidak bisa dinyalakan jika ada kunci non-demo aktif; kunci demo tidak memicu `StrictModeGuard`. |
| **Kunci Ketat (Strict Mode)** | Sebagian | `StrictModeGuard.kt`, `AppMonitorService.kt:148,175` | Tidak ada (**BUTUH HP**) | Aktif otomatis saat ada Detox Penuh non-demo; memblokir Settings & Uninstaller dinamis. Istilah "Bodyguard" masih ada di UI/docs. |
| **Tamper Alert (Lokal)** | Sebagian | `TamperingGuard.kt`, `OverlayPermissionGuard.kt`, `TamperingAlertHook.kt` | Tidak ada (**BUTUH HP**) | Notifikasi lokal saat izin Overlay/Usage dicabut atau service mati; `TamperingAlertHook` masih `NoOp` (belum kirim ke Orang Terpercaya). |
| **Edukasi & Aktivitas Alternatif** | Lengkap | `education_screen.dart`, `alternative_activities_data.dart` | Tidak ada | Konten lokal statis + `shared_preferences`. |
| **Filter DNS / Domain (Legacy)** | Dihapus/Arsip (sisa kode mati) | `blocked_domain.dart` (yatim), `BlockRulesManager.kt:104-119` (yatim) | Tidak ada | `DnsFilterService` sudah diarsipkan ke branch `legacy/dns-filter`; model Hive `BlockedDomain` & key prefs masih tersisa. |

---

## C. Alur Inti (FAKTA)

### C.1 Aplikasi Terkunci Dibuka → Overlay Muncul
- **Rantai:**
  - *Jalur Default (UsageStats):* `AppMonitorService.onCreate()` (`AppMonitorService.kt:119`) → `DetectorSelector.start()` → `UsageStatsDetector.ensurePollingIfNeeded()` (`UsageStatsDetector.kt:127-157`, tiap 400 ms) → `UsageStatsManager.queryEvents()` (`UsageStatsDetector.kt:177`) → callback `AppMonitorService.handleForegroundPackage()` (`AppMonitorService.kt:126`) → `BlockRulesManager.isAppBlocked()` (`BlockRulesManager.kt:305`) atau `StrictModeGuard.shouldBlockSystemPackage()` (`StrictModeGuard.kt:67`) → `OverlayManager.showOverlay()` (`OverlayManager.kt:82`) → `WindowManager.addView(..., TYPE_APPLICATION_OVERLAY)` (`OverlayManager.kt:134-146`) + `AppMonitorService.sendUserToHome()` (`AppMonitorService.kt:183`) + broadcast lokal `APP_BLOCKED_EVENT`.
  - *Jalur Opsional (Accessibility):* `JedaAccessibilityService.onAccessibilityEvent(TYPE_WINDOW_STATE_CHANGED)` (`JedaAccessibilityService.kt:78`) → `AccessibilityDetector.dispatchPackageChanged()` → `AppMonitorService.handleForegroundPackage()`.
- **Data dibaca/disimpan:** Membaca cache memori `BlockRulesManager.blockedRules` (dimuat dari `SharedPreferences("JedaNativePrefs")`); `OverlayManager` menyimpan penghitung percobaan harian (`incrementAndGetDailyAttemptCount`, `OverlayManager.kt:131`).
- **Cara gagal:** (1) Izin `SYSTEM_ALERT_WINDOW` dicabut → `OverlayManager.kt:120-123` batal tampil, hanya memicu nag notification; (2) Izin `PACKAGE_USAGE_STATS` dicabut & Accessibility mati → `queryEvents()` kosong, `lastKnownPackage` basi; (3) `AppMonitorService` dimatikan OS (`force stop` / OEM killer) → tidak ada detektor berjalan; (4) `sendUserToHome()` gagal di background pada Android 10+ bila Accessibility mati (background activity launch restriction, **BUTUH HP**).

### C.2 Evaluasi Jadwal
- **Rantai:** `LockEntry.allIntervals` (`lock_entry.dart`) → `StorageService.getActiveRules()` (`storage_service.dart:174-192`, konversi hari ISO 1–7 → Java `Calendar` 1–7) → `NativeBridgeService.updateBlockedList()` → `MainActivity.kt:172-200` → `BlockRulesManager.updateRules()` → `BlockRulesManager.checkRuleBlocked()` (`BlockRulesManager.kt:340-358`) → `ScheduleEvaluator.isScheduleActiveAt()` (`ScheduleEvaluator.kt`). Ketika layar menyala tapi tidak ada aturan aktif saat ini, `UsageStatsDetector.kt:137-146` memanggil `BlockRulesManager.millisUntilNextScheduledStart()` untuk tidur hemat hingga batas jadwal berikutnya (maks 30 dtk).
- **Data:** `LockEntry` di Hive box `lock_entries` → JSON string di `JedaNativePrefs`.
- **Cara gagal:** (1) Pengguna memajukan/memundurkan jam atau zona waktu sistem (`Calendar.getInstance()` langsung ikut berubah); (2) `startParts`/`endParts` format rusak akan melempar `FormatException` pada `int.parse()` (`storage_service.dart:184-187`).

### C.3 Hitung Kuota
- **Rantai:** `AppMonitorService.startQuotaAndPermissionLoop()` (`AppMonitorService.kt:197-239`, interval 1000 ms) → cek `PowerManager.isInteractive` & `currentForegroundPackage` → `QuotaTracker.calculateElapsedSeconds()` (selisih `SystemClock.elapsedRealtime()`, dibatasi maks 3 detik/tick) → `BlockRulesManager.incrementQuotaUsage()` (`BlockRulesManager.kt:368-404`, debounce 850 ms, simpan JSON ke CE+DP `SharedPreferences`, kirim broadcast `QUOTA_USAGE_TICK`) → jika kuota habis, langsung panggil `handleForegroundPackage()`. Saat Flutter aktif, `MainActivity.kt:50-55` meneruskan `QUOTA_USAGE` lewat `EventChannel`, dan saat Dashboard dibuka memanggil `getNativeQuotaUsage()` → `StorageService.syncNativeQuotaUsage()` (`storage_service.dart:135-156`).
- **Data:** `usedTodaySeconds` & `lastResetDate` di `JedaNativePrefs` (native) dan `quota_entries` (Hive).
- **Cara gagal:** (1) Jika `UsageStatsDetector` kehilangan transisi keluar (mis. ke layar kunci tanpa `ACTION_SCREEN_OFF` tepat waktu), `currentForegroundPackage` sempat tertahan hingga `checkScreenInteractive()` mendeteksinya; (2) Sinkronisasi ke Hive memakai `max(hive, native)` (`storage_service.dart:142-150`), tetapi jika Flutter memanggil `updateBlockedList` *sebelum* `syncNativeQuotaUsage`, nilai Hive yang lebih kecil dapat menimpa `usedTodaySeconds` native! (P1).

### C.4 Pemulihan Setelah Reboot / Update Aplikasi / Proses Dimatikan Sistem
- **Rantai:** `AndroidManifest.xml:73-89` (`BootReceiver` dengan `directBootAware="true"`) menerima `BOOT_COMPLETED`, `LOCKED_BOOT_COMPLETED`, `QUICKBOOT_POWERON`, `MY_PACKAGE_REPLACED`, `USER_PRESENT`, `TIME_SET`, `TIMEZONE_CHANGED`, `ACTION_WATCHDOG_CHECK` → `BootReceiver.ensureServicesRunning()` (`BootReceiver.kt:62-86`) → baca `BlockRulesManager.getBlockedRulesJson()` (fallback ke Device-Protected Storage saat Direct Boot sebelum buka kunci) → `startForegroundService(AppMonitorService)` + jadwalkan ulang alarm inexact `AlarmManager.setAndAllowWhileIdle` (`BootReceiver.kt:53`) + `JedaKeepAliveJobService` (`JobScheduler` persisted 15 menit, `JedaKeepAliveJobService.kt:50-53`). Saat task di-swipe: `AppMonitorService.onTaskRemoved()` (`AppMonitorService.kt:335`) & `onDestroy()` (`AppMonitorService.kt:340`) memanggil `scheduleRestartIfNeeded()` (5 detik) dan `TamperingGuard.onUnexpectedServiceStop()`.
- **Cara gagal:** (1) Android 12+ `ForegroundServiceStartNotAllowedException` bila `startForegroundService` dipanggil dari konteks yang tidak diizinkan (ditangkap `catch` di `BootReceiver.kt:77`, lalu retry 15 dtk — tetapi tetap bisa gagal berulang di OEM agresif, **BUTUH HP**); (2) `Force Stop` dari Settings membatalkan *seluruh* `AlarmManager`, `JobScheduler`, dan `BroadcastReceiver` sampai pengguna membuka Jeda lagi; (3) Vendor Transsion/Xiaomi/Oppo dapat membunuh service jika Autostart tidak diaktifkan (**BUTUH HP**).

### C.5 Onboarding Izin
- **Rantai:** `main.dart:89-91` cek `storageService.isOnboardingDone()` → `FeatureWalkthroughScreen` → `PermissionOnboardingScreen` → `NativeBridgeService.checkAllPermissions()` / `openSettingsFor()` → `MainActivity.kt` membuka Settings Android (`ACTION_USAGE_ACCESS_SETTINGS`, `ACTION_MANAGE_OVERLAY_PERMISSION`, `ACTION_APP_NOTIFICATION_SETTINGS`, `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `ACTION_ACCESSIBILITY_SETTINGS`) → `storageService.setOnboardingDone(true)` → `DashboardScreen`.
- **Cara gagal:** Saat ini `NativeBridgeService.checkAllPermissions()` (`native_bridge_service.dart:64`) memanggil `checkDeviceAdminPermission` yang sudah dihapus di `MainActivity.kt` → `MissingPluginException` **TIDAK** tertangkap oleh `on PlatformException` (`native_bridge_service.dart:74` hanya menangkap `PlatformException`, bukan `MissingPluginException`!) → **CRASH/ERROR P0** saat membuka onboarding atau pengaturan!

### C.6 Login + Sinkron Tantangan
- **Rantai:** `LoginScreen` / `RegisterScreen` → `OtpVerificationScreen` → `AuthNotifier.loginManual()` / `verifyOtpAndLogin()` / `loginGoogle()` (`auth_provider.dart:37-71`) → `ApiService` (`POST /api/auth/login|verify-otp|google`) → simpan JWT ke `FlutterSecureStorage` (`api_service.dart:59-61`) → `GET /api/auth/me`. Di `DashboardScreen`: `api.syncLocks()` (`dashboard_screen.dart:361`) hanya dipanggil jika opt-in cloud sync aktif atau sedang ikut tantangan; `api.reportForcedOpen()` (`dashboard_screen.dart:181`) dipanggil saat event blokir dan pengguna dalam tantangan.
- **Cara gagal:** (1) Cold start Vercel / timeout 15 dtk (`api_service.dart:26-27`) → melempar pesan error jaringan; (2) Token 401 → interceptor `api_service.dart:46-51` menghapus token & memanggil `onUnauthorized` → `AuthNotifier` reset state ke `null`; (3) `loginManual` pada akun belum verifikasi OTP ditolak backend (`403`).

### C.7 Pembuatan, Penghapusan, dan Pengeditan Kunci
- **Rantai:**
  - *Buat/Edit:* `AddLockScreen` / `AddQuotaScreen` → `StorageService.addLock()` / `addQuota()` (menulis ke Hive, menandai `demo_item_ids` jika Mode Demo aktif) → `DashboardScreen` memanggil `StorageService.getActiveRules()` → `NativeBridgeService.startMonitoring(rules)` + `updateBlockedList(rules)` (`dashboard_screen.dart:331-332,391-392`) → `MainActivity.kt` menulis ke `JedaNativePrefs` & mengirim broadcast `UPDATE_BLOCKED_LIST`.
  - *Hapus:* `DashboardScreen._confirmDeleteLock()` (`dashboard_screen.dart:1106`) / `_confirmDeleteQuota()` (`dashboard_screen.dart:1386`) → cek `storage.canDeleteLockNow(itemId: ...)` (cooldown 4 hari kecuali item demo) → `storage.removeLock()` / `removeQuota()` + `recordLockDeletion()` → `nativeBridge.updateBlockedList(activeRules)`.
- **Cara gagal:** (1) **Edit aturan saat ini TIDAK punya cooldown/friksi** (`_openEditLock` / `_openEditQuota` langsung membuka form edit tanpa cek 4 hari — celah besar yang memang ditargetkan T13); (2) Jika `updateBlockedList` gagal, Hive sudah terubah sementara native masih memakai aturan lama.

---

## D. Ketahanan dan Konsistensi (FAKTA + Risiko)

1. **Sumber kebenaran aturan (Hive vs `SharedPreferences` native) [P1]:**
   - Ada **dua sumber kebenaran**: Flutter menulis ke Hive (`lock_entries`, `quota_entries`), lalu mendorong salinan JSON ke native `SharedPreferences("JedaNativePrefs")` via `MethodChannel`. Sebaliknya, native memperbarui `usedTodaySeconds` secara mandiri di `JedaNativePrefs` saat Flutter mati.
   - Jika `MethodChannel` gagal (`NativeBridgeService.kt`/`.dart:35-37,53-55`), error hanya di-`debugPrint` tanpa retry/rollback → Hive dan native **tidak sinkron**.
   - Jika Flutter engine mati, pemblokiran dan kuota tetap berjalan dari `JedaNativePrefs` (`BlockRulesManager.kt:176-188`).
   - **Risiko desync kuota:** `DashboardScreen` harus selalu memanggil `syncNativeQuotaUsage` sebelum `getActiveRules()` + `updateBlockedList()`, jika tidak progres kuota native bisa tertimpa angka Hive yang lebih lama.
2. **Thread-safety `BlockRulesManager.blockedRules` [P2]:**
   - `blockedRules` adalah `mutableListOf<JSONObject>()` (`BlockRulesManager.kt:19`) yang diakses dari: Main Thread (`MainActivity`, `OverlayManager`, `JedaAccessibilityService`), `Dispatchers.Default` coroutine (`AppMonitorService` quota loop & `UsageStatsDetector` polling), serta `BootReceiver`/`JedaKeepAliveJobService`.
   - Seluruh method pembaca/penulis `blockedRules` diberi `@Synchronized` (`BlockRulesManager.kt:65,75,146,175,190,209,216,229,252,262,267,279,288,304,322,367`).
   - **Celah tersisa:** `getRuleForPackage()` (`BlockRulesManager.kt:289`) mengembalikan referensi langsung `JSONObject` yang ada di dalam `blockedRules` (bukan salinan). Ketika `incrementQuotaUsage()` memodifikasi `rule.put("usedTodaySeconds", ...)` (`BlockRulesManager.kt:385`) di background thread sementara `OverlayManager` membaca `JSONObject` yang sama di Main Thread, secara teoritis dapat terjadi pembacaan tidak konsisten pada `org.json.JSONObject` (tidak thread-safe).
3. **Migrasi data Hive [P1]:**
   - Terdapat 3 model Hive: `LockEntry` (`typeId: 0`, field 0–13), `BlockedDomain` (`typeId: 1`, field 0–3), `QuotaEntry` (`typeId: 2`, field 0–11).
   - **Tidak ada versi skema (`schema_version`)** dan tidak ada migrasi terstruktur di `main.dart:58-68` atau `storage_service.dart:26-31`.
   - Jika field baru ditambahkan *tanpa* `defaultValue` pada tipe non-nullable, atau `typeId`/indeks `@HiveField` diubah, `Hive.openBox` pada pengguna lama dapat melempar `TypeError`/`HiveError` dan **membuat aplikasi gagal start (crash di `main()`)**. (Catatan: `LockEntry` sudah memakai `defaultValue` pada field 6, 7, 10, 11 sehingga kompatibel mundur untuk field tersebut).
4. **Perilaku tanpa jaringan & backend down/cold start [P2]:**
   - Fitur inti (Detox, Jadwal, Kuota, Mode Demo, Edukasi) **100% lokal** dan tidak terblokir oleh login/jaringan (`auth_provider.dart:31-34` menangkap error `getMe()` dan jatuh ke `AsyncValue.data(null)`).
   - Timeout Dio disetel 15 detik (`api_service.dart:26-27`). Saat backend cold start/down, tab Komunitas/Tantangan/Login akan gagal dengan pesan error; tidak ada retry otomatis atau cache offline untuk data tantangan/profil.
   - `main.dart:18-55` mengganti *semua* `ErrorWidget.builder` dengan pesan *"Pastikan Anda Terhubung dengan Internet"* — jika terjadi bug layout/null UI saat offline maupun online, pesan ini menyesatkan pengguna dan pengembang.
5. **Peluang crash [P0–P2]:**
   - **[P0] `MissingPluginException` tidak tertangkap:** `native_bridge_service.dart:64,74` menangkap `on PlatformException`, padahal `MissingPluginException` (ketika method tidak ada di `MainActivity.kt`, seperti `checkDeviceAdminPermission` saat ini) adalah turunan `Exception`, **bukan** `PlatformException`!
   - **[P1] Cast tidak aman di Kotlin:** `MainActivity.kt:134,174` (`as? List<Map<String, Any>>` unchecked cast), `AppMonitorService.kt:302,323` (`as NotificationManager`, `as AlarmManager`), `OverlayManager.kt:35,445` (`as WindowManager`, `as NotificationManager`), `MainActivity.kt:268` (`as PowerManager`), `UsageStatsHelper.kt:43` (`as UsageStatsManager`) — semuanya cast non-null `as` tanpa `?`.
   - **[P2] 31 blok `catch` kosong** menyembunyikan kegagalan diam-diam (terutama di `BlockRulesManager.kt` saat `SharedPreferences.commit()` gagal).
   - `BroadcastReceiver` (`BootReceiver.kt`, `AppMonitorService.screenReceiver`) sudah membungkus logika utama dengan `try/catch`, sehingga relatif aman dari crash proses.

---

## E. Celah Bypass (FAKTA dari Analisis Kode)

| No | Vektor Bypass | Status | Bukti Kode & Catatan |
|---|---|---|---|
| 1 | **Force stop** | **tidak** | Android membatalkan semua service, `AlarmManager`, dan `JobScheduler` saat force stop. `StrictModeGuard` hanya menghalangi buka Settings saat Detox Penuh aktif (tidak saat Jadwal/Kuota). |
| 2 | **Hapus data aplikasi** | **tidak** | Menghapus Hive & `JedaNativePrefs` lokal. Hanya terhalang sebagian saat Detox Penuh aktif via `StrictModeGuard`. |
| 3 | **Cabut izin Usage Access / Overlay** | **sebagian** | `TamperingGuard.kt:39-77` & `OverlayPermissionGuard.kt:99-130` mendeteksi dan mengirim notifikasi berulang (nag tiap 3,5 dtk untuk overlay; cooldown 60 dtk untuk Usage Access), tetapi tidak mencegah pencabutan dan tidak lagi menghalangi pemakaian aplikasi target. |
| 4 | **Mode pesawat (offline)** | **ditangani** | Aturan lokal berjalan penuh dari `JedaNativePrefs` tanpa internet (`BlockRulesManager.kt`). Namun sinkronisasi/pelaporan tantangan tertunda. |
| 5 | **Ubah jam / zona waktu** | **tidak** | `BlockRulesManager.kt:332,342,360` & `StorageService.dart:373` memakai wall-clock (`System.currentTimeMillis()`, `Calendar.getInstance()`, `DateTime.now()`). Memajukan jam langsung mengakhiri Detox/cooldown 4 hari atau keluar dari jendela jadwal. (Target T13 `ClockGuard`). |
| 6 | **Safe mode** | **tidak** | Android tidak menjalankan aplikasi pihak ketiga (termasuk `AppMonitorService` & `BootReceiver`) di Safe Mode. Batasan OS Android. |
| 7 | **Uninstall** | **sebagian** | `StrictModeGuard.kt:36-38` memblokir package uninstaller *hanya* saat Detox Penuh non-demo aktif. Saat Jadwal/Kuota atau via ADB/Play Store/launcher drag-uninstall di beberapa OEM, aplikasi dapat dihapus (**BUTUH HP**). |
| 8 | **Split-screen** | **tidak** | `UsageStatsDetector.kt:188-199` hanya mengambil 1 `newestPkg` terbaru; aplikasi terkunci di panel kedua yang tidak baru di-resume dapat lolos (**BUTUH HP**). |
| 9 | **Picture-in-Picture (PiP)** | **tidak** | Jendela PiP tidak memicu `ACTIVITY_RESUMED` baru setelah pengguna berpindah ke aplikasi lain (**BUTUH HP**). |
| 10 | **Jendela mengambang (freeform/pop-up)** | **tidak** | Sama seperti split-screen; perilaku `UsageEvents` & `TYPE_WINDOW_STATE_CHANGED` bervariasi per OEM (**BUTUH HP**). |
| 11 | **Buka lewat notifikasi / shortcut / deep link / tautan aplikasi lain** | **ditangani** (perlu uji **BUTUH HP**) | Activity target tetap memicu `ACTIVITY_RESUMED` (`UsageStatsDetector.kt:189`) atau `TYPE_WINDOW_STATE_CHANGED` (`JedaAccessibilityService.kt:79`), sehingga tetap terdeteksi. |
| 12 | **Browser membuka situs yang sama** | **tidak** | `DnsFilterService` sudah diarsipkan ke `legacy/dns-filter` dan tidak ada pemblokiran URL/domain aktif di `main`. |
| 13 | **Aplikasi kloning (Dual Apps / Second Space / Secure Folder / Work Profile)** | **tidak** | `UsageStatsManager` dan `PackageManager` hanya melihat profil user aktif; profil kerja/ruang kedua terisolasi oleh Android (**BUTUH HP**). |
| 14 | **Widget** | **tidak** | Interaksi di widget launcher tidak memindahkan package target ke foreground; hanya jika widget membuka Activity aplikasi target baru terdeteksi. |
| 15 | **Asisten Google** | **sebagian** | Jika Asisten hanya menampilkan overlay/jawaban tanpa membuka Activity target → tidak terblokir; jika meluncurkan aplikasi target → terdeteksi oleh detektor. |
| 16 | **Aplikasi baru dipasang setelah kunci dibuat** | **tidak** | Kunci berbasis `packageName` eksplisit yang dipilih pengguna; aplikasi baru dengan package berbeda otomatis tidak terkunci. |
| 17 | **Aplikasi target dihapus lalu dipasang ulang** | **ditangani** | Aturan disimpan berdasarkan `packageName` string (`BlockRulesManager.kt:313`); setelah dipasang ulang dengan `packageName` sama, aturan langsung berlaku kembali (**BUTUH HP**). |

---

## F. Keamanan Aplikasi Android (FAKTA)

### F.1 Penyimpanan Token
- **FAKTA:** JWT disimpan menggunakan **`FlutterSecureStorage`** (`lib/core/services/api_service.dart:15-16,59-69`, key `jeda_jwt_token`), **bukan** `SharedPreferences` biasa.
- **Catatan:** `shared_preferences` hanya dipakai di `education_screen.dart:3` dan `uninstall_friction_screen.dart:3` (non-kredensial).

### F.2 Audit `AndroidManifest.xml` (Source & Merged Release)
- **Komponen `android:exported="true"` di `android/app/src/main/AndroidManifest.xml`:**
  1. `.MainActivity` (`AndroidManifest.xml:20-37`) — intent-filter `MAIN`/`LAUNCHER` (wajar).
  2. `.JedaKeepAliveJobService` (`AndroidManifest.xml:55-59`) — dilindungi `android:permission="android.permission.BIND_JOB_SERVICE"`.
  3. `.BootReceiver` (`AndroidManifest.xml:73-89`) — intent-filter boot/update/time + **custom action `com.mindfullock.app.ACTION_WATCHDOG_CHECK` tanpa proteksi permission** (P3: aplikasi lain bisa memicu receiver ini, efeknya hanya memanggil `ensureServicesRunning`).
  4. `.JedaAccessibilityService` (`AndroidManifest.xml:92-104`) — dilindungi `android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"`; `accessibility_service_config.xml` menyetel `canRetrieveWindowContent="false"`.
- **Atribut keamanan `<application>`:**
  - `android:allowBackup`: **TIDAK DISETEL** di `AndroidManifest.xml:15-18` (default Android = `true` → risiko backup ADB, **P1**).
  - `android:debuggable`: Tidak disetel manual di manifest (dikendalikan build type Gradle: `false` pada release, `true` pada debug).
  - `android:usesCleartextTraffic`: Tidak disetel manual (default Android 9+ API 28+ = `false`; namun `minSdk = 26` artinya Android 8.0–8.1 masih mengizinkan cleartext secara default — **P2**).
  - `android:networkSecurityConfig`: **TIDAK ADA**.

### F.3 R8 / Minify / Obfuscation & Logging Rilis
- **`android/app/build.gradle.kts:56-65`:** `buildTypes.release` **TIDAK** menyetel `isMinifyEnabled = true`, `isShrinkResources = true`, maupun `proguardFiles`, dan tidak ada file `proguard-rules.pro` di `android/app/` (**P0/P1**).
- **Logging rilis:** Log latensi deteksi di `AppMonitorService.kt:154-158` sudah dijaga dengan `(applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0`. Tidak ditemukan logging token/password/email di kode Dart/Kotlin. Namun masih banyak `e.printStackTrace()` di Kotlin (mis. `BlockRulesManager.kt:170,186,202`, `MainActivity.kt:405`, `BootReceiver.kt:42,58,78,84`) yang tetap menulis stack trace ke logcat di build rilis.

---

## G. Performa (FAKTA)

### G.1 Semua Loop / Timer / Worker / Alarm Background
| Komponen | Lokasi | Interval | Pekerjaan | Saat Layar Mati |
|---|---|---|---|---|
| `UsageStatsDetector` polling coroutine | `UsageStatsDetector.kt:127-157` | 400 ms (aktif) / hingga 30 dtk (idle jadwal) | `UsageStatsManager.queryEvents()` (window 10 dtk) → callback deteksi | **Berhenti total** (`ACTION_SCREEN_OFF` memanggil `stopPollingLoop()`, `UsageStatsDetector.kt:59-62`). |
| `AppMonitorService` quota & permission loop | `AppMonitorService.kt:197-239` | 1.000 ms (terus-menerus selama service hidup) | `TamperingGuard.tick()` (cek Overlay + Usage + Notif) + hitung kuota `elapsedRealtime` | **Tetap berputar tiap 1 detik!** `TamperingGuard.tick()` tetap mengecek izin tiap detik walau layar mati (`AppMonitorService.kt:204`), meski kuota di-skip saat `!screenOn`. (**P2 baterai**). |
| `AppMonitorService` watchdog loop | `AppMonitorService.kt:241-252` | 60.000 ms | Menjadwalkan ulang `BootReceiver.scheduleWatchdogAlarm(..., 120_000L)` | Tetap berjalan selama CPU tidak Doze. |
| `BootReceiver` AlarmManager watchdog | `BootReceiver.kt:22-44` | 120.000 ms (`setAndAllowWhileIdle`) | Memastikan `AppMonitorService` hidup & menjadwalkan `JedaKeepAliveJobService` | Dapat membangunkan perangkat saat Doze (`RTC_WAKEUP`, **P2 baterai**). |
| `JedaKeepAliveJobService` | `JedaKeepAliveJobService.kt:49-54` | 15 menit (persisted) + immediate 5–60 dtk | `BootReceiver.ensureServicesRunning()` | Dikelola `JobScheduler` Android. |

### G.2 Operasi I/O per Tick
- **Saat aplikasi kuota berada di foreground (tiap 1 detik):** `BlockRulesManager.incrementQuotaUsage()` (`BlockRulesManager.kt:368-404`) melakukan: `loadRules()` (baca 2 `SharedPreferences` CE + DP) → serialisasi seluruh `blockedRules` ke JSON → **`saveBlockedRulesJson()` dengan `.commit()` sinkron ke 2 file `SharedPreferences` (CE + DP) setiap 1 detik!** (`BlockRulesManager.kt:68,71,394`). Ini menyebabkan disk fsync berulang tiap detik (**P2**).
- **Saat layar menyala & aturan aktif (tiap 400 ms, mode UsageStats):** 1 panggilan IPC `UsageStatsManager.queryEvents(startTime, now)` (`UsageStatsDetector.kt:177`).
- **Tiap 1 detik selama service aktif:** `TamperingGuard.tick()` → `OverlayPermissionGuard.tick()` (`OverlayPermissionGuard.kt:102`) memanggil `BlockRulesManager.hasAnyActiveRules()` → `loadRules()` → **membaca CE + DP `SharedPreferences` setiap 1 detik**! (`BlockRulesManager.kt:76-102,323`).

### G.3 Ukuran APK, Cold Start, & Profiling
- **Ukuran APK (dari build rilis terakhir di `D:\Jeda\build\app\outputs\flutter-apk\`):**
  - `app-release.apk` (universal): **53,86 MB** (`lib/x86_64` 18,97 MB, `lib/arm64-v8a` 17,61 MB, `lib/armeabi-v7a` 15,36 MB, `classes.dex` 1,00 MB compressed / 2,26 MB uncompressed, `assets/flutter_assets` 0,19 MB, `res` 0,20 MB, `other` 0,36 MB).
  - `app-arm64-v8a-release.apk` (per-ABI): **19,51 MB** (`lib/arm64-v8a` 17,67 MB, `dex` 1,00 MB, `assets` 0,19 MB, `res` 0,20 MB).
- **Waktu cold start:** **BUTUH HP** (tidak dapat diukur tanpa perangkat/emulator).
- **Profiling (CPU/Memori/Baterai via DevTools / Android Profiler):** **belum** pernah dilakukan.

---

## H. Kesiapan Demo dan Rilis (FAKTA)

1. **Langkah build dari clone bersih:**
   1. `git clone <repo> && cd Jeda`
   2. `flutter pub get`
   3. `flutter build apk --release --split-per-abi` (atau `--release` untuk universal)
   4. `adb install build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
   - **Tanpa `android/key.properties`:** **BERHASIL** — `android/app/build.gradle.kts:58-63` otomatis jatuh ke `signingConfigs.getByName("debug")` jika `key.properties` tidak ada.
   - **Tanpa `android/app/google-services.json`:** `google-services.json` **terlacak di git** (`git ls-files` mengonfirmasi `android/app/google-services.json`), sehingga clone bersih langsung memiliki file ini dan plugin `com.google.gms.google-services` berhasil. (Jika file itu dihapus, build Gradle akan gagal).
   - **Catatan:** `android/app/jeda-release-key.jks` dan `android/key.properties` **tidak** terlacak di git (hanya ada di mesin lokal).
2. **Kebutuhan backend saat demo:**
   - **Jalan penuh offline:** Detox Penuh, Jadwal Multi-Interval, Kuota Harian + Tiket Darurat, Mode Demo, Kunci Ketat, Tamper Alert lokal, Edukasi, Statistik screen time lokal.
   - **Butuh backend (`https://jeda-backend.vercel.app/api`):** Register/Login Manual + OTP, Login Google, Tantangan Teman, Follow/Teman, Leaderboard, Badge cloud, Notifikasi in-app, Opt-in Cloud Rule Sync.
3. **Versi toolchain & status pinning:**
   - Flutter: `3.41.1` (stable), Dart `3.11.0` — `pubspec.yaml:7` hanya membatasi `sdk: '>=3.2.0 <4.0.0'` (**tidak dipin** ke patch; tidak ada `.fvmrc`).
   - AGP: `8.11.1`, Kotlin: `2.2.20`, Google Services: `4.4.2` (`android/settings.gradle.kts:22-24` — **dipin**).
   - Gradle Wrapper: `8.14` (`android/gradle/wrapper/gradle-wrapper.properties` — **dipin**).
   - `compileSdk = 36`, `minSdk = 26`, `targetSdk = 34` (`android/app/build.gradle.kts:21,35-36`).
4. **Seed data akun demo:** Tidak ada skrip seed akun demo di repo. Hanya ada seed 16 badge di `D:\jeda-backend\src\db\seeds\badges.seed.sql` (dan di akhir `SUPABASE_FULL_SETUP.sql`).

---

## I. Dokumentasi (FAKTA)

| Dokumen | Lokasi | Status vs Kode Saat Ini |
|---|---|---|
| `README.md` (App) | `D:\Jeda\README.md` | **Usang sebagian:** masih menyebut `BIND_DEVICE_ADMIN` / "Bodyguard" (belum diubah T12c); SHA-256 merujuk commit lama `498a6a6`. |
| `PERMISSIONS.md` | `D:\Jeda\PERMISSIONS.md` | **Usang sebagian:** masih mencantumkan `BIND_DEVICE_ADMIN` aktif (karena T12c belum dikerjakan). |
| `AUDIT.md` | `D:\Jeda\AUDIT.md` | **Cukup mutakhir** (terakhir diperbarui `18b66a4`), tetapi tabel "Status Sekarang" belum mencerminkan T12a. |
| `PLAN_T12_T15.md` | `D:\Jeda\PLAN_T12_T15.md` | **Mutakhir** (`02d376a`). |
| `DEPLOY_CHECKLIST.md` | `D:\jeda-backend\DEPLOY_CHECKLIST.md` | **Mutakhir** (`75df849`, sudah mencakup migrasi `003`, `004`, dan reservasi `005`). |
| `README.md` (Backend) | `D:\jeda-backend\README.md` | **TIDAK DIVERIFIKASI** (terakhir diubah 19 Okt 2026, kemungkinan besar belum memuat perubahan keamanan Des 2026). |
| **ERD & Diagram Arsitektur** | — | **Tidak ada** file ERD maupun diagram arsitektur (`*.mmd`, `*.puml`, `*.drawio`, atau `docs/`) di kedua repo. |

---

# BAGIAN II — BACKEND (`D:\jeda-backend`)

## II.A Inventaris Backend (FAKTA)

### Jumlah File & Baris Kode (tanpa `node_modules/`)
| Direktori | Bahasa | Jumlah File | Total Baris |
|---|---|---:|---:|
| `D:\jeda-backend\src` | JavaScript | 31 | 2.328 |
| `D:\jeda-backend\tests` | JavaScript (test) | 2 | 406 |
| `D:\jeda-backend\src\db` | SQL | 6 | 295 |
| **Total Backend** | **JS + SQL** | **39** | **3.029** |

### Dependency, `npm audit`, & `npm outdated`
- **`package.json:15-34`:** `bcryptjs ^3.0.3`, `cors ^2.8.6`, `dotenv ^17.4.2`, `express ^5.2.1`, `express-validator ^7.3.2`, `firebase-admin 12.7.0`, `google-auth-library ^11.0.2`, `jose 4.15.9`, `jsonwebtoken ^9.0.3`, `jwks-rsa 3.0.1`, `multer ^2.3.0` (**tidak dipakai di `src/`**), `nodemailer ^9.1.1`, `pg ^8.23.0`, `uuid ^14.0.2`; dev: `nodemon ^3.1.14`, `supertest ^7.3.2`.
- **`npm audit --omit=dev`:** **15 kerentanan (9 moderate, 4 high, 2 critical)**:
  - *Critical:* `websocket-driver <=0.8.1` (6 CVE DoS/memory exhaustion), dll.
  - *High:* `body-parser 2.0.0-2.3.0` (DoS), `multer 2.0.0-2.4.0` (2 DoS — padahal tidak dipakai!), `node-forge <=1.4.3`, `nodemailer <=10.1.3` (TLS/addressparser DoS), `firebase-admin` (transitif `uuid`/`@google-cloud/*`).
  - *Moderate:* `fast-xml-parser <=5.12.0` (ReDoS).
- **`npm outdated`:** `dotenv` (17.4.2→18.0.10), `express` (5.2.1→5.3.0), `firebase-admin` (12.7.0→14.5.1), `google-auth-library` (11.0.2→11.3.4), `jose` (4.15.9→6.2.19), `jwks-rsa` (3.0.1→4.1.0), `multer` (2.3.0→2.5.0), `nodemailer` (9.1.1→10.6.3), `pg` (8.23.0→8.23.1), `uuid` (14.0.2→14.0.3).

### Git, CI, & Tes Backend
- **Commit di `main`:** `24` (1 branch: `main`). **CI:** **Tidak ada**.
- **Tes (`npm test` → `node --test tests/*.test.js`):**
  1. `tests/schema_otp.test.js`: membangun skema dari `SUPABASE_FULL_SETUP.sql` + semua migrasi `src/db/migrations/*.sql`, memverifikasi `otp_code` menerima hash SHA-256 64 karakter, dan menjalankan alur `registerManual` → `verifyOtp` E2E (**1 kasus — PASS**).
  2. `tests/security.test.js`: isolasi IDOR `GET /api/challenges/:id` 2 akun, privasi `GET /api/users/:id/profile`, lockout OTP >5 percobaan salah, penolakan `loginManual` belum verifikasi & pencabutan JWT via `logout` (`token_version`) (**4 kasus — PASS**).
  - **Total:** **5/5 PASS**. Cakupan kode: **TIDAK DIVERIFIKASI**.
  - **Tanpa tes:** `follow.service.js`, `leaderboard.service.js`, `badge.service.js`, `badge-checker.js`, `points.service.js`, `notification.service.js`, `challenge.service.js` (selain detail IDOR), `rateLimit.js` (HTTP 429 test).
- **Grep kualitas kode backend:** 0 `TODO/FIXME/HACK/XXX`, 2 `catch (_) {}` kosong (`src/index.js:6`, `src/services/challenge.service.js:98`), 0 log kredensial/secret (hanya 1 peringatan konfigurasi di `src/config/firebase.js:18`).

## II.B Keamanan Backend: Tabel Seluruh Rute (FAKTA — Bagian F.4)
Catatan: Setiap router di-mount ganda di `/api/<x>` dan `/<x>` (`src/index.js:57-70`). CORS dibatasi ke `ALLOWED_ORIGINS` (default `https://jeda-landing-page.vercel.app`) atau klien tanpa header `Origin` (`src/index.js:27-41`). `app.set('trust proxy', 1)` aktif untuk Vercel (`src/index.js:22`).

| Rute | Auth | Otorisasi Resource | Validasi Input (`express-validator`) | Rate Limit |
|---|---|---|---|---|
| `GET /`, `/health`, `/api/health` | Publik | Publik | Tidak ada | Tidak ada |
| `POST /api/auth/register` | Publik | Publik | `email`, `username` (3–32), `password` (6–128), `display_name` | **Tidak ada** (**P2**) |
| `POST /api/auth/verify-otp` | Publik | Email + hash OTP + maks 5 coba | `email`, `otp_code` (6 digit) | DB: 10 req / 15 mnt (IP + email) |
| `POST /api/auth/resend-otp` | Publik | Email terdaftar | `email` | DB: 5 req / 15 mnt (IP + email) |
| `POST /api/auth/login` | Publik | Hanya `is_email_verified = true` | `password` + `identifier`/`email`/`username` | DB: 10 req / 15 mnt (IP + id) |
| `POST /api/auth/google` | Publik | Verifikasi Google/Firebase ID token | `id_token` non-empty | **Tidak ada** (**P2**) |
| `GET /api/auth/me` | `authenticate` | User sendiri (`req.user.id`) | — | Tidak ada |
| `POST /api/auth/logout` | `authenticate` | User sendiri (`token_version + 1`) | — | Tidak ada |
| `GET /api/users/search` | `authenticate` | User login | Query string (tidak divalidasi `express-validator`) | Tidak ada |
| `GET /api/users/:id/profile` | `optionalAuth` | Profil publik (tanpa `package_name`/`app_name` terkunci) | — | Tidak ada |
| `PUT /api/users/me` | `authenticate` | User sendiri | `username`, `display_name`, `bio`, `avatar_url` | Tidak ada |
| `POST /api/users/me/sync-locks` | `authenticate` | User sendiri | `locks` array maks 100 | Tidak ada |
| `POST /api/users/me/report-forced-open` | `authenticate` | User sendiri | `package_name` (1–200), `locked_app_id` opsional | Tidak ada |
| `POST /api/challenges` | `authenticate` | User login (creator) | `title`, `package_name`, `duration_hours` (1–720), `challenge_type`, `invite_user_ids` | Tidak ada |
| `GET /api/challenges/global` | `optionalAuth` | Tantangan `global` | — | Tidak ada |
| `GET /api/challenges/my` | `authenticate` | Tantangan milik/diikuti user | — | Tidak ada |
| `GET /api/challenges/:id` | `authenticate` | Cek keanggotaan untuk `private` (`404` jika bukan anggota) | — | Tidak ada |
| `POST /api/challenges/:id/join` | `authenticate` | Hanya `global` (`404` untuk `private`) | — | Tidak ada |
| `POST /api/challenges/:id/respond` | `authenticate` | Hanya user yang diundang | `action` (`accept`/`decline`) | Tidak ada |
| `POST /api/challenges/:id/surrender` | `authenticate` | Hanya peserta | — | Tidak ada |
| `POST /api/challenges/:id/attempt` | `authenticate` | Hanya peserta | — | Tidak ada |
| `POST/DELETE /api/follows/:userId` | `authenticate` | `follower_id = req.user.id` | — | Tidak ada |
| `GET /api/follows/friends\|followers\|following` | `authenticate` | User sendiri | — | Tidak ada |
| `GET /api/badges` | `optionalAuth` | Publik (+ status earned jika login) | — | Tidak ada |
| `GET /api/badges/my`, `POST /api/badges/check` | `authenticate` | User sendiri | — | Tidak ada |
| `GET /api/leaderboard` | `optionalAuth` | Publik | — | Tidak ada |
| `GET /api/notifications`, `POST /api/notifications/read` | `authenticate` | `user_id = req.user.id` | — | Tidak ada |

- **Alur Lupa Password:** **TIDAK ADA** (0 hasil grep di backend & Flutter).
- **Alur Hapus Akun:** **TIDAK ADA** (0 hasil grep di backend & Flutter — wajib jika kelak rilis ke Play Store).
- **Catatan `rateLimit.js:55-58`:** Jika tabel `auth_rate_limits` tidak bisa diakses, limiter bersifat *fail-open* (meloloskan request agar auth tidak crash).

## II.C Skema Database & Indeks (FAKTA — Bagian F.5)
- **Membangun DB dari nol:** **CUKUP** jika dijalankan berurutan: `SUPABASE_FULL_SETUP.sql` → `002_performance_indexes.sql` → `003_security_hardening.sql` → `004_fix_otp_column.sql` (dibuktikan oleh `tests/schema_otp.test.js` yang lulus). Catatan: `001_manual_auth_otp.sql` sudah tercakup di `SUPABASE_FULL_SETUP.sql`, dan `004_fix_otp_column.sql` idempoten.
- **Skema aktual di Supabase produksi:** **TIDAK DIVERIFIKASI** (audit read-only tanpa koneksi ke DB produksi).
- **Daftar Indeks (`SUPABASE_FULL_SETUP.sql` + `002_performance_indexes.sql`):**
  - `users`: `total_points DESC`, `current_streak_days DESC`, GIN `pg_trgm` pada `username`, `display_name`, `email`, serta `created_at DESC` (selain PK & UNIQUE `email`/`username`/`firebase_uid`).
  - `follows`: `follower_id`, `following_id`, `(follower_id, following_id)`, `created_at DESC`.
  - `challenges`: `(challenge_type, status, created_at DESC)`, `creator_id`, `package_name`, partial `end_time WHERE status = 'active'`.
  - `challenge_participants`: `challenge_id`, `user_id`, `(user_id, status)`, `(challenge_id, status)`.
  - `challenge_forced_opens`: `challenge_id`, `user_id`, `opened_at DESC`.
  - `locked_apps`: `(user_id, is_active)`, `(user_id, start_time DESC)`.
  - `forced_opens`: `(user_id, opened_at DESC)`.
  - `points_transactions`: `(user_id, created_at DESC)`.
  - `user_badges`: `user_id`, `badge_id`.
  - `notifications`: `(user_id, created_at DESC)`.
  - `auth_rate_limits`: PK `rate_key` (`003_security_hardening.sql`).

---

# BAGIAN III — PENILAIAN TEKNIS (PENDAPAT)

*Seluruh isi Bagian J di bawah ini adalah **PENDAPAT** teknis yang diturunkan dari fakta di atas.*

## J.1 10 Lokasi Kode Paling Berisiko

| # | Lokasi (`file:baris`) | Risiko | Alasan |
|---|---|---|---|
| 1 | `D:\Jeda\lib\core\services\native_bridge_service.dart:64,74,103,119` | **P0** | Memanggil `checkDeviceAdminPermission`/`requestDeviceAdminPermission`/`removeDeviceAdmin` yang sudah dihapus di `MainActivity.kt`, dan `catch` hanya menangkap `PlatformException` (bukan `MissingPluginException`) → **crash saat buka Onboarding/Pengaturan**. |
| 2 | `D:\Jeda\android\app\build.gradle.kts:56-65` | **P0** | Build `release` tidak mengaktifkan R8 (`isMinifyEnabled`) maupun `proguardFiles`; kode native dan struktur internal mudah dibongkar. |
| 3 | `D:\Jeda\android\app\src\main\kotlin\com\mindfullock\app\BlockRulesManager.kt:332,342,360` | **P0** | Evaluasi Detox, Jadwal, dan Pas Darurat memakai wall-clock (`System.currentTimeMillis()` / `Calendar.getInstance()`), mudah dibypass hanya dengan memajukan jam sistem. |
| 4 | `D:\Jeda\android\app\src\main\AndroidManifest.xml:15-18` | **P1** | Tidak ada `android:allowBackup="false"` dan `networkSecurityConfig`; pada `minSdk=26` data prefs/Hive bisa dibackup dan Android 8.x masih mengizinkan cleartext. |
| 5 | `D:\Jeda\lib\core\services\storage_service.dart:135-156,169-235` | **P1** | Dual-source-of-truth (Hive vs `JedaNativePrefs`); jika `updateBlockedList` terpanggil sebelum `syncNativeQuotaUsage`, kuota terpakai di native bisa tertimpa angka lebih rendah. |
| 6 | `D:\Jeda\lib\features\dashboard\dashboard_screen.dart:696-720` | **P1** | `_openEditLock` dan `_openEditQuota` langsung mengizinkan pelonggaran durasi/jadwal/kuota tanpa cooldown 4 hari, mem-bypass komitmen hapus kunci. |
| 7 | `D:\Jeda\lib\main.dart:18-55` | **P1** | `ErrorWidget.builder` menutupi *semua* crash render Flutter dengan pesan *"Pastikan Anda Terhubung dengan Internet"*, menyembunyikan bug UI saat debugging & produksi. |
| 8 | `D:\jeda-backend\package.json:15-30` | **P1** | 15 kerentanan `npm audit` (2 critical, 4 high), termasuk `multer` yang bahkan tidak dipakai di `src/`. |
| 9 | `D:\Jeda\android\app\src\main\kotlin\com\mindfullock\app\BlockRulesManager.kt:65-73,368-404` | **P2** | `incrementQuotaUsage()` memanggil `SharedPreferences.commit()` sinkron ke 2 file (CE+DP) setiap 1 detik, dan `OverlayPermissionGuard.tick()` membaca 2 file prefs setiap 1 detik walau layar mati. |
| 10 | `D:\Jeda\lib\features\dashboard\dashboard_screen.dart` (1.745 baris) & `gamification_screen.dart` (1.981 baris) | **P2** | God-widgets monolitik dengan 12 `catch (_) {}` kosong; menyulitkan pengujian, rawan regresi saat menambah fitur T13–T15. |

## J.2 Tiga Fungsi / Kelas Paling Kompleks (Penjelasan Sederhana untuk Pemula)

1. **`AppMonitorService` (`android/app/src/main/kotlin/com/mindfullock/app/AppMonitorService.kt`, 318 baris):**
   Bayangkan ini adalah satpam 24 jam yang berjaga di latar belakang HP. Saat satpam ini bangun, ia memilih satu alat pengawas (Accessibility jika dinyalakan, atau UsageStats jika tidak) agar tidak ada dua satpam yang bentrok. Setiap kali pengguna membuka aplikasi lain, satpam langsung mengecek buku aturan (`BlockRulesManager`): kalau aplikasi itu dikunci, satpam segera memasang layar penghalang (`OverlayManager`) dan memulangkan pengguna ke Home. Sambil berjaga, setiap 1 detik ia juga mengecek apakah pengguna mematikan izin dan menghitung detik pemakaian kuota harian. Setiap 1 menit ia memasang alarm cadangan agar kalau dimatikan sistem Android, ia bisa bangun lagi.

2. **`BlockRulesManager` (`android/app/src/main/kotlin/com/mindfullock/app/BlockRulesManager.kt`, 365 baris):**
   Ini adalah buku catatan aturan utama di sisi Android native. Karena Android punya dua laci penyimpanan (laci biasa yang terkunci saat HP baru menyala, dan laci khusus Direct Boot yang tetap bisa dibaca sebelum buka PIN), kelas ini selalu menulis salinan aturan ke kedua laci sekaligus. Di dalam memori, ia menyimpan daftar aturan dalam format JSON agar pengecekan cepat tanpa terus-menerus membuka file. Ia bertugas menjawab tiga hal: apakah aplikasi ini sedang diblokir sekarang (cek Detox, Jadwal, atau Kuota), kapan jadwal terdekat berikutnya akan mulai, serta mereset dan menambah detik kuota harian.

3. **`DashboardScreen` (`lib/features/dashboard/dashboard_screen.dart`, 1.745 baris):**
   Ini adalah ruang kendali utama yang dilihat pengguna setiap kali membuka Jeda. Satu file ini menanggung terlalu banyak pekerjaan sekaligus: membaca daftar kunci dan kuota dari Hive, menyinkronkan detik kuota terbaru dari Android native, mendengarkan laporan kejadian blokir dari `EventChannel`, menampilkan kartu status, modal detail, tombol edit dan hapus dengan aturan tunggu 4 hari, hingga mengirim sinkronisasi opsional ke server backend. Karena semua logika bisnis dan tampilan bercampur dalam satu kelas besar, mengubah satu tombol saja berisiko tidak sengaja menyentuh alur lain.

## J.3 Kode Mati atau Duplikat (Selain Evaluasi Jadwal Dart/Kotlin)
- **Dependency Flutter tak terpakai (`pubspec.yaml`):** `flutter_inappwebview`, `permission_handler`, `path_provider` — 0 import di `lib/`.
- **Dependency Backend tak terpakai (`package.json`):** `multer` (0 import di `src/`, namun membawa 2 CVE High).
- **Model & Storage Domain yatim:** `lib/core/models/blocked_domain.dart` (+ `.g.dart`), `StorageService._domainBox`, `addBlockedDomain`, `toggleDomain`, `getAllDomains` (`storage_service.dart:17,22,28,237-251`), dan `BlockRulesManager.saveDnsFilterEnabled`/`isDnsFilterEnabled` (`BlockRulesManager.kt:104-119`).
- **Sisa Device Admin / stub:** `lib/features/settings/uninstall_friction_screen.dart` (352 baris, tidak lagi relevan pasca T12a), `JedaAccessibilityService.clearBlockedState()` (`JedaAccessibilityService.kt:34-36`, fungsi kosong).
- **Duplikasi serialisasi JSON aturan:** Loop konversi `List<Map<String, Any>>` → `JSONArray` di `MainActivity.kt:138-153` (`startMonitoring`) dan `MainActivity.kt:177-191` (`updateBlockedList`) identik.

## J.4 Yang Paling Perlu Dirapikan Sebelum Melanjutkan T12–T15
1. **Tuntaskan T12b & T12c segera:** Saat ini working tree `D:\Jeda` berada di tengah T12a sehingga `checkAllPermissions()` berisiko `MissingPluginException`. Selesaikan T12 sebelum pekerjaan apa pun lainnya.
2. **Hapus dependency tak terpakai (`flutter_inappwebview`, `permission_handler`, `path_provider`, `multer`) & jalankan `npm audit fix`:** Mengurangi ukuran APK, mempercepat build Gradle, dan menutup CVE backend yang tidak perlu.
3. **Aktifkan `allowBackup="false"`, `isMinifyEnabled = true` (dengan proguard rules aman untuk Flutter/Gson/Hive), dan perbaiki `ErrorWidget.builder`:** Menutup risiko keamanan P0/P1 dan mencegah bug UI tersembunyi di balik pesan "tidak ada internet".
4. **Hentikan I/O `SharedPreferences` tiap 1 detik saat layar mati:** Di `AppMonitorService.kt:204`, pindahkan `TamperingGuard.tick()` agar hanya berjalan saat layar menyala atau tiap ≥15–30 detik, dan ganti `.commit()` tiap detik pada `incrementQuotaUsage()` menjadi `.apply()` + flush periodik (mis. tiap 5–10 detik atau saat pindah aplikasi).
5. **Pecah `DashboardScreen` minimal untuk logika kebijakan aturan** (ekstrak ke controller/service murni) agar T13 (`isLooser` + `PendingChange`) tidak makin membebani file 1.745 baris.

## J.5 Potensi Tabrakan Rencana T12–T15 dengan Keadaan Kode Sekarang
1. **T12 (Hapus Device Admin):** Working tree sudah menghapus sisi native (T12a), tetapi `native_bridge_service.dart`, `permission_onboarding_screen.dart`, `settings_screen.dart`, `dashboard_screen.dart`, dan `uninstall_friction_screen.dart` belum disesuaikan (T12b). Harus diselesaikan dalam satu rangkaian rapi sebelum lanjut T13.
2. **T13 (Aturan Asimetris & Jalur Tunggal Hapus+PendingChange):**
   - `DashboardScreen` saat ini memanggil `storage.canDeleteLockNow()` secara tersebar di 4 tempat (`_showLockDetailModal`, `_confirmDeleteLock`, `_showQuotaDetailModal`, `_confirmDeleteQuota`) dan `_openEditLock`/`_openEditQuota` belum melewati policy guard apa pun. Penyatuan ke satu fungsi kebijakan murni perlu menyentuh seluruh titik masuk edit & hapus ini.
   - `QuotaEntry` tidak punya `startTime`/`createdAt` di Hive (`quota_entry.dart` hanya punya `lastResetDate` & `lastTicketResetDate`), padahal aturan T13 "perubahan dalam 5 menit sejak dibuat langsung berlaku" membutuhkan timestamp pembuatan (`createdAt`) dengan `defaultValue` aman agar tidak merusak data Hive lama!
3. **T14 (Tangga Friksi, Activity dari Overlay, & `unlock_attempts` SQLite):**
   - `MainActivity` memakai `android:launchMode="singleTop"` dan `android:autoRemoveFromRecents="true"` (`AndroidManifest.xml:23-24`). Meluncurkan rute Flutter `/unlock-request` dari `OverlayManager` ke `MainActivity` berisiko menampilkan `DashboardScreen` jika pengguna menekan Back atau jika engine sudah terbuka di Dashboard — **lebih aman memakai `Activity` terpisah** (atau guard rute ketat di `MainActivity` yang menolak navigasi ke Dashboard/Edit sebelum pas diberikan).
   - `OverlayManager.kt` saat ini memiliki sistem "Pas Darurat 5 menit" sendiri untuk kuota (`USE_EMERGENCY_TICKET`, `OverlayManager.kt:299-356`); perlu diputuskan secara eksplisit apakah Pas Darurat kuota digabung ke Tangga Friksi T14 atau dipertahankan terpisah agar tidak ada dua tombol izin di overlay.
4. **T15 (Orang Terpercaya, FCM, & Heartbeat):**
   - `firebase-admin` di backend (`12.7.0`) sudah terpasang, tetapi `src/config/firebase.js:18` menunjukkan kredensial Firebase bisa kosong (fallback ke Google OAuth). T15b harus memastikan pengiriman FCM gagal dengan anggun (graceful fallback ke tabel `notifications` + polling 3 detik) bila env service account belum disetel.
   - `AndroidManifest.xml` belum memiliki `WorkManager` maupun `FirebaseMessagingService`; penambahan `firebase_messaging` + `androidx.work` akan menambah beberapa komponen receiver/service di merged manifest yang harus diaudit ulang di `PERMISSIONS.md`.
