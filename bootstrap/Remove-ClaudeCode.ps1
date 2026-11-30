# Cleanup after the visit. Run through Abschluss.cmd AFTER Claude Code was closed. ASCII only.
#   1. removes the technician's login and - only if we installed it - Claude Code itself
#   2. if the repo was loaded with bootstrap\Get-Support.ps1 (temporary folder): saves berichte\, kunden\ and
#      docs\ERFAHRUNGEN.md as ZIP to a USB stick (or the public desktop) and then deletes the folder
# Paths as documented at https://code.claude.com/docs/en/setup (uninstall) and .../authentication.
[CmdletBinding()]
param(
    [switch]$KeepInstall,   # only remove the login, keep the program (e.g. for a follow-up visit)
    [switch]$KeepFolder     # do not delete the temporary working folder
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$marker = Join-Path $env:USERPROFILE '.pc-support-claude-installiert'
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$cred = Join-Path $claudeDir '.credentials.json'

if (Get-Process -Name claude -ErrorAction SilentlyContinue) {
    Write-Host 'Claude Code laeuft noch. Bitte zuerst beenden (/exit) und Abschluss.cmd erneut starten.' -ForegroundColor Yellow
    exit 1
}

function Remove-PathQuiet {
    param([string]$Path)
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        try { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop; Write-Host ("entfernt: {0}" -f $Path) }
        catch { Write-Host ("NICHT entfernt: {0} ({1})" -f $Path, $_.Exception.Message) -ForegroundColor Yellow }
    }
}

# ---------------------------------------------------------------- 1) Claude Code
Remove-PathQuiet $cred   # the login always goes
Remove-PathQuiet (Join-Path $env:PUBLIC 'pc-support-nas')

$claudePresent = (Test-Path -LiteralPath $claudeDir) -or (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.local\bin\claude.exe')) -or [bool](Get-Command claude -ErrorAction SilentlyContinue)
if (-not (Test-Path -LiteralPath $marker)) {
    if ($claudePresent) { Write-Host 'Claude Code war auf diesem Konto schon vor dem Einsatz vorhanden: Programm und Einstellungen bleiben, nur die Anmeldung wurde entfernt.' -ForegroundColor Yellow }
    else { Write-Host 'Claude Code ist auf diesem Konto nicht installiert: nichts zu entfernen.' }
} elseif ($KeepInstall) {
    Write-Host 'Anmeldung entfernt, Programm bleibt installiert (-KeepInstall).'
} else {
    Remove-PathQuiet $claudeDir
    Remove-PathQuiet (Join-Path $env:USERPROFILE '.claude.json')
    Remove-PathQuiet (Join-Path $env:USERPROFILE '.local\bin\claude.exe')
    Remove-PathQuiet (Join-Path $env:USERPROFILE '.local\share\claude')
    if ($env:APPDATA) { Remove-PathQuiet (Join-Path $env:APPDATA 'Anthropic') }
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        $listed = (& $winget.Source list --id Anthropic.ClaudeCode --exact --accept-source-agreements 2>$null | Out-String)
        if ($listed -match 'Anthropic\.ClaudeCode') { & $winget.Source uninstall --id Anthropic.ClaudeCode --exact --silent | Out-Null; Write-Host 'winget-Paket Anthropic.ClaudeCode deinstalliert.' }
    }
    Remove-PathQuiet $marker
}

# ---------------------------------------------------------------- 2) reports and temporary folder
$tempMarker = Join-Path $repoRoot '.temporaer-geladen'
$isTemporary = Test-Path -LiteralPath $tempMarker
$berichte = Join-Path $repoRoot 'berichte'
$sessions = @(Get-ChildItem -LiteralPath $berichte -Directory -ErrorAction SilentlyContinue)
$saved = $true

if ($isTemporary -and $sessions.Count -gt 0) {
    $saved = $false
    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
    $zipName = "PC-Support-Berichte_{0}_{1}.zip" -f $env:COMPUTERNAME, $stamp
    $stage = Join-Path ([System.IO.Path]::GetTempPath()) ('pc-support-export-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path (Join-Path $stage 'berichte') -Force)
        foreach ($s in $sessions) { Copy-Item -LiteralPath $s.FullName -Destination (Join-Path $stage 'berichte') -Recurse -Force -ErrorAction Stop }
        $kunden = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'kunden') -Filter '*.md' -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '_VORLAGE.md' -and $_.Name -ne 'README.md' })
        if ($kunden.Count -gt 0) {
            [void](New-Item -ItemType Directory -Path (Join-Path $stage 'kunden') -Force)
            foreach ($k in $kunden) { Copy-Item -LiteralPath $k.FullName -Destination (Join-Path $stage 'kunden') -Force -ErrorAction Stop }
        }
        $erf = Join-Path $repoRoot 'docs\ERFAHRUNGEN.md'
        if (Test-Path -LiteralPath $erf) {
            [void](New-Item -ItemType Directory -Path (Join-Path $stage 'docs') -Force)
            Copy-Item -LiteralPath $erf -Destination (Join-Path $stage 'docs') -Force
        }
        $zipTemp = Join-Path ([System.IO.Path]::GetTempPath()) $zipName
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zipTemp -Force -ErrorAction Stop

        # destination: USB stick if one is plugged in, otherwise the public desktop
        $sticks = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=2' -ErrorAction SilentlyContinue | Where-Object { $_.Size -and [double]$_.FreeSpace -gt (Get-Item -LiteralPath $zipTemp).Length })
        $dest = $null
        if ($sticks.Count -eq 1) { $dest = $sticks[0].DeviceID + '\' }
        elseif ($sticks.Count -gt 1) {
            Write-Host ''
            Write-Host 'Mehrere Wechseldatentraeger gefunden:'
            foreach ($d in $sticks) { Write-Host ("  {0}  {1}" -f $d.DeviceID, $d.VolumeName) }
            $answer = (Read-Host 'Laufwerksbuchstabe fuer die Berichte (leer = Desktop)').Trim().TrimEnd(':').ToUpper()
            $pick = $sticks | Where-Object { $_.DeviceID -eq ($answer + ':') } | Select-Object -First 1
            if ($pick) { $dest = $pick.DeviceID + '\' }
        }
        $onDesktop = $false
        if (-not $dest) { $dest = Join-Path $env:PUBLIC 'Desktop'; $onDesktop = $true }
        $final = Join-Path $dest $zipName
        Copy-Item -LiteralPath $zipTemp -Destination $final -Force -ErrorAction Stop
        Remove-Item -LiteralPath $zipTemp -Force -ErrorAction SilentlyContinue
        if ((Test-Path -LiteralPath $final) -and (Get-Item -LiteralPath $final).Length -gt 0) {
            $saved = $true
            Write-Host ''
            Write-Host ("Berichte gesichert: {0}" -f $final) -ForegroundColor Green
            if ($onDesktop) {
                Write-Host 'Kein USB-Stick gefunden: Das ZIP liegt auf dem Desktop. Bitte JETZT mitnehmen (an dich selbst senden' -ForegroundColor Yellow
                Write-Host 'oder in deinen Cloud-Speicher laden) und danach vom Desktop loeschen.' -ForegroundColor Yellow
            }
        }
    } catch {
        Write-Host ("Berichte konnten NICHT gesichert werden: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
if ($isTemporary -and -not $KeepFolder) {
    if ($saved) {
        # this script and the calling batch file live inside the folder: delete it from a detached process
        $escaped = $repoRoot.Replace("'", "''")
        $code = "for (`$i = 0; `$i -lt 150; `$i++) { Start-Sleep -Seconds 2; Remove-Item -LiteralPath '$escaped' -Recurse -Force -ErrorAction SilentlyContinue; if (-not (Test-Path -LiteralPath '$escaped')) { break } }"
        Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -WorkingDirectory $env:SystemRoot -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ('"' + $code + '"'))
        Write-Host ("Der Arbeitsordner {0} wird geloescht, sobald dieses Fenster geschlossen ist." -f $repoRoot) -ForegroundColor Green
    } else {
        Write-Host ("Der Arbeitsordner {0} bleibt bestehen, weil die Berichte nicht gesichert wurden." -f $repoRoot) -ForegroundColor Yellow
        Write-Host 'Ordner "berichte" von Hand sichern, dann Abschluss.cmd erneut starten oder den Ordner loeschen.'
    }
} elseif (-not $isTemporary) {
    Write-Host 'Das Repo liegt dauerhaft hier (Stick oder eigene Kopie): Der Ordner bleibt, Berichte liegen unter "berichte".'
}
Write-Host 'Noch von Hand pruefen: Wurde im Browser des Kunden ein Konto angemeldet (claude.ai, GitHub)? Dort abmelden.'
exit 0
