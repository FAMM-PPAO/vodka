<#
.SYNOPSIS
  Pulls the SAKE branch of FAMM-PPAO/vodka, builds vodka.exe, and assembles a portable
  game folder (default C:\SAKE\vodka-amd): vodka.exe, shader-replace\, scripts\get-runtimes.ps1.
  Runtimes you already downloaded there are kept; the old vodka.exe is kept as a backup.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\SAKE\Build-Sake.ps1 
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\SAKE\vodka-amd',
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

# 3. Assemble the portable folder
New-Item -ItemType Directory -Force -Path $InstallDir, (Join-Path $InstallDir 'scripts'), (Join-Path $InstallDir 'shader-replace') | Out-Null
$dest = Join-Path $InstallDir 'vodka.exe'
if (Test-Path $dest) {
    $bak = Join-Path $InstallDir ("vodka.exe.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Copy-Item $dest $bak
    Write-Host "Backed up old exe to $bak"
}
Copy-Item $exe $dest -Force
$shaders = Join-Path $SrcDir 'target\shader-replace'
if (Test-Path $shaders) {
    Get-ChildItem (Join-Path $InstallDir 'shader-replace') -File | Remove-Item -Force
    Get-ChildItem $shaders -File | Where-Object { $_.Name -match '^[0-9a-f]{16}\.(compute|pixel|vertex|mesh)\.(dxil|views|interface)$' } |
        Copy-Item -Destination (Join-Path $InstallDir 'shader-replace') -Force
} else {
    Write-Host "WARNING: $shaders not found; replacement shaders not copied." -ForegroundColor Yellow
}
Copy-Item (Join-Path $SrcDir 'scripts\get-runtimes.ps1') (Join-Path $InstallDir 'scripts') -Force
foreach ($f in 'LICENSE', 'README.md', 'CHANGELOG.md') { Copy-Item (Join-Path $SrcDir $f) $InstallDir -Force }
$n = (Get-ChildItem (Join-Path $InstallDir 'shader-replace') -File).Count
Write-Host "Installed SAKE build $commit to $InstallDir ($n replacement shader files)" -ForegroundColor Green
