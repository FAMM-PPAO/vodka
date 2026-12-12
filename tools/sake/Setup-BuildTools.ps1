<#
.SYNOPSIS
  One-time install of what SAKE needs to build vodka.exe: Git, Rust (rustup) and
  Visual Studio 2022 Build Tools with the C++ workload and Windows SDK (dxc.exe).
  Run from an Administrator PowerShell. Safe to run again: installed tools are skipped.
#>
$ErrorActionPreference = 'Stop'
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'ERROR: run this from PowerShell opened with "Run as administrator".' -ForegroundColor Red; exit 1
}
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host 'ERROR: winget is missing. Install "App Installer" from the Microsoft Store, then run this again.' -ForegroundColor Red; exit 1
}

function Install-IfMissing([string]$id, [string]$check, [string[]]$extra) {
    if ($check -and (Get-Command $check -ErrorAction SilentlyContinue)) { Write-Host "OK: $id already installed"; return }
    Write-Host "Installing $id ..." -ForegroundColor Cyan
    $wgArgs = @('install', '--id', $id, '-e', '--accept-source-agreements', '--accept-package-agreements') + $extra
    & winget @wgArgs
}

Install-IfMissing 'Git.Git' 'git' @()
Install-IfMissing 'Rustlang.Rustup' 'rustup' @()

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$haveVc = $false
if (Test-Path $vswhere) {
    $haveVc = [bool](& $vswhere -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath)
}
if ($haveVc) { Write-Host 'OK: Visual Studio C++ build tools already installed' }
else {
    Install-IfMissing 'Microsoft.VisualStudio.2022.BuildTools' '' @('--override',
        '--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.Windows11SDK.22621 --includeRecommended')
}

Write-Host ''
Write-Host 'Done. CLOSE this PowerShell window and open a new one so the new tools are on PATH.' -ForegroundColor Green
