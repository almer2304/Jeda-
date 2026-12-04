# Panduan Uji Manual T14 — Tangga Friksi, Izin Sementara, & Isolasi Layar

Gunakan panduan ini untuk memverifikasi T14 langsung di HP Android (disarankan pakai **Mode Demo** untuk jeda 3 detik, lalu uji 1x di **Mode Mandiri** untuk memastikan durasi asli 10/30/60 detik).

---

## Prasyarat
- Install build terbaru di HP (`flutter run --release` atau APK hasil build).
- Aktifkan **Overlay** dan **Akses Penggunaan** (serta **Mode Presisi** jika di itel S23).
- Hubungkan kabel USB untuk cek cold-start latency:
  ```powershell
  adb logcat -s JedaUnlockLatency
  ```

---

## Skenario 1 — Pengecualian Aplikasi Telepon & Jeda
1. Buka Jeda → **Tambah Kunci** / **Tambah Kuota**.
2. Cari aplikasi **Telepon / Phone / Dialer** dan **Jeda**.
3. **Expected:** Keduanya **tidak muncul** di daftar pilihan aplikasi.

---

## Skenario 2 — Detox Penuh Tanpa Tombol Izin
1. Kunci 1 aplikasi (misal Instagram/YouTube) dengan **Detox Penuh**.
2. Buka aplikasi tersebut.
3. **Expected:**
   - Overlay tampil menampilkan `"Izin tersisa: 3 dari 3 hari ini • Streak aman"` (tanpa tulisan `"Toleransi lupa X/4"`).
   - Hanya ada tombol **"Kembali ke Beranda"** — **tidak ada** tombol `"Minta izin buka"`.

---

## Skenario 3 — Tangga Friksi 3x Beruntun & Isolasi `UnlockRequestActivity`
1. Buat aturan **Jadwal** (aktif sekarang) atau **Kuota Harian** yang sudah habis pada 1 aplikasi uji.
2. Buka aplikasi uji → klik **"Minta izin buka"**.
3. **Cek Cold-Start Latency:** Lihat output `adb logcat -s JedaUnlockLatency` (`coldStartMs=...`).
   - Target: `< 1000 ms`. Jika di HP nyata `> 1000 ms`, catat angkanya untuk aktivasi mitigasi `FlutterEngineCache` / splash native.
4. **Cek Isolasi Tombol Back:**
   - Di layar minta izin, tekan tombol **Back** fisik/gesture HP.
   - **Expected:** Langsung keluar ke **Home / Beranda HP** — **tidak pernah** masuk ke Dashboard atau layar Edit Jeda.
5. **Izin #1 (Streak Aman):**
   - Buka lagi aplikasi uji → klik **"Minta izin buka"**.
   - Tunggu jeda napas (**10 detik** di Mandiri, **3 detik** di Demo).
   - Coba ketik niat asal-asalan seperti `"asdf"` atau `"a"` → **Expected:** tombol lanjut ditolak / pesan validasi muncul.
   - Ketik niat wajar (min 15 huruf, >= 2 kata), misal `"Cek pesan penting dari dosen"` → tekan konfirmasi.
   - **Expected:** Aplikasi terbuka selama **10 menit** (tidak bisa diperpanjang).
   - Jika aturan berupa **Kuota Harian**, waktu pakai selama izin tetap terhitung.
6. **Izin Habis → Pesan Niat Muncul:**
   - Setelah 10 menit habis (atau saat overlay muncul lagi setelah pass kedaluwarsa), buka aplikasi uji.
   - **Expected:** Overlay menampilkan kotak pengingat:
     `Kamu bilang: "Cek pesan penting dari dosen". Waktunya selesai.`
     dan status `"Izin tersisa: 2 dari 3 hari ini • Streak aman"`.
7. **Izin #2 (Peringatan Sebelum Izin #3):**
   - Ulangi permintaan izin #2 (jeda **30 detik** di Mandiri / **3 detik** di Demo).
   - Setelah izin #2 selesai, overlay berikutnya harus menampilkan:
     `"Izin tersisa: 1 dari 3 hari ini • Izin berikutnya memutus streak"`.
8. **Izin #3 (Memutus Streak Hari Ini):**
   - Ulangi permintaan izin #3 (jeda **60 detik** di Mandiri / **3 detik** di Demo).
   - Di layar `UnlockRequestScreen`, harus tampil banner peringatan bahwa izin ke-3 memutus streak hari ini.
9. **Izin #4 Ditolak (Mode Mandiri):**
   - Setelah izin #3 habis, buka aplikasi uji lagi.
   - **Expected:** Overlay menampilkan `"Izin tersisa: 0 dari 3 hari ini • Streak hari ini terputus"` dan teks `"Batas 3 izin hari ini sudah terpakai."` (tombol `"Minta izin buka"` hilang).
