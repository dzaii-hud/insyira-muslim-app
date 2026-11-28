# Build AAB rilis Insyira (untuk Google Play).
#
# Kenapa ada skrip ini, bukan sekadar `flutter build appbundle`?
#
#   1. **Cache Gradle dipindah ke D:\gradle-home.**
#      Build rilis butuh beberapa GB di folder cache Gradle, dan drive C:
#      di komputer ini sudah nyaris penuh — build gagal dengan pesan
#      "There is not enough space on the disk" (bukan error kode).
#   2. **Alamat API wajib produksi.** AAB yang dibangun tanpa
#      `--dart-define=API_BASE_URL` akan menembak alamat LAN dev, dan SELURUH
#      data online (kajian, fawaidh, jadwal) kosong di HP pengguna.
#
# Pemakaian:
#   .\deploy\android\build-rilis.ps1
#
# Sebelum mengunggah ke Play: naikkan `version: 1.0.0+N` di pubspec.yaml DAN
# `nomorBuild` di lib/app_info.dart (Google Play menolak versionCode yang
# sudah pernah dipakai).

param(
    [string]$ApiBaseUrl = 'https://api.pusatoleolehpekanbaru.id/api'
)

$ErrorActionPreference = 'Stop'

if ($ApiBaseUrl -notlike '*/api') {
    throw "ApiBaseUrl wajib diakhiri '/api' (nilai sekarang: $ApiBaseUrl)."
}

$akar = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Push-Location $akar

try {
    # Cache Gradle di D: kalau ada (lihat catatan di atas).
    if (Test-Path 'D:\gradle-home') {
        $env:GRADLE_USER_HOME = 'D:\gradle-home'
        Write-Host "GRADLE_USER_HOME = D:\gradle-home" -ForegroundColor DarkGray
    }

    $versi = (Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    Write-Host "Versi: $versi" -ForegroundColor Cyan
    Write-Host "API : $ApiBaseUrl" -ForegroundColor Cyan

    flutter build appbundle --release "--dart-define=API_BASE_URL=$ApiBaseUrl"
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build appbundle gagal (exit $LASTEXITCODE)."
    }

    $aab = Join-Path $akar 'build\app\outputs\bundle\release\app-release.aab'
    if (-not (Test-Path $aab)) {
        throw "AAB tidak terbentuk di $aab"
    }

    $ukuran = [math]::Round((Get-Item $aab).Length / 1MB, 1)
    Write-Host ""
    Write-Host "SELESAI: $aab ($ukuran MB)" -ForegroundColor Green
    Write-Host "Unggah berkas ini ke Google Play Console (Internal/Closed testing)." -ForegroundColor Green
}
finally {
    Pop-Location
}
