# Skrip Pengukuran Baterai Jeda (adb dumpsys batterystats)
# Jalankan saat HP Android terhubung via USB (ADB debugging aktif).
# TIDAK dijalankan otomatis oleh agent; siapkan untuk uji lapangan pemilik.

param(
    [ValidateSet("reset", "collect")]
    [string]$Mode = "collect",
    [string]$Package = "com.mindfullock.app",
    [string]$OutFile = "battery_report_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
)

if ($Mode -eq "reset") {
    Write-Host "[1/2] Mereset statistik baterai (cabut charger setelah ini untuk mulai uji)..."
    adb shell dumpsys batterystats --reset
    adb shell dumpsys batterystats --enable full-wake-history
    Write-Host "[2/2] Selesai. Biarkan HP berjalan 2-3 jam (termasuk layar mati lama), lalu jalankan:"
    Write-Host "      .\docs\measure_battery.ps1 -Mode collect"
    exit 0
}

Write-Host "Mengambil dumpsys batterystats untuk $Package -> $OutFile ..."
$header = @"
=== JEDA BATTERY STATS REPORT ===
Timestamp : $(Get-Date -Format o)
Device    : $(adb shell getprop ro.product.manufacturer) $(adb shell getprop ro.product.model)
Android   : $(adb shell getprop ro.build.version.release) (SDK $(adb shell getprop ro.build.version.sdk))
Package   : $Package
=================================
"@
$header | Out-File -FilePath $OutFile -Encoding utf8
adb shell dumpsys batterystats $Package | Out-File -FilePath $OutFile -Append -Encoding utf8
Write-Host "Ringkasan wake locks & estimasi daya tersimpan di $OutFile"
