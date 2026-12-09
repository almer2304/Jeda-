# AUDIT.md — Audit Izin, Arsitektur, & Jaringan Aplikasi Jeda (T0)

Dokumen ini mencatat kondisi awal kode sumber `D:\Jeda` sebelum refactor T0–T11, diikuti ringkasan status terkini setelah seluruh perubahan diterapkan.

---

## Status Sekarang (Ringkasan Before / After Pasca T0–T11)

| Temuan Audit | Sebelum (Kondisi Awal T0) | Sekarang (Pasca T0–T11) |
|---|---|---|
| **Accessibility membaca isi layar** | `canRetrieveWindowContent="true"`; memanggil `rootInActiveWindow` & `findAccessibilityNodeInfosByText("Jeda")`. | `canRetrieveWindowContent="false"`; hanya `TYPE_WINDOW_STATE_CHANGED`; `packageNames` dibatasi dinamis. **0 hasil** grep `rootInActiveWindow` / `findAccessibilityNodeInfosByText`. Opsional (Level 3). |
| **Pengiriman `package_name` ke backend** | Otomatis mengirim `sync-locks` (`package_name`, `app_name`, `schedule_details`) & `report-forced-open` saat login. | Default **OFF** untuk pengguna solo. Toggle opt-in *"Sinkronkan aturan ke akun"* hanya mengirim payload minimal (tanpa `app_name` & jadwal detail). `report-forced-open` hanya dikirim saat ada tantangan aktif untuk paket tersebut. |
| **Workaround vendor Transsion** | `VirtualDisplay` 1×1 (`JedaFocusGuardDisplay`), `PushJobIntentService`, action palsu `QS_TILE` / `APPWIDGET_UPDATE`. | Dihapus dari `main` dan diarsipkan di branch `legacy/transsion-keepalive`. Diganti foreground service + watchdog tidak eksak + panduan autostart Transsion (Level 2). |
| **Deteksi ganda (dual-active)** | `AppMonitorService` (polling 300 ms) dan `JedaAccessibilityService` (event + loop 1000 ms) berjalan bersamaan. | Strategy pattern (`ForegroundDetector` + `DetectorSelector`): hanya satu detektor aktif (default `UsageStatsDetector` 400 ms saat layar menyala & ada aturan aktif, atau `AccessibilityDetector` bila diaktifkan). |
| **Izin yang dihapus** | Manifest memuat `QUERY_ALL_PACKAGES`, `USE_EXACT_ALARM`, `SCHEDULE_EXACT_ALARM`, `WAKE_LOCK`, dan `BIND_VPN_SERVICE`. | `QUERY_ALL_PACKAGES` diganti `<queries>`; `USE_EXACT_ALARM`, `SCHEDULE_EXACT_ALARM`, `WAKE_LOCK`, `BIND_VPN_SERVICE`, & `ACCESS_NETWORK_STATE` dihapus dari `main`. `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` dipertahankan karena dipakai `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (Level 2). |
| **Mode Demo (Juri)** | Belum ada → sempat memakai ketuk 5x. | Toggle eksplisit di Pengaturan, hanya bisa dinyalakan saat tidak ada kunci aktif, banner permanen `MODE DEMO`, kunci demo terisolasi (`isDemo`), dan tidak mempengaruhi kunci non-demo. |
| **Filter DNS (`DnsFilterService`)** | Toggle aktif di Pengaturan, meneruskan DNS ke pihak ketiga CleanBrowsing, `loadBlockedDomains()` tidak terpakai. | **Diarsipkan ke branch `legacy/dns-filter`** dan dihapus dari `main` beserta `BIND_VPN_SERVICE` dan feature flag-nya. |
| **Perhitungan Kuota** | `+1` per tick 1 detik di 2 service paralel. | Fungsi murni `QuotaTracker.calculateElapsedSeconds` berbasis selisih `SystemClock.elapsedRealtime()` (maks 3 detik/tick), hanya saat layar menyala & target di foreground; 1 pemilik tunggal (`AppMonitorService`) + unit test JUnit (`QuotaTrackerTest`). |
| **Distribusi APK** | `jeda.apk` di-commit langsung ke repo `jeda-landing-page`. | `*.apk` ditambahkan ke `.gitignore`, `jeda.apk` dilepas dari git tracking, dialihkan ke **GitHub Releases** dengan checksum SHA-256 di `README.md` & landing page. |
| **Keamanan Backend (`D:\jeda-backend`)** | IDOR `GET /challenges/:id`, OTP `Math.random()` plain tanpa batas percobaan/rate limit, `loginManual` tanpa cek email terverifikasi, JWT 30 hari tanpa revocation, CORS `*`, profil publik membocorkan `active_locks`. | IDOR diperbaiki (404 untuk non-anggota), OTP `crypto.randomInt` + SHA-256 hash + batas 5 percobaan DB + rate limit PostgreSQL, `loginManual` wajib verified, JWT 7 hari + `token_version` logout, CORS dibatasi `ALLOWED_ORIGINS`, profil publik hanya kirim `active_locks_count`, validasi `express-validator`, dan 5/5 tes `supertest` + skema OTP lulus. |
| **Device Admin & "Bodyguard" (T12)** | Meminta `BIND_DEVICE_ADMIN` (`JedaDeviceAdminReceiver`, `device_admin.xml`, `uninstall_friction_screen.dart`) dengan klaim anti-uninstall. | **Dihapus total** dari manifest, native Kotlin, UI Flutter, dokumentasi, dan landing page. Istilah diganti menjadi **Kunci Ketat** (`StrictModeGuard` berbasis `hasStrictLockActive()` saja). `NativeBridgeService` kini menangani `MissingPluginException` dengan aman. |
| **Stabilisasi & Performa (Sprint 0)** | `allowBackup` default aktif, tanpa `networkSecurityConfig`, `ErrorWidget` menyesatkan, 3 dep Flutter & `multer` backend tak terpakai, desync kuota, `SharedPreferences` dibaca/ditulis tiap 1 dtk walau layar mati, tanpa CI. | `allowBackup="false"` + `networkSecurityConfig` non-cleartext; `ErrorWidget` netral; dep & kode mati dihapus (-0,36 MB/APK); merge kuota `max(native, kiriman)` + unit test; `TamperingGuard` 30 dtk & pause saat layar mati + flush kuota periodik 8 dtk; rate limit `/auth/register` & `/auth/google` + `npm audit fix` (0 critical); CI GitHub Actions & `docs/FIELD_TEST.md` + `docs/MANUAL_TEST_S0.md`. |
| **Aturan Asimetris & `ClockGuard` (T13)** | Edit aturan langsung berlaku tanpa friksi; cooldown hapus 4 hari berdiri sendiri; evaluasi Detox/Pas/cooldown memakai `System.currentTimeMillis()` / `DateTime.now()` yang rentan ubah jam. | Gerbang kebijakan tunggal `RulePolicy` (`isLooser` bitset 7×1440, KECIL 24j / BESAR 72j, alasan tertulis, `PendingChange` fail-closed + konfirmasi 24j, cooldown 4 hari terpadu, `QuotaEntry.createdAt` nullable + `schema_version`). `ClockGuard.kt` (`trustedNow()`, `BOOT_COUNT`, sinkron header HTTP `Date` jika drift > 5 mnt). **Batasan diketahui:** lompatan maju jam sistem saat perangkat *offline* pasca reboot tidak dapat dideteksi hingga perangkat kembali online. |
| **Ketahanan Latar Belakang (Resmi)** | Tidak ada deteksi downtime service; tidak ada panel cek ketahanan per merek HP. | `ResilienceTracker.kt` mencatat `last_alive` berbasis `trustedNow` tiap 5 menit (tanpa I/O per detik) & alasan stop (`onTaskRemoved`/`onDestroy`), menampilkan pesan netral saat terhenti ≥15 mnt, serta Panel Ketahanan di Pengaturan (deteksi baterai & Mode Presisi + konfirmasi manual Autostart/Recents + panduan `Build.MANUFACTURER`) dan matriks uji A/B/C di `docs/FIELD_TEST.md` (Konfigurasi C reboot LULUS di itel S23). |
| **Tangga Izin & `unlock_attempts` (T14)** | Overlay memakai teks "Toleransi lupa X/4" & tombol Pas Darurat kuota terpisah; tidak ada riwayat niat lokal. | Satu sistem tangga 3 izin/hari × 10 menit (10/30/60 dtk, 3 dtk di Demo, peringatan streak sebelum izin ke-3, jarak min 10 mnt), satu tombol *"Minta izin buka"* di overlay, `UnlockRequestActivity` terpisah (Back → Home, isolasi rute total, cold-start terukur `322 ms` di itel S23), `TemporaryPassManager` berbasis `ClockGuard` (menampilkan *"Kamu bilang: [niat]. Waktunya selesai."* saat habis), pengecualian dialer & Jeda di app picker, tampilan izin terpakai di detail penguncian/kuota, serta SQLite `unlock_attempts` + 4 query di `docs/QUERIES.md`. |
| **Redesain Streak Lokal (Streak Tahap 2)** | Sumber streak terbelah 3 (Hive pasif, native `daily_attempt_count` 4x lokal, server `CURRENT_DATE` UTC + `report-forced-open` yang putus untuk pengguna solo & mereset jika 1 hari tak buka UI). | Sumber kebenaran tunggal lokal di SQLite v2 `daily_log` + `StreakEngine` idempoten berbasis `ClockGuard.trustedNowUtc().toLocal()` (hari bersih = ≥1 kunci aktif & `izin <= 2`; izin ke-3 memutus streak; backfill otomatis hari offline). Dashboard menampilkan streak lokal & mengirim snapshot ke `POST /api/users/me/sync-streak` saat online; aturan lama 4x UTC di backend dinonaktifkan. |
| **Orang Terpercaya, Persetujuan, & FCM (T15a–c)** | Belum ada akuntabilitas sosial; pelonggaran/izin di Mode Komitmen belum terhubung ke orang terpercaya maupun push notification. | Backend (`005_trusted_person.sql`, `policy.js`, `trusted`/`unlock-requests`/`devices` routes, `UPDATE` atomik, consume idempoten, anti-IDOR `404`, push FCM netral), FCM klien (`firebase_messaging` + `firebase_core`, fallback polling 3 dtk + notifikasi in-app, manifest merger diaudit di `PERMISSIONS.md`), `TrustedModeResolver` fail-closed, layar Orang Terpercaya / Permintaan Masuk / Status Permintaan, integrasi `UnlockRequestScreen` (izin ke-1+ di Komitmen & Detox) & `RuleChangeGate` (`loosen_rule`). **Keterbatasan diketahui:** Jeda tidak memverifikasi identitas fisik orang terpercaya; penghapusan akun orang terpercaya (`ON DELETE CASCADE`) mengakhiri hubungan tanpa masa 72 jam; reinstal aplikasi mempertahankan status Komitmen di server namun aturan lokal tidak dipulihkan tanpa opt-in sync. |
| **Heartbeat & Silent FCM Probe (T15d)** | Uninstall Jeda atau perangkat offline lama saat Mode Komitmen tidak menghasilkan notifikasi ke orang terpercaya. | Native Android `HeartbeatJobService` (`JobScheduler` periodik 4 jam, tanpa dependency baru, `device_secret` terhash SHA-256) hanya aktif di Mode Komitmen; backend `006_device_heartbeat.sql` + cron per jam (`POST /api/devices/check-heartbeats` dengan `X-Cron-Secret`) mengirim Silent FCM Probe jika perangkat diam > 8 jam. Jika token `unregistered`, mengirim notifikasi netral `device_uninstalled`; jika tidak, mengirim `device_offline` (cooldown 12 jam). **Keterbatasan diketahui:** uninstall saat perangkat *offline* baru terdeteksi setelah perangkat kembali terhubung ke internet (Google Play Services melaporkan token tidak valid). |

---

# Kondisi Awal (Sebelum T0–T11)

## 1. Pemetaan Penggunaan Setiap Izin

| Izin di `AndroidManifest.xml` | Status Saat Ini | Lokasi Pemakaian (File & Fungsi) |
|---|---|---|
| `PACKAGE_USAGE_STATS` | Wajib (Onboarding Step 1) | - `UsageStatsHelper.kt`: `getForegroundApp()` (`queryEvents`), `isPermissionGranted()` (`AppOpsManager`), `getAppUsageComparison()` (`queryUsageStats`)<br>- `AppMonitorService.kt`: `startMonitoringLoop()`<br>- `JedaAccessibilityService.kt`: `startSafetyCheckLoop()`<br>- `MainActivity.kt`: `checkUsagePermission`, `openUsageSettings`, `getAppUsageComparison` |
| `SYSTEM_ALERT_WINDOW` | Wajib (Onboarding Step 2) | - `OverlayManager.kt`: `showOverlayInternal()` (`TYPE_APPLICATION_OVERLAY`), `isPermissionGranted()` (`Settings.canDrawOverlays`)<br>- `OverlayPermissionGuard.kt`: `tick()` (memantau pencabutan izin overlay dan mengirim notifikasi peringatan)<br>- `MainActivity.kt`: `checkOverlayPermission`, `openOverlaySettings` |
| `FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_SPECIAL_USE` | Otomatis | - `AndroidManifest.xml`: `AppMonitorService` (`android:foregroundServiceType="specialUse"`), **belum** memiliki `<property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" />`<br>- `AppMonitorService.kt`: `startForegroundServiceWithNotification()` (`startForeground(1, notification)`)<br>- `MainActivity.kt` & `BootReceiver.kt`: `startForegroundService()` |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Opsional di onboarding (Step 3 punya tombol *Lewati*), tapi **tidak** memakai `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | - `MainActivity.kt`: `checkBatteryOptimization()` (`pm.isIgnoringBatteryOptimizations`), `openBatterySettings()` (mencoba `com.itel.powermanager` lalu fallback ke `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`) |
| `POST_NOTIFICATIONS` | Diminta di `MainActivity.configureFlutterEngine()` (API 33+) | - `MainActivity.kt`: `requestPermissions(POST_NOTIFICATIONS)`<br>- `AppMonitorService.kt`: notifikasi foreground service<br>- `OverlayPermissionGuard.kt`: notifikasi peringatan jika overlay dicabut<br>- `JedaDeviceAdminReceiver.kt`: `showBypassWarningNotification()` |
| `VIBRATE` | Otomatis | - Tidak ada pemanggilan `Vibrator` langsung di Kotlin/Dart. Digunakan secara tidak langsung oleh `NotificationChannel.enableVibration(true)` di `JedaDeviceAdminReceiver.kt` dan `OverlayPermissionGuard.kt`. |
| `RECEIVE_BOOT_COMPLETED` | Otomatis | - `BootReceiver.kt`: `onReceive()` mendengarkan `BOOT_COMPLETED`, `LOCKED_BOOT_COMPLETED`, `QUICKBOOT_POWERON`, `MY_PACKAGE_REPLACED`, `USER_PRESENT`, `TIME_SET`, `TIMEZONE_CHANGED`, `APPWIDGET_UPDATE`. |
| `WAKE_LOCK` | Otomatis (tidak dipakai secara eksplisit) | - **Tidak ditemukan** pemanggilan `PowerManager.newWakeLock()` di seluruh codebase Kotlin maupun Dart. (`OverlayManager.kt` memakai `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON` saat overlay tampil). |
| `QUERY_ALL_PACKAGES` | Ada di Manifest | - `MainActivity.kt`: `getInstalledApps()` (`pm.getInstalledApplications(PackageManager.GET_META_DATA)`), `getAppIcon()`<br>- `LauncherHelper.kt`: `isLauncher()` (`pm.queryIntentActivities(ACTION_MAIN + CATEGORY_HOME)`) |
| `SCHEDULE_EXACT_ALARM` & `USE_EXACT_ALARM` | Ada di Manifest (tidak ada langkah onboarding khusus) | - `BootReceiver.kt`: `scheduleExactOrFallback()` (`setAlarmClock`, `setExactAndAllowWhileIdle`, `setExact`) untuk watchdog (`7701`) dan batas jadwal (`7702`)<br>- `AppMonitorService.kt`: `scheduleImmediateRestartIfNeeded()` (`setAlarmClock` / `setExact`) |
| `BIND_DEVICE_ADMIN` | Wajib (Onboarding Step 4) | - `JedaDeviceAdminReceiver.kt`: `onDisableRequested()`<br>- `MainActivity.kt`: `checkDeviceAdminPermission`, `requestDeviceAdminPermission`, `removeDeviceAdmin`<br>- `permission_onboarding_screen.dart`: Step 4 (wajib, tidak bisa dilewati)<br>- `uninstall_friction_screen.dart`: mencabut admin sebelum uninstall<br>- `device_admin.xml`: mendeklarasikan `<force-lock />` |
| `BIND_ACCESSIBILITY_SERVICE` | Wajib (Onboarding Step 5) | - `JedaAccessibilityService.kt`: `onAccessibilityEvent()`, `startSafetyCheckLoop()`, `sendUserToHome()`<br>- `accessibility_service_config.xml`<br>- `MainActivity.kt`: `checkAccessibilityPermission`, `requestAccessibilityPermission`<br>- `permission_onboarding_screen.dart`: Step 5 (wajib, tidak bisa dilewati) |
| `BIND_VPN_SERVICE` | Sudah di balik toggle di Pengaturan (nonaktif default), namun tanpa layar penjelasan & tanpa deteksi konflik VPN / Private DNS | - `DnsFilterService.kt`: `VpnService` mengarahkan DNS ke CleanBrowsing Family Filter (`185.228.168.168`, `185.228.169.168`, IPv6 `2a0d:2a00:1::`, `2a0d:2a00:2::`)<br>- `MainActivity.kt`: `startVpnService`, `stopVpnService`, `checkVpnStatus`<br>- `AppMonitorService.kt` & `BootReceiver.kt`: menghidupkan ulang `DnsFilterService` jika `isDnsFilterEnabled == true`<br>- `settings_screen.dart`: `SwitchListTile` "Aktifkan Filter DNS Bersih" |
| `INTERNET` | Otomatis | - `api_service.dart` (Dio HTTP client ke `https://jeda-backend.vercel.app/api`)<br>- `google_sign_in` (OAuth Google) |

---

## 2. Penggunaan Accessibility Service (TERMASUK PEMBACAAN ISI LAYAR)

> **PERINGATAN TEMUAN KRITIS:** Saat ini `JedaAccessibilityService` **MEMBACA ISI LAYAR / TEKS**!

Detail di kode aktual:
1. **`accessibility_service_config.xml`**:
   - `android:canRetrieveWindowContent="true"` (mengaktifkan akses pohon tampilan/teks jendela).
   - `android:accessibilityEventTypes="typeWindowStateChanged|typeWindowsChanged"`.
   - `android:accessibilityFlags="flagDefault|flagRetrieveInteractiveWindows"`.
   - Tidak ada `android:packageNames` (menerima event dari seluruh aplikasi di HP).
2. **`JedaAccessibilityService.kt`**:
   - **Membaca isi layar/teks (baris 209–226):** Ketika `packageName == "com.android.settings"` dan `className` mengandung `DeviceAdminAdd`, `DeviceAdminSettings`, atau `SubSettings`, layanan memanggil `rootInActiveWindow` lalu `nodeInfo.findAccessibilityNodeInfosByText("Jeda")`. Jika teks `"Jeda"` ditemukan di layar, aplikasi melakukan `performGlobalAction(GLOBAL_ACTION_HOME)` dan membuka halaman peringatan.
   - **Membaca `rootInActiveWindow` secara berkala (baris 80–82 & 196–198):** Di `startSafetyCheckLoop()` (setiap 1000 ms) dan fallback `onAccessibilityEvent()`, memanggil `rootInActiveWindow?.packageName` untuk mendeteksi aplikasi foreground.
   - **Deteksi aplikasi terkunci & tracking kuota:** Memicu `overlayManager.showOverlay(packageName)` dan memanggil `BlockRulesManager.incrementQuotaUsage()`.
   - **Aksi global:** `sendUserToHome()` memanggil `performGlobalAction(GLOBAL_ACTION_HOME)`.

---

## 3. Audit Pemanggilan Jaringan & Pengiriman Data ke Server / Pihak Ketiga

> **PERINGATAN TEMUAN KRITIS:** Aplikasi **SAAT INI MENGIRIMKAN NAMA PAKET DAN DAFTAR APLIKASI YANG DIKUNCI** ke backend Jeda (`https://jeda-backend.vercel.app/api`) jika pengguna sedang login!

Semua pemanggilan jaringan ditemukan di `lib/core/services/api_service.dart` (via `dio`) dan `google_sign_in`:

1. **Pengiriman daftar aplikasi terkunci (`POST /users/me/sync-locks`)**:
   - **Lokasi:** `lib/features/dashboard/dashboard_screen.dart` baris 316–335 → `api.syncLocks(lockDataList)`.
   - **Payload yang dikirim:** `id`, **`package_name`**, **`app_name`**, `lock_type`, `start_time`, `duration_hours`, `is_active`, `focus_goal`, `description`, `schedule_details` (jam & hari jadwal).
   - **Kapan terjadi:** Otomatis setiap kali `DashboardBody._initData()` dijalankan jika `api.isLoggedIn() == true` dan ada kunci aktif.
2. **Pengiriman nama paket saat percobaan buka paksa (`POST /users/me/report-forced-open`)**:
   - **Lokasi:** `lib/features/dashboard/dashboard_screen.dart` baris 141–158 → `api.reportForcedOpen(packageName)`.
   - **Payload yang dikirim:** **`package_name`**, `locked_app_id` (opsional).
   - **Kapan terjadi:** Setiap kali event blokir (`APP_BLOCKED_EVENT`) diterima dari native saat pengguna login.
3. **Sinkronisasi tantangan (`GET /challenges/my`)**:
   - **Lokasi:** `dashboard_screen.dart` baris 340 & `gamification_screen.dart` — mengambil tantangan aktif yang berisi `packageName` untuk dimasukkan ke aturan blokir lokal.
4. **Endpoint Komunitas & Akun lainnya (`api_service.dart`)**:
   - Auth (`/auth/register`, `/auth/login`, `/auth/google`, `/auth/verify-otp`, `/auth/me`)
   - Sosial (`/users/search`, `/users/:id/profile`, `/follows/*`, `/leaderboard`, `/badges/*`, `/challenges/*`, `/notifications/*`).
5. **Riwayat pemakaian (`UsageStats`) & daftar semua aplikasi terinstal:**
   - **TIDAK dikirim ke server.** `getAppUsageComparison()` dan `getInstalledApps()` hanya diproses lokal di perangkat.
6. **SDK Analytics / Iklan pihak ketiga:**
   - **TIDAK ADA.** Tidak ditemukan Firebase Analytics, Crashlytics, AdMob, Facebook SDK, atau tracker pihak ketiga di `pubspec.yaml` maupun `android/app/build.gradle.kts`. Plugin `com.google.gms.google-services` hanya digunakan untuk `google_sign_in`.
7. **DNS pihak ketiga (jika VPN aktif):**
   - `DnsFilterService.kt` meneruskan DNS ke server publik CleanBrowsing Family Filter (`185.228.168.168` / `185.228.169.168`).

---

## 4. Mekanisme Deteksi Aplikasi Terbuka Saat Ini

Saat ini menggunakan **campuran (dual-active secara bersamaan, bukan strategy selector)**:
1. **Polling di `AppMonitorService.kt` (`startMonitoringLoop`)**:
   - Loop `while (isActive)` dengan `delay(300)` (300 ms).
   - Memanggil `UsageStatsHelper.getForegroundApp()` yang menjalankan `UsageStatsManager.queryEvents(endTime - 60000L, endTime)` setiap 300 ms.
   - **Catatan efisiensi:** Loop tetap berputar setiap 300 ms bahkan saat layar mati (meski `getForegroundApp()` mengembalikan `null` saat `!isInteractive || isKeyguardLocked`).
   - **Catatan cache:** `BlockRulesManager.isAppBlocked(pkg, context)` memanggil `loadRules(context)` yang membaca `SharedPreferences` setiap 300 ms (tidak murni cached di memori tanpa I/O prefs).
2. **Event + Polling di `JedaAccessibilityService.kt`**:
   - Event-driven via `onAccessibilityEvent()` (`TYPE_WINDOW_STATE_CHANGED` & `TYPE_WINDOWS_CHANGED`).
   - Plus polling tambahan `startSafetyCheckLoop()` setiap 1000 ms yang juga memanggil `rootInActiveWindow` dan `UsageStatsHelper.getForegroundApp()`.
3. **Keduanya berjalan paralel**: `AppMonitorService` dan `JedaAccessibilityService` sama-sama bisa memicu `overlayManager.showOverlay()` dan `BlockRulesManager.incrementQuotaUsage()` (mengandalkan debounce 850 ms di `incrementQuotaUsage` dan flag `isOverlayShowing` di `OverlayManager`).

---

## 5. Mekanisme Jadwal Kunci Dimulai & Diakhiri Saat Ini

Menggunakan **kombinasi evaluasi loop + alarm eksak**:
1. **Evaluasi aktual (mulai & berakhirnya blokir):** Dilakukan di dalam `BlockRulesManager.checkRuleBlocked(rule)` yang dipanggil pada setiap tick polling (`AppMonitorService` tiap 300 ms dan `JedaAccessibilityService` tiap 1000 ms) dengan membandingkan `Calendar.getInstance()` terhadap `startHour:startMinute`, `endHour:endMinute`, dan `days`.
2. **Alarm Eksak (`BootReceiver.kt` & `AppMonitorService.kt`):**
   - `BootReceiver.scheduleNextBoundaryAlarm()` menjadwalkan alarm eksak (`setExactAndAllowWhileIdle`) pada jam mulai jadwal berikutnya hanya untuk membangunkan `BootReceiver` → memastikan `AppMonitorService` menyala.
   - `BootReceiver.scheduleWatchdogAlarm()` dan `AppMonitorService.scheduleImmediateRestartIfNeeded()` menggunakan `setAlarmClock` / `setExactAndAllowWhileIdle` untuk menghidupkan ulang service jika mati.
   - Selain alarm, juga sudah ada `JedaKeepAliveJobService` (`JobScheduler` periodik 15 menit) dan `com.transsion.push.service.PushJobIntentService`.

---

## 6. Bahasa, Stack, & Struktur Proyek

- **Stack Utama:** **Flutter (Dart SDK `>=3.2.0 <4.0.0`)** untuk UI & business logic, dikombinasikan dengan **Android Native Kotlin** melalui `MethodChannel` (`com.mindfullock/control`) dan `EventChannel` (`com.mindfullock/app_events`).
- **State Management & Local DB:** `flutter_riverpod` + `Hive` (`LockEntry`, `QuotaEntry`, `BlockedDomain`) + `SharedPreferences` (sinkronisasi aturan JSON ke layer Kotlin Native di `JedaNativePrefs`, termasuk `DeviceProtectedStorage` untuk direct boot).
- **Android SDK:** `minSdk = 26` (Android 8.0), `targetSdk = 34` (Android 14), `compileSdk = 36`.
- **Struktur File Utama:**
  - Native Kotlin: `android/app/src/main/kotlin/com/mindfullock/app/*.kt` (+ `com/transsion/push/service/PushJobIntentService.kt`)
  - Flutter UI & Services: `lib/core/services/native_bridge_service.dart`, `lib/features/onboarding/permission_onboarding_screen.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/dashboard/dashboard_screen.dart`, `lib/features/lock_manager/add_lock_screen.dart`.

---

## 7. Temuan Tambahan & Ketidaksesuaian dengan Asumsi Dokumen (Mohon Konfirmasi)

Berikut beberapa temuan penting yang **bertentangan dengan asumsi dokumen instruksi** atau perlu keputusan Anda sebelum lanjut ke T1–T11:

1. **Pengiriman `package_name` & daftar aplikasi terkunci ke backend (`syncLocks` & `reportForcedOpen`)**:
   - Di T10 disebutkan: *"Pastikan tab Komunitas hanya mengirim data yang dibutuhkan (akun, streak, leaderboard, tantangan). **Tidak** mengirim daftar aplikasi atau riwayat pemakaian."*
   - Faktanya, saat ini `dashboard_screen.dart` mengirim `package_name`, `app_name`, dan detail jadwal lewat `POST /users/me/sync-locks` (untuk ditampilkan di profil publik/leaderboard) serta `POST /users/me/report-forced-open`.
   - **Pertanyaan:** Apakah pada T10 kita harus **menghapus/menonaktifkan pengiriman `syncLocks` dan `reportForcedOpen`** (atau menjadikannya opt-in), atau tetap dibiarkan hanya untuk tantangan komunitas?
2. **Accessibility saat ini membaca teks layar (`findAccessibilityNodeInfosByText("Jeda")`)**:
   - Di T3 diminta `canRetrieveWindowContent="false"` dan tidak boleh membaca teks layar. Artinya logika anti-uninstall di `JedaAccessibilityService` yang mencari teks `"Jeda"` akan dihapus dan digantikan oleh mekanisme strict-mode T4 (memblokir paket Settings/installer secara dinamis saat strict mode aktif).
3. **Workaround vendor spesifik di kode native (potensi red flag penilaian keamanan juri)**:
   - `AppMonitorService.kt` membuat `VirtualDisplay` 1x1 piksel (`createVirtualDisplay("JedaFocusGuardDisplay")`) sebagai trik keep-alive.
   - `AndroidManifest.xml` mendaftarkan service palsu `com.transsion.push.service.PushJobIntentService` dan menyamar sebagai `ACTION_APPWIDGET_UPDATE` / `QS_TILE` untuk membypass policy vendor Transsion/Itel.
   - `MainActivity.kt` (`openBatterySettings`) memanggil `com.itel.powermanager.PowerManagerActivity`.
   - **Catatan:** Hal-hal ini berisiko menurunkan nilai **Keamanan Aplikasi** & **Kerapihan Code** saat juri meninjau source code di GitHub. Apakah ingin dirapikan juga atau dibiarkan di luar lingkup refactor?
4. **Stack adalah Flutter + Kotlin Native**:
   - Onboarding (T5), toggle VPN (T7), opt-in Device Admin & Mode Demo (T6), serta panduan vendor (T8) akan diimplementasikan di **Flutter (Dart)** yang berkomunikasi lewat `MethodChannel` dengan implementasi **Kotlin Native** (`ForegroundDetector`, `DetectorSelector`, `UsageStatsDetector`, `AccessibilityDetector`, dll.).
5. **Bug kecil yang ditemukan saat audit (dicatat sesuai aturan bagian 6)**:
   - `DnsFilterService.loadBlockedDomains()` membaca `flutter_blocked_domains` dari `SharedPreferences` tetapi hasilnya tidak pernah dipakai; VPN hanya mengatur DNS ke CleanBrowsing.
   - `MainActivity.kt` baris 455 tidak memanggil `unregisterReceiver(blockEventReceiver)` untuk global receiver yang didaftarkan di baris 125 (hanya unregister `LocalBroadcastManager`), berpotensi menyebabkan `IntentReceiverLeaked` saat Activity dihancurkan.
6. **Risiko keandalan di perangkat Transsion (HiOS / XOS / itelOS) setelah penghapusan workaround**:
   - Arsip workaround Transsion (`PushJobIntentService`, `VirtualDisplay` 1x1, action `QS_TILE` / `APPWIDGET_UPDATE`) dipindahkan ke branch `legacy/transsion-keepalive`.
   - Pada branch `main`, mesin kebijakan latar belakang agresif Transsion (Griffin / Smart Manager) berpotensi menghentikan `AppMonitorService` saat layar mati lama atau setelah reboot jika pengguna belum mengaktifkan **Auto-start** dan **Unrestricted Battery** secara manual.
   - Mitigasi standar: `AppMonitorService` sebagai foreground service + watchdog alarm tidak eksak (`setAndAllowWhileIdle`) + `JobScheduler` standar + panduan autostart khusus Transsion (HiOS/XOS/itel) pada onboarding Level 2 (T8).


---

## 8. Hasil Scan Riwayat Git (Secret, Keystore, API Key, & URL Sensitif)

*Catatan: `gitleaks` tidak terpasang di mesin ini; pemindaian dilakukan langsung pada seluruh riwayat commit (`git log --all --full-history` & `git log --all -S`). **Tidak ada** riwayat git yang diubah/dihapus tanpa konfirmasi.*

| Pola / File yang Dipindai | Hasil di Riwayat Git | Detail & Rekomendasi |
|---|---|---|
| `*.jks`, `*.keystore`, `key.properties`, `.env*` | **0 temuan (BERSIH)** | File keystore dan `key.properties` tidak pernah masuk ke riwayat git. |
| Password keystore | **0 temuan (BERSIH)** | Tidak ditemukan di riwayat git. |
| `storePassword` | 1 commit (`c0224d0`) | Hanya nama properti `keystoreProperties.getProperty("storePassword")` di `build.gradle.kts` (bukan nilai password). |
| `android/app/google-services.json` (`AIza...`) | **Ditemukan** di commit `2394ba4` *(masih terlacak di `main`)* | Berisi Firebase Android Client API Key & OAuth Client ID. Di Android, nilai ini adalah identifier klien publik (bukan secret server), namun disarankan membatasi API Key berdasarkan Package Name + SHA-1 di Google Cloud Console. |
| `googleServerClientId` (`*.apps.googleusercontent.com`) | **Ditemukan** di commit `2394ba4` (`lib/core/constants/api_constants.dart`) | Public OAuth 2.0 Web Client ID untuk `google_sign_in` (bukan client secret). |
| `ngrok` | **Ditemukan** di commit `2394ba4` (`api_constants.dart` & `api_service.dart`) | Header `'ngrok-skip-browser-warning': 'true'` dan komentar URL dev lama (Base URL produksi saat ini: `https://jeda-backend.vercel.app/api`). |

---

## 9. Verifikasi Grep API Aksesibilitas Terlarang

Pemindaian seluruh kode sumber pada `D:\Jeda\android\app\src` dan `D:\Jeda\lib`:
- `rootInActiveWindow`: **0 hasil**
- `findAccessibilityNodeInfosByText`: **0 hasil**

---

## 10. Hasil Pengujian (Otomatis & 8 Skenario Uji Bagian 7)

### A. Pengujian Otomatis (Lulus di Mesin Build)
- `flutter analyze`: **LULUS (0 issues)**
- `flutter test test/schedule_evaluation_test.dart`: **LULUS (4/4 test passed)** — mencakup jadwal hari yang sama, jadwal lintas tengah malam (`22:00–06:00`), wrap-around Minggu→Senin (`weekday 7 → 1`), dan deteksi konflik overlap lintas tengah malam.

### B. 8 Skenario Uji Manual di Perangkat / Emulator
*Status lingkungan saat audit dijalankan (2026-12-02): `adb devices` tidak mendeteksi perangkat fisik yang terhubung dan `flutter emulators` tidak menemukan AVD image terpasang di mesin build. Tabel di bawah disiapkan untuk pencatatan langsung saat pengujian di HP/emulator Android 11, 14, dan 15:*

| # | Skenario Uji | Status | Perangkat & Versi Android | Latensi Deteksi (ms) | Catatan |
|---|---|---|---|---|---|
| 1 | Instal bersih, selesaikan Level 1 (< 1 menit), buat kunci kuota, buka app terkunci → overlay muncul | **Menunggu HP/AVD** | — | UsageStats: `___ ms` / A11y: `___ ms` | Siap diuji dengan APK rilis terbaru |
| 2 | Kunci terjadwal mulai & berakhir sesuai jam (termasuk lintas tengah malam) | **Unit Test LULUS** / Manual Menunggu HP | — | — | Logika jadwal lulus 4/4 unit test |
| 3 | Reboot HP → aturan pulih otomatis (`BootReceiver`) | **Menunggu HP/AVD** | — | — | — |
| 4 | Mode pesawat → 3 mode kunci inti tetap jalan 100% offline | **Menunggu HP/AVD** | — | — | — |
| 5 | Cabut izin overlay / Usage Access → notifikasi peringatan lokal muncul (`TamperingGuard`) | **Menunggu HP/AVD** | — | — | — |
| 6 | Strict mode tanpa Accessibility → membuka Pengaturan memunculkan overlay (`StrictModeGuard`) | **Menunggu HP/AVD** | — | — | — |
| 7 | Aktifkan lalu nonaktifkan Accessibility (Mode Presisi) → tanpa crash & fitur inti tetap jalan | **Menunggu HP/AVD** | — | — | — |
| 8 | Daftar pemilih aplikasi lengkap di Android 11+ tanpa `QUERY_ALL_PACKAGES` | **Menunggu HP/AVD** | — | — | — |
