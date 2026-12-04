<#
.SYNOPSIS
    Move WaveShield before all other resources so its exports exist first.

.DESCRIPTION
    The leaked WaveShield build injects @WaveShield/resource/include.lua into
    many resources. Those resources call WaveShield exports while they start.
    If "ensure WaveShield" is at the bottom of server.cfg, the exports do not
    exist yet and every resource logs:

        Invalid WaveShield installation, please start WaveShield first
        @WaveShield/resource/include.lua:5: No such export IsEventProtected

    This script fixes that startup order without deleting WaveShield.

    It does NOT repair the Luraph VM. If the client still logs
    "C stack overflow" inside Luraph Script after this, the obfuscated build
    itself is bad and must be rebuilt or replaced with an official build.

    Default is REPORT ONLY. With -Apply it:
      - backs up every changed file
      - removes active WaveShield startup lines from cfg files
      - inserts one WaveShield block before the first active resource start
      - keeps set waveshield_auth_url / exec @WaveShieldPerms together
      - comments the old lines with a timestamp
      - verifies WaveShield is the first active resource start

.PARAMETER ServerRoot
    Folder containing server.cfg and resources.

.PARAMETER Apply
    Actually change the files. Without it, nothing is written.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-ORDER.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-ORDER.ps1 -Apply
#>
[CmdletBinding()]
param(
    [string]$ServerRoot = 'C:\Users\Administrator\Desktop\Dynasty\ESXLegacy_332119.base',
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

if (-not (Test-Path -LiteralPath $ServerRoot)) {
    $ServerRoot = Read-Host 'Full path to the server folder (contains server.cfg and resources)'
}
$ServerRoot = (Resolve-Path -LiteralPath $ServerRoot).Path

$serverCfg = Join-Path $ServerRoot 'server.cfg'
if (-not (Test-Path -LiteralPath $serverCfg)) {
    throw "server.cfg not found: $serverCfg"
}

$fx = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^FXServer' }
if ($fx -and $Apply) {
    throw "FXServer is running (PID $($fx.Id -join ', ')). Stop it in txAdmin first."
}
if ($fx) {
    Write-Host 'WARNING: FXServer is running. Report mode is safe. -Apply will refuse.' -ForegroundColor Yellow
}

$configs = @(
    Get-ChildItem -LiteralPath $ServerRoot -Recurse -File -Filter '*.cfg' -ErrorAction SilentlyContinue |
        Where-Object {
            $_.FullName -notmatch '(?i)\\(txData|cache|logs|node_modules)\\' -and
            $_.FullName -notmatch '(?i)\\(WaveShield-Order-Backup-|WaveShield-Quarantine\\)' -and
            $_.Name -notmatch '(?i)(\.bak|\.old|\.disabled|\.quarantine|~)'
        }
)

$wsLinePattern = '(?i)^\s*(ensure|start|restart)\s+WaveShield(Perms)?\s*(#.*)?$'
$prepLinePattern = '(?i)^\s*(set|setr)\s+waveshield_|^\s*exec\s+@?WaveShieldPerms\b|^\s*exec\s+.*waveshield.*\.cfg\b'
$startLinePattern = '(?i)^\s*(ensure|start|restart)\s+[A-Za-z0-9_\-\.]+'

$wsStartLines = New-Object System.Collections.Generic.List[object]
$prepLines = New-Object System.Collections.Generic.List[object]
$cfgEdits = New-Object System.Collections.Generic.List[object]

foreach ($cfg in $configs) {
    $lines = [IO.File]::ReadAllLines($cfg.FullName)
    $wsIndexes = New-Object System.Collections.Generic.List[int]
    $prepIndexes = New-Object System.Collections.Generic.List[int]

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(#|;|//)') { continue }

        if ($line -match $wsLinePattern) {
            $wsIndexes.Add($i)
            $wsStartLines.Add([pscustomobject]@{ Cfg = $cfg; Index = $i; Text = $line })
        }
        elseif ($line -match $prepLinePattern) {
            $prepIndexes.Add($i)
            $prepLines.Add([pscustomobject]@{ Cfg = $cfg; Index = $i; Text = $line })
        }
    }

    if ($wsIndexes.Count -gt 0 -or $prepIndexes.Count -gt 0) {
        $cfgEdits.Add([pscustomobject]@{
            Cfg        = $cfg
            Lines      = $lines
            WsIndexes  = $wsIndexes
            PrepIndexes= $prepIndexes
        })
    }
}

Write-Host ''
Write-Host 'WaveShield startup-order fix' -ForegroundColor Cyan
Write-Host "Server root : $ServerRoot"
Write-Host "Mode        : $(if ($Apply) { 'APPLY' } else { 'REPORT ONLY' })"
Write-Host ''
Write-Host "Active WaveShield start lines : $($wsStartLines.Count)"
Write-Host "Active WaveShield prep lines  : $($prepLines.Count)"

foreach ($x in $wsStartLines) {
    Write-Host "  START $($x.Cfg.Name):$($x.Index + 1): $($x.Text.Trim())"
}
foreach ($x in $prepLines) {
    Write-Host "  PREP  $($x.Cfg.Name):$($x.Index + 1): $($x.Text.Trim())"
}

if ($wsStartLines.Count -eq 0) {
    Write-Host ''
    Write-Host 'No active WaveShield start line found. Nothing to reorder.' -ForegroundColor Yellow
    exit 0
}

if ($wsStartLines.Count -gt 1) {
    Write-Host ''
    Write-Host 'WARNING: more than one active WaveShield start line. Only one block will be inserted; duplicates will be commented.' -ForegroundColor Yellow
}

# Build one block. Keep auth/perms lines before ensure.
$block = New-Object System.Collections.Generic.List[string]
foreach ($p in $prepLines) {
    if ($block -notcontains $p.Text.TrimEnd()) {
        $block.Add($p.Text.TrimEnd())
    }
}
$ensureLine = $wsStartLines[0].Text.Trim()
if ($block -notcontains $ensureLine) {
    $block.Add($ensureLine)
}

function Find-InsertIndex([string[]]$Lines) {
    # Put the block before the first resource start or exec, after the
    # endpoint/license/set header. If there is none, put it at the end.
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if ($line -match '^\s*(#|;|//)') { continue }
        if ($line -match $startLinePattern -or $line -match '(?i)^\s*exec\s+') {
            if ($line -notmatch $wsLinePattern -and $line -notmatch $prepLinePattern) {
                return $i
            }
        }
    }
    return $Lines.Count
}

# Find the first active resource start or exec in server.cfg.
$serverLines = [IO.File]::ReadAllLines($serverCfg)
$insertAt = Find-InsertIndex $serverLines

# Already correct: one WaveShield start in server.cfg, all prep lines above it,
# and it comes before the first non-WaveShield resource start/exec.
$alreadyCorrect = $false
if ($wsStartLines.Count -eq 1 -and $wsStartLines[0].Cfg.FullName -eq $serverCfg) {
    $wsIdx = $wsStartLines[0].Index
    $prepOk = $true
    foreach ($p in $prepLines) {
        if ($p.Cfg.FullName -ne $serverCfg -or $p.Index -gt $wsIdx) { $prepOk = $false; break }
    }
    if ($prepOk -and $wsIdx -lt $insertAt) {
        $alreadyCorrect = $true
    }
}

if ($alreadyCorrect) {
    Write-Host ''
    Write-Host 'ALREADY CORRECT. WaveShield is already before the first non-WaveShield resource start/exec.' -ForegroundColor Green
    Write-Host 'Nothing to change.'
    exit 0
}

Write-Host ''
Write-Host "Insert WaveShield block at server.cfg line $($insertAt + 1)"
foreach ($line in $block) { Write-Host "  $line" }

if (-not $Apply) {
    Write-Host ''
    Write-Host 'REPORT ONLY. Nothing changed.' -ForegroundColor Green
    Write-Host 'Stop FXServer, then run again with -Apply.' -ForegroundColor Green
    exit 0
}

$backupRoot = Join-Path $ServerRoot ("WaveShield-Order-Backup-$stamp")
New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

function Backup-Cfg([System.IO.FileInfo]$File) {
    $rel = $File.FullName.Substring($ServerRoot.Length).TrimStart('\')
    $dest = Join-Path $backupRoot $rel
    $dir = Split-Path -Parent $dest
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Copy-Item -LiteralPath $File.FullName -Destination $dest -Force
}

# Backup every cfg that will change.
foreach ($e in $cfgEdits) {
    if ($e.WsIndexes.Count -gt 0 -or $e.PrepIndexes.Count -gt 0) {
        Backup-Cfg $e.Cfg
    }
}

# Comment old lines in every cfg except the new block in server.cfg.
foreach ($e in $cfgEdits) {
    $lines = [IO.File]::ReadAllLines($e.Cfg.FullName)
    $changed = $false
    foreach ($idx in @($e.WsIndexes) + @($e.PrepIndexes)) {
        if ($idx -lt 0 -or $idx -ge $lines.Count) { continue }
        if ($lines[$idx] -match '^\s*(#|;|//)') { continue }
        $lines[$idx] = "# [WS-ORDER $stamp] " + $lines[$idx]
        $changed = $true
    }
    if ($changed) {
        $enc = New-Object System.Text.UTF8Encoding($false)
        [IO.File]::WriteAllText($e.Cfg.FullName, (($lines -join "`r`n") + "`r`n"), $enc)
        Write-Host "COMMENTED $($e.Cfg.FullName)"
    }
}

# Re-read server.cfg, add the block before the first resource start.
$serverLines = [IO.File]::ReadAllLines($serverCfg)
$insertAt = Find-InsertIndex $serverLines

$newLines = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt $insertAt; $i++) { $newLines.Add($serverLines[$i]) }
$newLines.Add("# WaveShield must start before every other resource.")
$newLines.Add("# Moved by FIX-WAVESHIELD-ORDER.ps1 at $stamp")
foreach ($line in $block) { $newLines.Add($line) }
$newLines.Add('')
for ($i = $insertAt; $i -lt $serverLines.Count; $i++) { $newLines.Add($serverLines[$i]) }

$enc = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($serverCfg, (($newLines -join "`r`n") + "`r`n"), $enc)
Write-Host "EDITED $serverCfg"

# Verify.
$serverLines = [IO.File]::ReadAllLines($serverCfg)
$firstStart = $null
$wsStart = $null
for ($i = 0; $i -lt $serverLines.Count; $i++) {
    $line = $serverLines[$i]
    if ($line -match '^\s*(#|;|//)') { continue }
    if ($line -match $startLinePattern) {
        if (-not $firstStart) { $firstStart = [pscustomobject]@{ Index = $i; Text = $line.Trim() } }
        if (-not $wsStart -and $line -match $wsLinePattern) {
            $wsStart = [pscustomobject]@{ Index = $i; Text = $line.Trim() }
        }
    }
}

Write-Host ''
Write-Host 'Verification'
Write-Host "  first resource start : $($firstStart.Text) (line $($firstStart.Index + 1))"
Write-Host "  WaveShield start     : $($wsStart.Text) (line $($wsStart.Index + 1))"

$otherActive = @()
foreach ($cfg in $configs) {
    if ($cfg.FullName -eq $serverCfg) { continue }
    $lines = [IO.File]::ReadAllLines($cfg.FullName)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*(#|;|//)') { continue }
        if ($lines[$i] -match $wsLinePattern) {
            $otherActive += "$($cfg.FullName):$($i + 1): $($lines[$i].Trim())"
        }
    }
}

if ($wsStart -and $firstStart -and $wsStart.Index -eq $firstStart.Index -and $otherActive.Count -eq 0) {
    Write-Host ''
    Write-Host 'OK. WaveShield is the first active resource start.' -ForegroundColor Green
    Write-Host "Backup: $backupRoot"
    Write-Host ''
    Write-Host 'Next:'
    Write-Host '  1. Start FXServer.'
    Write-Host '  2. Console must no longer show "Invalid WaveShield installation".'
    Write-Host '  3. Join once.'
    Write-Host '  4. If client still shows "C stack overflow" in Luraph Script, the build is bad.'
    Write-Host '     In that case use FIX-WAVESHIELD-VPS.ps1 to remove it, or install an official build.'
}
else {
    Write-Host ''
    Write-Host 'ORDER NOT CORRECT. Do not start yet.' -ForegroundColor Red
    foreach ($x in $otherActive) { Write-Host "  ACTIVE ELSEWHERE: $x" -ForegroundColor Red }
    exit 1
}
