# Lenh ngan cho Spytify. Go: .\spytify <lenh>
param([string]$Lenh = 'help', [string]$Noi = 'pc')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$core = Join-Path $root 'core'
$web = Join-Path $root 'website'
$site = 'https://www.spytify.stream'

foreach ($dir in "$env:USERPROFILE\.cargo\bin", 'C:\src\flutter\bin') {
  if (Test-Path -LiteralPath $dir) { $env:Path = "$dir;$env:Path" }
}

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }

function Stop-Here($text) {
  Write-Host "`nDUNG LAI: $text" -ForegroundColor Red
  exit 1
}

# Chay mot chuong trinh trong thu muc $dir, loi thi dung han.
function Run($dir, $exe, [string[]]$argv) {
  Set-Location -LiteralPath $dir
  Write-Host "> $exe $argv" -ForegroundColor DarkGray
  & $exe @argv
  if ($LASTEXITCODE -ne 0) { Stop-Here "'$exe $argv' bi loi. Xem dong bao loi phia tren." }
}

function Assert-AppClosed {
  if (Get-Process Spytify -ErrorAction SilentlyContinue) { Stop-Here 'Spytify dang mo. Dong app roi chay lai.' }
}

function Test-Api {
  Step 'Test API'
  Run $root 'node' @('--test', 'tests/community.test.mjs', 'tests/library.test.mjs', 'tests/security.test.mjs')
}

# Lay ma moi nhat, vi workflow tu sua website/sidestore.json tren GitHub.
function Update-Code {
  Step 'Lay ma moi nhat tu GitHub'
  Set-Location -LiteralPath $root
  $before = @(git stash list).Count
  Run $root 'git' @('pull', '--rebase', '--autostash', 'origin', 'main')
  if (@(git stash list).Count -gt $before) {
    Stop-Here 'Phan dang sua bi trung voi ma moi. Git da cat no trong stash, chua mat gi. Hay nho xu ly truoc khi chay tiep.'
  }
}

function Test-Site {
  Step 'Kiem tra trang that'
  $bad = 0
  foreach ($path in '/', '/terms', '/join', '/sidestore.json', '/api/auth-google?health=1') {
    try {
      $code = (Invoke-WebRequest -Uri "$site$path" -UseBasicParsing -TimeoutSec 20).StatusCode
      Write-Host "  OK   $path ($code)" -ForegroundColor Green
    } catch {
      $bad++
      Write-Host "  LOI  $path  $($_.Exception.Message)" -ForegroundColor Red
    }
  }
  if ($bad) { Stop-Here "$bad trang bi loi. Quay ve ban web truoc: .\spytify rollback" }
}

# ---- Android ----

function Get-AndroidSdk {
  foreach ($dir in $env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, "$env:LOCALAPPDATA\Android\Sdk") {
    if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'platform-tools\adb.exe'))) { return $dir }
  }
  Stop-Here 'Chua thay Android SDK. Cai Android Studio (developer.android.com/studio), mo len mot lan de no tai SDK, chay: flutter doctor --android-licenses, roi chay lai.'
}

function Get-Phones($adb) {
  @(& $adb devices | Where-Object { $_ -match "^(\S+)\s+device$" } | ForEach-Object { ($_ -split '\s+')[0] })
}

# Khong co may nao cam vao thi mo may ao dau tien.
function Start-Emulator($sdk, $adb) {
  if (& $adb devices | Where-Object { $_ -match '\sunauthorized$' }) {
    Stop-Here 'Dien thoai chua cho phep. Mo khoa man hinh, bam Allow o bang USB debugging, roi chay lai.'
  }
  $emulator = Join-Path $sdk 'emulator\emulator.exe'
  $avd = $null
  if (Test-Path -LiteralPath $emulator) {
    $avd = & $emulator -list-avds | Where-Object { $_ -match '^[\w.-]+$' } | Select-Object -First 1
  }
  if (-not $avd) {
    Stop-Here 'Khong thay dien thoai hay may ao. Cam dien thoai Android bang cap va bat USB debugging, hoac tao may ao trong Android Studio > Device Manager.'
  }
  Step "Mo may ao $avd"
  Start-Process -FilePath $emulator -ArgumentList '-avd', $avd
  for ($i = 0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    $phone = Get-Phones $adb | Select-Object -First 1
    if ($phone -and "$(& $adb -s $phone shell getprop sys.boot_completed)".Trim() -eq '1') { return $phone }
  }
  Stop-Here 'May ao mo qua lau. Doi no len man hinh chinh roi chay lai.'
}

function Start-Android {
  $sdk = Get-AndroidSdk
  $adb = Join-Path $sdk 'platform-tools\adb.exe'
  $phones = @(Get-Phones $adb)
  if ($phones.Count -eq 0) {
    $phone = Start-Emulator $sdk $adb
  } elseif ($phones.Count -eq 1) {
    $phone = $phones[0]
  } else {
    for ($i = 0; $i -lt $phones.Count; $i++) { Write-Host "  $($i + 1). $($phones[$i])" }
    $pick = 0
    if (-not [int]::TryParse((Read-Host 'Chon so may'), [ref]$pick) -or $pick -lt 1 -or $pick -gt $phones.Count) {
      Stop-Here 'So may khong dung.'
    }
    $phone = $phones[$pick - 1]
  }

  # Ban thu ky bang khoa khac nen khong cai de len ban tai tu web duoc: flutter se go ban cu.
  $info = (& $adb -s $phone shell dumpsys package stream.spytify.app) -join "`n"
  if ($info -match 'versionName=' -and $info -notmatch 'DEBUGGABLE') {
    Write-Host "`nMay $phone dang co ban Spytify tai tu web. Cai ban thu se XOA ban do va du lieu cua no tren may." -ForegroundColor Yellow
    if ((Read-Host 'Go dong y de tiep tuc') -ne 'dong y') { Stop-Here 'Da huy, chua thay doi gi tren dien thoai.' }
  }

  $targets = @{ 'arm64-v8a' = 'aarch64-linux-android'; 'armeabi-v7a' = 'armv7-linux-androideabi'; 'x86_64' = 'x86_64-linux-android' }
  $abi = "$(& $adb -s $phone shell getprop ro.product.cpu.abi)".Trim()
  $target = $targets[$abi]
  if (-not $target) { Stop-Here "Khong ho tro loai chip '$abi'." }
  Step 'Chuan bi loi Rust cho Android'
  Run $core 'rustup' @('target', 'add', $target)
  Step "Build va mo app tren $phone (r: nap lai giao dien, q: thoat)"
  Run $app 'flutter' @('run', '-d', $phone)
}

switch ($Lenh.ToLower()) {
  'web' {
    Update-Code
    Step 'Cai thu vien'
    Run $web 'npm' @('install')
    Test-Api
    Step 'Dua web len Cloudflare'
    Run $web 'npx' @('wrangler', 'deploy')
    Test-Site
    Write-Host "`nXONG. Web da len." -ForegroundColor Green
  }
  'run' {
    if ($Noi -eq 'pc') { & (Join-Path $app 'rebuild-and-run.ps1') }
    elseif ($Noi -eq 'mobile') {
      Assert-AppClosed
      Step 'Mo app Windows voi khung dien thoai (r: nap lai giao dien, q: thoat, Ctrl+Shift+M: bat/tat khung)'
      Run $app 'flutter' @('run', '-d', 'windows', '--dart-define=MOBILE_PREVIEW=true')
    }
    else { Stop-Here "Khong hieu '$Noi'. Dung: run hoac run mobile. Chay tren Android that thi dung: .\spytify android" }
  }
  'android' { Start-Android }
  'build' {
    Assert-AppClosed
    Step 'Build ban Windows (release)'
    Run $app 'flutter' @('build', 'windows', '--release')
    Write-Host "`nXONG: $(Join-Path $app 'build\windows\x64\runner\Release\Spytify.exe')" -ForegroundColor Green
  }
  'test' {
    Test-Api
    Step 'Kiem tra app'
    Run $app 'dart' @('analyze')
    Run $app 'flutter' @('test')
    Step 'Test loi Rust'
    Run $core 'cargo' @('test', '--locked')
    Write-Host "`nXONG. Tat ca deu dat." -ForegroundColor Green
  }
  'check' { Test-Site }
  'dev' { Run $web 'npx' @('wrangler', 'dev') }
  'log' { Run $web 'npx' @('wrangler', 'tail') }
  'rollback' { Run $web 'npx' @('wrangler', 'rollback') }
  default {
    if ($Lenh -ne 'help') { Write-Host "Khong co lenh '$Lenh'." -ForegroundColor Yellow }
    Write-Host @'

  .\spytify web          Lay ma moi, test, dua web len, kiem tra trang that
  .\spytify run          Build va mo app Windows
  .\spytify run mobile   Mo app Windows voi giao dien dien thoai
  .\spytify android      Chay tren dien thoai Android hoac may ao
  .\spytify build        Build ban Windows de phat hanh
  .\spytify test         Chay toan bo test
  .\spytify check        Kiem tra trang that co song khong
  .\spytify dev          Chay web thu tren may
  .\spytify log          Xem loi web truc tiep
  .\spytify rollback     Quay ve ban web truoc
'@
    if ($Lenh -ne 'help') { exit 1 }
  }
}
