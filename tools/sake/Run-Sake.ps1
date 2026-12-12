<#
.SYNOPSIS
  Starts the SAKE-AMD build from C:\SAKE\vodka-amd with the bench settings
  (Series X, ultrawide at the monitor's size, FSR Performance, no frame generation)
  and records its output to C:\SAKE\logs.

  The first run finds game_scarlett_master.exe on your drives and remembers it in
  C:\SAKE\game-path.txt (or pass -Game). It also downloads the runtimes the first time.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\SAKE\Run-Sake.ps1
#>
[CmdletBinding()]
param(
    [string]$Game = '',
    [string]$Dir = 'C:\SAKE\vodka-amd',
    [string]$Upscale = '0.5'
)
$ErrorActionPreference = 'Stop'
function Fail([string]$m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }

$exe = Join-Path $Dir 'vodka.exe'
if (-not (Test-Path $exe)) { Fail "$exe not found. Run Build-Sake.ps1 first." }

# 1. Game path
$saved = 'C:\SAKE\game-path.txt'
if (-not $Game -and (Test-Path $saved)) { $Game = (Get-Content $saved -Raw).Trim() }
if (-not $Game -or -not (Test-Path $Game)) {
    Write-Host 'Looking for game_scarlett_master.exe on your drives (once)...'
    $drives = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -gt 0 } | ForEach-Object { $_.Root }
    $found = foreach ($d in $drives) {
        Get-ChildItem $d -Filter game_scarlett_master.exe -Recurse -Depth 6 -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    $found = @($found | Where-Object { $_ })
    if ($found.Count -eq 0) { Fail 'game_scarlett_master.exe not found. Run again with -Game "<full path to game_scarlett_master.exe>".' }
    $Game = $found[0].FullName
}
Set-Content -Path $saved -Value $Game
Write-Host "Game: $Game" -ForegroundColor Green

# 2. Runtimes (first time only)
$getRt = Join-Path $Dir 'scripts\get-runtimes.ps1'
if (-not (Test-Path (Join-Path $Dir 'D3D12\D3D12Core.dll')) -or -not (Test-Path (Join-Path $Dir 'fsr'))) {
    Write-Host 'Downloading runtimes (D3D12 Agility SDK, FSR, SDL3)...'
    & powershell -ExecutionPolicy Bypass -File $getRt -Destination $Dir -Components D3D12, FSR, SDL3
    if ($LASTEXITCODE -ne 0) { Fail 'Runtime download failed. Paste the output above.' }
}

# 3. Settings for this run
$env:LARP_FSR_PATH        = Join-Path $Dir 'fsr'
$env:LARP_UPSCALER        = 'fsr'
$env:LARP_UPSCALER_SCALE  = $Upscale
$env:LARP_FRAME_GENERATION = 'off'
$env:LARP_FRAME_RATE      = '60'
$env:LARP_ULTRAWIDE       = '1'

# 4. Run and record
$logs = 'C:\SAKE\logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$log = Join-Path $logs ("run-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")
Write-Host "Starting SAKE-AMD. Output goes to $log" -ForegroundColor Cyan
Write-Host 'The first start compiles shaders: wait for the banner to reach 100%.'
Push-Location $Dir
try {
    & $exe run $Game --execute --console series-x *>&1 | Tee-Object -FilePath $log
    $code = $LASTEXITCODE
} finally { Pop-Location }

# 5. Report
Write-Host ''
Write-Host "exit code: $code" -ForegroundColor Yellow
if ($code -ne 0) {
    Write-Host '--- last 60 lines ---'
    Get-Content $log -Tail 60
    $crash = Get-ChildItem $env:LOCALAPPDATA\larp, $Dir -Recurse -Filter crashes.log -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($crash) { Write-Host "--- $($crash.FullName) (last 30 lines) ---"; Get-Content $crash.FullName -Tail 30 }
    Write-Host ''
    Write-Host 'Copy everything from "exit code" down and paste it into the thread.' -ForegroundColor Green
}
