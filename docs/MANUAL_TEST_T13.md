# MANUAL_TEST_T13.md — Skrip Uji Manual HP untuk T13 (Aturan Asimetris, PendingChange, & ClockGuard)

**Estimasi durasi:** ±20 menit di perangkat Android fisik.  
**Tips cepat:** Gunakan **Mode Demo** untuk memverifikasi alur tunggu & konfirmasi (24 jam → **1 menit**, 72 jam → **2 menit**), lalu uji juga pada aturan nyata untuk memverifikasi `ClockGuard`.

| # | Skenario & Langkah | Hasil yang Diharapkan | Hasil |
|---|---|---|---|
| 1 | **Pengetatan langsung berlaku:** Buat aturan Kuota 60 menit (tunggu >5 menit agar lewat masa tenggang, atau pakai aturan lama) → edit menjadi **30 menit**. | Langsung tersimpan dan berlaku tanpa dialog alasan / masa tunggu. | `[ ]` |
| 2 | **Pelonggaran KECIL (Mode Demo — 1 menit):** Nyalakan Mode Demo → buat jadwal `19:00–16:00` → tunggu >5 mnt (atau edit aturan nyata `60 → 70 mnt` di Mode Demo) → masukkan alasan ≥15 karakter & ≥3 kata. | Tersimpan sebagai `PendingChange` (kartu pending tampil di Beranda; aturan lama tetap berlaku). Setelah masa tunggu selesai & Beranda dibuka/di-resume, muncul *"Kamu minta mengubah ... karena '[alasan]'. Masih ingin?"* dengan tombol **Konfirmasi** & **Batalkan**. | `[ ]` |
| 3 | **Hanya 1 `PendingChange` sekaligus:** Saat ada 1 permintaan pending aktif, coba longgarkan/hapus aturan lain. | Ditolak rapi dengan dialog *"Ada Permintaan Pending Aktif"*. | `[ ]` |
| 4 | **Batalkan PendingChange:** Ketuk **Batalkan** pada kartu pending di Beranda. | Permintaan dibatalkan seketika; aturan lama tetap aktif; tidak memakai jatah cooldown 4 hari. | `[ ]` |
| 5 | **Uji `ClockGuard` (ubah jam maju & mundur):** Buat Detox Penuh 2 jam (non-demo) atau ajukan `PendingChange` 24 jam → masuk Pengaturan Android → matikan waktu otomatis → **majukan jam HP +48 jam** → kembali ke Jeda dan coba buka aplikasi terkunci. | `ClockGuard.trustedNow()` tetap memakai waktu monotonik (`elapsedRealtime`); Detox tetap terkunci dan `effective_at` `PendingChange` **tidak** langsung jatuh tempo. | `[ ]` |
| 6 | **Kembalikan jam otomatis & online:** Nyalakan kembali waktu otomatis + buka tab Komunitas (panggil API). | Header HTTP `Date` dari API menyinkronkan ulang `ClockGuard` tanpa error. | `[ ]` |
