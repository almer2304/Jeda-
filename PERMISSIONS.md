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
| `WAKE_LOCK` | **Otomatis (Manifest)** | Izin standar sistem; **tidak pernah ditahan terus-menerus** (tidak ada pemanggilan `PowerManager.newWakeLock()` di kode; polling berhenti otomatis saat layar mati). | Otomatis saat instal | — | `UsageStatsDetector` menghentikan loop saat `ACTION_SCREEN_OFF`. |
| `ACCESS_NETWORK_STATE` | **Otomatis (Manifest)** | Mendeteksi konflik VPN lain (`TRANSPORT_VPN`) dan status Private DNS (`isPrivateDnsActive`) sebelum mengaktifkan modul opsional Blokir Situs. | Otomatis saat instal | — | Diperlukan oleh `ConnectivityManager.getActiveNetwork()`. |
| `INTERNET` | **Otomatis (Manifest)** | Hanya untuk fitur opsional tab **Komunitas** (login akun, leaderboard, tantangan teman). Ketiga mode kunci inti bekerja **100% offline**. | Otomatis saat instal | Mode pesawat/offline: semua kunci tetap berjalan penuh; tab Komunitas menampilkan pesan ramah offline. | Tidak ada alternatif untuk fitur komunitas cloud. |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | **Level 2 (Opsional)** | Mencegah OS/vendor mematikan `AppMonitorService` saat idle. | Wizard Onboarding (Level 2) / Pengaturan | **Tidak memblokir.** Aplikasi tetap berjalan penuh; watchdog tidak eksak (`setAndAllowWhileIdle` + `JobScheduler` 15 menit) akan menghidupkan ulang service dengan toleransi beberapa menit jika dimatikan sistem. | Untuk build APK lomba digunakan dialog langsung (`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) demi UX juri; untuk rilis Play Store ditandai agar memakai `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`. |
| `BIND_DEVICE_ADMIN` | **Level 3 (Opt-in)** | **Mode Bodyguard:** mencegah uninstall impulsif selama sesi fokus ketat. Deklarasi kebijakan minimal (`<uses-policies />`, tanpa `<force-lock />` atau `<wipe-data />`). | Hanya saat pengguna mengaktifkan Mode Bodyguard di Pengaturan | Aplikasi berfungsi penuh; saat dicabut, `StrictModeGuard` berdegradasi mulus tanpa crash. | Tidak dipakai di Mode Demo agar perangkat juri selalu bebas dicopot/dibatalkan. |
| `BIND_ACCESSIBILITY_SERVICE` | **Level 3 (Opt-in)** | **Mode Presisi:** deteksi event `TYPE_WINDOW_STATE_CHANGED` yang lebih cepat dibanding polling `UsageStats`. `canRetrieveWindowContent="false"`, `packageNames` dibatasi dinamis hanya ke aplikasi terkunci (+ Settings/installer saat strict mode). **Tidak pernah membaca teks/isi layar.** | Hanya saat pengguna mengaktifkan Mode Presisi di Pengaturan | Aplikasi tetap berfungsi penuh menggunakan `UsageStatsDetector` (default) dan `StrictModeGuard` dinamis tanpa Accessibility. | `UsageStatsDetector` (polling 400 ms) dijadikan default agar pengguna tidak wajib melewati Restricted Settings Android 13/14. |
| `BIND_VPN_SERVICE` | **Level 3 (Ditunda / Disembunyikan dari UI)** | **Modul Blokir Situs (Ditunda):** kode `DnsFilterService` dipertahankan untuk pengembangan lanjutan, namun toggle disembunyikan dari UI Pengaturan karena saat ini DNS query diteruskan ke pihak ketiga (CleanBrowsing) dan `loadBlockedDomains()` belum menyaring situs pilihan pengguna secara lokal. | **Tidak diminta** pada rilis saat ini (disembunyikan di balik feature flag). | Aplikasi berfungsi penuh tanpa VPN dan tanpa ikon VPN. | Akan diaktifkan kembali setelah implementasi filter domain lokal murni tanpa pihak ketiga. |

---

## 3. Izin yang Telah Dihapus dari Manifest

1. **`QUERY_ALL_PACKAGES` → Dihapus**, diganti `<queries>` deklaratif (`ACTION_MAIN` + `CATEGORY_LAUNCHER`, `CATEGORY_HOME`, `SETTINGS`, `ACTION_DELETE`).
2. **`USE_EXACT_ALARM` & `SCHEDULE_EXACT_ALARM` → Dihapus**, diganti evaluasi jadwal langsung di loop `AppMonitorService` + watchdog tidak eksak (`setAndAllowWhileIdle` & `JobScheduler` 15 menit).

---

## 4. Transparansi Data Jaringan (Sesuai Kode Aktual)

- **Pengguna Solo (Default):** **Tidak ada** `package_name`, nama aplikasi, daftar aplikasi, maupun riwayat `UsageStats` yang dikirim ke server mana pun. Ketiga mode kunci berjalan 100% lokal (termasuk dalam mode pesawat).
- **Toggle Opt-in "Sinkronkan aturan ke akun" (Pengaturan, default OFF):** Jika pengguna login dan menyalakan toggle ini secara sadar, hanya `id`, `package_name`, `lock_type`, `duration_hours`, dan `is_active` yang dikirim ke backend Jeda (tanpa `app_name` dan tanpa detail jadwal).
- **Tantangan Teman Aktif:** Endpoint `report-forced-open` hanya dipanggil apabila pengguna sedang mengikuti tantangan komunitas aktif untuk paket aplikasi tersebut.
- **SDK Analytics / Iklan:** Tidak ada SDK analytics, tracker, maupun iklan pihak ketiga di aplikasi ini.
