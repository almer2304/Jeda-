# PLAN_T12_T15.md — Rencana Implementasi Jeda (T12 → Sprint 0 → T13 → T14 → Streak → T15)

Dokumen ini telah diselaraskan dengan **Master Prompt Final** (menggantikan `JEDA_T12_T15_SPEC.md` dan revisi sebelumnya).

## Ringkasan Perbedaan dari Rencana Sebelumnya
1. **Ditambahkan Sprint 0 (Stabilisasi)** setelah T12 sebelum T13 (manifest `allowBackup="false"` & `networkSecurityConfig`, perbaikan `ErrorWidget.builder`, hapus dependency & kode mati, perbaikan desync kuota, optimasi I/O `TamperingGuard` & `incrementQuotaUsage`, rate limit register/Google & `npm audit fix`, perbaikan onboarding URI per-aplikasi, dokumentasi `ERD.md`/`ARCHITECTURE.md`/`FIELD_TEST.md`, CI minimal, seed 2 akun demo).
2. **T13:**
   - Ditambahkan klasifikasi ukuran pelonggaran: `reduction ≤ 0.5` → **KECIL** (24 jam), `> 0.5` / hapus kunci / kurangi detox / hapus aplikasi → **BESAR** (72 jam).
   - Ditambahkan jendela konfirmasi akhir `LOOSEN_CONFIRM_WINDOW_HOURS = 24` setelah masa tunggu (status `awaiting_confirmation`), maksimal 1 `PendingChange` aktif sekaligus.
   - Kunci terhubung tantangan **tidak bisa dilonggarkan** (hanya jalur menyerah).
   - `QuotaEntry` mendapat `@HiveField` baru nullable `createdAt` + `schema_version` di `user_stats`.
3. **T14:**
   - Tangga izin disederhanakan: **maks 3 izin/hari total semua aplikasi**, masing-masing **10 menit**, tanpa perpanjangan, jeda napas **10 / 30 / 60 detik**, jarak minimum antar izin `MIN_GAP_BETWEEN_PASSES_MINUTES = 10`.
   - Modifier jam malam dan kategori **dihapus** dari lingkup.
   - Pas Darurat kuota (`USE_EMERGENCY_TICKET`) **digabung** ke tangga izin (satu sistem, satu tombol di overlay).
   - Wajib menggunakan **Activity terpisah** (`UnlockRequestActivity` berbasis `FlutterActivity`), bukan route di `MainActivity`.
4. **Tahap Streak (Audit → Redesain)** ditambahkan secara eksplisit antara T14 dan T15:
   - Audit read-only terlebih dahulu sebelum redesain.
   - Redesain berbasis `daily_log(date_local, izin_dipakai, hari_bebas)`: hari bersih = ≥1 kunci aktif & izin ≤ 2; izin ke-3 memutus streak; pelonggaran aturan tidak memutus streak; perhitungan idempoten; efek api di tahap akhir.
5. **Konstanta terpusat:** Semua ambang/durasi berada di satu file konstanta per sisi (Dart & Kotlin).

---

## Konstanta Kebijakan (Terpusat)
| Konstanta | Nilai Awal | Mode Demo |
|---|---|---|
| `MAX_PASSES_PER_DAY` | 3 | 3 |
| `PASS_DURATION_MINUTES` | 10 | 10 (atau dipersingkat saat uji) |
| `BREATH_PAUSE_SECONDS` | 10 / 30 / 60 | 3 / 3 / 3 |
| `CLEAN_DAY_MAX_PASSES` | 2 | 2 |
| `MIN_GAP_BETWEEN_PASSES_MINUTES` | 10 | 0 |
| `INTENT_MIN_CHARS` / `INTENT_MIN_WORDS` | 15 / 3 | 15 / 3 |
| `LOOSEN_SMALL_WAIT_HOURS` | 24 | 1 menit |
| `LOOSEN_BIG_WAIT_HOURS` | 72 | 2 menit |
| `LOOSEN_BIG_THRESHOLD` | 0.5 (50%) | 0.5 |
| `LOOSEN_CONFIRM_WINDOW_HOURS` | 24 | 24 |
| `LOOSEN_MIN_DAYS_BETWEEN_APPROVED` | 4 | 4 (lewati untuk item demo) |
| `GRACE_PERIOD_MINUTES` | 5 | 5 |
| `TRUSTED_INVITE_TTL_DAYS` | 7 | 7 |
| `TRUSTED_REMOVAL_COOLDOWN_HOURS` | 72 | 72 (uji via env non-prod) |
| `TRUSTED_INVITES_PER_DAY` | 5 | 5 |
| `MAX_OWNERS_PER_TRUSTED` | 5 | 5 |
| `UNLOCK_REQUEST_TTL_MINUTES` | 15 | 15 |
| `APPROVAL_CONSUME_WINDOW_MINUTES` | 10 | 10 |
| `UNLOCK_REQUESTS_PER_DAY` | 5 (hari lokal server WIB) | 5 |
| `REASON_MIN_CHARS` / `REASON_MAX_CHARS` | 15 / 280 | 15 / 280 |
| `POLL_INTERVAL_SECONDS` | 3 | 3 |
| `KOMITMEN_LOOSEN_EXTRA_WAIT_HOURS` | 0 | 0 |
| `UNLOCK_REQUEST_RETENTION_DAYS` | 30 | 30 |
| `TAMPER_ALERT_MIN_INTERVAL_MINUTES` (T15d-1) | 30 | 30 |

---

## Tahapan Eksekusi & Titik Henti Laporan

### 1. T12 — Hapus Device Admin Total *(STOP & LAPORKAN)*
- **T12a (Native & Manifest):** Hapus `JedaDeviceAdminReceiver.kt`, `device_admin.xml`, `<receiver>` & `BIND_DEVICE_ADMIN`, handler MethodChannel Device Admin di `MainActivity.kt`, perbarui `StrictModeGuard.kt` agar hanya bergantung pada `hasStrictLockActive()`.
- **T12b (Flutter UI & Bridge):** Hapus `uninstall_friction_screen.dart` & seluruh rujukan Device Admin; perbaiki bug P0 `MissingPluginException` di `NativeBridgeService`; ganti "Bodyguard" → **"Kunci Ketat"** di UI.
- **T12c (Docs & Landing Page):** Perbarui `README.md` (termasuk 1 baris catatan migrasi penguji build lama), `PERMISSIONS.md`, `AUDIT.md`, dan 9 file landing page (`D:\jeda-landing-page\web`).

### 2. Sprint 0 — Stabilisasi *(STOP & LAPORKAN)*
- **Wajib (1–7):** `allowBackup="false"` + `networkSecurityConfig` non-cleartext; perbaikan `ErrorWidget.builder`; hapus dependency & kode mati (`flutter_inappwebview`, `permission_handler`, `path_provider`, `multer`, `BlockedDomain`, `isDnsFilterEnabled`, `clearBlockedState`) + ukur APK sebelum/sesudah; perbaikan desync kuota (`max(native, kiriman)` + unit test); optimasi performa (`TamperingGuard` & `incrementQuotaUsage` flush periodik + unit test + skrip `dumpsys batterystats`); backend rate limit `/auth/register` & `/auth/google` + `/users/search` min 2 char + `npm audit fix` tanpa `--force`; onboarding URI per-aplikasi + petunjuk cari "Jeda".
- **Opsional (8–10):** `docs/ERD.md`, `docs/ARCHITECTURE.md`, `docs/FIELD_TEST.md` (termasuk checklist Transsion); `.github/workflows/ci.yml`; seed 2 akun demo terverifikasi.

### 3. T13 — Aturan Asimetris, Mode Mandiri, & `ClockGuard` *(STOP & LAPORKAN)*
- **Rumus ukuran pelonggaran (`reduction ∈ [0,1]`):**
  - *Jadwal:* `missingMinutes / oldTotalBlockedMinutes` (bitset 7×1440).
  - *Kuota:* `(newQuotaMinutes - oldQuotaMinutes) / newQuotaMinutes`.
  - *Detox dipendekkan, hapus kunci, hapus aplikasi dari kunci, atau perubahan tipe:* selalu **BESAR** (`reduction = 1.0`).
  - `reduction ≤ 0.5` → KECIL (24 jam), `> 0.5` → BESAR (72 jam).
- Gerbang kebijakan tunggal `lib/core/policy/rule_policy.dart` mencakup seluruh titik edit/hapus + cooldown 4 hari + `PendingChange` (maks 1 aktif, konfirmasi 24 jam, fail-closed) + `QuotaEntry.createdAt` nullable + `schema_version`.
- `ClockGuard.kt` (`trustedNow()`, `BOOT_COUNT`, server `Date` header sync) + unit test jam palsu.

### 4. T14 — Tangga Izin Buka, Niat Tertulis, & `unlock_attempts` *(STOP & LAPORKAN)*
- `ladderFor` murni (3 izin/hari × 10 menit, 10/30/60 dtk, peringatan streak sebelum izin ke-3, `MIN_GAP_BETWEEN_PASSES_MINUTES = 10`).
- Gabungkan Pas Darurat kuota ke satu sistem tangga; luncurkan `UnlockRequestActivity` terpisah dari overlay (ukur latensi cold start); `TemporaryPass` native; pengecualian dialer & Jeda.
- SQLite `unlock_attempts` (`sqflite` + `path`) + `docs/QUERIES.md` (4 query).

### 5. Streak — Audit Read-Only *(STOP & LAPORKAN)* → Redesain
- Audit penuh jalur streak lokal & server; setelah disetujui, redesain berbasis `daily_log(date_local, izin_dipakai, hari_bebas)` (idempoten, hari tanpa kunci tidak menambah/memutus, efek api di tahap akhir).

### 6. T15 — Orang Terpercaya, Persetujuan, & Notifikasi *(Final Spec)*
- **Tujuan:** Akuntabilitas sosial (friksi & akuntabilitas, bukan keamanan mutlak; Jeda tidak memverifikasi identitas fisik orang terpercaya).
- **Keputusan Desain Final:**
  - Hanya pengguna yang **saling follow** (diverifikasi di server); maks 1 hubungan terbuka (`invited`/`active`/`pending_removal`) per pemilik; maks `MAX_OWNERS_PER_TRUSTED` (5) pemilik per orang terpercaya.
  - **Mode Komitmen** = ada hubungan `active` atau `pending_removal`; selain itu **Mode Mandiri**. Cache klien bersifat **fail-closed** (jika cache berkata Komitmen, tetap Komitmen offline hingga server memastikan sebaliknya).
  - Mengakhiri hubungan (oleh pemilik atau orang terpercaya) → `pending_removal` efektif setelah **72 jam** (pemohon bisa membatalkan; tanpa persetujuan otomatis).
  - Jenis permintaan: `temp_pass` (izin ke-4+ di Komitmen → 10 menit, tetap tercatat di `unlock_attempts` & `daily_log`) dan `loosen_rule` (pelonggaran aturan di Komitmen → menggantikan tunggu 24/72 jam & konfirmasi mandiri, berlaku pada `max(consume + KOMITMEN_LOOSEN_EXTRA_WAIT_HOURS, akhir jendela aktif)`). Kunci tantangan & Detox penuh tetap tidak bisa dibuka/dilonggarkan; kunci demo tetap terisolasi.
  - Privasi: orang terpercaya hanya melihat nama pemohon, `app_label`, durasi/`change_summary`, dan `reason` (tidak melihat riwayat pemakaian/daftar aplikasi/aturan lengkap). Push FCM & notifikasi memakai teks **netral**.
  - Status kedaluwarsa & penyelesaian `pending_removal` dihitung **lazy** (tanpa cron) dengan `UPDATE` bersyarat atomik.
  - Dependency baru yang disetujui: hanya `firebase_messaging` di T15b (alasan: membangunkan HP orang terpercaya saat ada permintaan/undangan).
- **Sub-tahap & Titik Henti:**
  - **T15a (Backend — STOP & LAPORKAN sebelum migrasi 005 & smoke test produksi):** `src/config/policy.js`, migrasi idempoten `src/db/migrations/005_trusted_person.sql` (`trusted_relations`, `unlock_requests`, `devices`), router `trusted.routes.js`, `unlockRequest.routes.js`, `device.routes.js`, notifikasi tabel `notifications` + push FCM netral (graceful fallback + hapus token invalid), tes 3 akun `tests/trusted_person.test.js`, perluasan `tests/schema_otp.test.js`, dan pembaruan `DEPLOY_CHECKLIST.md`.
  - **T15b (FCM Klien) + T15c (Flutter UI & Integrasi T13/T14 — buat tag `pre-t15` sebelum mulai; STOP & LAPORKAN):** `firebase_messaging`, registrasi perangkat, fallback polling 3 dtk, `TrustedModeResolver`, layar Orang Terpercaya / Undangan / Permintaan Masuk / Status Permintaan, integrasi `ladderFor` & `RuleChangeGate`, audit manifest hasil merge di `PERMISSIONS.md`, dan `docs/MANUAL_TEST_T15.md`.
  - **T15d-1 (Opsional — Peringatan Perlindungan Berubah, hanya jika T15a–c E2E di 2 akun sebelum 14 Des):** `device_secret` hash + native `TamperAlertSender` (`HttpURLConnection` tanpa dependency baru) + throttle `TAMPER_ALERT_MIN_INTERVAL_MINUTES = 30`. *(T15d-2 Heartbeat terjadwal ditunda dan dicatat di `AUDIT.md`.)*
- **KEPUTUSAN AGEN (Fail-closed & Konservatif):**
  - `UNLOCK_REQUESTS_PER_DAY` (5/hari) dan `TRUSTED_INVITES_PER_DAY` (5/hari) dihitung per hari kalender WIB (`Asia/Jakarta`, `UTC+7`) di server menggunakan batas awal hari WIB.
  - Pengambilan `GET /unlock-requests/incoming` membersihkan maksimal 50 baris kedaluwarsa yang lebih tua dari `UNLOCK_REQUEST_RETENTION_DAYS` (30 hari) secara lazy agar query tetap ringan.
  - `POST /unlock-requests/:id/decision` & `POST /unlock-requests/:id/cancel` & `POST /unlock-requests/:id/consume` mengembalikan `404` apabila pemanggil bukan peserta yang berwenang (anti-IDOR), dan `409` untuk konflik status pada peserta yang sah.
