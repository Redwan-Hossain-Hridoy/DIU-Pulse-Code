# ════════════════════════════════════════════════════════════════════════
# DIU Pulse — production release build (backend spec 14.3, 16.4; v3.0 CR-25)
#
# Run from the project folder in PowerShell:
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1           # GitHub build: diu-pulse-<version>.apk + SHA-256
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1 -Play     # Play build: app bundle (.aab)
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1 -Github -Play   # both
#
# CR-25.1: the two builds come from the same code; --dart-define=DISTRIBUTION
# decides. The Play build has no self-update code and no install permission.
# Needs android\key.properties (your upload key, docs\RELEASE.md) and env\prod.json.
# Raise "version:" in pubspec.yaml (the number after + must grow) before every release.
# ════════════════════════════════════════════════════════════════════════
param([switch]$Github, [switch]$Play)
if (-not $Github -and -not $Play) { $Github = $true }
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Check($ok, $message) { if (-not $ok) { Write-Host $message -ForegroundColor Red; exit 1 } }

Check (Test-Path 'android\key.properties') 'android\key.properties is missing. See docs\RELEASE.md, step 2.'
Check (Test-Path 'env\prod.json') 'env\prod.json is missing. See docs\STAGE_1_SETUP.md.'
$prod = Get-Content 'env\prod.json' -Raw | ConvertFrom-Json
Check ($prod.ENV_NAME -eq 'prod') 'env\prod.json must contain "ENV_NAME": "prod".'
Check ($prod.SUPABASE_URL -like 'https://*.supabase.co') 'env\prod.json: SUPABASE_URL looks wrong.'
Check ($prod.SUPABASE_PUBLISHABLE_KEY -like 'sb_publishable_*') 'env\prod.json must use the PUBLISHABLE key, never a secret key.'

$version = ((Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value)
Write-Host "Building DIU Pulse $version for production ($($prod.SUPABASE_URL))" -ForegroundColor Green

Step 'Clean and get packages'
flutter clean | Out-Null
flutter pub get
Check ($LASTEXITCODE -eq 0) 'flutter pub get failed.'

Step 'Analyze and test'
flutter analyze
Check ($LASTEXITCODE -eq 0) 'flutter analyze reported problems.'
flutter test
Check ($LASTEXITCODE -eq 0) 'Some tests failed.'

$symbols = "build\symbols\$($version -replace '\+', '_')"
$plain = $version.Split('+')[0]
if ($Play) {
  Step 'Play build: app bundle for Google Play (obfuscated, DISTRIBUTION=play)'
  flutter build appbundle --release --dart-define-from-file=env/prod.json --dart-define=DISTRIBUTION=play --obfuscate --split-debug-info=$symbols
  Check ($LASTEXITCODE -eq 0) 'The app bundle build failed.'
}
if ($Github) {
  Step 'GitHub build: one universal APK (obfuscated, DISTRIBUTION=github)'
  flutter build apk --release --dart-define-from-file=env/prod.json --dart-define=DISTRIBUTION=github --obfuscate --split-debug-info=$symbols
  Check ($LASTEXITCODE -eq 0) 'The APK build failed.'
  # CR-25.2.2 – the release file name and its SHA-256 for the release notes and App settings.
  $apk = "build\app\outputs\flutter-apk\diu-pulse-$plain.apk"
  Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' $apk -Force
  $sha = (Get-FileHash $apk -Algorithm SHA256).Hash.ToLower()
}

Step 'Keep the debug symbols (needed to read crash reports)'
New-Item -ItemType Directory -Force -Path 'release-symbols' | Out-Null
$zip = "release-symbols\diu_pulse_$($version -replace '\+', '_')_symbols.zip"
Compress-Archive -Path "$symbols\*" -DestinationPath $zip -Force

Write-Host "`nDone." -ForegroundColor Green
if ($Play) { Write-Host "  Bundle : build\app\outputs\bundle\release\app-release.aab" }
if ($Github) {
  Write-Host "  APK    : $apk"
  Write-Host "  SHA-256: $sha"
  Write-Host "  Upload the APK to a GitHub release v$plain of diu-pulse-releases, put the SHA-256 in the release notes,"
  Write-Host "  then enter version, notes, APK link and SHA-256 in App settings (docs\UPDATE_1_1_DEPLOY.md)."
}
Write-Host "  Symbols: $zip  (keep privately; not in Git)"
