# MANUAL_TEST_S0.md — Skrip Uji Manual Terpadu (T12 + Sprint 0)

**Estimasi durasi:** ±45–60 menit di perangkat Android fisik.  
**Prasyarat:**
- Bangun atau pasang APK rilis terbaru (`app-arm64-v8a-release.apk` atau `app-release.apk`).
- Jika memperbarui dari build lama yang masih mengaktifkan Device Admin, **nonaktifkan Device Admin di Pengaturan Android terlebih dahulu** sebelum memperbarui.
- Siapkan 1 aplikasi uji (mis. Instagram / YouTube / TikTok).

**Identitas Pengujian:**
- Tanggal: `________________`
- Perangkat & ROM: `________________`
- Versi Android: `________________`
- Commit / Build: `________________`

---

## Bagian 1 — T12: Tanpa Device Admin, Onboarding, & Kunci Ketat (±10 menit)

| # | Langkah | Hasil yang Diharapkan | Hasil (Lulus/Gagal) | Catatan |
|---|---|---|---|---|
| 1.1 | Instal bersih & buka Jeda → lewati Walkthrough → masuk Wizard Izin. | Tidak ada langkah atau istilah "Bodyguard" / Device Admin di Walkthrough maupun Level 1–3. | `[ ]` | |
| 1.2 | Ketuk **Akses Penggunaan** dan **Tampil di Atas Aplikasi Lain**. | Muncul dialog panduan *"Cari 'Jeda' di daftar, lalu aktifkan"* sebelum Pengaturan terbuka. Setelah diaktifkan & tekan Back, status otomatis berubah menjadi aktif tanpa crash. | `[ ]` | |
| 1.3 | Aktifkan izin **Notifikasi**, lalu selesaikan Level 1 (Level 2 boleh dilewati atau diaktifkan). | Masuk ke Beranda (`DashboardScreen`) lancar tanpa crash / error `MissingPluginException`. | `[ ]` | |
| 1.4 | Buka tab **Pengaturan**. | Tidak ada item "Mode Bodyguard (Admin Perangkat)" dan tidak ada menu "Prosedur Pencopotan Jeda". Mode Demo tersedia. | `[ ]` | |
| 1.5 | Buat 1 **Detox Penuh** (non-demo, durasi 1 jam) pada aplikasi uji → coba buka aplikasi uji → lalu coba buka **Pengaturan Android**. | Aplikasi uji memunculkan overlay Jeda. Membuka Pengaturan Android juga memunculkan overlay **Kunci Ketat** (`StrictModeGuard`) tanpa Device Admin. | `[ ]` | |
| 1.6 | Hapus/akhiri Detox Penuh → nyalakan **Mode Demo** di Pengaturan → buat 1 Detox Demo → coba buka Pengaturan Android. | Banner `MODE DEMO` tampil permanen. Kunci demo **tidak** memblokir Pengaturan Android dan dapat dihapus kapan saja tanpa cooldown 4 hari. | `[ ]` | |
| 1.7 | Matikan Mode Demo (pastikan tidak ada kunci aktif) → cek menu *Device Admin apps* di Pengaturan Android. | Jeda **tidak terdaftar** sebagai Device Admin dan dapat di-uninstall normal dari launcher/Pengaturan. | `[ ]` | |

---

## Bagian 2 — Sprint 0: Kuota Harian, Desync, App-Switch, Recents, & Reboot (±20 menit)

| # | Langkah | Hasil yang Diharapkan | Hasil (Lulus/Gagal) | Catatan |
|---|---|---|---|---|
| 2.1 | Buat aturan **Kuota Harian** (mis. 2 menit) untuk aplikasi uji. Buka aplikasi uji dan gunakan selama ~20 detik. | Kuota berjalan nyata sesuai waktu foreground (bukan loncat-loncat). Tidak ada lag / stutter. | `[ ]` | |
| 2.2 | **Pindah aplikasi (app-switch):** Pindah ke aplikasi lain / Beranda HP, lalu buka Jeda. | Progres kuota (~20 dtk) langsung ter-flush dan tampil akurat di Beranda Jeda. | `[ ]` | |
| 2.3 | **Uji anti-desync:** Tambah/edit aturan kunci lain di Jeda (memicu `updateBlockedList`), lalu cek kembali sisa kuota aplikasi uji. | `usedTodaySeconds` kuota **tidak turun / tidak ter-reset** ke angka lebih kecil (`max(native, kiriman)` terjaga). | `[ ]` | |
| 2.4 | **Geser dari Recents:** Geser Jeda keluar dari *Recent Apps* → tunggu 15 detik → buka aplikasi uji lagi selama ~20 detik → kembali ke Jeda. | Layanan pemantau tetap/kembali aktif; pemakaian kuota tetap bertambah; saat menyentuh 2 menit, overlay kuota habis muncul. | `[ ]` | |
| 2.5 | **Reboot HP:** Restart perangkat dengan aturan kuota/jadwal aktif → buka kunci layar → tunggu 30 detik → buka aplikasi uji (yang kuotanya sudah habis / sedang terkunci). | `BootReceiver` memulihkan `AppMonitorService` otomatis; nilai kuota sebelum reboot tetap terjaga dan overlay muncul. | `[ ]` | |

---

## Bagian 3 — Sprint 0: Layar Mati Lama (`TamperingGuard`) & Baterai (±20 menit)

| # | Langkah | Hasil yang Diharapkan | Hasil (Lulus/Gagal) | Catatan |
|---|---|---|---|---|
| 3.1 | *(Opsional ADB)* Jalankan `.\docs\measure_battery.ps1 -Mode reset` lalu cabut USB. | Reset batterystats berhasil. | `[ ]` | |
| 3.2 | Pastikan ada ≥1 kunci aktif → matikan layar HP selama **15–20 menit** (atau 2–3 jam untuk uji lapangan penuh). | Tidak ada notifikasi palsu/spam saat layar mati; baterai tidak terkuras abnormal. | `[ ]` | |
| 3.3 | Nyalakan layar → cabut izin **Akses Penggunaan** (atau **Overlay**) lewat Pengaturan (saat hanya aturan Kuota/Jadwal yang aktif) → tunggu ≤35 detik dengan layar menyala. | Notifikasi peringatan lokal `TamperingGuard` muncul. Setelah izin dinyalakan kembali, notifikasi peringatan hilang. | `[ ]` | |
| 3.4 | *(Opsional ADB)* Hubungkan USB & jalankan `.\docs\measure_battery.ps1 -Mode collect`. | File `battery_report_*.txt` terbentuk; cek wake lock & konsumsi daya Jeda. | `[ ]` | |

---

## Bagian 4 — Onboarding per Vendor & Backend (±10 menit)

| # | Langkah | Hasil yang Diharapkan | Hasil (Lulus/Gagal) | Catatan |
|---|---|---|---|---|
| 4.1 | Catat perilaku tombol **Akses Penggunaan** & **Overlay** di perangkat uji (langsung ke halaman Jeda atau membuka daftar aplikasi?). | Cocokkan dengan tabel di `docs/FIELD_TEST.md` dan catat bila ada perbedaan ROM. | `[ ]` | |
| 4.2 | *(Jika online)* Uji tab Komunitas → Login akun terverifikasi → cari user dengan 1 huruf (mis. `a`) vs ≥2 huruf. | Pencarian 1 huruf ditolak rapi (`400`); pencarian ≥2 huruf mengembalikan maks 20 hasil. | `[ ]` | |
| 4.3 | Nyalakan **Mode Pesawat** → buka aplikasi terkunci → buka Beranda & Edukasi. | Penguncian tetap bekerja 100% offline; tidak ada crash atau layar merah. | `[ ]` | |

---

**Kesimpulan Penguji:** `[ ] LULUS — Siap lanjut T13` / `[ ] ADA TEMUAN (catat di atas)`
