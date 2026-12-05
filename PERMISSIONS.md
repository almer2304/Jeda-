# PERMISSIONS.md — Transparansi & Arsitektur Izin Jeda

Dokumen ini menjelaskan seluruh izin Android yang dideklarasikan oleh aplikasi **Jeda** (`com.mindfullock.app`), tingkatan prioritasnya, kapan diminta, perilaku aplikasi jika ditolak, serta alternatif teknis yang dipertimbangkan.

---

## 1. Filosofi Izin Bertingkat (Just-in-Time)

Jeda menerapkan prinsip **least privilege** dengan 3 tingkatan izin:
- **Level 1 (Wajib — Inti):** Hanya 3 izin minimum agar ketiga mode penguncian (Detox Penuh, Kunci Terjadwal, Kuota Harian) berjalan 100% lokal di perangkat.
- **Level 2 (Stabilitas — Opsional):** Disarankan agar sistem vendor agresif tidak mematikan layanan latar belakang, namun **boleh dilewati** dan tidak memblokir penggunaan aplikasi.
- **Level 3 (Opt-in per Fitur):** Tidak diminta saat onboarding awal. Hanya diminta secara eksplisit dengan dialog penjelasan ketika pengguna mengaktifkan fitur terkait di dalam aplikasi.

---

## 2. Tabel Rinci Seluruh Izin

| Izin | Level | Alasan Dibutuhkan | Kapan Diminta | Perilaku Jika Ditolak / Dicabut | Alternatif yang Dipertimbangkan |
|---|---|---|---|---|---|
| `PACKAGE_USAGE_STATS` | **Level 1 (Wajib)** | Mendeteksi aplikasi foreground secara lokal (`UsageStatsDetector` tiap 400 ms saat layar menyala) dan menghitung durasi pemakaian kuota harian. | Wizard Onboarding (Level 1) | Onboarding tidak lanjut sebelum aktif. Jika dicabut saat sesi fokus aktif, `TamperingGuard` menampilkan notifikasi peringatan lokal. | `ActivityManager.getRunningTasks` sudah deprecated sejak Android 5.0; `UsageStatsManager` adalah API standar resmi. |
| `SYSTEM_ALERT_WINDOW` | **Level 1 (Wajib)** | Memunculkan layar jeda bernapas (*mindful pause*) di atas aplikasi terkunci (`OverlayManager`). | Wizard Onboarding (Level 1) | Onboarding tidak lanjut sebelum aktif. Jika dicabut saat sesi aktif, `OverlayPermissionGuard` & `TamperingGuard` mengirim notifikasi peringatan lokal. | Meluncurkan `Activity` biasa dari background diblokir Android 10+ (Background Activity Launch restrictions). |
| `POST_NOTIFICATIONS` | **Level 1 (Wajib)** | Menampilkan notifikasi senyap foreground service, status kuota, dan peringatan lokal jika izin dicabut. | Wizard Onboarding (Level 1) / API 33+ | Layanan tetap bisa berjalan namun notifikasi peringatan tampering tidak dapat ditampilkan oleh sistem. | Tidak ada alternatif di Android 13+ untuk menampilkan notifikasi foreground/alert. |
| `FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_SPECIAL_USE` | **Otomatis (Manifest)** | Menjalankan `AppMonitorService` secara transparan di latar belakang dengan subtype `on_device_app_blocker_and_screen_time_monitor`. | Otomatis saat instal | — | `WorkManager` saja memiliki interval minimum 15 menit sehingga tidak bisa mendeteksi pembukaan aplikasi secara real-time. |
| `RECEIVE_BOOT_COMPLETED` | **Otomatis (Manifest)** | Memulihkan aturan kunci aktif setelah perangkat di-*restart* (`BootReceiver`). | Otomatis saat instal | — | Tanpa ini, pengguna cukup me-restart HP untuk membatalkan semua kunci aktif. |
| `VIBRATE` | **Otomatis (Manifest)** | Umpan balik getar ringan pada notifikasi peringatan keamanan. | Otomatis saat instal | — | Opsional, izin normal tanpa risiko privasi. |
| `INTERNET` | **Otomatis (Manifest)** | Hanya untuk fitur opsional tab **Komunitas** (login akun, leaderboard, tantangan teman). Ketiga mode kunci inti bekerja **100% offline**. | Otomatis saat instal | Mode pesawat/offline: semua kunci tetap berjalan penuh; tab Komunitas menampilkan pesan ramah offline. | Tidak ada alternatif untuk fitur komunitas cloud. |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | **Level 2 (Opsional)** | Diperlukan oleh intent langsung `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` pada `MainActivity.openBatterySettings` (dipertahankan untuk UX juri/APK; untuk Play Store perlu diganti ke `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`). | Wizard Onboarding (Level 2) / Pengaturan | **Tidak memblokir.** Aplikasi tetap berjalan penuh; watchdog tidak eksak (`setAndAllowWhileIdle` + `JobScheduler` 15 menit) akan menghidupkan ulang service dengan toleransi beberapa menit jika dimatikan sistem. | `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` untuk rilis Play Store. |
| `BIND_ACCESSIBILITY_SERVICE` | **Level 3 (Opt-in)** | **Mode Presisi:** deteksi event `TYPE_WINDOW_STATE_CHANGED` yang lebih cepat dibanding polling `UsageStats`. `canRetrieveWindowContent="false"`, `packageNames` dibatasi dinamis hanya ke aplikasi terkunci (+ Settings/installer saat strict mode). **Tidak pernah membaca teks/isi layar.** | Hanya saat pengguna mengaktifkan Mode Presisi di Pengaturan | Aplikasi tetap berfungsi penuh menggunakan `UsageStatsDetector` (default) dan `StrictModeGuard` dinamis tanpa Accessibility. | `UsageStatsDetector` (polling 400 ms) dijadikan default agar pengguna tidak wajib melewati Restricted Settings Android 13/14. |
| `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `com.google.android.c2dm.permission.RECEIVE` *(Merged via `firebase_messaging` — T15b)* | **Otomatis (Merged Manifest)** | Dibutuhkan oleh Firebase Cloud Messaging (`FlutterFirebaseMessagingReceiver`, `FirebaseInstanceIdReceiver`, `FlutterFirebaseMessagingBackgroundService`, `FirebaseMessagingService`) untuk membangunkan HP **Orang Terpercaya** saat ada undangan/permintaan persetujuan baru. Tidak dihapus agar FCM berfungsi normal. | Otomatis saat instal | Jika layanan Google Play tidak tersedia atau izin notifikasi ditolak, Jeda tetap berjalan normal lewat **polling (tiap 3 detik di layar status) & daftar notifikasi dalam aplikasi**. | Polling murni tanpa FCM tidak bisa membangunkan HP orang terpercaya saat aplikasi tertutup. |

---

## 3. Izin yang Telah Dihapus dari Manifest

1. **`QUERY_ALL_PACKAGES` → Dihapus**, diganti `<queries>` deklaratif (`ACTION_MAIN` + `CATEGORY_LAUNCHER`, `CATEGORY_HOME`, `SETTINGS`, `ACTION_DELETE`).
2. **`USE_EXACT_ALARM` & `SCHEDULE_EXACT_ALARM` → Dihapus**, diganti evaluasi jadwal langsung di loop `AppMonitorService` + watchdog tidak eksak (`setAndAllowWhileIdle` & `JobScheduler` 15 menit).
3. **`WAKE_LOCK` & `ACCESS_NETWORK_STATE` (dari manifest sumber utama) → Dihapus dari `AndroidManifest.xml` aplikasi** karena kode lokal Jeda tidak memakai `PowerManager.newWakeLock()`. *(Catatan T15b: kedua izin ini masuk kembali **khusus melalui manifest merger** dari plugin `firebase_messaging` / Google Play Services bersama `com.google.android.c2dm.permission.RECEIVE` dan `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` untuk menerima push FCM netral; didokumentasikan pada Bagian 2 di atas.)*
4. **`BIND_VPN_SERVICE` → Dihapus dari `main`** (kode `DnsFilterService` diarsipkan di branch `legacy/dns-filter`), karena implementasi sebelumnya meneruskan DNS ke pihak ketiga (CleanBrowsing) dan belum menyaring situs pilihan pengguna secara lokal.
5. **`BIND_DEVICE_ADMIN` → Dihapus total (T12)** beserta `JedaDeviceAdminReceiver` dan `device_admin.xml`. Jeda tidak lagi meminta hak Administrator Perangkat; proteksi sesi **Kunci Ketat** mengandalkan `StrictModeGuard` (saat Detox Penuh aktif) dan `TamperingGuard` lokal.

---

## 4. Transparansi Data Jaringan (Sesuai Kode Aktual)

- **Pengguna Solo (Default):** **Tidak ada** `package_name`, nama aplikasi, daftar aplikasi, maupun riwayat `UsageStats` yang dikirim ke server mana pun. Ketiga mode kunci berjalan 100% lokal (termasuk dalam mode pesawat).
- **Toggle Opt-in "Sinkronkan aturan ke akun" (Pengaturan, default OFF):** Jika pengguna login dan menyalakan toggle ini secara sadar, hanya `id`, `package_name`, `lock_type`, `duration_hours`, dan `is_active` yang dikirim ke backend Jeda (tanpa `app_name` dan tanpa detail jadwal).
- **Tantangan Teman Aktif:** Endpoint `report-forced-open` hanya dipanggil apabila pengguna sedang mengikuti tantangan komunitas aktif untuk paket aplikasi tersebut.
- **Fitur Orang Terpercaya & Push FCM (T15, Opsional / Opt-in):**
  - Saat login, aplikasi mendaftarkan `device_id` (UUID acak lokal) dan token FCM ke `POST /api/devices/register` (berhenti mengirim saat logout).
  - Saat pengguna **Mode Komitmen** mengirim permintaan persetujuan (`temp_pass` atau `loosen_rule`), hanya `app_label` (bukan `package_name`), durasi atau `change_summary`, dan `reason` yang dikirim ke server agar terlihat oleh orang terpercaya di dalam aplikasi (dihapus otomatis setelah 30 hari). Riwayat pemakaian, daftar aplikasi terkunci, dan jadwal lengkap **tidak pernah dikirim** ke orang terpercaya.
  - Push FCM & baris notifikasi hanya berisi teks **netral** (mis. *"Ada permintaan baru di Jeda."*) dan ID — **tidak memuat alasan** sehingga layar kunci tetap privat.
- **SDK Analytics / Iklan:** Tidak ada SDK analytics, tracker, maupun iklan pihak ketiga di aplikasi ini.
