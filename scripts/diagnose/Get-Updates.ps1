# Read-only: pending Windows/driver updates, update health, problem devices, old drivers, app updates. ASCII only.
[CmdletBinding()]
param(
    [switch]$SkipOnlineSearch   # skip the Windows Update online search (can take 1-3 minutes)
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}

# ---- update service / policies
$wu = @(Get-Cim Win32_Service -Filter "Name='wuauserv'") | Select-Object -First 1
$auPol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$wsus = Get-RegValue $auPol 'WUServer'
$noAuto = Get-RegValue ($auPol + '\AU') 'NoAutoUpdate'
$pauseUntil = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' 'PauseUpdatesExpiryTime'
$d.Dienst = [ordered]@{
    Status = $(if ($wu) { "$($wu.State)" } else { $null }); Start = $(if ($wu) { "$($wu.StartMode)" } else { $null })
    WSUS = $wsus; AutoUpdateAus = $noAuto; PausiertBis = $pauseUntil
}
if ($wu -and "$($wu.StartMode)" -eq 'Disabled') { Add-Finding $f 'UPD_SERVICE_DISABLED' 'kritisch' 'Windows-Update-Dienst (wuauserv) ist deaktiviert.' }
if ($wsus -or ($null -ne $noAuto -and [int]$noAuto -eq 1)) { Add-Finding $f 'UPD_MANAGED' 'hinweis' ("WSUS={0} NoAutoUpdate={1}" -f $wsus, $noAuto) }
if ($pauseUntil) {
    $until = Invoke-Safe { [datetime]$pauseUntil }
    if ($until -and $until -gt (Get-Date)) { Add-Finding $f 'UPD_PAUSED' 'warnung' ("Updates pausiert bis {0}" -f $until.ToString('yyyy-MM-dd')) }
}

# ---- last installed hotfix
$lastFix = $null
foreach ($q in @(Get-Cim Win32_QuickFixEngineering)) {
    if ($q.InstalledOn -and ($null -eq $lastFix -or $q.InstalledOn -gt $lastFix)) { $lastFix = $q.InstalledOn }
}
$d.LetztesUpdate = ConvertTo-Iso $lastFix
$lastFixAge = $null
if ($lastFix) {
    $lastFixAge = [math]::Round(((Get-Date) - $lastFix).TotalDays, 0)
    if ($lastFixAge -ge (Get-Threshold 'updateAlterWarnTage' 45)) { Add-Finding $f 'UPD_LAST_OLD' 'warnung' ("Letztes Update vor {0} Tagen ({1})" -f $lastFixAge, $lastFix.ToString('yyyy-MM-dd')) }
}

# ---- Windows Update agent: pending updates + history
$pending = @(); $history = @(); $searchError = $null
$session = Invoke-Safe { New-Object -ComObject Microsoft.Update.Session }
if ($session) {
    $searcher = Invoke-Safe { $session.CreateUpdateSearcher() }
    if ($searcher) {
        $count = Invoke-Safe { $searcher.GetTotalHistoryCount() } 0
        if ($count -gt 0) {
            foreach ($h in @(Invoke-Safe { $searcher.QueryHistory(0, [math]::Min(40, $count)) } @())) {
                if (-not $h.Title) { continue }
                $history += [ordered]@{ Zeit = (ConvertTo-Iso $h.Date); Titel = "$($h.Title)"; Ergebnis = $(switch ([int]$h.ResultCode) { 2 { 'ok' } 3 { 'ok_mit_fehlern' } 4 { 'fehlgeschlagen' } 5 { 'abgebrochen' } default { "code$($h.ResultCode)" } }) }
            }
        }
        if (-not $SkipOnlineSearch) {
            try {
                $result = $searcher.Search('IsInstalled=0 and IsHidden=0')
                foreach ($u in $result.Updates) {
                    $cats = @($u.Categories | ForEach-Object { "$($_.Name)" })
                    $pending += [ordered]@{
                        Titel = "$($u.Title)"; KB = (@($u.KBArticleIDs | ForEach-Object { "KB$_" }) -join ',')
                        Art = $(if ([int]$u.Type -eq 2) { 'Treiber' } else { 'Software' }); Kategorien = $cats
                        Schweregrad = "$($u.MsrcSeverity)"; MB = [math]::Round([double]$u.MaxDownloadSize / 1MB, 0)
                        Heruntergeladen = [bool]$u.IsDownloaded; Optional = [bool]$u.BrowseOnly
                    }
                }
            } catch { $searchError = "$($_.Exception.Message)" }
        } else { $notes += 'Online-Suche nach Updates uebersprungen (-SkipOnlineSearch).' }
    }
} else { $notes += 'Windows-Update-Agent (COM) nicht verfuegbar.' }
$d.Ausstehend = $pending
$d.Verlauf = $history
$d.Suchfehler = $searchError
if ($searchError) { Add-Finding $f 'UPD_SEARCH_FAILED' 'warnung' $searchError }
$pendSoft = @($pending | Where-Object { $_.Art -eq 'Software' })
$pendDrv = @($pending | Where-Object { $_.Art -eq 'Treiber' })
if ($pendSoft.Count -gt 0) {
    $sev = $(if (@($pendSoft | Where-Object { $_.Schweregrad -match 'Critical|Important' }).Count -gt 0 -or $pendSoft.Count -ge 5) { 'warnung' } else { 'hinweis' })
    Add-Finding $f 'UPD_PENDING' $sev ("{0} Updates offen: {1}" -f $pendSoft.Count, (@($pendSoft | Select-Object -First 5 | ForEach-Object { $_.Titel }) -join ' | '))
}
if ($pendDrv.Count -gt 0) {
    Add-Finding $f 'UPD_DRIVERS_PENDING' 'hinweis' ("{0} Treiber ueber Windows Update: {1}" -f $pendDrv.Count, (@($pendDrv | Select-Object -First 5 | ForEach-Object { $_.Titel }) -join ' | '))
}
$recentFail = @($history | Where-Object { $_.Ergebnis -eq 'fehlgeschlagen' -and $_.Zeit -and ([datetime]$_.Zeit) -gt (Get-Date).AddDays(-30) })
if ($recentFail.Count -ge 2) {
    Add-Finding $f 'UPD_FAILED_RECENT' 'warnung' ("{0} fehlgeschlagene Installationen in 30 Tagen: {1}" -f $recentFail.Count, (@($recentFail | Select-Object -First 3 | ForEach-Object { $_.Titel }) -join ' | '))
}

# ---- devices with problems (Device Manager warnings)
$problemDevices = @()
foreach ($dev in @(Get-Cim Win32_PnPEntity -Filter 'ConfigManagerErrorCode<>0')) {
    $code = [int]$dev.ConfigManagerErrorCode
    if ($code -eq 22 -or $code -eq 45) { continue }   # 22 = disabled on purpose, 45 = not connected
    $devName = @("$($dev.Name)", "$($dev.Caption)", "$($dev.Description)", "$($dev.PNPDeviceID)") | Where-Object { $_.Trim() } | Select-Object -First 1
    $problemDevices += [ordered]@{ Name = "$devName"; Klasse = "$($dev.PNPClass)"; Fehlercode = $code; Id = "$($dev.PNPDeviceID)" }
}
$d.ProblemGeraete = $problemDevices
if ($problemDevices.Count -gt 0) {
    Add-Finding $f 'DRV_PROBLEM_DEVICES' 'warnung' (@($problemDevices | Select-Object -First 6 | ForEach-Object { "{0} (Code {1})" -f $_.Name, $_.Fehlercode }) -join ', ')
}

# ---- driver age for the classes that matter for speed and stability
$oldYears = [int](Get-Threshold 'treiberAlterWarnJahre' 5)
$drivers = @()
$classes = "DeviceClass='DISPLAY' OR DeviceClass='NET' OR DeviceClass='MEDIA' OR DeviceClass='HDC' OR DeviceClass='SCSIADAPTER' OR DeviceClass='BLUETOOTH'"
foreach ($dr in @(Get-Cim Win32_PnPSignedDriver -Filter $classes)) {
    if (-not $dr.DeviceName -or "$($dr.DriverProviderName)" -match '^Microsoft') { continue }
    $age = $null
    if ($dr.DriverDate) { $age = [math]::Round(((Get-Date) - $dr.DriverDate).TotalDays / 365, 1) }
    $drivers += [ordered]@{ Geraet = "$($dr.DeviceName)"; Klasse = "$($dr.DeviceClass)"; Anbieter = "$($dr.DriverProviderName)"; Version = "$($dr.DriverVersion)"; Datum = (ConvertTo-Iso $dr.DriverDate); AlterJahre = $age }
}
$d.Treiber = $drivers
$oldDrivers = @($drivers | Where-Object { $null -ne $_.AlterJahre -and $_.AlterJahre -ge $oldYears -and $_.Klasse -match 'DISPLAY|NET' })
if ($oldDrivers.Count -gt 0) {
    Add-Finding $f 'DRV_OLD' 'hinweis' (@($oldDrivers | Select-Object -First 5 | ForEach-Object { "{0} ({1}, {2} Jahre)" -f $_.Geraet, $_.Version, $_.AlterJahre }) -join ', ')
}

# ---- vendor update tool suggestion
$cs = Get-Cim Win32_ComputerSystem
$vendor = $(if ($cs) { "$($cs.Manufacturer)" } else { '' })
$tool = $null
if ($vendor -match 'Dell') { $tool = 'Dell Command | Update' }
elseif ($vendor -match 'LENOVO') { $tool = 'Lenovo System Update / Lenovo Vantage' }
elseif ($vendor -match 'HP|Hewlett') { $tool = 'HP Support Assistant / HP Image Assistant' }
elseif ($vendor -match 'ASUS') { $tool = 'MyASUS' }
elseif ($vendor -match 'Acer') { $tool = 'Acer Care Center / Acer-Supportseite' }
elseif ($vendor -match 'Microsoft') { $tool = 'Windows Update (Surface-Firmware kommt darueber)' }
elseif ($vendor -match 'FUJITSU') { $tool = 'Fujitsu DeskUpdate' }
elseif ($vendor -match 'Medion') { $tool = 'Medion-Serviceportal (Treiber nach MSN-Nummer)' }
$d.HerstellerTool = $tool

# ---- app updates through winget (output is a text table; kept raw for interpretation)
$wingetCount = $null
if (Test-IsWindowsHost) {
    $wg = Invoke-Safe { (Get-Command winget.exe -ErrorAction Stop).Source }
    if ($wg) {
        $r = Invoke-Exe $wg 'upgrade --include-unknown --accept-source-agreements --disable-interactivity' 120 ([System.Text.Encoding]::UTF8)
        $lines = @("$($r.StdOut)" -split "`r?`n" | Where-Object { $_ -match '\S' -and $_ -notmatch '^[\s\-\\|/]+$' })
        $d.WingetUpgrades = @($lines | Select-Object -Last 60)
        # summary line like "5 upgrades available." - table rows are padded with runs of spaces
        foreach ($ln in $lines) {
            if ($ln -match '^\s*(\d+) \S' -and $ln -notmatch '\s{2,}\S') { $wingetCount = [int]$Matches[1]; break }
        }
        if ($null -ne $wingetCount -and $wingetCount -ge (Get-Threshold 'appUpdatesWarnAnzahl' 5)) {
            Add-Finding $f 'APP_UPDATES' 'hinweis' ("{0} Programm-Updates ueber winget verfuegbar" -f $wingetCount)
        }
    } else { $notes += 'winget nicht verfuegbar (altes Windows 10 oder anderes Benutzerkonto).' }
}

$k = [ordered]@{ UpdatesOffen = $pendSoft.Count; TreiberOffen = $pendDrv.Count; LetztesUpdateTage = $lastFixAge; ProblemGeraete = $problemDevices.Count; AppUpdates = $wingetCount }
New-ModuleResult -Module 'updates' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
