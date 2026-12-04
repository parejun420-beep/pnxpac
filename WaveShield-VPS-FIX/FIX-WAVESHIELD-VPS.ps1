<#
.SYNOPSIS
    Disable and remove the cracked WaveShield build from an FXServer pack.

.DESCRIPTION
    Default is REPORT ONLY. With -Apply it:
      - refuses to run while FXServer is running
      - moves resources\WaveShield, resources\WaveShieldPerms and similar
        top-level WaveShield folders into a timestamped quarantine
      - restores a clean fxmanifest.lua from .wsbak when one exists
      - otherwise comments every manifest line that references WaveShield
      - comments active ensure/start/restart WaveShield, set waveshield_*,
        and exec @WaveShieldPerms lines in cfg files
      - moves copied WaveShield payload files and injected include.lua files
        into quarantine
      - backs up every edited file
      - scans again and reports anything left

.PARAMETER ServerRoot
    Folder containing server.cfg and resources.

.PARAMETER QuarantineRoot
    Parent folder for quarantine. A timestamped subfolder is created.

.PARAMETER Apply
    Actually clean. Without it the script only reports.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-VPS.ps1 -ServerRoot "C:\FXServer\server-data"

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\FIX-WAVESHIELD-VPS.ps1 -ServerRoot "C:\FXServer\server-data" -Apply
#>
[CmdletBinding()]
param(
    [string]$ServerRoot = 'C:\Users\Administrator\Desktop\Dynasty\ESXLegacy_332119.base',
    [string]$QuarantineRoot = 'C:\WaveShield-Quarantine',
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$quarantine = Join-Path $QuarantineRoot $stamp

if (-not (Test-Path -LiteralPath $ServerRoot)) {
    $ServerRoot = Read-Host 'Full path to the server folder (contains server.cfg and resources)'
}
$ServerRoot = (Resolve-Path -LiteralPath $ServerRoot).Path
$res = Join-Path $ServerRoot 'resources'

if (-not (Test-Path -LiteralPath $res)) {
    throw "resources folder not found under: $ServerRoot"
}

$fx = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^FXServer' }
if ($fx -and $Apply) {
    throw "FXServer is running (PID $($fx.Id -join ', ')). Stop it in txAdmin first, then run -Apply."
}

$edits = New-Object System.Collections.Generic.List[object]
$moves = New-Object System.Collections.Generic.List[object]
$notes = New-Object System.Collections.Generic.List[string]

function Get-Rel([string]$Base, [string]$Full) {
    return $Full.Substring($Base.Length).TrimStart('\')
}
function Test-WaveShieldRel([string]$Rel) {
    return $Rel -match '(?i)^WaveShield($|[\\/])'
}
function Test-BackupName([string]$Name) {
    return $Name -match '(?i)(\.bak|\.old|\.disabled|\.quarantine|\.wsbak|~)'
}
function Add-Edit([string]$Path, [string]$Rel, [int[]]$Lines, [string]$Prefix, [bool]$Restore) {
    $edits.Add([pscustomobject]@{ Path = $Path; Rel = $Rel; Lines = $Lines; Prefix = $Prefix; Restore = $Restore })
}

Write-Host ''
Write-Host 'WaveShield VPS cleanup' -ForegroundColor Cyan
Write-Host "Server root : $ServerRoot"
Write-Host "Quarantine  : $quarantine"
Write-Host "Mode        : $(if ($Apply) { 'APPLY' } else { 'REPORT ONLY' })"

# 1. WaveShield resource folders
$wsDirs = Get-ChildItem -LiteralPath $res -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '(?i)^WaveShield($|Perms$|[-._])' }
foreach ($d in $wsDirs) {
    $rel = Get-Rel $res $d.FullName
    $moves.Add([pscustomobject]@{ Path = $d.FullName; Rel = $rel; Kind = 'dir' })
    Write-Host "  quarantine folder : $rel"
}

# 2. Resource manifests
$manifestNames = @('fxmanifest.lua', '__resource.lua')
$manifestCount = 0
$manifestHits = 0
$manifests = Get-ChildItem -LiteralPath $res -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $manifestNames -contains $_.Name }

foreach ($m in $manifests) {
    $manifestCount++
    $rel = Get-Rel $res $m.FullName
    if (Test-WaveShieldRel $rel) { continue }

    $lines = [IO.File]::ReadAllLines($m.FullName)
    $bad = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*--') { continue }
        if ($lines[$i] -match '(?i)waveshield|@WaveShield/resource/include\.lua') {
            $bad += ($i + 1)
        }
    }
    if ($bad.Count -eq 0) { continue }

    $manifestHits++
    $bak = $m.FullName + '.wsbak'
    $useBak = (Test-Path -LiteralPath $bak) -and
              -not (Select-String -LiteralPath $bak -Pattern '(?i)waveshield' -Quiet)

    if ($useBak) {
        $moves.Add([pscustomobject]@{ Path = $bak; Rel = (Get-Rel $res $bak); Kind = 'file' })
        Add-Edit $m.FullName $rel $bad '-- ' $true
        Write-Host "  restore .wsbak    : $rel"
    }
    else {
        Add-Edit $m.FullName $rel $bad '-- ' $false
        Write-Host "  comment lines     : $rel"
        foreach ($n in $bad) { Write-Host ("    line {0}: {1}" -f $n, $lines[$n - 1].Trim()) }
    }
}

# 3. Copied include.lua and WaveShield payload
$loose = Get-ChildItem -LiteralPath $res -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -eq 'include.lua' -or $_.Name -match '(?i)^waveshield.*\.(lua|js)$' }

foreach ($f in $loose) {
    $rel = Get-Rel $res $f.FullName
    if (Test-WaveShieldRel $rel) { continue }

    if ($f.Name -eq 'include.lua') {
        $text = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction SilentlyContinue
        if ($text -notmatch '(?i)waveshield|checkConvar|checkHttpRequest|IsEventProtected|fma\.wtf') {
            $notes.Add("external include.lua left alone (no WaveShield markers): $rel")
            continue
        }
    }

    $moves.Add([pscustomobject]@{ Path = $f.FullName; Rel = $rel; Kind = 'file' })
    Write-Host "  quarantine file   : $rel"
}

# 4. Config files
$cfgSeen = @{}
$cfgFiles = New-Object System.Collections.Generic.List[object]
$serverCfg = Join-Path $ServerRoot 'server.cfg'
if (Test-Path -LiteralPath $serverCfg) {
    $cfgFiles.Add((Get-Item -LiteralPath $serverCfg))
    $cfgSeen[$serverCfg] = $true
}
Get-ChildItem -LiteralPath $ServerRoot -Recurse -File -Filter '*.cfg' -ErrorAction SilentlyContinue |
    Where-Object {
        $_.FullName -notmatch '(?i)\\(txData|cache|logs|node_modules)\\' -and
        $_.FullName -notmatch '(?i)\\resources\\WaveShield[^\\]*\\' -and
        -not (Test-BackupName $_.Name)
    } |
    ForEach-Object {
        if (-not $cfgSeen.ContainsKey($_.FullName)) {
            $cfgSeen[$_.FullName] = $true
            $cfgFiles.Add($_)
        }
    }

$cfgHits = 0
foreach ($f in $cfgFiles) {
    $rel = Get-Rel $ServerRoot $f.FullName
    $lines = [IO.File]::ReadAllLines($f.FullName)
    $bad = @()

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*#') { continue }

        if ($line -match '(?i)^\s*(ensure|start|restart)\s+WaveShield(Perms)?\b' -or
            $line -match '(?i)^\s*(set|setr)\s+waveshield_' -or
            $line -match '(?i)^\s*exec\s+@?WaveShieldPerms\b' -or
            $line -match '(?i)^\s*exec\s+.*waveshield.*\.cfg\b') {
            $bad += ($i + 1)
        }
        elseif ($line -match '(?i)^\s*add_filesystem_permission\s+.*WaveShield') {
            $notes.Add("$rel -> line $($i + 1): $($line.Trim()) (left alone; WaveShield is removed)")
        }
    }

    if ($bad.Count -gt 0) {
        $cfgHits++
        Add-Edit $f.FullName $rel $bad '# ' $false
        Write-Host "  comment lines     : $rel"
        foreach ($n in $bad) { Write-Host ("    line {0}: {1}" -f $n, $lines[$n - 1].Trim()) }
    }
}

# 5. Startup scripts
$scriptFiles = Get-ChildItem -LiteralPath $ServerRoot -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object {
        $_.Extension -in @('.bat', '.cmd', '.ps1') -and
        $_.FullName -notmatch '(?i)\\(txData|cache|logs|node_modules|resources)\\' -and
        $_.FullName -ne $PSCommandPath -and
        -not (Test-BackupName $_.Name)
    }

$scriptHits = 0
foreach ($f in $scriptFiles) {
    $rel = Get-Rel $ServerRoot $f.FullName
    $lines = [IO.File]::ReadAllLines($f.FullName)
    $bad = @()

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(REM\b|::|#)') { continue }

        if ($f.Extension -eq '.ps1') {
            if ($line -match '(?i)Start-Process.*WaveShield' -or
                $line -match '(?i)^\s*(ensure|start|restart)\s+WaveShield(Perms)?\b' -or
                $line -match '(?i)waveshield_auth_url') {
                $bad += ($i + 1)
            }
        }
        else {
            if ($line -match '(?i)^\s*(start|ensure)\s+"?WaveShield(Perms)?\b' -or
                $line -match '(?i)waveshield_auth_url') {
                $bad += ($i + 1)
            }
        }
    }

    if ($bad.Count -gt 0) {
        $scriptHits++
        $prefix = if ($f.Extension -eq '.ps1') { '# ' } else { 'REM ' }
        Add-Edit $f.FullName $rel $bad $prefix $false
        Write-Host "  comment lines     : $rel"
        foreach ($n in $bad) { Write-Host ("    line {0}: {1}" -f $n, $lines[$n - 1].Trim()) }
    }
}

Write-Host ''
Write-Host "Manifests scanned : $manifestCount (touched $manifestHits)"
Write-Host "Configs scanned   : $($cfgFiles.Count) (touched $cfgHits)"
Write-Host "Startup scripts   : $($scriptFiles.Count) (touched $scriptHits)"
Write-Host "Folders to move   : $(@($moves | Where-Object Kind -eq 'dir').Count)"
Write-Host "Files to move     : $(@($moves | Where-Object Kind -eq 'file').Count)"
Write-Host "Files to edit     : $($edits.Count)"

if ($notes.Count -gt 0) {
    Write-Host ''
    Write-Host 'Reported, not changed:'
    foreach ($n in $notes) { Write-Host "  $n" }
}

if (-not $Apply) {
    Write-Host ''
    Write-Host 'REPORT ONLY. Nothing changed.' -ForegroundColor Green
    Write-Host 'Stop FXServer, then run again with -Apply.' -ForegroundColor Green
    exit 0
}

New-Item -ItemType Directory -Path $quarantine -Force | Out-Null
$log = Join-Path $quarantine 'cleanup.log'
Add-Content -LiteralPath $log -Value "WaveShield cleanup $stamp" -Encoding UTF8
Add-Content -LiteralPath $log -Value "ServerRoot: $ServerRoot" -Encoding UTF8

# Move WaveShield folders first.
foreach ($d in ($moves | Where-Object Kind -eq 'dir')) {
    $dest = Join-Path $quarantine (Join-Path 'resources' $d.Rel)
    $parent = Split-Path -Parent $dest
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Move-Item -LiteralPath $d.Path -Destination $dest -Force
    Write-Host "QUARANTINED DIR  $($d.Rel)"
    Add-Content -LiteralPath $log -Value "QUARANTINED DIR  $($d.Rel)" -Encoding UTF8
}

# Edit files while .wsbak files are still next to them.
foreach ($e in $edits) {
    if (-not (Test-Path -LiteralPath $e.Path)) { continue }

    $backup = Join-Path $quarantine (Join-Path 'backup' $e.Rel)
    $backupDir = Split-Path -Parent $backup
    if ($backupDir -and -not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $e.Path -Destination $backup -Force

    if ($e.Restore) {
        $bak = $e.Path + '.wsbak'
        if (Test-Path -LiteralPath $bak) {
            Copy-Item -LiteralPath $bak -Destination $e.Path -Force
            Write-Host "RESTORED         $($e.Rel)"
            Add-Content -LiteralPath $log -Value "RESTORED         $($e.Rel)" -Encoding UTF8
            continue
        }
    }

    $lines = [IO.File]::ReadAllLines($e.Path)
    foreach ($n in $e.Lines) {
        $idx = $n - 1
        if ($idx -lt 0 -or $idx -ge $lines.Count) { continue }
        if ($lines[$idx] -match '^\s*(--|#|REM\b|::)') { continue }
        $lines[$idx] = $e.Prefix + "[WS-DISABLED $stamp] " + $lines[$idx]
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($e.Path, (($lines -join "`r`n") + "`r`n"), $enc)
    Write-Host "EDITED           $($e.Rel)"
    Add-Content -LiteralPath $log -Value "EDITED           $($e.Rel)" -Encoding UTF8
}

# Move copied files and used .wsbak files.
foreach ($f in ($moves | Where-Object Kind -eq 'file')) {
    if (-not (Test-Path -LiteralPath $f.Path)) { continue }
    $dest = Join-Path $quarantine (Join-Path 'files' $f.Rel)
    $parent = Split-Path -Parent $dest
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Move-Item -LiteralPath $f.Path -Destination $dest -Force
    Write-Host "QUARANTINED FILE $($f.Rel)"
    Add-Content -LiteralPath $log -Value "QUARANTINED FILE $($f.Rel)" -Encoding UTF8
}

# Verify.
$leftDirs = @(Get-ChildItem -LiteralPath $res -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '(?i)^WaveShield($|Perms$|[-._])' })

$leftManifests = @(Get-ChildItem -LiteralPath $res -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $manifestNames -contains $_.Name } |
    Select-String -Pattern '(?i)waveshield' |
    Where-Object { $_.Line -notmatch '^\s*--' })

$leftCfg = @(Get-ChildItem -LiteralPath $ServerRoot -Recurse -File -Filter '*.cfg' -ErrorAction SilentlyContinue |
    Where-Object {
        $_.FullName -notmatch '(?i)\\(txData|cache|logs|node_modules)\\' -and
        -not (Test-BackupName $_.Name)
    } |
    Select-String -Pattern '(?i)^\s*(ensure|start|restart)\s+WaveShield(Perms)?\b|^\s*(set|setr)\s+waveshield_|^\s*exec\s+@?WaveShieldPerms\b')

$leftIncludes = @(Get-ChildItem -LiteralPath $res -Recurse -File -Filter 'include.lua' -ErrorAction SilentlyContinue |
    Where-Object {
        $rel = Get-Rel $res $_.FullName
        -not (Test-WaveShieldRel $rel)
    } |
    Where-Object {
        $text = Get-Content -LiteralPath $_.FullName -Raw -ErrorAction SilentlyContinue
        $text -match '(?i)waveshield|checkConvar|checkHttpRequest|IsEventProtected|fma\.wtf'
    })

Write-Host ''
Write-Host 'Verification'
Write-Host "  WaveShield folders left   : $($leftDirs.Count)"
Write-Host "  manifest references left  : $($leftManifests.Count)"
Write-Host "  active cfg lines left     : $($leftCfg.Count)"
Write-Host "  injected include.lua left : $($leftIncludes.Count)"

foreach ($x in $leftManifests) {
    Write-Host "  MANIFEST LEFT: $($x.Path):$($x.LineNumber) $($x.Line.Trim())" -ForegroundColor Red
}
foreach ($x in $leftCfg) {
    Write-Host "  CFG LEFT     : $($x.Path):$($x.LineNumber) $($x.Line.Trim())" -ForegroundColor Red
}
foreach ($x in $leftIncludes) {
    Write-Host "  INCLUDE LEFT : $($x.FullName)" -ForegroundColor Red
}

if ($leftDirs.Count -eq 0 -and $leftManifests.Count -eq 0 -and $leftCfg.Count -eq 0 -and $leftIncludes.Count -eq 0) {
    Write-Host ''
    Write-Host 'CLEAN. WaveShield is out of resources and no active references remain.' -ForegroundColor Green
    Write-Host "Quarantine: $quarantine"
    Write-Host ''
    Write-Host 'Next:'
    Write-Host '  1. Start FXServer.'
    Write-Host '  2. Console must show no WaveShield and no include.lua errors.'
    Write-Host '  3. Join once. Client log must show no WaveShield.'
    Write-Host '  4. Delete WaveShield BanId 30399 and 84533 in the panel if reachable.'
}
else {
    Write-Host ''
    Write-Host 'NOT CLEAN. Read the red lines above before starting.' -ForegroundColor Red
    Write-Host "Quarantine: $quarantine"
    exit 1
}
