<#
.SYNOPSIS
  Pulls the SAKE branch of FAMM-PPAO/vodka, builds vodka.exe, and copies it into your
  VODKA folder (the old vodka.exe is kept as a timestamped backup).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\SAKE\Build-Sake.ps1 -InstallDir 'D:\Games\VODKA'
#>
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [string]$Branch = 'claude/project-thread-bcqvw3',
    [string]$SrcDir = 'C:\SAKE\src\vodka',
    [string]$Repo = 'https://github.com/FAMM-PPAO/vodka.git'
)
$ErrorActionPreference = 'Stop'
function Fail([string]$m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }
foreach ($t in 'git', 'cargo') {
    if (-not (Get-Command $t -ErrorAction SilentlyContinue)) { Fail "$t not found. Run Setup-BuildTools.ps1 first, then open a NEW PowerShell window." }
}

# 1. Get or update the source
if (-not (Test-Path (Join-Path $SrcDir '.git'))) {
    New-Item -ItemType Directory -Force -Path (Split-Path $SrcDir) | Out-Null
    git clone --branch $Branch $Repo $SrcDir
    if ($LASTEXITCODE -ne 0) { Fail 'git clone failed.' }
} else {
    git -C $SrcDir fetch origin $Branch
    if ($LASTEXITCODE -ne 0) { Fail 'git fetch failed.' }
    git -C $SrcDir checkout -B $Branch FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { Fail 'git checkout failed (local edits in the source folder?).' }
}
$commit = (git -C $SrcDir rev-parse --short HEAD).Trim()
Write-Host "Source at $commit" -ForegroundColor Green

# 2. Build (first build takes a while: Rust toolchain download + full compile)
Push-Location $SrcDir
try {
    cargo build --release --locked -p larp
    if ($LASTEXITCODE -ne 0) { Fail 'cargo build failed. Paste the last 40 lines of output into the thread.' }
} finally { Pop-Location }
$exe = Join-Path $SrcDir 'target\release\vodka.exe'
if (-not (Test-Path $exe)) { Fail "Build finished but $exe is missing." }

# 3. Install
if ($InstallDir) {
    if (-not (Test-Path $InstallDir)) { Fail "InstallDir '$InstallDir' does not exist." }
    $dest = Join-Path $InstallDir 'vodka.exe'
    if (Test-Path $dest) {
        $bak = Join-Path $InstallDir ("vodka.exe.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        Copy-Item $dest $bak
        Write-Host "Backed up old exe to $bak"
    }
    Copy-Item $exe $dest -Force
    Write-Host "Installed SAKE build $commit to $dest" -ForegroundColor Green
} else {
    Write-Host "Built $exe (commit $commit). Pass -InstallDir to copy it into your VODKA folder." -ForegroundColor Green
}
