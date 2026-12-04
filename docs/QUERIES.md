# QUERIES.md — Dokumentasi Query Analitik Lokal `unlock_attempts` (T14c)

Tabel `unlock_attempts` disimpan 100% lokal di SQLite (`jeda_unlock_attempts.db`, `databaseVersion = 1`). Alasan penambahan dependency `sqflite` + `path`: mendukung migrasi skema berversi (`onCreate`/`onUpgrade`) dan query agregat SQL terindeks secara langsung tanpa membaca seluruh baris ke memori.

## Skema & Indeks

```sql
CREATE TABLE unlock_attempts (
  id TEXT PRIMARY KEY,
  package_name TEXT NOT NULL,
  app_label TEXT NOT NULL,
  lock_id TEXT NOT NULL,
  attempt_no INTEGER NOT NULL,
  ladder_level INTEGER NOT NULL,
  intent_text TEXT NOT NULL,
  requested_minutes INTEGER NOT NULL,
  granted_minutes INTEGER NOT NULL,
  outcome TEXT NOT NULL CHECK(outcome IN ('pass_granted', 'cancelled', 'blocked', 'approval_requested')),
  created_at_utc INTEGER NOT NULL,
  local_hour INTEGER NOT NULL,
  local_dow INTEGER NOT NULL
);

CREATE INDEX idx_unlock_attempts_created_at_utc ON unlock_attempts(created_at_utc);
CREATE INDEX idx_unlock_attempts_package_name   ON unlock_attempts(package_name);
CREATE INDEX idx_unlock_attempts_local_hour     ON unlock_attempts(local_hour);
```

- **`idx_unlock_attempts_created_at_utc`:** Mempercepat filter rentang waktu (`WHERE created_at_utc >= ?`) untuk Query 1, Query 3, dan hitung izin harian.
- **`idx_unlock_attempts_package_name`:** Mempercepat pengelompokan per aplikasi (`GROUP BY package_name`) pada Query 2.
- **`idx_unlock_attempts_local_hour`:** Mempercepat agregasi distribusi jam rawan (`GROUP BY local_hour`) pada Query 1.

---

## 4 Query Agregat Utama

### 1. Permintaan per Jam (7 Hari Terakhir)
Menunjukkan jam-jam paling rawan impuls pengguna selama seminggu terakhir.
```sql
SELECT local_hour, COUNT(*) AS request_count
FROM unlock_attempts
WHERE created_at_utc >= ? -- nowUtcMs - 7 hari
GROUP BY local_hour
ORDER BY local_hour ASC;
```
**Indeks dipakai:** `idx_unlock_attempts_created_at_utc` (filter 7 hari) + `idx_unlock_attempts_local_hour`.

### 2. 5 Aplikasi dengan Permintaan Terbanyak
Menunjukkan aplikasi mana yang paling sering memicu keinginan membuka paksa.
```sql
SELECT package_name, app_label, COUNT(*) AS request_count
FROM unlock_attempts
GROUP BY package_name, app_label
ORDER BY request_count DESC, package_name ASC
LIMIT 5;
```
**Indeks dipakai:** `idx_unlock_attempts_package_name`.

### 3. Tren Harian (7 Hari Terakhir)
Menunjukkan perkembangan harian jumlah permintaan, izin yang disetujui, dan yang dibatalkan sendiri oleh pengguna.
```sql
SELECT
  date((created_at_utc + ?) / 1000, 'unixepoch') AS day_local,
  COUNT(*) AS total_requests,
  SUM(CASE WHEN outcome = 'pass_granted' THEN 1 ELSE 0 END) AS granted_count,
  SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_count
FROM unlock_attempts
WHERE created_at_utc >= ? -- nowUtcMs - N hari
GROUP BY day_local
ORDER BY day_local ASC;
```
**Indeks dipakai:** `idx_unlock_attempts_created_at_utc`.

### 4. Rasio Permintaan yang Dibatalkan
Mengukur efektivitas jeda napas & niat tertulis: seberapa sering pengguna mengurungkan niat membuka aplikasi.
```sql
SELECT
  COUNT(*) AS total_requests,
  SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_count,
  CASE
    WHEN COUNT(*) = 0 THEN 0.0
    ELSE CAST(SUM(CASE WHEN outcome = 'cancelled' THEN 1 ELSE 0 END) AS REAL) / COUNT(*)
  END AS cancellation_ratio
FROM unlock_attempts;
```
**Alasan:** Agregasi satu lintasan (*single-pass*) atas seluruh riwayat lokal; sangat cepat karena skala data lokal perangkat (ratusan–ribuan baris).
