$ErrorActionPreference = 'Stop'
$env:Path = "C:\Users\scout\.cargo\bin;C:\src\flutter\bin;$env:Path"
Set-Location -LiteralPath $PSScriptRoot

$p = Get-Process spytify_ferrum -ErrorAction SilentlyContinue
if ($p) {
  Write-Host ""
  Write-Host "Spytify Ferrum dang chay (PID: $($p.Id -join ', '))." -ForegroundColor Yellow
  Write-Host "Hay DONG HAN cua so Spytify Ferrum (bam X), roi nhan Enter de build ban moi." -ForegroundColor Yellow
  while ($true) {
    Read-Host "Dong app xong thi nhan Enter" | Out-Null
    $p = Get-Process spytify_ferrum -ErrorAction SilentlyContinue
    if (-not $p) { break }
    Write-Host "App van dang chay (PID: $($p.Id -join ', ')). Hay dong han roi nhan Enter lai." -ForegroundColor Yellow
  }
}

Write-Host ""
Write-Host "Dang build lai Flutter Windows (debug)..." -ForegroundColor Cyan
flutter build windows --debug
if ($LASTEXITCODE -ne 0) {
  Write-Host "Build that bai. Xem loi phia tren." -ForegroundColor Red
  exit 1
}

$exe = Join-Path $PSScriptRoot 'build\windows\x64\runner\Debug\spytify_ferrum.exe'
if (-not (Test-Path -LiteralPath $exe)) {
  Write-Host "Khong tim thay exe sau khi build: $exe" -ForegroundColor Red
  exit 1
}

$built = Get-Item -LiteralPath $exe
Write-Host ""
Write-Host "Build xong: $($built.FullName)" -ForegroundColor Green
Write-Host "Thoi gian build: $($built.LastWriteTime)" -ForegroundColor Green
Start-Process -FilePath $exe
