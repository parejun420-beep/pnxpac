<#
.SYNOPSIS
    Read-only check: is WaveShield in the right order, and is the build the
    known cracked one that crashes clients?

.DESCRIPTION
    This script NEVER writes, moves, or deletes anything. It only reads.

    It reports:
      - where WaveShield starts compared to every other resource
      - which resources WaveShield has injected @WaveShield include lines into
      - which resources have .wsbak backups from the WaveShield installer
      - the SHA-256 of WaveShield/resource/include.lua and whether it matches
        the leaked FMA build that crashes the FiveM client

    Use it before running any fix script. If something looks wrong, stop and
    read the report instead of guessing.

.PARAMETER ServerRoot
    Folder containing server.cfg and resources.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\CHECK-WAVESHIELD-IMPACT.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\CHECK-WAVESHIELD-IMPACT.ps1 -ServerRoot "D:\FXServer\server-data"
#>
[CmdletBinding()]
param(
    [string]$ServerRoot = 'C:\Users\Administrator\Desktop\Dynasty\ESXLegacy_332119.base'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $ServerRoot)) {
    $ServerRoot = Read-Host 'Full path to the server folder (contains server.cfg and resources)'
}
$ServerRoot = (Resolve-Path -LiteralPath $ServerRoot).Path

$serverCfg = Join-Path $ServerRoot 'server.cfg'
if (-not (Test-Path -LiteralPath $serverCfg)) {
    throw "server.cfg not found: $serverCfg"
}

$res = Join-Path $ServerRoot 'resources'
$wsLinePattern = '(?i)^\s*(ensure|start|restart)\s+WaveShield(Perms)?\s*(#.*)?$'
$anyStartPattern = '(?i)^\s*(ensure|start|restart)\s+[A-Za-z0-9_\-\.]+'
$wsRefPattern = '(?i)waveshield'
$knownCrackedPrefix = '84B0D9EE037B2BC01E68'

Write-Host ''
Write-Host 'WaveShield impact check (READ ONLY)' -ForegroundColor Cyan
Write-Host "Server root : $ServerRoot"
Write-Host 'This script does not write, move, or delete any file.'
Write-Host ''

# ---------- 1. Startup order ----------
Write-Host '1. Startup order' -ForegroundColor Cyan
Write-Host '----------------'

$wsHits = New-Object System.Collections.Generic.List[object]
$firstStart = $null
$cfgFiles = @(
    Get-ChildItem -LiteralPath $ServerRoot -Recurse -File -Filter '*.cfg' -ErrorAction SilentlyContinue |
        Where-Object {
            $_.FullName -notmatch '(?i)\\(txData|cache|logs|node_modules)\\' -and
            $_.FullName -notmatch '(?i)\\(WaveShield-Order-Backup-|WaveShield-Quarantine\\)' -and
            $_.Name -notmatch '(?i)(\.bak|\.old|\.disabled|\.quarantine|~)'
        }
)

foreach ($cfg in $cfgFiles) {
    $lines = [IO.File]::ReadAllLines($cfg.FullName)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(#|;|//)') { continue }
        if ($line -match $wsLinePattern) {
            $wsHits.Add([pscustomobject]@{ Cfg = $cfg; Index = $i; Text = $line.Trim() })
        }
        if (-not $firstStart -and $line -match $anyStartPattern -and $line -notmatch $wsLinePattern) {
            if ($cfg.FullName -eq $serverCfg) {
                $firstStart = [pscustomobject]@{ Cfg = $cfg; Index = $i; Text = $line.Trim() }
            }
        }
    }
}

if ($wsHits.Count -eq 0) {
    Write-Host '  WaveShield start line : NOT FOUND' -ForegroundColor Yellow
    Write-Host '  Nothing can load @WaveShield includes, so no include errors.'
}
else {
    foreach ($h in $wsHits) {
        Write-Host ("  WaveShield start line : {0}:{1}: {2}" -f $h.Cfg.Name, ($h.Index + 1), $h.Text)
    }
}

if ($firstStart) {
    Write-Host ("  First other resource  : {0}:{1}: {2}" -f $firstStart.Cfg.Name, ($firstStart.Index + 1), $firstStart.Text)
}
else {
    Write-Host '  First other resource  : none found in server.cfg'
}

$orderOk = $false
if ($wsHits.Count -eq 1 -and $wsHits[0].Cfg.FullName -eq $serverCfg -and $firstStart -and $wsHits[0].Index -lt $firstStart.Index) {
    $orderOk = $true
}
if ($wsHits.Count -gt 1) {
    Write-Host '  Order verdict         : WARN - more than one active WaveShield start line' -ForegroundColor Yellow
}
elseif ($orderOk) {
    Write-Host '  Order verdict         : OK - WaveShield starts before other resources' -ForegroundColor Green
}
elseif ($wsHits.Count -eq 1) {
    Write-Host '  Order verdict         : WARN - WaveShield starts after another resource' -ForegroundColor Yellow
    Write-Host '                          This causes "Invalid WaveShield installation" and'
    Write-Host '                          "No such export IsEventProtected" errors.'
    Write-Host '                          FIX-WAVESHIELD-ORDER.ps1 changes only .cfg lines and'
    Write-Host '                          backs them up. It does not touch resource files.'
}
Write-Host ''

# ---------- 2. Resource injection ----------
Write-Host '2. Resources WaveShield touched' -ForegroundColor Cyan
Write-Host '-------------------------------'

$resourceHits = New-Object System.Collections.Generic.List[object]
$wsbakCount = 0

if (Test-Path -LiteralPath $res) {
    $dirs = @(Get-ChildItem -LiteralPath $res -Directory -ErrorAction SilentlyContinue)
    foreach ($d in $dirs) {
        if ($d.Name -match '(?i)^WaveShield(Perms)?$') { continue }
        $manifestNames = @('fxmanifest.lua', '__resource.lua')
        $manifests = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $manifestNames -contains $_.Name })
        $refs = New-Object System.Collections.Generic.List[string]
        foreach ($m in $manifests) {
            $mlines = [IO.File]::ReadAllLines($m.FullName)
            for ($i = 0; $i -lt $mlines.Count; $i++) {
                $line = $mlines[$i]
                if ($line -match '^\s*(#|;|//)') { continue }
                if ($line -match $wsRefPattern) {
                    $refs.Add(("{0}:{1}: {2}" -f $m.Name, ($i + 1), $line.Trim()))
                }
            }
        }
        $baks = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Filter '*.wsbak' -ErrorAction SilentlyContinue)
        $wsbakCount += $baks.Count
        if ($refs.Count -gt 0 -or $baks.Count -gt 0) {
            $resourceHits.Add([pscustomobject]@{ Name = $d.Name; Refs = $refs; Baks = $baks.Count })
        }
    }
}

if ($resourceHits.Count -eq 0) {
    Write-Host '  No resource references WaveShield. Nothing injected.' -ForegroundColor Green
}
else {
    Write-Host ("  Resources with WaveShield refs: {0}" -f $resourceHits.Count)
    foreach ($r in $resourceHits) {
        Write-Host ("  - {0}  (refs {1}, .wsbak {2})" -f $r.Name, $r.Refs.Count, $r.Baks)
        foreach ($line in $r.Refs) { Write-Host ("      {0}" -f $line) -ForegroundColor DarkGray }
    }
    Write-Host ''
    Write-Host '  These are WaveShield injections, not your own code.'
    Write-Host '  FIX-WAVESHIELD-VPS.ps1 comments those lines and restores .wsbak'
    Write-Host '  originals. It backs up every file it edits before writing.'
}
Write-Host ("  .wsbak backups found: {0}" -f $wsbakCount)
Write-Host ''

# ---------- 3. Build identity ----------
Write-Host '3. WaveShield build' -ForegroundColor Cyan
Write-Host '-------------------'

$wsRoot = Join-Path $res 'WaveShield'
if (-not (Test-Path -LiteralPath $wsRoot)) {
    Write-Host '  WaveShield resource folder : not found' -ForegroundColor Yellow
}
else {
    $include = Join-Path $wsRoot 'resource\include.lua'
    if (Test-Path -LiteralPath $include) {
        $size = (Get-Item -LiteralPath $include).Length
        $hash = (Get-FileHash -LiteralPath $include -Algorithm SHA256).Hash
        Write-Host ("  include.lua : {0} bytes" -f $size)
        Write-Host ("  SHA-256     : {0}" -f $hash)
        if ($hash.StartsWith($knownCrackedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            Write-Host '  Build match : KNOWN LEAKED FMA BUILD' -ForegroundColor Red
            Write-Host '  This is the build that logs "C stack overflow" and then bans the player.'
            Write-Host '  Reordering only removes the missing-export errors. It cannot repair this blob.'
        }
        else {
            Write-Host '  Build match : does not match the known leaked stable hash' -ForegroundColor Yellow
            Write-Host '  Unknown build. Test on a controlled server before trusting it.'
        }
    }
    else {
        Write-Host '  include.lua : not found' -ForegroundColor Yellow
    }

    $auth = Join-Path $wsRoot 'auth\license.txt'
    Write-Host ("  auth\license.txt present: {0}" -f (Test-Path -LiteralPath $auth))
}
Write-Host ''

Write-Host 'Summary' -ForegroundColor Cyan
Write-Host '-------'
if ($orderOk) { Write-Host '  Load order     : OK' -ForegroundColor Green } else { Write-Host '  Load order     : needs fix (cfg only)' -ForegroundColor Yellow }
if ($resourceHits.Count -gt 0) { Write-Host ("  Injections     : {0} resource(s) reference WaveShield" -f $resourceHits.Count) } else { Write-Host '  Injections     : none' }
Write-Host ''
Write-Host 'Nothing was changed. To fix order: run FIX-WAVESHIELD-ORDER.ps1 (report first,'
Write-Host 'then -Apply with FXServer stopped). It edits .cfg files only and backs them up.'
