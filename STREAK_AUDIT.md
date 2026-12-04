# STREAK_AUDIT.md — Audit Read-Only Sistem Streak Jeda (Tahap 1)

**Tanggal:** 2026-12-04  
**Sifat:** *Read-only* (tidak mengubah perilaku streak saat ini; dasar persetujuan sebelum Redesain Tahap 2).

---

## a. Pelacakan Seluruh Jalur Streak (Lokal & Server)

| Komponen | Lokasi (`file:baris`) | Peran & Kapan Diperbarui | Definisi "Hari" & Zona Waktu | Siapa yang Mereset |
|---|---|---|---|---|
| **Hive `streak_days`** | `lib/core/services/storage_service.dart:265-278` (`getStreakDaysSync`, `saveStreakDays`) | Cache lokal murni. **Tidak pernah di-increment secara lokal!** Hanya disalin dari `profile.currentStreakDays` saat login (`dashboard_screen.dart:250-258`) atau di-reset ke `0` saat `reportForcedOpen` mengembalikan `tolerance_exceeded == true` (`dashboard_screen.dart:182-189`). | Mengikuti server (tidak punya definisi hari lokal). | `dashboard_screen.dart:184` (jika server melaporkan `tolerance_exceeded == true`). |
| **Server `current_streak_days` & `last_streak_date` & `longest_streak_days`** | `D:\jeda-backend\src\services\user.service.js:10-42` (`evaluateAndUpdateStreak`) | Dipanggil **hanya** saat request HTTP melewati middleware `authenticate` (`src/middleware/auth.js:21`) atau saat profil dibuka via `getUserProfile` (`src/services/user.service.js:51`).<br>• Jika `last_streak_date == CURRENT_DATE`: tidak berubah.<br>• Jika `last_streak_date == CURRENT_DATE - 1 day` dan pelanggaran kemarin `< 5`: `current_streak_days + 1`.<br>• Jika `last_streak_date == CURRENT_DATE - 1 day` dan pelanggaran kemarin `>= 5`: reset ke `0`.<br>• Selain itu (lompat ≥2 hari atau `NULL`): di-set ke **`1`** (bukan `0`!). | **`CURRENT_DATE` PostgreSQL (UTC di Supabase!)** — bukan WIB (`UTC+7`). | 1. `evaluateAndUpdateStreak` (`user.service.js:24`) jika pelanggaran kemarin `>= 5`.<br>2. `reportForcedOpen` (`user.service.js:237`) jika pelanggaran hari ini `>= 5`.<br>3. `surrenderChallenge` (`challenge.service.js:266`) langsung set `current_streak_days = 0`. |
| **Server `total_forced_opens`** | `src/services/user.service.js:222-251` | Di-increment `+1` setiap kali `POST /api/users/me/report-forced-open` dipanggil; juga menyisipkan baris ke tabel `forced_opens`. | `opened_at >= CURRENT_DATE` (**UTC PostgreSQL**). | Tidak pernah di-reset (akumulatif seumur hidup). |
| **Native `daily_attempt_count` & `daily_attempt_date`** | `OverlayManager.kt:131,238-242,398,412-430` | Dihitung **terpisah** di `SharedPreferences` setiap overlay tampil (debounce 3 detik). Menampilkan teks *"Toleransi lupa hari ini: X/4"* atau *"Batas toleransi terlampaui ... Streak fokusmu terputus!"* + heads-up notification jika `dailyCount >= 5`. **Tidak mengubah Hive `streak_days` secara langsung!** | `SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())` (**jam dinding lokal perangkat**). | Otomatis kembali ke `0` saat `savedDate != today`. |
| **Konsumen Streak** | `dashboard_screen.dart:1355`, `points-calculator.js:45-47`, `badge-checker.js:9-11`, `leaderboard.service.js:7` | Tampil di Beranda (`authState.value?.currentStreakDays ?? _streakDays`), pengali poin (`1 + streak * 0.05`, maks `2.0x`), badge `streak_7`/`30`/`365`, dan leaderboard `streak`. | Mengikuti nilai server. | — |

---

## b. Aturan Lama "Lebih dari 4 Pembukaan Paksa → Streak Hangus"

Aturan lama tersebar di **dua tempat independen yang tidak sinkron**:
1. **Di Android Native (`OverlayManager.kt:238-242, 398, 412-430`):**
   - Setiap kali overlay blokir tampil (dengan debounce 3.000 ms), `incrementAndGetDailyAttemptCount()` menaikkan `daily_attempt_count` di `SharedPreferences` untuk tanggal lokal `yyyy-MM-dd`.
   - Untuk hitungan `1..4`: overlay menampilkan *"Toleransi lupa hari ini: X/4 kali (Streak fokusmu masih aman)"*.
   - Untuk hitungan `>= 5`: overlay menampilkan *"⚠️ Batas toleransi terlampaui (X kali hari ini). Streak fokusmu terputus!"* dan memicu notifikasi heads-up `showToleranceExceededHeadsUpNotification()`.
   - **Fakta penting:** Native hanya menampilkan teks/notifikasi — **tidak ada** kode di native yang mengubah Hive `streak_days`.
2. **Di Backend (`D:\jeda-backend\src\services\user.service.js:228-251`):**
   - Saat `POST /api/users/me/report-forced-open` dipanggil, server menghitung `COUNT(*) FROM forced_opens WHERE user_id = $1 AND opened_at >= CURRENT_DATE`.
   - Jika `todayForcedOpens >= 5`: `isToleranceExceeded = true`, server mengeksekusi `UPDATE users SET current_streak_days = 0, last_streak_date = CURRENT_DATE`, dan memotong `-20` poin (`FORCED_OPEN_PENALTY`).
   - Saat `dashboard_screen.dart:182-189` menerima `res['tolerance_exceeded'] == true`, Flutter menyetel `storage.saveStreakDays(0)`.

---

## c. Ketergantungan Streak pada `report-forced-open`

- **YA — ketergantungan kritis ditemukan (putus sejak T10):**
  - Pada `dashboard_screen.dart:175-177`:
    ```dart
    // Privacy guarantee: only report forced-open attempts when user is actively participating in a challenge for this package
    if (!_activeChallengePackages.contains(packageName)) return;
    ```
  - Akibatnya, untuk **pengguna solo (tidak sedang ikut tantangan)**, `report-forced-open` **tidak pernah dipanggil**!
  - Kontradiksi yang terjadi saat ini:
    1. Di HP pengguna solo, pada percobaan ke-5 `OverlayManager.kt:242` berkata *"Streak fokusmu terputus!"* — **padahal** di Hive maupun di server streak **tidak pernah di-reset**!
    2. Di server, pengguna solo yang login dan membuka aplikasi tiap hari akan terus mendapat `current_streak_days + 1` meskipun tidak punya satu pun kunci aktif dan berkali-kali membuka aplikasi terkunci!
    3. Pengguna solo yang **tidak login** (offline-only) memiliki `streak_days` di Hive yang **selamanya `0`** karena tidak ada logika increment lokal sama sekali.

---

## d. Risiko & Cacat Desain Saat Ini

1. **[P0] Pergantian hari di UTC (`CURRENT_DATE` Supabase) vs WIB (`UTC+7`):**
   - `user.service.js:17,22,23,228` memakai `CURRENT_DATE` (UTC). Di Indonesia (WIB = UTC+7), pergantian hari terjadi pukul **07:00 pagi WIB**, bukan tengah malam 00:00 WIB! Sementara `OverlayManager.kt:414` memakai tanggal lokal perangkat (00:00 WIB).
2. **[P0] Increment hanya saat aplikasi/API dibuka, tanpa syarat ≥1 kunci aktif:**
   - Jika pengguna tidak membuka aplikasi selama 1 hari (padahal seluruh kunci aktif berjalan mulus di background), `last_streak_date` tertinggal 2 hari → saat besok membuka aplikasi, `evaluateAndUpdateStreak` masuk cabang `ELSE 1` (`user.service.js:25`), **memutus streak menjadi 1 padahal pengguna sangat patuh!**
   - Sebaliknya, pengguna yang menghapus semua kunci tetap naik streak-nya tiap hari selama membuka aplikasi.
3. **[P1] Dua sumber tidak sinkron (Hive vs Server vs Native `daily_attempt_count`):**
   - Native memakai batas 4x pada hari lokal, backend memakai batas 4x pada hari UTC (hanya bila ikut tantangan), dan Hive hanya cache pasif.
4. **[P1] Rentan manipulasi jam dinding:**
   - `OverlayManager.kt:414` memakai `Date()` / `System.currentTimeMillis()`, belum memakai `ClockGuard.trustedNowUtc()`.
5. **[P2] Ketidakkonsistenan kode badge (`SUPABASE_FULL_SETUP.sql` vs `badge-checker.js`):**
   - `SUPABASE_FULL_SETUP.sql:178-192` men-seed kode `streak_3`, `streak_7`, `streak_14`, `streak_30`, `streak_60`, `zero_forced_7`, `zero_forced_30`, sedangkan `badge-checker.js:9-16` mengecek `streak_7`, `streak_30`, `streak_365`, `no_force_7`, `no_force_30`, `no_force_365` (beberapa kode tidak cocok).

---

## e. Cakupan Streak Saat Ini (Per Pengguna vs Per Aplikasi)

- **Per pengguna (1 angka universal per user):**
  - Server menyimpan 1 kolom `users.current_streak_days` & `users.longest_streak_days`.
  - Hive menyimpan 1 angka `user_stats['streak_days']`.
  - Native `daily_attempt_count` di `OverlayManager.kt:416` juga agregat global (tidak dipisah per `packageName`).

---

## f. Ringkasan Rekomendasi untuk Redesain Tahap 2 (Menunggu Persetujuan)

- Pindahkan sumber kebenaran streak ke **lokal berbasis `daily_log(date_local, izin_dipakai, hari_bebas)`** (SQLite bersama `unlock_attempts`, tanggal lokal berdasarkan `ClockGuard.trustedNowUtc()`).
- Definisikan **hari bersih** = ada ≥1 kunci aktif **dan** `izin_dipakai <= 2` (`CLEAN_DAY_MAX_PASSES`); hitung streak secara **idempoten** dari riwayat `daily_log` (sehingga pengguna offline-only tetap mendapat streak akurat, tidak terputus meski tidak membuka UI setiap hari, dan tidak meleset 7 jam akibat UTC).
- Gantikan sepenuhnya aturan lama "4 pembukaan paksa" di `OverlayManager.kt` dan `user.service.js`, serta tentukan mekanisme sinkronisasi salinan streak ke server (untuk leaderboard/badge) saat online.
