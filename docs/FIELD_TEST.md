# FIELD_TEST.md — Log & Kerangka Uji Lapangan Jeda

Dokumen ini digunakan untuk mencatat pengujian lapangan pada perangkat Android fisik untuk build baru (pasca T12 + Sprint 0, tanpa Device Admin dan tanpa trik keep-alive Transsion).

> **Catatan:** Uji lapangan sebelumnya dilakukan pada build lama (masih Accessibility, Device Admin, dan trik Transsion) di **itel S23** dan **Samsung S23 Ultra**, sehingga hasilnya belum berlaku untuk build baru.

---

## 1. Perilaku yang Diharapkan per Vendor (Onboarding URI `package:com.mindfullock.app`)

| Vendor / ROM | `ACTION_USAGE_ACCESS_SETTINGS` + `package:` URI | `ACTION_MANAGE_OVERLAY_PERMISSION` + `package:` URI | Catatan Stabilitas Latar Belakang |
|---|---|---|---|
| **Samsung (One UI 5–7)** | Umumnya mengabaikan URI dan membuka **daftar semua aplikasi** (dialog *"Cari 'Jeda' di daftar, lalu aktifkan"* membantu pengguna). | Umumnya membuka daftar atau langsung ke halaman Jeda tergantung versi One UI. | Relatif stabil jika Jeda dimasukkan ke *Never sleeping apps* / baterai *Unrestricted*. |
| **Transsion (HiOS / XOS / itelOS)** | Membuka **daftar aplikasi** (terkadang butuh scroll manual mencari Jeda). | Biasanya membuka langsung halaman Jeda atau daftar overlay. | **Risiko tertinggi** (Griffin / Smart Manager agresif membunuh service setelah swipe recents atau layar mati lama). Wajib aktifkan Autostart + Unrestricted Battery. |
| **Xiaomi (MIUI / HyperOS)** | Membuka **daftar aplikasi**; beberapa versi menampilkan hitung mundur 10 detik untuk izin sensitif. | Membuka halaman Jeda atau daftar; kadang perlu izin tambahan *Display pop-up windows while running in the background*. | Wajib aktifkan **Autostart** dan setel Battery Saver ke **No restrictions**. |
| **Oppo / Realme (ColorOS / Realme UI)** | Membuka **daftar aplikasi**. | Umumnya membuka langsung halaman Jeda atau daftar overlay. | Wajib aktifkan **Allow background activity** & **Allow auto-launch** di App Info → Battery usage. |

---

## 2. Checklist Khusus Perangkat Transsion (itel / Infinix / Tecno)

Jalankan setelah mengaktifkan Level 1 + Level 2 (Unrestricted Battery + Autostart di Phone Master / Smart Manager):

- [ ] **Geser dari Recents (Task Swipe):** Buka Jeda → pastikan ada ≥1 kunci aktif → geser Jeda keluar dari daftar *Recent Apps* → tunggu 30 detik → buka aplikasi terkunci. **Harapan:** `AppMonitorService` pulih (via `onTaskRemoved` / `BootReceiver` / `JedaKeepAliveJobService`) dan overlay muncul.
- [ ] **Tunggu 2–3 Jam (Idle / Doze):** Biarkan HP tidak dipakai 2–3 jam (layar mati) dengan ≥1 kunci aktif → nyalakan layar → buka aplikasi terkunci. **Harapan:** overlay muncul tanpa perlu membuka Jeda dulu.
- [ ] **Reboot Perangkat:** Restart HP → buka kunci layar → tunggu 30 detik → buka aplikasi terkunci. **Harapan:** `BootReceiver` memulihkan `AppMonitorService` otomatis dan overlay muncul.
- [ ] **Layar Mati Lama & Baterai:** Jalankan `.\docs\measure_battery.ps1 -Mode reset` sebelum tidur/idle 2–3 jam, lalu `.\docs\measure_battery.ps1 -Mode collect` setelahnya. **Harapan:** konsumsi baterai Jeda rendah (< 2%/jam), tidak ada wake lock terus-menerus saat layar mati.

---

## 3. Matriks Uji Konfigurasi Ketahanan (A / B / C)

Gunakan matriks ini di perangkat ketat (khususnya **itel S23**) setelah build yang memuat `a15fbcc` (perbaikan `UsageStatsDetector` & wake dari `AccessibilityService`) dan pelacak `ResilienceTracker`:

- **Konfigurasi A:** Default (Level 1 saja: Usage Access, Overlay, Notifikasi).
- **Konfigurasi B:** Level 1 + Autostart (jika tersedia) + Baterai Tanpa Batasan + Kunci Jeda di *Recent Apps*.
- **Konfigurasi C:** Konfigurasi B + **Mode Presisi (Accessibility)** aktif (`canRetrieveWindowContent="false"`).

| Konfigurasi | Skenario | Notifikasi "Jeda aktif" ada/tidak | Overlay muncul/tidak | Pesan "sempat terhenti" saat buka Jeda | Catatan |
|---|---|---|---|---|---|
| **A (Default)** | Reboot HP | `[ ] Ada / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | |
| **A (Default)** | Layar mati lama (2–3 jam) | `[ ] Ada / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | |
| **B (+Baterai/Autostart/Recents)** | Reboot HP | `[ ] Ada / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | |
| **B (+Baterai/Autostart/Recents)** | Layar mati lama (2–3 jam) | `[ ] Ada / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | |
| **C (+Mode Presisi)** | Reboot HP | `[x] Ada / [ ] Tidak` | `[x] Ya / [ ] Tidak` | `[ ] Ya / [x] Tidak` | **LULUS di itel S23 (2026-12-04):** `JedaAccessibilityService.onServiceConnected()` membangunkan `AppMonitorService` otomatis pasca-reboot tanpa buka Jeda dulu. |
| **C (+Mode Presisi)** | Layar mati lama (2–3 jam) | `[ ] Ada / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | `[ ] Ya / [ ] Tidak` | |

---

## 4. Tabel Pencatatan Uji Lapangan

| Tanggal | Durasi | Perangkat | Versi Android / ROM | Build / Commit | Skenario | Hasil (Lulus/Gagal) | Temuan & Catatan |
|---|---|---|---|---|---|---|---|
| `2026-12-03` | `2 jam 8 mnt` | `ITEL itel S665L (itel S23)` | `Android 12 (SDK 31) / itelOS` | `891d685` | `MANUAL_TEST_S0 + dumpsys batterystats` | `Sebagian (Reboot Gagal, lainnya Lulus)` | Baterai sangat bagus: CPU total hanya `1,49 mAh` (0,03% dari 5000 mAh), CPU screen-off `12 ms`, partial wakelock `0`. Reboot: `JedaKeepAliveJobService canceled(4x)` & `ACTION_WATCHDOG_CHECK: 0x` karena itelOS memblokir `BOOT_COMPLETED` (menu Auto-start tidak tersedia di Phone Master versi ini). |
| `2026-12-04` | `15 mnt` | `ITEL itel S665L (itel S23)` | `Android 12 (SDK 31) / itelOS` | `60c76e8` | `MANUAL_TEST_T14 + JedaUnlockLatency` | `Lulus` | `UnlockRequestActivity ready in 322ms` (jauh di bawah batas `1000 ms`, tidak perlu `FlutterEngineCache`). Tangga friksi, validasi niat, isolasi Back → Home, dan overlay terpadu berfungsi normal. |
| `YYYY-MM-DD` | `__ jam` | `Samsung S23 Ultra` | `Android 14 / One UI` | `<commit>` | `S0 / Reboot / Kuota` | `___` | `___` |
