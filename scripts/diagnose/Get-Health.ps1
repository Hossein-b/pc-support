# Read-only: stability - event log errors, crashes, disk errors, volume state, restore points. ASCII only.
# Events are selected by provider and id, never by message text (messages are localized).
[CmdletBinding()]
param(
    [int]$Days = 30
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin
$since = (Get-Date).AddDays(-$Days)

function Get-Events {
    param([hashtable]$Filter, [int]$Max = 500)
    return @(Invoke-Safe { Get-WinEvent -FilterHashtable $Filter -MaxEvents $Max -ErrorAction Stop } @())
}

function Get-TopErrors {
    param([string]$Log)
    $ev = Get-Events @{ LogName = $Log; Level = 1, 2; StartTime = $since } 1500
    $out = @()
    foreach ($g in @($ev | Group-Object { "$($_.ProviderName)|$($_.Id)" } | Sort-Object Count -Descending | Select-Object -First 12)) {
        $first = $g.Group | Select-Object -First 1
        $msg = "$(Invoke-Safe { $first.Message })"
        if ($msg.Length -gt 220) { $msg = $msg.Substring(0, 220) }
        $out += [ordered]@{ Quelle = "$($first.ProviderName)"; Id = $first.Id; Anzahl = $g.Count; Zuletzt = (ConvertTo-Iso $first.TimeCreated); Text = ($msg -replace '\s+', ' ') }
    }
    return $out
}

$d.SystemFehlerTop = @(Get-TopErrors 'System')
$d.AnwendungsFehlerTop = @(Get-TopErrors 'Application')

# ---- specific signals
$diskEv = Get-Events @{ LogName = 'System'; Id = 7, 11, 51, 52, 55, 98, 129, 153, 154, 157; StartTime = $since } 400
$diskEv = @($diskEv | Where-Object { "$($_.ProviderName)" -match '^(disk|Microsoft-Windows-Ntfs|Ntfs|volmgr|stornvme|storahci|iaStor.*|nvme.*|atapi|cdrom)$' -and [int]$_.Level -le 3 -and [int]$_.Level -ge 1 })
$kp41 = Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since } 100
$bug = Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $since } 50
$whea = Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $since } 100
$svcCrash = Get-Events @{ LogName = 'System'; ProviderName = 'Service Control Manager'; Id = 7031, 7034; StartTime = $since } 200
$appCrash = Get-Events @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $since } 400
$appHang = Get-Events @{ LogName = 'Application'; ProviderName = 'Application Hang'; Id = 1002; StartTime = $since } 200

function Get-FirstProperty {
    param($Entry)
    return "$(Invoke-Safe { $Entry.Properties[0].Value })"
}
$crashApps = @($appCrash | Group-Object { Get-FirstProperty $_ } | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object { [ordered]@{ Programm = $_.Name; Abstuerze = $_.Count } })
$hangApps = @($appHang | Group-Object { Get-FirstProperty $_ } | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object { [ordered]@{ Programm = $_.Name; Haenger = $_.Count } })
$crashSvcs = @($svcCrash | Group-Object { Get-FirstProperty $_ } | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object { [ordered]@{ Dienst = $_.Name; Abstuerze = $_.Count } })
$bugCodes = @($bug | Select-Object -First 5 | ForEach-Object { [ordered]@{ Zeit = (ConvertTo-Iso $_.TimeCreated); Code = (Get-FirstProperty $_) } })

$d.Signale = [ordered]@{
    ZeitraumTage = $Days
    DatentraegerFehler = $diskEv.Count
    DatentraegerFehlerDetails = @($diskEv | Group-Object { "$($_.ProviderName) $($_.Id)" } | ForEach-Object { "{0} x{1}" -f $_.Name, $_.Count })
    UnerwarteteAbschaltungen = $kp41.Count
    Bluescreens = $bug.Count; BluescreenCodes = $bugCodes
    HardwareFehlerWHEA = $whea.Count
    ProgrammAbstuerze = $crashApps; ProgrammHaenger = $hangApps; DienstAbstuerze = $crashSvcs
}
if ($diskEv.Count -gt 0) {
    $sev = $(if ($diskEv.Count -ge 5) { 'kritisch' } else { 'warnung' })
    Add-Finding $f 'HEALTH_DISK_ERRORS' $sev ("{0} Datentraeger-/Dateisystemfehler in {1} Tagen: {2}" -f $diskEv.Count, $Days, ($d.Signale.DatentraegerFehlerDetails -join ', '))
}
if ($bug.Count -gt 0) {
    Add-Finding $f 'HEALTH_BSOD' 'warnung' ("{0} Bluescreens in {1} Tagen. Codes: {2}" -f $bug.Count, $Days, (@($bugCodes | ForEach-Object { $_.Code }) -join ' | '))
}
if ($kp41.Count -ge 2) { Add-Finding $f 'HEALTH_UNEXPECTED_SHUTDOWN' 'warnung' ("{0} unerwartete Abschaltungen (Kernel-Power 41) in {1} Tagen" -f $kp41.Count, $Days) }
if ($whea.Count -gt 0) { Add-Finding $f 'HEALTH_WHEA' 'warnung' ("{0} Hardwarefehler-Meldungen (WHEA) in {1} Tagen" -f $whea.Count, $Days) }
$topCrash = $crashApps | Select-Object -First 1
if ($topCrash -and $topCrash.Abstuerze -ge (Get-Threshold 'appAbsturzWarnAnzahl' 5)) {
    Add-Finding $f 'HEALTH_APP_CRASHES' 'hinweis' (@($crashApps | Select-Object -First 4 | ForEach-Object { "{0} x{1}" -f $_.Programm, $_.Abstuerze }) -join ', ')
}
if ($crashSvcs.Count -gt 0 -and (@($crashSvcs | ForEach-Object { $_.Abstuerze }) | Measure-Object -Sum).Sum -ge 3) {
    Add-Finding $f 'HEALTH_SERVICE_CRASHES' 'hinweis' (@($crashSvcs | Select-Object -First 4 | ForEach-Object { "{0} x{1}" -f $_.Dienst, $_.Abstuerze }) -join ', ')
}

# ---- reliability index (1 = unstable ... 10 = stable)
$rel = @(Get-Cim Win32_ReliabilityStabilityMetrics) | Sort-Object TimeGenerated -Descending | Select-Object -First 1
if ($rel) {
    $idx = [math]::Round([double]$rel.SystemStabilityIndex, 1)
    $d.Zuverlaessigkeitsindex = $idx
    if ($idx -lt (Get-Threshold 'stabilitaetsindexWarn' 4)) { Add-Finding $f 'HEALTH_STABILITY_LOW' 'hinweis' ("Zuverlaessigkeitsindex {0} von 10" -f $idx) }
}

# ---- volume state
$volState = @()
foreach ($v in @(Invoke-Safe { Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter -and "$($_.DriveType)" -eq 'Fixed' } } @())) {
    $volState += [ordered]@{ Laufwerk = "$($v.DriveLetter):"; Zustand = "$($v.HealthStatus)"; Status = "$($v.OperationalStatus)" }
    if ("$($v.HealthStatus)" -and "$($v.HealthStatus)" -notmatch '^(Healthy|0)$') {
        Add-Finding $f 'HEALTH_VOLUME_REPAIR' 'warnung' ("{0}: Zustand {1}" -f $v.DriveLetter, $v.HealthStatus)
    }
}
$d.Volumes = $volState

# ---- component store quick check (admin, a few seconds)
if ($isAdmin -and (Test-IsWindowsHost)) {
    $ch = Invoke-Exe 'dism.exe' '/Online /Cleanup-Image /CheckHealth /English' 180
    $d.KomponentenspeicherCheck = (Get-TextTail "$($ch.StdOut)" 5)
    if ("$($ch.StdOut)" -match 'repairable|corrupt' -and "$($ch.StdOut)" -notmatch 'No component store corruption') {
        Add-Finding $f 'HEALTH_COMPONENT_STORE' 'warnung' (Get-TextTail "$($ch.StdOut)" 3)
    }
} elseif (-not $isAdmin) { $notes += 'DISM-Kurzcheck nur mit Administratorrechten.' }

# ---- system restore
$srDisabled = Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' 'DisableSR'
$rpInterval = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' 'RPSessionInterval'
$points = @()
if ($isAdmin) {
    foreach ($rp in @(Invoke-Safe { Get-ComputerRestorePoint -ErrorAction Stop } @())) {
        $when = Invoke-Safe { [System.Management.ManagementDateTimeConverter]::ToDateTime($rp.CreationTime) }
        $points += [ordered]@{ Zeit = (ConvertTo-Iso $when); Beschreibung = "$($rp.Description)" }
    }
}
$d.Systemwiederherstellung = [ordered]@{ RPSessionInterval = $rpInterval; PerRichtlinieAus = $srDisabled; Punkte = @($points | Select-Object -Last 5) }
if ($null -ne $rpInterval -and [int]$rpInterval -eq 0) { Add-Finding $f 'HEALTH_NO_RESTORE' 'hinweis' 'Systemwiederherstellung ist ausgeschaltet.' }

$k = [ordered]@{
    DatentraegerFehler = $diskEv.Count; Bluescreens = $bug.Count; UnerwarteteAbschaltungen = $kp41.Count
    Zuverlaessigkeitsindex = $(if ($d.Contains('Zuverlaessigkeitsindex')) { $d.Zuverlaessigkeitsindex } else { $null })
}
New-ModuleResult -Module 'health' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
