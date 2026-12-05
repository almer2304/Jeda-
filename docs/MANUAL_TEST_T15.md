# Panduan Uji Manual T15 — Orang Terpercaya, Persetujuan, & Notifikasi

Gunakan **dua perangkat** (atau satu HP fisik + satu emulator), **dua akun terverifikasi yang saling follow** (`Akun A` = Pemilik, `Akun B` = Orang Terpercaya), terhubung ke backend produksi (`https://jeda-backend.vercel.app/api`).

> **Catatan:** Transisi masa tunggu **72 jam** (`pending_removal → revoked`) diuji melalui tes otomatis dengan jam palsu (`tests/trusted_person.test.js` & `test/trusted_person_client_test.dart`), bukan manual.

---

## Prasyarat
- Install build T15b+c di kedua perangkat.
- Login `Akun A` di Perangkat 1, dan `Akun B` di Perangkat 2.
- Pastikan `Akun A` dan `Akun B` sudah **saling follow** di tab Komunitas.

---

## 10 Skenario Uji Manual

1. **Undang → Tolak**
   - `Akun A`: Buka **Orang Terpercaya** (dari Beranda atau Pengaturan) → tap **"Undang orang terpercaya"** → pilih `Akun B` → centang kotak persetujuan → **Kirim Undangan**.
   - `Akun B`: Terima notifikasi netral *"Ada undangan baru di Jeda."* → buka **Orang Terpercaya** → lihat penjelasan peran → tap **Tolak**.
   - **Expected:** `Akun A` kembali ke status *Mode Mandiri* (tidak ada hubungan terbuka).

2. **Undang → Terima → Mode Komitmen Aktif**
   - `Akun A` mengundang `Akun B` lagi; `Akun B` tap **Terima**.
   - **Expected:** Di HP `Akun A`, badge di Beranda & layar Orang Terpercaya berubah menjadi **"Mode Komitmen aktif"**.

3. **Minta Izin ke-4 → Push Netral → Setujui → Izin 10 Menit Aktif**
   - Di HP `Akun A`, pakai 3 izin sementara terlebih dahulu (atau siapkan kondisi izin ke-4 pada aturan Jadwal/Kuota non-demo).
   - Buka aplikasi terkunci → overlay menampilkan **"Butuh persetujuan orang terpercaya"** + tombol **"Minta persetujuan orang terpercaya"**.
   - Tulis niat (≥15 karakter) → kirim → layar **Status Permintaan** (`Menunggu`, polling tiap 3 detik).
   - Di HP `Akun B`: muncul notifikasi push netral (*"Ada permintaan baru di Jeda."*, tanpa alasan di layar kunci). Buka **Permintaan Masuk** → lihat nama pemohon, aplikasi, durasi 10 mnt, dan alasan → tap **Setuju**.
   - **Expected:** HP `Akun A` otomatis melakukan `consume` dan membuka aplikasi selama **10 menit** (tercatat di `unlock_attempts` & `daily_log`).

4. **Minta Izin → Tolak → Kunci Tetap Berlaku**
   - `Akun A` mengirim permintaan izin lagi → `Akun B` tap **Tolak**.
   - **Expected:** Layar status `Akun A` menampilkan status **Ditolak** (*"Kunci tetap berlaku."*) dan aplikasi tetap terkunci.

5. **Minta Izin → Biarkan Kedaluwarsa (15 Menit)**
   - `Akun A` mengirim permintaan izin → `Akun B` tidak menjawab hingga melewati 15 menit.
   - **Expected:** Status berubah menjadi **Kedaluwarsa** (*"Kunci tetap berlaku."*) dan tidak bisa lagi disetujui oleh `Akun B`.

6. **Mode Pesawat Saat Meminta → Fail-Closed**
   - Nyalakan **Mode Pesawat** di HP `Akun A` → coba kirim permintaan persetujuan (izin ke-4 atau pelonggaran aturan).
   - **Expected:** Muncul pesan **"Butuh internet untuk meminta persetujuan"** dan kunci tetap berlaku. Mode Komitmen tetap aktif dari cache lokal.

7. **Pelonggaran Jadwal di Mode Komitmen (`loosen_rule`)**
   - Matikan Mode Pesawat di HP `Akun A` → edit jadwal agar lebih longgar (atau naikkan kuota harian) → tulis alasan wajib → kirim permintaan `loosen_rule`.
   - Di HP `Akun B`: buka **Permintaan Masuk** → lihat `change_summary` (mis. *"Mengubah jadwal ..."*) & alasan → tap **Setuju**.
   - **Expected:** Perubahan diterapkan sesuai aturan `max(waktu consume + KOMITMEN_LOOSEN_EXTRA_WAIT_HOURS, akhir jendela aktif)` tanpa masa tunggu 24/72 jam Mandiri.

8. **Akhiri Hubungan (`pending_removal`) → Batalkan**
   - `Akun A` (atau `Akun B`) tap **"Akhiri hubungan"** → konfirmasi masa tunggu 72 jam.
   - **Expected:** Kedua HP menampilkan status **`pending_removal`** dengan hitung mundur 72 jam; Mode Komitmen tetap aktif. Hanya pemohon yang melihat tombol **"Batalkan penghentian"** → tap batalkan → kembali ke **Aktif**.

9. **Fallback Tanpa Push (Matikan Data → Buka Aplikasi)**
   - Matikan data/Wi-Fi di HP `Akun B` saat `Akun A` mengirim permintaan → nyalakan kembali data lalu buka aplikasi Jeda (tanpa mengetuk notifikasi push).
   - **Expected:** Lencana angka permintaan menunggu tampil di kartu **Orang Terpercaya** Beranda dan permintaan muncul di **Permintaan Masuk**.

10. **Tutup Paksa Saat `approved` Belum di-Consume → Retry Idempoten**
    - `Akun A` mengirim permintaan pelonggaran (`loosen_rule`) → tutup paksa aplikasi Jeda di HP `Akun A` sebelum `Akun B` menyetujui → `Akun B` tap **Setuju** → buka kembali Jeda di HP `Akun A`.
    - **Expected:** Saat Beranda memuat ulang (`_syncTrustedAndFcmInBackground`), aplikasi otomatis melakukan `consume` satu kali dengan `idempotency_key` tersimpan dan menerapkan pelonggaran sesuai aturan.
