# Stufe 2: installs Windows updates, drivers from Windows Update and/or app updates (winget). ASCII only.
# Never reboots on its own. Runs for a long time on old machines: start it in the background and poll.
#
#   (no switch) / -Windows   quality and security updates (no previews, no feature upgrade)
#   -Drivers                 driver updates offered by Windows Update (no firmware/BIOS)
#   -Apps                    winget upgrade --all
#   -FeatureUpgrade          also allow feature upgrades (best effort; long, needs backup first)
#   -IncludeFirmware -Bestaetigt   Stufe 3: firmware/BIOS packages (AC power, BitLocker key at hand!)
#   -IncludePreview          also preview updates
#   -ExcludeKB KB5000001,... skip single updates
#   -IgnoreBattery           run although a laptop is on battery
#   -WhatIf                  list what would be installed
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Windows,
    [switch]$Drivers,
    [switch]$Apps,
    [switch]$FeatureUpgrade,
    [switch]$IncludeFirmware,
    [switch]$Bestaetigt,
    [switch]$IncludePreview,
    [string[]]$ExcludeKB = @(),
    [switch]$IgnoreBattery,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Updates'
if (-not $Windows -and -not $Drivers -and -not $Apps) { $Windows = $true }
$simulate = [bool]$WhatIfPreference
if (-not $simulate -and -not (Assert-AdminOrBlock -SessionDir $session -Aktion 'Updates installieren' -Bereich $bereich -Stufe 2)) { exit 2 }
if ($IncludeFirmware -and -not $Bestaetigt) {
    Add-ActionLog -SessionDir $session -Aktion 'Firmware-/BIOS-Updates' -Status blockiert -Bereich $bereich -Stufe 3 `
        -Details 'Stufe 3: nur mit ausdruecklicher Freigabe des Kunden (-Bestaetigt), Netzteil und BitLocker-Wiederherstellungsschluessel.'
    exit 2
}

# ---- laptops: not on battery
$bat = @(Get-Cim Win32_Battery) | Select-Object -First 1
if ($bat -and [int]$bat.BatteryStatus -eq 1 -and -not $IgnoreBattery -and -not $simulate) {
    Add-ActionLog -SessionDir $session -Aktion 'Updates installieren' -Status blockiert -Bereich $bereich -Stufe 2 -Details 'Laptop laeuft auf Akku: Netzteil anschliessen (oder -IgnoreBattery).'
    exit 2
}

$exclude = @($ExcludeKB | ForEach-Object { "$_" -split ',' } | ForEach-Object { ($_ -replace '(?i)kb', '').Trim() } | Where-Object { $_ })
$rebootNeeded = $false
$exitCode = 0

if ($Windows -or $Drivers) {
    try {
        $us = New-Object -ComObject Microsoft.Update.Session
        $us.ClientApplicationID = 'PC-Support'
        $searcher = $us.CreateUpdateSearcher()
        Write-Host 'Suche nach Updates ...'
        $result = $searcher.Search('IsInstalled=0 and IsHidden=0')
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl
        $skipped = @()
        foreach ($u in $result.Updates) {
            $title = "$($u.Title)"
            $isDriver = ([int]$u.Type -eq 2)
            $cats = @($u.Categories | ForEach-Object { "$($_.Name)" })
            $catIds = @($u.Categories | ForEach-Object { "$($_.CategoryID)" })
            $kbs = @($u.KBArticleIDs | ForEach-Object { "$_" })
            $isUpgrade = ($catIds -contains '3689bdc8-b205-4af4-8d4a-a63924c5e9d5') -or ($cats -contains 'Upgrades')
            $isFirmware = $isDriver -and ("$($u.DriverClass)" -match 'Firmware' -or $title -match 'Firmware|BIOS|UEFI')
            $reason = $null
            if ($isDriver -and -not $Drivers) { $reason = 'Treiber nicht angefordert' }
            elseif (-not $isDriver -and -not $Windows -and -not ($isUpgrade -and $FeatureUpgrade)) { $reason = 'Windows-Updates nicht angefordert' }
            elseif ($isUpgrade -and -not $FeatureUpgrade) { $reason = 'Funktionsupgrade (nur mit -FeatureUpgrade)' }
            elseif ($isFirmware -and -not $IncludeFirmware) { $reason = 'Firmware/BIOS (Stufe 3)' }
            elseif ($title -match 'Preview|Vorschau' -and -not $IncludePreview) { $reason = 'Vorschau-Update' }
            elseif (@($kbs | Where-Object { $exclude -contains $_ }).Count -gt 0) { $reason = 'per -ExcludeKB ausgeschlossen' }
            elseif ($u.InstallationBehavior -and $u.InstallationBehavior.CanRequestUserInput) { $reason = 'verlangt Benutzereingaben' }
            if ($reason) { $skipped += ("{0} [{1}]" -f $title, $reason); continue }
            [void]$coll.Add($u)
        }
        Write-Host ("{0} Updates ausgewaehlt, {1} uebersprungen." -f $coll.Count, $skipped.Count)
        foreach ($s in $skipped) { Write-Host ("  uebersprungen: {0}" -f $s) }

        if ($simulate) {
            foreach ($u in $coll) { Write-Host ("[SIMULATION] wuerde installieren: {0} ({1} MB)" -f $u.Title, [math]::Round([double]$u.MaxDownloadSize / 1MB, 0)) }
        } elseif ($coll.Count -eq 0) {
            Add-ActionLog -SessionDir $session -Aktion 'Windows-/Treiber-Updates' -Status uebersprungen -Bereich $bereich -Stufe 2 `
                -Details ("Nichts zu installieren. Uebersprungen: {0}" -f ($skipped -join ' | '))
        } else {
            foreach ($u in $coll) { if (-not $u.EulaAccepted) { try { $u.AcceptEula() } catch { } } }
            Write-Host 'Lade herunter ...'
            $dl = $us.CreateUpdateDownloader()
            $dl.Updates = $coll
            [void]$dl.Download()
            $toInstall = New-Object -ComObject Microsoft.Update.UpdateColl
            foreach ($u in $coll) { if ($u.IsDownloaded) { [void]$toInstall.Add($u) } }
            Write-Host ("Installiere {0} Updates ..." -f $toInstall.Count)
            $ires = $null
            if ($toInstall.Count -gt 0) {
                $inst = $us.CreateUpdateInstaller()
                $inst.Updates = $toInstall
                $ires = $inst.Install()
                $rebootNeeded = [bool]$ires.RebootRequired
            }
            for ($i = 0; $ires -and $i -lt $toInstall.Count; $i++) {
                $u = $toInstall.Item($i)
                $code = [int]$ires.GetUpdateResult($i).ResultCode
                $hr = $ires.GetUpdateResult($i).HResult
                $kind = $(if ([int]$u.Type -eq 2) { 'Treiber-Update' } else { 'Windows-Update' })
                if ($code -eq 2 -or $code -eq 3) {
                    Add-ActionLog -SessionDir $session -Aktion ("{0}: {1}" -f $kind, $u.Title) -Status durchgefuehrt -Bereich $bereich -Stufe 2 `
                        -Rueckgaengig 'Einstellungen > Windows Update > Updateverlauf > Updates deinstallieren bzw. Geraete-Manager > Treiber zuruecksetzen'
                } else {
                    $exitCode = 1
                    Add-ActionLog -SessionDir $session -Aktion ("{0}: {1}" -f $kind, $u.Title) -Status fehlgeschlagen -Bereich $bereich -Stufe 2 `
                        -Details ("ResultCode {0}, HResult 0x{1:X8}" -f $code, $hr)
                }
            }
            foreach ($u in $coll) {
                if (-not $u.IsDownloaded) {
                    $exitCode = 1
                    Add-ActionLog -SessionDir $session -Aktion ("Update: {0}" -f $u.Title) -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details 'Download fehlgeschlagen.'
                }
            }
        }
    } catch {
        $exitCode = 1
        Add-ActionLog -SessionDir $session -Aktion 'Windows-/Treiber-Updates' -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details "$($_.Exception.Message)"
    }
}

if ($Apps) {
    $winget = Invoke-Safe { (Get-Command winget.exe -ErrorAction Stop).Source }
    if (-not $winget) {
        Add-ActionLog -SessionDir $session -Aktion 'Programm-Updates (winget)' -Status blockiert -Bereich $bereich -Stufe 2 -Details 'winget ist in diesem Benutzerkontext nicht verfuegbar.'
    } elseif ($simulate) {
        $r = Invoke-Exe $winget 'upgrade --accept-source-agreements --disable-interactivity' 180 ([System.Text.Encoding]::UTF8)
        Write-Host (Get-TextTail "$($r.StdOut)" 40)
    } else {
        Write-Host 'winget upgrade --all ...'
        $r = Invoke-Exe $winget 'upgrade --all --silent --accept-package-agreements --accept-source-agreements --disable-interactivity' 5400 ([System.Text.Encoding]::UTF8)
        $tail = Get-TextTail (("$($r.StdOut)" -replace '[^\x20-\x7E\r\n]', '')) 15
        if ($r.TimedOut) {
            $exitCode = 1
            Add-ActionLog -SessionDir $session -Aktion 'Programm-Updates (winget)' -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details ("Zeitueberschreitung. {0}" -f $tail)
        } else {
            Add-ActionLog -SessionDir $session -Aktion 'Programm-Updates (winget)' -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details ("ExitCode {0}. {1}" -f $r.ExitCode, $tail)
        }
    }
}

if ($rebootNeeded) { Write-Host 'NEUSTART ERFORDERLICH, um die Updates abzuschliessen (mit dem Kunden abstimmen).' -ForegroundColor Yellow }
exit $exitCode
