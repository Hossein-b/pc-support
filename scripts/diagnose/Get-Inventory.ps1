# Read-only: hardware, Windows version, support status, device class. ASCII only.
[CmdletBinding()]
param()

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin

$cs = Get-Cim Win32_ComputerSystem
$bios = Get-Cim Win32_BIOS
$os = Get-Cim Win32_OperatingSystem
$cpu = @(Get-Cim Win32_Processor) | Select-Object -First 1
$encl = @(Get-Cim Win32_SystemEnclosure) | Select-Object -First 1
$battery = @(Get-Cim Win32_Battery)

# ---- device
$chassis = @()
if ($encl -and $encl.ChassisTypes) { $chassis = @($encl.ChassisTypes | ForEach-Object { [int]$_ }) }
$laptopTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
$isLaptop = $false
foreach ($c in $chassis) { if ($laptopTypes -contains $c) { $isLaptop = $true } }
if ($battery.Count -gt 0) { $isLaptop = $true }

$d.Geraet = [ordered]@{
    Hostname     = Get-HostNameSafe
    Hersteller   = $(if ($cs) { "$($cs.Manufacturer)".Trim() } else { $null })
    Modell       = $(if ($cs) { "$($cs.Model)".Trim() } else { $null })
    Seriennummer = $(if ($bios) { "$($bios.SerialNumber)".Trim() } else { $null })
    BiosVersion  = $(if ($bios) { "$($bios.SMBIOSBIOSVersion)" } else { $null })
    BiosDatum    = $(if ($bios) { ConvertTo-Iso $bios.ReleaseDate } else { $null })
    Typ          = $(if ($isLaptop) { 'Laptop' } else { 'Desktop' })
    Domaene      = $(if ($cs -and $cs.PartOfDomain) { "$($cs.Domain)" } else { $null })
    Firmware     = $(switch (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'PEFirmwareType') { 1 { 'BIOS (Legacy)' } 2 { 'UEFI' } default { 'Unbekannt' } })
}

# ---- windows
$cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$build = 0
if ($os) { $build = [int]("$($os.BuildNumber)") }
$ubr = Get-RegValue $cv 'UBR'
$displayVersion = Get-RegValue $cv 'DisplayVersion'
if (-not $displayVersion) { $displayVersion = Get-RegValue $cv 'ReleaseId' }
$edition = Get-RegValue $cv 'EditionID'
$family = 'Unbekannt'
if ($build -ge 22000) { $family = 'Windows 11' }
elseif ($build -ge 10240) { $family = 'Windows 10' }
elseif ($build -ge 9200) { $family = 'Windows 8.x' }
elseif ($build -ge 7600) { $family = 'Windows 7' }
# ProductType 1 = workstation; 2/3 = server (same build numbers as client Windows, different lifecycle)
$isServer = ($os -and $os.ProductType -and [int]$os.ProductType -ne 1)
if ($isServer) { $family = 'Windows Server' }
$lastBoot = $null; $uptimeDays = $null
if ($os -and $os.LastBootUpTime) {
    $lastBoot = $os.LastBootUpTime
    $uptimeDays = [math]::Round(((Get-Date) - $lastBoot).TotalDays, 1)
}
$arch = $(if ($os) { "$($os.OSArchitecture)" } else { $null })
$is64 = [System.Environment]::Is64BitOperatingSystem

$d.Windows = [ordered]@{
    Name           = $(if ($os) { "$($os.Caption)".Trim() } else { $null })
    Familie        = $family
    Version        = $displayVersion
    Build          = $(if ($ubr) { "$build.$ubr" } else { "$build" })
    Edition        = $edition
    Architektur    = $arch
    Sprache        = (Invoke-Safe { (Get-Culture).Name })
    InstalliertAm  = $(if ($os) { ConvertTo-Iso $os.InstallDate } else { $null })
    LetzterStart   = ConvertTo-Iso $lastBoot
    LaufzeitTage   = $uptimeDays
    PowerShell     = "$($PSVersionTable.PSVersion)"
}

# ---- support status from config/windows-lifecycle.json
$life = Read-JsonFile (Join-Path $SupportConfigDir 'windows-lifecycle.json')
$supportEnd = $null; $supportState = 'unbekannt'; $lifeNote = $null
if ($life -and $life.builds -and -not $isServer) {
    $entry = $life.builds.PSObject.Properties[[string]$build]
    if ($entry) {
        $e = $entry.Value
        $isEnt = ("$edition" -match 'Enterprise|Education|IoT')
        $dateText = $(if ($isEnt -and $e.ende_enterprise) { $e.ende_enterprise } else { $e.ende_home_pro })
        $lifeNote = $e.hinweis
        if ($dateText) {
            $supportEnd = [datetime]::ParseExact($dateText, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
            $daysLeft = [int]($supportEnd - (Get-Date)).TotalDays
            if ($daysLeft -lt 0) { $supportState = 'abgelaufen' }
            elseif ($daysLeft -lt 120) { $supportState = 'laeuft_bald_ab' }
            else { $supportState = 'unterstuetzt' }
        }
    }
}
if ($family -eq 'Windows 7' -or $family -eq 'Windows 8.x') { $supportState = 'abgelaufen' }
if ($family -eq 'Windows 10' -and $supportState -eq 'unbekannt' -and $build -gt 0 -and $build -lt 19045) { $supportState = 'abgelaufen' }
$d.Windows.SupportEnde = ConvertTo-Iso $supportEnd
$d.Windows.SupportStatus = $supportState
$d.Windows.SupportHinweis = $lifeNote
if ($supportState -eq 'abgelaufen') {
    Add-Finding $f 'OS_SUPPORT_ENDED' 'kritisch' ("{0} {1} (Build {2}), Support-Ende {3}" -f $family, $displayVersion, $build, $(if ($supportEnd) { $supportEnd.ToString('yyyy-MM-dd') } else { 'laengst erreicht' }))
} elseif ($supportState -eq 'laeuft_bald_ab') {
    Add-Finding $f 'OS_SUPPORT_ENDING' 'warnung' ("{0} {1}, Support-Ende {2}" -f $family, $displayVersion, $supportEnd.ToString('yyyy-MM-dd'))
} elseif ($supportState -eq 'unbekannt') {
    if ($isServer) { Add-Finding $f 'OS_SUPPORT_UNKNOWN' 'hinweis' ("Windows Server (Build {0}): Lebenszyklus gesondert pruefen, die Tabelle gilt nur fuer Client-Windows" -f $build) }
    else { Add-Finding $f 'OS_SUPPORT_UNKNOWN' 'hinweis' ("Build {0} nicht in config/windows-lifecycle.json" -f $build) }
}
if (-not $is64) {
    Add-Finding $f 'OS_32BIT' 'warnung' ("Architektur: {0}" -f $arch)
}
if ($null -ne $uptimeDays -and $uptimeDays -ge (Get-Threshold 'laufzeitWarnTage' 10)) {
    Add-Finding $f 'UPTIME_LONG' 'warnung' ("Seit {0} Tagen kein Neustart" -f $uptimeDays)
}

# ---- activation
$lic = @(Get-Cim SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'") | Select-Object -First 1
if ($lic) {
    $d.Windows.Aktiviert = ($lic.LicenseStatus -eq 1)
    if ($lic.LicenseStatus -ne 1) { Add-Finding $f 'WIN_NOT_ACTIVATED' 'warnung' ("LicenseStatus={0}" -f $lic.LicenseStatus) }
} else { $d.Windows.Aktiviert = $null }

# ---- pending reboot
$rebootReasons = @()
if (Invoke-Safe { Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' } $false) { $rebootReasons += 'CBS' }
if (Invoke-Safe { Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' } $false) { $rebootReasons += 'WindowsUpdate' }
if (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations') { $rebootReasons += 'FileRename' }
$d.Windows.NeustartAusstehend = $rebootReasons
if (@($rebootReasons | Where-Object { $_ -ne 'FileRename' }).Count -gt 0) {
    Add-Finding $f 'REBOOT_PENDING' 'warnung' ("Grund: {0}" -f ($rebootReasons -join ', '))
}

# ---- cpu
$d.CPU = [ordered]@{
    Name        = $(if ($cpu) { "$($cpu.Name)".Trim() } else { $null })
    Kerne       = $(if ($cpu) { $cpu.NumberOfCores } else { $null })
    Threads     = $(if ($cpu) { $cpu.NumberOfLogicalProcessors } else { [System.Environment]::ProcessorCount })
    MaxMHz      = $(if ($cpu) { $cpu.MaxClockSpeed } else { $null })
    Virtualisierung = $(if ($cs) { "$($cs.HypervisorPresent)" } else { $null })
}
if ($cpu -and $cpu.NumberOfCores -and [int]$cpu.NumberOfCores -le 2 -and [int]$cpu.NumberOfLogicalProcessors -le 2) {
    Add-Finding $f 'CPU_WEAK' 'hinweis' ("{0} ({1} Kerne / {2} Threads)" -f "$($cpu.Name)".Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
}

# ---- ram
$ramTotalGB = $null
if ($cs -and $cs.TotalPhysicalMemory) { $ramTotalGB = [math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 1) }
$modules = @()
foreach ($m in @(Get-Cim Win32_PhysicalMemory)) {
    $type = switch ([int]$m.SMBIOSMemoryType) { 20 { 'DDR' } 21 { 'DDR2' } 24 { 'DDR3' } 26 { 'DDR4' } 34 { 'DDR5' } default { "Typ $($m.SMBIOSMemoryType)" } }
    $modules += [ordered]@{
        Slot = "$($m.DeviceLocator)"; GB = (ConvertTo-GB $m.Capacity 0); Typ = $type; MHz = $m.Speed
        Hersteller = "$($m.Manufacturer)".Trim(); Teilenummer = "$($m.PartNumber)".Trim()
    }
}
$arr = @(Get-Cim Win32_PhysicalMemoryArray) | Select-Object -First 1
$slots = $null; $maxGB = $null
if ($arr) {
    $slots = $arr.MemoryDevices
    if ($arr.MaxCapacityEx) { $maxGB = [math]::Round([double]$arr.MaxCapacityEx / 1MB, 0) }
    elseif ($arr.MaxCapacity) { $maxGB = [math]::Round([double]$arr.MaxCapacity / 1MB, 0) }
}
$d.RAM = [ordered]@{ GesamtGB = $ramTotalGB; Slots = $slots; SlotsBelegt = $modules.Count; MaxGB = $maxGB; Module = $modules }
if ($null -ne $ramTotalGB) {
    $slotInfo = "{0} GB RAM, {1} von {2} Slots belegt, max. {3} GB laut Firmware" -f $ramTotalGB, $modules.Count, $slots, $maxGB
    if ($ramTotalGB -lt (Get-Threshold 'ramKritischGB' 3.9)) { Add-Finding $f 'RAM_VERY_LOW' 'kritisch' $slotInfo }
    elseif ($ramTotalGB -lt (Get-Threshold 'ramWarnGB' 7.5)) { Add-Finding $f 'RAM_LOW' 'warnung' $slotInfo }
}

# ---- physical disks
$sysDisk = Get-SystemDiskInfo
$disks = @()
$pds = @(Invoke-Safe { Get-PhysicalDisk -ErrorAction Stop } @())
foreach ($pd in $pds) {
    $rel = $null
    if ($isAdmin) { $rel = Invoke-Safe { $pd | Get-StorageReliabilityCounter -ErrorAction Stop } }
    $entry = [ordered]@{
        Nummer = "$($pd.DeviceId)"; Modell = "$($pd.FriendlyName)"; Typ = "$($pd.MediaType)"; Bus = "$($pd.BusType)"
        GB = (ConvertTo-GB $pd.Size 0); Zustand = "$($pd.HealthStatus)"; Status = "$($pd.OperationalStatus)"
        IstSystemdisk = ("$($pd.DeviceId)" -eq "$($sysDisk.DiskNumber)")
        TemperaturC = $(if ($rel) { $rel.Temperature } else { $null })
        VerschleissProzent = $(if ($rel) { $rel.Wear } else { $null })
        Betriebsstunden = $(if ($rel) { $rel.PowerOnHours } else { $null })
        LesefehlerGesamt = $(if ($rel) { $rel.ReadErrorsTotal } else { $null })
    }
    $disks += $entry
    if ("$($pd.HealthStatus)" -and "$($pd.HealthStatus)" -notmatch '^(Healthy|0)$') {
        Add-Finding $f 'DISK_HEALTH_BAD' 'kritisch' ("{0}: Zustand {1}" -f $pd.FriendlyName, $pd.HealthStatus)
    }
    if ($rel -and $rel.Wear -and [int]$rel.Wear -ge (Get-Threshold 'ssdVerschleissWarnProzent' 80)) {
        Add-Finding $f 'DISK_WEAR_HIGH' 'warnung' ("{0}: Verschleiss {1}%" -f $pd.FriendlyName, $rel.Wear)
    }
    if ($rel -and $rel.ReadErrorsTotal -and [long]$rel.ReadErrorsTotal -gt 0 -and "$($pd.MediaType)" -match 'HDD|3') {
        Add-Finding $f 'DISK_READ_ERRORS' 'warnung' ("{0}: {1} Lesefehler" -f $pd.FriendlyName, $rel.ReadErrorsTotal)
    }
}
if ($pds.Count -eq 0) {
    foreach ($dd in @(Get-Cim Win32_DiskDrive)) {
        $disks += [ordered]@{ Nummer = "$($dd.Index)"; Modell = "$($dd.Model)"; Typ = 'Unbekannt'; Bus = "$($dd.InterfaceType)"; GB = (ConvertTo-GB $dd.Size 0); Zustand = "$($dd.Status)" }
    }
}
# classic SMART failure prediction (admin)
if ($isAdmin) {
    foreach ($s in @(Get-Cim MSStorageDriver_FailurePredictStatus 'root\wmi')) {
        if ($s.PredictFailure) { Add-Finding $f 'DISK_SMART_FAIL' 'kritisch' ("SMART meldet drohenden Ausfall: {0}" -f $s.InstanceName) }
    }
} else { $notes += 'SMART/Verschleisswerte nur mit Administratorrechten.' }
$d.Datentraeger = $disks
$d.Systemdisk = $sysDisk
if ($sysDisk.MediaType -eq 'HDD') {
    Add-Finding $f 'DISK_SYSTEM_HDD' 'warnung' ("Systemlaufwerk ist eine HDD: {0} ({1} GB)" -f $sysDisk.Model, $sysDisk.SizeGB)
}

# ---- gpu
$gpus = @()
foreach ($g in @(Get-Cim Win32_VideoController)) {
    $gpus += [ordered]@{ Name = "$($g.Name)"; Treiber = "$($g.DriverVersion)"; TreiberDatum = (ConvertTo-Iso $g.DriverDate); Aufloesung = ("{0}x{1}" -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution) }
    if ("$($g.Name)" -match 'Microsoft Basic Display|Basic Render|Standard-VGA|Standard VGA') {
        Add-Finding $f 'GPU_BASIC_DRIVER' 'warnung' ("Grafikadapter laeuft mit Basistreiber: {0}" -f $g.Name)
    }
}
$d.Grafik = $gpus

# ---- battery
if ($battery.Count -gt 0) {
    $design = @(Get-Cim BatteryStaticData 'root\wmi') | Select-Object -First 1
    $full = @(Get-Cim BatteryFullChargedCapacity 'root\wmi') | Select-Object -First 1
    $wearPct = $null
    if ($design -and $full -and [double]$design.DesignedCapacity -gt 0) {
        $wearPct = [math]::Round(100 - ([double]$full.FullChargedCapacity / [double]$design.DesignedCapacity * 100), 0)
        if ($wearPct -lt 0) { $wearPct = 0 }
    }
    $onAC = $null
    $b0 = $battery[0]
    if ($null -ne $b0.BatteryStatus) { $onAC = ([int]$b0.BatteryStatus -ne 1) }
    $d.Akku = [ordered]@{ Vorhanden = $true; LadungProzent = $b0.EstimatedChargeRemaining; AmNetz = $onAC; KapazitaetsverlustProzent = $wearPct }
    if ($null -ne $wearPct -and $wearPct -ge (Get-Threshold 'akkuVerlustWarnProzent' 40)) {
        Add-Finding $f 'BATTERY_WORN' 'hinweis' ("Akku hat {0}% seiner Kapazitaet verloren" -f $wearPct)
    }
} else { $d.Akku = [ordered]@{ Vorhanden = $false } }

# ---- security hardware / Windows 11 readiness
$tpm = $null; $secureBoot = $null
if ($isAdmin) {
    $t = @(Get-Cim Win32_Tpm 'root\cimv2\Security\MicrosoftTpm') | Select-Object -First 1
    if ($t) { $tpm = [ordered]@{ Vorhanden = $true; Aktiviert = [bool]$t.IsEnabled_InitialValue; Version = ("$($t.SpecVersion)" -split ',')[0].Trim() } }
    else { $tpm = [ordered]@{ Vorhanden = $false } }
    $secureBoot = Invoke-Safe { [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } $false
    $bl = Invoke-Safe { Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop }
    if ($bl) { $d.BitLocker = [ordered]@{ Schutz = "$($bl.ProtectionStatus)"; Status = "$($bl.VolumeStatus)" } }
} else { $notes += 'TPM/Secure Boot/BitLocker nur mit Administratorrechten.' }
$d.TPM = $tpm
$d.SecureBoot = $secureBoot
if ($family -eq 'Windows 10') {
    $blockers = @()
    if ($d.Geraet.Firmware -ne 'UEFI') { $blockers += 'kein UEFI' }
    if ($isAdmin) {
        if (-not $tpm -or -not $tpm.Vorhanden) { $blockers += 'kein TPM' }
        elseif ("$($tpm.Version)" -notmatch '^2') { $blockers += ("TPM {0} statt 2.0" -f $tpm.Version) }
        if (-not $secureBoot) { $blockers += 'Secure Boot aus/nicht moeglich' }
    }
    if ($null -ne $ramTotalGB -and $ramTotalGB -lt 3.9) { $blockers += 'weniger als 4 GB RAM' }
    if (-not $is64) { $blockers += '32-Bit-System' }
    $d.Windows11 = [ordered]@{ Hindernisse = $blockers; CpuPruefung = 'manuell (PC-Integritaetspruefung / Herstellerliste)'; VollstaendigGeprueft = $isAdmin }
    if ($blockers.Count -gt 0) { Add-Finding $f 'WIN11_BLOCKED' 'hinweis' ("Hindernisse: {0}" -f ($blockers -join '; ')) }
    else { Add-Finding $f 'WIN11_POSSIBLE' 'hinweis' ("Keine Hindernisse bei Firmware/TPM/RAM gefunden; CPU: {0}" -f $d.CPU.Name) }
}

# ---- context
$tu = Get-TargetUser
$d.Kontext = [ordered]@{
    IstAdmin = $isAdmin; ProzessBenutzer = $tu.ProcessUser; AngemeldeterBenutzer = $tu.Name
    GleicherBenutzer = $tu.IsCurrentUser; BenutzerHiveGeladen = $tu.HiveLoaded; Profilpfad = $tu.ProfilePath
}
if (-not $isAdmin) { Add-Finding $f 'CTX_NOT_ADMIN' 'hinweis' 'Diagnose ohne Administratorrechte: SMART, TPM, Prefetch, Defender-Ausschluesse u. a. fehlen.' }
if (-not $tu.IsCurrentUser) { Add-Finding $f 'CTX_OTHER_USER' 'hinweis' ("Shell laeuft als {0}, angemeldet ist {1}" -f $tu.ProcessUser, $tu.Name) }

# ---- device class for decision making
$klasse = 'aktuell'
if ($sysDisk.MediaType -eq 'HDD' -or ($null -ne $ramTotalGB -and $ramTotalGB -lt 7.5) -or ($cpu -and [int]$cpu.NumberOfLogicalProcessors -le 2)) { $klasse = 'altgeraet' }
if ($sysDisk.MediaType -eq 'HDD' -and $null -ne $ramTotalGB -and $ramTotalGB -lt 3.9) { $klasse = 'altgeraet_kritisch' }
$d.Geraeteklasse = $klasse

$k = [ordered]@{
    Geraeteklasse = $klasse; RamGB = $ramTotalGB; SystemdiskTyp = $sysDisk.MediaType
    Windows = ("{0} {1}" -f $family, $displayVersion); LaufzeitTage = $uptimeDays
}
New-ModuleResult -Module 'inventory' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
