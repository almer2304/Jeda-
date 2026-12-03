# PLAN_T12_T15.md — Rencana Implementasi T12–T15

Dokumen ini disusun sebelum mengubah kode apa pun (Aturan 0.1), berisi jawaban faktual atas 6 pertanyaan Bagian 2 dan rencana kerja rinci untuk **T12, T13, T14, dan T15**. Implementasi baru akan dimulai setelah dokumen ini disetujui.

---

## Bagian A — Jawaban 6 Pertanyaan Audit Awal (Bagian 2)

### 1. Penyimpanan Model Aturan Kunci & Sinkronisasi ke Native
- **Lokal Flutter (Hive):** Disimpan di [`lib/core/services/storage_service.dart`](file:///D:/Jeda/lib/core/services/storage_service.dart) menggunakan 4 Hive box:
  - `lock_entries` (`Box<LockEntry>`, `typeId: 0`): `id`, `packageName`, `appName`, `startTime`, `durationHours`, `isActive`, `isScheduled`, `scheduledStart/End/Days`, `intervalsJson` (serialisasi `ScheduleInterval`), `focusGoal`, `description`.
  - `quota_entries` (`Box<QuotaEntry>`, `typeId: 2`): `id`, `groupName`, `packageNames`, `dailyQuotaMinutes`, `usedTodaySeconds`, `lastResetDate`, `emergencyTickets`, `activeEmergencyUntil`, dll.
  - `user_stats` (`Box`): menyimpan `onboarding_done`, `hours_saved`, `streak_days`, `last_lock_deletion_millis`, `demo_mode_enabled`, `demo_item_ids`, `cloud_rule_sync_enabled`.
  - `blocked_domains` (`Box<BlockedDomain>`, `typeId: 1`): sisa fitur domain (tidak aktif).
- **Sinkronisasi ke Native Kotlin:** `StorageService.getActiveRules()` mengonversi seluruh `LockEntry` & `QuotaEntry` menjadi `List<Map<String, dynamic>>` → dikirim via `MethodChannel('com.mindfullock/control')` (`startMonitoring` / `updateBlockedList`) di `NativeBridgeService` → `MainActivity.kt` menserialisasi ke JSON string → disimpan oleh `BlockRulesManager.saveBlockedRulesJson()` ke **`SharedPreferences("JedaNativePrefs")`** (pada kedua storage: Credential-Encrypted & Device-Protected untuk direct boot) dan di-cache di memori `BlockRulesManager.blockedRules`.

### 2. Implementasi Aturan "Hapus 1 Penguncian per 4 Hari" Saat Ini
- Berada di [`lib/core/services/storage_service.dart`](file:///D:/Jeda/lib/core/services/storage_service.dart) baris 284–355:
  - Konstanta `deletionCooldownDuration = Duration(days: 4)`.
  - Key `_statsBox.get('last_lock_deletion_millis')`.
  - Method: `getLastDeletionTime()`, `canDeleteLockNow({String? itemId})` (melewati cooldown hanya untuk `isDemoLock(itemId)`), `getRemainingDeletionCooldown()`, `recordLockDeletion()`.
- Dipanggil di [`lib/features/dashboard/dashboard_screen.dart`](file:///D:/Jeda/lib/features/dashboard/dashboard_screen.dart) pada `_showLockDetailModal`, `_confirmDeleteLock`, `_showQuotaDetailModal`, dan `_confirmDeleteQuota`.

### 3. Mekanisme Notifikasi & Firebase Messaging Saat Ini
- **Backend (`/api/notifications`):** [`src/services/notification.service.js`](file:///D:/jeda-backend/src/services/notification.service.js) hanya melakukan `INSERT`/`SELECT`/`UPDATE` pada tabel PostgreSQL `notifications` (in-app notifications).
- **Klien Flutter:** Menggunakan **polling manual / pull-to-refresh** via `api.getNotifications(limit: 30)` saat membuka tab Komunitas (`gamification_screen.dart`).
- **Firebase Messaging (`firebase_messaging`):** **Belum dipakai** di `pubspec.yaml` maupun `D:\jeda-backend` (sejauh ini `firebase-admin` di backend hanya dipakai untuk verifikasi token `google_sign_in`).

### 4. Mekanisme UI Overlay Saat Ini & Input Teks
- [`OverlayManager.kt`](file:///D:/Jeda/android/app/src/main/kotlin/com/mindfullock/app/OverlayManager.kt) membangun `LinearLayout` native murni dan menempelkannya lewat `WindowManager.addView(..., TYPE_APPLICATION_OVERLAY)` dengan flag `FLAG_NOT_TOUCH_MODAL | FLAG_LAYOUT_IN_SCREEN | FLAG_KEEP_SCREEN_ON`.
- **Tidak cocok untuk input teks (`EditText`):** Jendela overlay `WindowManager` sering bermasalah dengan fokus keyboard lunak (IME), penutupan back-button, dan perilaku vendor Android 12–15.
- **Keputusan arsitektur (sesuai T14b):** Tombol *"Minta izin buka"* pada overlay akan meluncurkan **Activity khusus** (`UnlockRequestActivity` atau rute Flutter khusus) yang memiliki fokus keyboard penuh dan dapat dimulai dari background karena aplikasi sudah memiliki izin `SYSTEM_ALERT_WINDOW`.

### 5. Skema Database Backend Saat Ini & Nomor Migrasi Terakhir
- **Nomor migrasi terakhir:** `004_fix_otp_column.sql` (setelah penyesuaian butir 1: `001_manual_auth_otp.sql`, `002_performance_indexes.sql`, `003_security_hardening.sql`, `004_fix_otp_column.sql`). Migrasi berikutnya untuk T15 adalah **`005_trusted_person.sql`**.
- **Skema tabel inti saat ini** (dari `SUPABASE_FULL_SETUP.sql` + `003` + `004`):
  - `users`: `id (uuid PK)`, `firebase_uid`, `email`, `username`, `display_name`, `password_hash`, `avatar_url`, `bio`, `is_email_verified`, `otp_code (text — telah diperbaiki di SUPABASE_FULL_SETUP.sql + 004_fix_otp_column.sql + tes schema_otp.test.js)`, `otp_expires`, `otp_attempts (int)`, `token_version (int)`, `total_points`, `total_forced_opens`, `longest_streak_days`, `current_streak_days`, `last_streak_date`, `created_at`, `updated_at`.
  - `follows`: `id (uuid PK)`, `follower_id (FK users)`, `following_id (FK users)`, `created_at`, unique `(follower_id, following_id)`.
  - `challenges`: `id (uuid PK)`, `creator_id (FK users)`, `title`, `description`, `package_name`, `app_name`, `duration_hours`, `max_forced_opens`, `challenge_type`, `status`, `start_time`, `end_time`, `min_participants`, `max_participants`, `points_reward`, `created_at`.
  - `notifications`: `id (uuid PK)`, `user_id (FK users)`, `type (varchar(50))`, `title`, `body`, `data (jsonb)`, `is_read`, `created_at`.
  - Tabel tambahan: `locked_apps`, `forced_opens`, `points_transactions`, `badges`, `user_badges`, `challenge_participants`, `challenge_forced_opens`, `auth_rate_limits`.

### 6. Inventaris Lengkap Referensi Device Admin & "Bodyguard"
- **Repo `D:\Jeda` (14 file):**
  - *Kode Native (hapus/ubah):* `AndroidManifest.xml`, `JedaDeviceAdminReceiver.kt` (hapus), `res/xml/device_admin.xml` (hapus), `MainActivity.kt` (hapus handler `checkDeviceAdminPermission`, `requestDeviceAdminPermission`, `removeDeviceAdmin`, `JEDA_ADMIN_DISABLE_REQUESTED`), `StrictModeGuard.kt` (hapus pengecekan `DevicePolicyManager`).
  - *Kode Flutter (hapus/ubah):* `lib/core/services/native_bridge_service.dart`, `lib/features/dashboard/dashboard_screen.dart` (hapus dialog `ADMIN_DISABLE_REQUESTED` & import `uninstall_friction_screen.dart`), `lib/features/onboarding/feature_walkthrough_screen.dart`, `lib/features/onboarding/permission_onboarding_screen.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/settings/uninstall_friction_screen.dart` (hapus).
  - *Dokumen:* `README.md`, `PERMISSIONS.md`, `AUDIT.md` (pertahankan hanya sebagai catatan sejarah di `AUDIT.md`).
- **Repo `D:\jeda-landing-page\web` (8 file):**
  - `index.html`, `src/App.jsx`, `src/components/ApkGuide.jsx`, `src/components/ComparisonMatrix.jsx`, `src/components/Faq.jsx`, `src/components/Features.jsx`, `src/components/Hero.jsx`, `src/components/InteractiveSimulator.jsx`, `src/components/PhilosophySection.jsx`.

---

## Bagian B — Rencana Implementasi per Tugas

### T12 — Hapus Device Admin Total
- **Sub-commit 1 (Native & Manifest):** Hapus `JedaDeviceAdminReceiver.kt`, `device_admin.xml`, `<receiver>` & `BIND_DEVICE_ADMIN` dari `AndroidManifest.xml`, bersihkan handler Device Admin & broadcast `JEDA_ADMIN_DISABLE_REQUESTED` di `MainActivity.kt`, perbarui `StrictModeGuard.kt` agar hanya bergantung pada sesi kunci ketat (`hasStrictLockActive()`).
- **Sub-commit 2 (Flutter UI & Bridge):** Hapus method Device Admin di `native_bridge_service.dart`, hapus `uninstall_friction_screen.dart` & rujukannya di `dashboard_screen.dart` & `settings_screen.dart`, ganti istilah "Bodyguard" menjadi **"Kunci Ketat"** di seluruh UI (`feature_walkthrough_screen.dart`, `permission_onboarding_screen.dart`, `settings_screen.dart`).
- **Sub-commit 3 (Dokumen & Landing Page):** Perbarui `README.md` (tambahkan 1 baris catatan migrasi untuk penguji build lama agar mencabut admin sebelum update), `PERMISSIONS.md`, `AUDIT.md`, dan seluruh 9 file di `D:\jeda-landing-page\web` agar tidak ada sisa "Bodyguard", Device Admin, maupun klaim "tidak bisa dihapus".
- **Verifikasi:** `gradlew :app:processReleaseManifest` (pastikan nihil `BIND_DEVICE_ADMIN`), `git grep -i "bodyguard\|device.admin\|DeviceAdmin"`, `flutter analyze`, semua unit test. **Berhenti & laporkan setelah T12.**

---

### T13 — Aturan Asimetris, Mode Mandiri, & `ClockGuard`
- **T13a — `isLooser` (fungsi murni, Dart):**
  - Buat `lib/core/policy/rule_policy.dart`:
    - Representasi jadwal: `List<bool>` / `Uint8List` berukuran `7 * 1440 = 10080` bit menandai menit terblokir per aplikasi.
    - Fungsi murni `isLooser(oldRules, newRules)` + `computeEffectiveAt(nowUtc, activeWindowEndUtc, isDemoMode)` (24 jam normal; 1 menit di Mode Demo).
    - Unit test lengkap di `test/rule_policy_test.dart`.
- **T13b — `PendingChange` & Penerapan (Fail-Closed, Jalur Tunggal dengan Hapus Kunci):**
  - Buat `lib/core/models/pending_change.dart` & simpan di box Hive lokal `pending_changes`.
  - **Jalur kebijakan tunggal:** Jadikan **"hapus kunci"** bagian dari alur pelonggaran `PendingChange`. Satukan `canDeleteLockNow` / cooldown 4 hari dengan `PendingChange` menjadi satu jalur kebijakan (tidak ada dua sistem paralel).
  - Perubahan dalam 5 menit sejak dibuat → langsung berlaku; lebih ketat → langsung berlaku; lebih longgar (termasuk hapus kunci) → wajib niat ≥15 karakter, simpan `PendingChange` (Mandiri: `effective_at = max(trustedNow + 24j, akhir jendela aktif)`, tetap hormati batas maks. 1 pelonggaran per 4 hari; Komitmen: status pending butuh persetujuan T15). Mode Demo: 24 jam → 1 menit; 72 jam → 2 menit.
  - **Keputusan Fail-Closed:** `PendingChange` jatuh tempo diterapkan di Dart saat aplikasi dibuka/resumed (`DashboardScreen` init/resume). Jika aplikasi tidak dibuka, aturan lama tetap aktif di native.
- **T13c — `ClockGuard` (Kotlin Native + MethodChannel):**
  - Buat `android/app/src/main/kotlin/com/mindfullock/app/ClockGuard.kt`:
    - Simpan jangkar `(anchorWallUtc, anchorElapsedMs, bootCount, lastTrustedUtc)` di `SharedPreferences` (CE + DP).
    - Dalam satu boot: `anchorWallUtc + (elapsedNow - anchorElapsedMs)`; pasca reboot: `max(wallNow, lastTrustedUtc)`.
    - Catat event `ACTION_TIME_CHANGED`, `ACTION_DATE_CHANGED`, `ACTION_TIMEZONE_CHANGED` di `BootReceiver.kt`.
    - Sinkronisasi waktu server via header HTTP `Date` dari `ApiService` (jika selisih > 5 menit, perbarui jangkar `ClockGuard`).
    - Ekspos `getTrustedNowUtc()` & `syncServerTimeUtc()` lewat `MainActivity.kt` & `NativeBridgeService`.
    - Unit test JUnit `ClockGuardTest.kt` dengan clock palsu (jam maju, jam mundur, reboot, ganti zona waktu).
  - Catat batasan (lompatan maju jam saat offline pasca reboot) di `AUDIT.md`.
- **Verifikasi:** `flutter analyze`, `flutter test`, `gradlew :app:testDebugUnitTest`, update `PERMISSIONS.md` & `AUDIT.md`. **Berhenti & laporkan setelah T13.**

---

### T14 — Tangga Friksi, Niat Tertulis, & `unlock_attempts`
- **Dependency baru:** `sqflite` + `path` (dipilih dibanding `drift` karena jauh lebih ringan, tidak menambah `build_runner` codegen berat, punya `onCreate`/`onUpgrade` berversi bawaan untuk tabel analitik SQLite murni, serta mendukung query SQL analitik eksplisit untuk `docs/QUERIES.md`).
- **T14a — Mesin Tangga (fungsi murni):**
  - Buat `lib/core/policy/friction_ladder.dart` (semua konstanta di satu tempat): `ladderFor(attemptNoToday, hourOfDay, mode, category, isDemoMode)` dengan modifier pukul ≥23:00 (+1 tingkat) dan kategori game/sosmed (+1 tingkat), Mode Demo (jeda napas → 3 detik), serta Detox penuh → `blocked`.
  - Buat `lib/core/policy/intent_validator.dart` (≥15 karakter, ≥3 kata, tolak teks berulang seperti `"aaaaaaa"` atau `"tes tes tes"`).
- **T14b — Alur Activity & `TemporaryPass`:**
  - Di `OverlayManager.kt`: ganti/tambahkan tombol *"Minta izin buka"* (nonaktif untuk detox penuh) yang meluncurkan Activity Flutter/dedicated route `/unlock-request` dengan `packageName` target.
  - **Isolasi rute & pengukuran latensi:** Ukur latensi cold start saat Activity Flutter diluncurkan dari overlay (dalam ms), laporkan, dan usulkan mitigasi (warm engine / splash native) jika >1 detik. Pastikan Activity tersebut **tidak dapat** mengarahkan pengguna ke layar edit aturan sebelum izin diberikan.
  - Layar Flutter `lib/features/lock_manager/unlock_request_screen.dart`: hitung mundur jeda napas (3 detik di Mode Demo), tampilkan riwayat niat sebelumnya (permintaan ke-3), kolom input niat + pemberitahuan privasi lokal, pilihan durasi sesuai tangga.
  - Native `TemporaryPass` di `BlockRulesManager.kt`: simpan `(packageName, expiresAtUtc, intentText, grantedMinutes)` berbasis `ClockGuard.trustedNow()`. Detektor tidak memblokir selama pas aktif; saat habis, `OverlayManager.kt` menampilkan ulang overlay dengan pesan *"Kamu bilang: [niat], [X] menit."* Kuota tetap bertambah selama pas aktif.
  - Pengecualian daftar pilih aplikasi di `MainActivity.kt`: saring aplikasi telepon/dialer (`ACTION_DIAL`) & Jeda sendiri.
- **T14c — SQLite `unlock_attempts` & `docs/QUERIES.md`:**
  - Buat `lib/core/services/unlock_attempts_db.dart` (migrasi berversi `v1`) dengan tabel `unlock_attempts` dan indeks `(created_at_utc)`, `(package_name)`, `(local_hour)`.
  - Buat `docs/QUERIES.md` mendokumentasikan 4 query agregat beserta alasan indeksnya.
  - Unit test di `test/friction_ladder_test.dart` & `test/unlock_attempts_queries_test.dart`.
- **Verifikasi:** `flutter analyze`, seluruh unit test, update `PERMISSIONS.md` & `AUDIT.md`. **Berhenti & laporkan setelah T14 (sebelum memulai T15).**

---

### T15 — Persetujuan Orang Terpercaya (+ Heartbeat)
- **T15a — Backend (`D:\jeda-backend`, migrasi `005_trusted_person.sql`):**
  - Buat tabel `trusted_relations`, `unlock_requests`, dan `devices`.
  - Endpoint `POST /api/trusted/invite` (hanya mutual follow), `POST /api/trusted/:id/respond`, `POST /api/trusted/:id/remove` (72 jam `pending_removal`, 2 menit di Mode Demo), `POST /api/unlock-requests` (maks 5/hari, 15 mnt TTL), `GET /api/unlock-requests/incoming`, `GET /api/unlock-requests/:id`, `POST /api/unlock-requests/:id/decision`, `POST /api/unlock-requests/:id/consume` (idempoten, sekali pakai).
  - Tes `supertest` 3 akun (`pemilik`, `orang terpercaya`, `orang lain`) di `tests/trusted_person.test.js`.
  - Perbarui `DEPLOY_CHECKLIST.md` dengan urutan migrasi `005`.
- **T15b — Notifikasi FCM + Cadangan Polling & DB Notifications:**
  - Dependency baru: `firebase_messaging` (diperlukan untuk membangunkan HP orang terpercaya saat aplikasi tertutup; isi push netral *"Ada permintaan baru di Jeda."* tanpa menyertakan alasan/niat).
  - Kredensial FCM (service account) hanya lewat environment variable; tambahkan baris di tabel `notifications` sebagai cadangan jika push tidak tersedia. Catat penyimpanan token FCM di `PERMISSIONS.md`.
  - Cadangan polling `GET /api/unlock-requests/:id` tiap 3 detik saat layar status permintaan terbuka.
- **T15c — Klien Flutter (`Orang Terpercaya` & Alur Persetujuan):**
  - Layar `lib/features/trusted/trusted_person_screen.dart` & `incoming_requests_screen.dart`.
  - Fail-closed saat offline/kedaluwarsa; mode otomatis `komitmen` jika ada relasi `active`, selain itu `mandiri`.
- **T15d — Heartbeat (opsional; gerbang cakupan 14 Des):**
  - Dependency baru: `androidx.work:work-runtime-ktx` (native Kotlin `WorkManager` periodik ≥15 menit karena Flutter engine tidak selalu aktif di background).
  - Token perangkat berlingkup sempit (`device_token` terpisah dari JWT user), `POST /api/devices/heartbeat {device_id, status, app_version}`, `TamperingGuard` ping `DEGRADED`, endpoint `GET /api/internal/check-heartbeats` dengan `CRON_SECRET`, pesan netral *"Belum ada kabar dari Jeda di HP [nama] sejak [jam]."*
  - Pemicu jadwal: **GitHub Actions cron terjadwal** dengan `CRON_SECRET` di GitHub Secrets. Catat di `AUDIT.md` risiko jeda eksekusi GitHub Actions dan kemungkinan workflow dinonaktifkan otomatis jika repo tidak aktif 60 hari.
  - **Gerbang cakupan:** Jika T15a–c belum selesai E2E di dua akun pada 14 Desember, T15d (Heartbeat) dipotong.

---

## Ringkasan Dependency Baru yang Diantisipasi

| Tugas | Paket | Alasan |
|---|---|---|
| T14 | `sqflite` + `path` (Flutter) | Tabel analitik relasional `unlock_attempts` dengan migrasi berversi & query agregat SQL. |
| T15b | `firebase_messaging` (Flutter) | Push FCM berpayload netral untuk membangunkan perangkat orang terpercaya. |
| T15d | `androidx.work:work-runtime-ktx` (Android) | Periodic heartbeat native ≥15 menit yang andal tanpa menghidupkan Flutter engine. |
