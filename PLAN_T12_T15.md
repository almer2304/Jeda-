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
| `TRUSTED_REMOVAL_COOLDOWN_HOURS` | 72 | 2 menit |
| `UNLOCK_REQUEST_TTL_MINUTES` | 15 | 15 |
| `UNLOCK_REQUESTS_PER_DAY` | 5 | 5 |
| `HEARTBEAT_STALE_HOURS` | 8 | 8 |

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

### 6. T15 — Orang Terpercaya (+ Heartbeat jika E2E selesai sebelum 14 Des) *(STOP SEBELUM MULAI)*
- Migrasi `005_trusted_person.sql`, endpoint + tes supertest 3 akun, FCM push netral + fallback tabel `notifications` + polling 3 dtk, klien Flutter, dan (bila waktu cukup) `WorkManager` heartbeat + GitHub Actions cron (`CRON_SECRET`).
