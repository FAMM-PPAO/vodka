<#
.SYNOPSIS
  SAKE bench: captures frame times (PresentMon) plus RAM and VRAM of a running
  larp / MiniXS / VODKA process and writes one short summary to paste back.

.DESCRIPTION
  Start the game yourself, load into the bench spot, then run this script from
  an *Administrator* PowerShell. It does not start, read or change any game file.

  It downloads PresentMon (Intel's open-source frame-time capture tool) into
  C:\SAKE\tools the first time, captures for -Seconds, samples memory every
  2 seconds, and writes:
      C:\SAKE\bench\<Tag>.presentmon.csv   raw frame times
      C:\SAKE\bench\<Tag>.memory.csv       RAM / VRAM samples
      C:\SAKE\bench\<Tag>.summary.txt      the summary (also copied to clipboard)

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\SAKE\Bench-Scene.ps1 -Tag larpamd-461
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Tag,
    [int]$Seconds = 120,
    [int]$Countdown = 10,
    [string]$Process = '',
    [string]$OutDir = 'C:\SAKE\bench',
    [string]$ToolsDir = 'C:\SAKE\tools'
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Fail([string]$msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

# --- 1. Admin check (PresentMon needs it for ETW) ---------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Fail 'Run this from PowerShell opened with "Run as administrator".'
}

if ($Tag -notmatch '^[A-Za-z0-9._-]+$') { Fail 'Tag may only use letters, digits, dot, dash, underscore.' }
New-Item -ItemType Directory -Force -Path $OutDir, $ToolsDir | Out-Null

# --- 2. Find the game process -------------------------------------------------
$candidates = if ($Process) { @($Process) } else { @('larp', 'MiniXS', 'vodka') }
$proc = $null
foreach ($name in $candidates) {
    $p = Get-Process -Name $name -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 1
    if ($p) { $proc = $p; break }
}
if (-not $proc) { Fail "No running process named: $($candidates -join ', '). Start the game first, or pass -Process <name without .exe>." }
$exeName = "$($proc.ProcessName).exe"
Write-Host "Found $exeName (PID $($proc.Id))" -ForegroundColor Green

# --- 3. Get PresentMon --------------------------------------------------------
$pm = Get-ChildItem -Path $ToolsDir -Filter 'PresentMon*.exe' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
if (-not $pm) {
    Write-Host 'Downloading PresentMon (first run only)...'
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/GameTechDev/PresentMon/releases/latest' -Headers @{ 'User-Agent' = 'sake-bench' }
    $asset = $rel.assets | Where-Object { $_.name -match '^PresentMon-[\d\.]+-x64\.exe$' } | Select-Object -First 1
    if (-not $asset) { Fail "Could not find the PresentMon console exe in the latest release. Download it by hand from https://github.com/GameTechDev/PresentMon/releases into $ToolsDir" }
    $dest = Join-Path $ToolsDir $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $dest -UseBasicParsing
    $pm = Get-Item $dest
}
Write-Host "Using $($pm.Name)"

# --- 4. Countdown -------------------------------------------------------------
Write-Host ''
Write-Host "Switch to the game now and don't touch mouse or keyboard. Capture starts in $Countdown s and runs $Seconds s." -ForegroundColor Yellow
for ($i = $Countdown; $i -gt 0; $i--) { Write-Host -NoNewline "$i "; Start-Sleep -Seconds 1 }
Write-Host ''

# --- 5. Capture ---------------------------------------------------------------
$csvPath = Join-Path $OutDir "$Tag.presentmon.csv"
$memPath = Join-Path $OutDir "$Tag.memory.csv"
$sumPath = Join-Path $OutDir "$Tag.summary.txt"
Remove-Item $csvPath, $memPath, $sumPath -ErrorAction SilentlyContinue

$pmArgs = @('--process_id', "$($proc.Id)", '--output_file', "`"$csvPath`"", '--timed', "$Seconds",
            '--terminate_after_timed', '--stop_existing_session', '--session_name', 'sake_bench', '--no_console_stats')
$pmProc = Start-Process -FilePath $pm.FullName -ArgumentList $pmArgs -PassThru -WindowStyle Hidden

$samples = New-Object System.Collections.Generic.List[object]
$start = Get-Date
$deadline = $start.AddSeconds($Seconds + 15)
while (-not $pmProc.HasExited -and (Get-Date) -lt $deadline) {
    try {
        $proc.Refresh()
        if ($proc.HasExited) { break }
        $ded = 0; $shared = 0
        try {
            $c = Get-Counter -Counter @("\GPU Process Memory(pid_$($proc.Id)_*)\Dedicated Usage", "\GPU Process Memory(pid_$($proc.Id)_*)\Shared Usage") -ErrorAction Stop
            foreach ($s in $c.CounterSamples) {
                if ($s.Path -like '*dedicated usage') { $ded += $s.CookedValue } else { $shared += $s.CookedValue }
            }
        } catch { }
        $samples.Add([pscustomobject]@{
            t_s          = [math]::Round(((Get-Date) - $start).TotalSeconds, 1)
            ram_ws_mb    = [math]::Round($proc.WorkingSet64 / 1MB)
            ram_commit_mb= [math]::Round($proc.PrivateMemorySize64 / 1MB)
            vram_ded_mb  = [math]::Round($ded / 1MB)
            vram_shr_mb  = [math]::Round($shared / 1MB)
        })
    } catch { }
    Start-Sleep -Seconds 2
}
if (-not $pmProc.HasExited) { Stop-Process -Id $pmProc.Id -Force -ErrorAction SilentlyContinue }
$samples | Export-Csv -NoTypeInformation -Path $memPath
$crashed = $proc.HasExited

if (-not (Test-Path $csvPath)) { Fail "PresentMon wrote no CSV. Game crashed or PresentMon was blocked. Game exited: $crashed" }

# --- 6. Analyse ---------------------------------------------------------------
$rows = Import-Csv $csvPath
if (-not $rows -or $rows.Count -lt 10) { Fail 'Too few frames captured.' }
$cols = $rows[0].PSObject.Properties.Name
function Col([string[]]$names) { foreach ($n in $names) { if ($cols -contains $n) { return $n } }; return $null }
$cFt  = Col @('MsBetweenPresents', 'FrameTime')
$cGpu = Col @('MsGPUBusy', 'GPUBusy')
$cCpu = Col @('MsCPUBusy', 'CPUBusy')
if (-not $cFt) { Fail "CSV has no frame-time column. Columns: $($cols -join ',')" }

$inv = [Globalization.CultureInfo]::InvariantCulture
function Nums($colName) {
    $list = New-Object System.Collections.Generic.List[double]
    if (-not $colName) { return ,$list }
    foreach ($r in $rows) {
        $v = 0.0
        if ([double]::TryParse([string]$r.$colName, [Globalization.NumberStyles]::Float, $inv, [ref]$v) -and $v -gt 0) { $list.Add($v) }
    }
    return ,$list
}
$ft  = Nums $cFt
$gpu = Nums $cGpu
$cpu = Nums $cCpu

function Pct($list, [double]$p) {
    if ($list.Count -eq 0) { return [double]::NaN }
    $s = $list.ToArray(); [Array]::Sort($s)
    $s[[math]::Min($s.Length - 1, [int][math]::Round($p / 100.0 * ($s.Length - 1)))]
}
function AvgOf($list) { if ($list.Count -eq 0) { return [double]::NaN }; ($list | Measure-Object -Average).Average }
function LowFps($list, [double]$frac) {
    # average fps of the slowest $frac of frames (the common "1% low" definition)
    $s = $list.ToArray(); [Array]::Sort($s); [Array]::Reverse($s)
    $n = [math]::Max(1, [int][math]::Floor($s.Length * $frac))
    1000.0 / (($s[0..($n - 1)] | Measure-Object -Average).Average)
}

$totalMs  = ($ft | Measure-Object -Sum).Sum
$avgFps   = $ft.Count / ($totalMs / 1000.0)
$medFt    = Pct $ft 50
$p99Ft    = Pct $ft 99
$p999Ft   = Pct $ft 99.9
$maxFt    = ($ft | Measure-Object -Maximum).Maximum
$stutters = @($ft | Where-Object { $_ -gt 2.0 * $medFt }).Count
$over50   = @($ft | Where-Object { $_ -gt 50.0 }).Count
$avgSq = ($ft | ForEach-Object { $_ * $_ } | Measure-Object -Average).Average
$sdFt  = [math]::Sqrt([math]::Max(0, $avgSq - [math]::Pow(($totalMs / $ft.Count), 2)))

$gpuAvg = AvgOf $gpu
$cpuAvg = AvgOf $cpu
$bound = 'unknown (no GPU/CPU busy columns)'
if ($gpu.Count -gt 0) {
    $ratio = $gpuAvg / ($totalMs / $ft.Count)
    if ($ratio -ge 0.90) { $bound = 'GPU-bound' } elseif ($ratio -le 0.70) { $bound = 'CPU/stall-bound' } else { $bound = 'mixed' }
    $bound = "$bound (GPU busy = $([math]::Round($ratio * 100))% of frame time)"
}

function MemStat($prop) {
    if ($samples.Count -eq 0) { return 'n/a' }
    $m = $samples | Measure-Object -Property $prop -Average -Maximum
    "avg $([math]::Round($m.Average)) MB, peak $([math]::Round($m.Maximum)) MB"
}

$gpuName = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'Radeon|GeForce|Arc' } | Select-Object -First 1).Name
$drv     = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'Radeon|GeForce|Arc' } | Select-Object -First 1).DriverVersion
$cpuName = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
$ramGb   = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$exeVer  = ''
try { $exeVer = (Get-Item $proc.Path).VersionInfo.FileVersion } catch { }
$exeHash = ''
try { $exeHash = (Get-FileHash $proc.Path -Algorithm SHA256).Hash.Substring(0, 12) } catch { }

function F([double]$v, [int]$d = 1) { if ([double]::IsNaN($v)) { 'n/a' } else { [math]::Round($v, $d).ToString($inv) } }

$summary = @"
=== SAKE bench: $Tag ===
exe: $exeName  ver: $exeVer  sha256: $exeHash
pc: $cpuName | $gpuName (driver $drv) | $ramGb GB RAM
captured: $($ft.Count) frames over $(F ($totalMs/1000)) s   game exited during run: $crashed
avg fps:        $(F $avgFps)
1% low fps:     $(F (LowFps $ft 0.01))   (99th pct frame time $(F $p99Ft) ms)
0.1% low fps:   $(F (LowFps $ft 0.001))   (99.9th pct frame time $(F $p999Ft) ms)
frame time ms:  median $(F $medFt)  stdev $(F $sdFt)  max $(F $maxFt)
stutters:       $stutters frames > 2x median, $over50 frames > 50 ms
gpu busy ms:    $(F $gpuAvg)   cpu busy ms: $(F $cpuAvg)
bottleneck:     $bound
RAM working set:  $(MemStat 'ram_ws_mb')
RAM commit:       $(MemStat 'ram_commit_mb')
VRAM dedicated:   $(MemStat 'vram_ded_mb')
VRAM shared:      $(MemStat 'vram_shr_mb')
=== end ===
"@

$summary | Set-Content -Path $sumPath -Encoding UTF8
Write-Host ''
Write-Host $summary
try { $summary | Set-Clipboard; Write-Host 'Summary copied to clipboard. Paste it into the thread.' -ForegroundColor Green } catch { }
Write-Host "Files in $OutDir"
