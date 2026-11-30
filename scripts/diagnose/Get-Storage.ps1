# Read-only: free space, reclaimable junk per category, large folders. Deletes nothing. ASCII only.
[CmdletBinding()]
param(
    [switch]$Deep   # also: profile folder sizes and component store analysis (slow on HDDs)
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Junk.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin
$sysDrive = $env:SystemDrive
if (-not $sysDrive) { $sysDrive = 'C:' }

# ---- volumes
$vols = @()
$sysFreeGB = $null; $sysFreePct = $null
foreach ($v in @(Get-Cim Win32_LogicalDisk -Filter 'DriveType=3')) {
    if (-not $v.Size -or [double]$v.Size -le 0) { continue }
    $freePct = [math]::Round([double]$v.FreeSpace / [double]$v.Size * 100, 0)
    $entry = [ordered]@{ Laufwerk = "$($v.DeviceID)"; Name = "$($v.VolumeName)"; Dateisystem = "$($v.FileSystem)"; GB = (ConvertTo-GB $v.Size 0); FreiGB = (ConvertTo-GB $v.FreeSpace 1); FreiProzent = $freePct }
    $vols += $entry
    $isSys = ("$($v.DeviceID)" -eq $sysDrive)
    if ($isSys) { $sysFreeGB = $entry.FreiGB; $sysFreePct = $freePct }
    $ev = "{0} {1} GB frei von {2} GB ({3}%)" -f $v.DeviceID, $entry.FreiGB, $entry.GB, $freePct
    if ($freePct -lt (Get-Threshold 'diskFreiKritischProzent' 8) -or ($isSys -and $entry.FreiGB -lt (Get-Threshold 'diskFreiKritischGB' 10))) {
        Add-Finding $f 'DISK_FREE_CRITICAL' 'kritisch' $ev
    } elseif ($freePct -lt (Get-Threshold 'diskFreiWarnProzent' 15) -or ($isSys -and $entry.FreiGB -lt (Get-Threshold 'diskFreiWarnGB' 25))) {
        Add-Finding $f 'DISK_FREE_LOW' 'warnung' $ev
    }
}
$d.Laufwerke = $vols

# ---- junk categories
$junk = @()
$sum1 = [long]0; $sum2 = [long]0
foreach ($cat in @(Get-JunkCategories)) {
    $bytes = [long]0; $files = 0; $existing = @()
    foreach ($p in @($cat.Paths)) {
        $s = Get-DirStats -Path $p -MinAgeDays $cat.MinAgeDays -Filter $cat.Filter
        if ($s.Exists) { $bytes += $s.Bytes; $files += $s.Files; $existing += $p }
    }
    $junk += [ordered]@{ Id = $cat.Id; Stufe = $cat.Stufe; MB = (ConvertTo-MB $bytes); Dateien = $files; MindestalterTage = $cat.MinAgeDays; Info = $cat.Info; Pfade = $existing }
    if ($cat.Stufe -eq 1) { $sum1 += $bytes } else { $sum2 += $bytes }
}
$d.Datenmuell = $junk
$d.DatenmuellSummeStufe1MB = ConvertTo-MB $sum1
$d.DatenmuellSummeStufe2MB = ConvertTo-MB $sum2
if (-not $isAdmin) { $notes += 'Ohne Adminrechte sind Groessen anderer Profile, Papierkorb und Systemordner unvollstaendig.' }

if ($sum1 -ge ([long](Get-Threshold 'muellStufe1WarnMB' 1024) * 1MB)) {
    Add-Finding $f 'JUNK_STANDARD' 'warnung' ("{0} MB gefahrlos loeschbar (Temp, Fehlerberichte, alte Dumps)" -f (ConvertTo-MB $sum1))
} elseif ($sum1 -ge 200MB) {
    Add-Finding $f 'JUNK_STANDARD' 'hinweis' ("{0} MB gefahrlos loeschbar" -f (ConvertTo-MB $sum1))
}
$big2 = @($junk | Where-Object { $_.Stufe -eq 2 -and $_.MB -ge (Get-Threshold 'muellStufe2WarnMB' 1024) })
if ($big2.Count -gt 0) {
    Add-Finding $f 'JUNK_OPTIONAL' 'hinweis' (@($big2 | ForEach-Object { "{0}: {1} MB" -f $_.Id, $_.MB }) -join ', ')
}

# ---- hibernation / page file on the system drive
$hib = Invoke-Safe { Get-Item -LiteralPath ($sysDrive + '\hiberfil.sys') -Force -ErrorAction Stop }
$pgf = Invoke-Safe { Get-Item -LiteralPath ($sysDrive + '\pagefile.sys') -Force -ErrorAction Stop }
$d.Systemdateien = [ordered]@{
    HiberfilGB = $(if ($hib) { ConvertTo-GB $hib.Length 1 } else { 0 })
    PagefileGB = $(if ($pgf) { ConvertTo-GB $pgf.Length 1 } else { $null })
}
if ($hib -and $null -ne $sysFreePct -and $sysFreePct -lt 15 -and $hib.Length -ge 3GB) {
    Add-Finding $f 'HIBERFIL_LARGE' 'hinweis' ("hiberfil.sys belegt {0} GB bei nur {1}% freiem Platz" -f (ConvertTo-GB $hib.Length 1), $sysFreePct)
}

# ---- TRIM
if (Test-IsWindowsHost) {
    $trim = Invoke-Exe 'fsutil.exe' 'behavior query DisableDeleteNotify' 15
    $d.TrimAusgabe = (Get-TextTail "$($trim.StdOut)" 4)
    if ("$($trim.StdOut)" -match 'NTFS DisableDeleteNotify\s*=\s*1') {
        $sd = Get-SystemDiskInfo
        if ($sd.MediaType -eq 'SSD') { Add-Finding $f 'TRIM_DISABLED' 'warnung' 'TRIM ist deaktiviert (DisableDeleteNotify=1) auf einem SSD-System.' }
    }
}

# ---- downloads folder of the logged-on user (report only, never deleted automatically)
$tu = Get-TargetUser
$dl = Join-Path $tu.ProfilePath 'Downloads'
$dlStats = Get-DirStats -Path $dl
$oldInstallers = [long]0; $oldInstallerCount = 0
foreach ($ext in @('*.exe', '*.msi', '*.iso', '*.zip')) {
    $s = Get-DirStats -Path $dl -MinAgeDays 90 -Filter $ext
    $oldInstallers += $s.Bytes; $oldInstallerCount += $s.Files
}
$d.Downloads = [ordered]@{ Pfad = $dl; MB = (ConvertTo-MB $dlStats.Bytes); Dateien = $dlStats.Files; AlteInstallerMB = (ConvertTo-MB $oldInstallers); AlteInstallerAnzahl = $oldInstallerCount }
if ($oldInstallers -ge 2GB) {
    Add-Finding $f 'DOWNLOADS_OLD_INSTALLERS' 'hinweis' ("{0} alte Installer/Archive/ISOs im Download-Ordner ({1} MB, aelter als 90 Tage)" -f $oldInstallerCount, (ConvertTo-MB $oldInstallers))
}

# ---- deep: profile folder sizes, component store
if ($Deep) {
    $folders = @()
    foreach ($name in @('Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music', 'OneDrive', 'AppData\Local', 'AppData\Roaming')) {
        $s = Get-DirStats -Path (Join-Path $tu.ProfilePath $name)
        if ($s.Exists) { $folders += [ordered]@{ Ordner = $name; GB = (ConvertTo-GB $s.Bytes 1); Dateien = $s.Files } }
    }
    $d.ProfilOrdner = $folders
    if ($isAdmin) {
        $an = Invoke-Exe 'dism.exe' '/Online /Cleanup-Image /AnalyzeComponentStore /English' 600
        $d.KomponentenspeicherAnalyse = (Get-TextTail "$($an.StdOut)" 14)
        if ("$($an.StdOut)" -match 'Component Store Cleanup Recommended\s*:\s*Yes') {
            Add-Finding $f 'COMPONENT_STORE_CLEANUP' 'hinweis' 'DISM empfiehlt eine Bereinigung des Komponentenspeichers.'
        }
    }
}

$k = [ordered]@{ SystemFreiGB = $sysFreeGB; SystemFreiProzent = $sysFreePct; MuellStufe1MB = (ConvertTo-MB $sum1); MuellStufe2MB = (ConvertTo-MB $sum2) }
New-ModuleResult -Module 'storage' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
