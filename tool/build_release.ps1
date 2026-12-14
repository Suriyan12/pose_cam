# Builds the Play Store upload (app bundle) and split APKs with the release key and the real
# AdMob IDs from ads.json. Fails if the key or any real ad ID is missing.
#
#   powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
#
# Needs: android\key.properties (release key) and ads.json (copy ads.example.json and fill in
# the IDs from the AdMob console). Neither file is committed.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Test-Path 'ads.json')) { throw 'ads.json not found. Copy ads.example.json to ads.json and put in your AdMob IDs.' }
if (-not (Test-Path 'android\key.properties')) { throw 'android\key.properties not found (release key). See README "Release signing".' }

$env:POSECAM_REQUIRE_RELEASE_KEY = 'true'
$env:POSECAM_REQUIRE_REAL_ADS = 'true'

flutter build appbundle --release --dart-define-from-file=ads.json
if ($LASTEXITCODE -ne 0) { throw 'App bundle build failed.' }
flutter build apk --release --split-per-abi --dart-define-from-file=ads.json
if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }

Write-Host ''
Write-Host 'Upload to Play Console: build\app\outputs\bundle\release\app-release.aab'
Write-Host 'APKs for direct install:  build\app\outputs\flutter-apk\'
