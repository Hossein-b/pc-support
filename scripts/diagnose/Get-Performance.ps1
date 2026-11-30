# Read-only: why is this PC slow? CPU, RAM, disk load, boot time, power settings. ASCII only.
# Uses CIM perf classes instead of Get-Counter because counter names are localized (German Windows).
[CmdletBinding()]
param(
    [int]$SampleSeconds = 6
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin
$cores = [System.Environment]::ProcessorCount
if ($cores -lt 1) { $cores = 1 }

# ---- sampling: CPU per process (delta of CPU seconds), total CPU, disk activity
$snap1 = @{}
foreach ($p in @(Invoke-Safe { Get-Process -ErrorAction Stop } @())) {
    if ($null -ne $p.CPU) { $snap1[$p.Id] = [double]$p.CPU }
}
$t0 = Get-Date
$cpuSamples = @(); $diskBusy = @(); $diskQueue = @()
for ($i = 0; $i -lt [math]::Max(2, $SampleSeconds); $i++) {
    $pc = @(Get-Cim Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'") | Select-Object -First 1
    if ($pc) { $cpuSamples += [double]$pc.PercentProcessorTime }
    $pdk = @(Get-Cim Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'") | Select-Object -First 1
    if ($pdk) {
        $diskBusy += [math]::Max(0, 100 - [double]$pdk.PercentIdleTime)
        $diskQueue += [double]$pdk.AvgDiskQueueLength
    }
    Start-Sleep -Milliseconds 900
}
$elapsed = ((Get-Date) - $t0).TotalSeconds
if ($elapsed -le 0) { $elapsed = 1 }

$procNow = @(Invoke-Safe { Get-Process -ErrorAction Stop } @())
$cpuTop = @()
foreach ($p in $procNow) {
    if ($null -ne $p.CPU -and $snap1.ContainsKey($p.Id)) {
        $delta = [double]$p.CPU - $snap1[$p.Id]
        if ($delta -gt 0) {
            $cpuTop += [pscustomobject]@{ Name = $p.ProcessName; Id = $p.Id; CpuProzent = [math]::Round($delta / $elapsed / $cores * 100, 1) }
        }
    }
}
$cpuByName = @($cpuTop | Group-Object Name | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Instanzen = $_.Count; CpuProzent = [math]::Round((($_.Group | Measure-Object CpuProzent -Sum).Sum), 1) }
    } | Sort-Object CpuProzent -Descending | Select-Object -First 10)

$ramByName = @($procNow | Group-Object ProcessName | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Instanzen = $_.Count; RamMB = [math]::Round((($_.Group | Measure-Object WorkingSet64 -Sum).Sum) / 1MB, 0) }
    } | Sort-Object RamMB -Descending | Select-Object -First 12)

$cpuAvg = $null
if ($cpuSamples.Count -gt 0) { $cpuAvg = [math]::Round((($cpuSamples | Measure-Object -Average).Average), 0) }
$diskAvg = $null; $queueAvg = $null
if ($diskBusy.Count -gt 0) {
    $diskAvg = [math]::Round((($diskBusy | Measure-Object -Average).Average), 0)
    $queueAvg = [math]::Round((($diskQueue | Measure-Object -Average).Average), 1)
}

$d.CPU = [ordered]@{ AuslastungProzent = $cpuAvg; Messdauer_s = [math]::Round($elapsed, 0); TopProzesse = $cpuByName }
$d.Prozesse = [ordered]@{ Anzahl = $procNow.Count; TopRam = $ramByName }

if ($null -ne $cpuAvg -and $cpuAvg -ge (Get-Threshold 'cpuWarnProzent' 75)) {
    $top = @($cpuByName | Select-Object -First 3 | ForEach-Object { "{0} {1}%" -f $_.Name, $_.CpuProzent }) -join ', '
    Add-Finding $f 'CPU_HIGH' 'warnung' ("CPU im Mittel {0}% ueber {1}s. Top: {2}" -f $cpuAvg, [math]::Round($elapsed, 0), $top)
} else {
    $hog = @($cpuByName | Where-Object { $_.CpuProzent -ge (Get-Threshold 'prozessCpuWarnProzent' 40) }) | Select-Object -First 1
    if ($hog) { Add-Finding $f 'CPU_PROCESS_HOG' 'warnung' ("{0} belegt {1}% CPU" -f $hog.Name, $hog.CpuProzent) }
}

# ---- processes with heavy disk I/O (useful for '100% disk' complaints)
$ioTop = @()
$perfProc = @(Get-Cim Win32_PerfFormattedData_PerfProc_Process)
foreach ($pp in @($perfProc | Where-Object { $_.Name -ne '_Total' -and $_.Name -ne 'Idle' } | Sort-Object IODataBytesPersec -Descending | Select-Object -First 6)) {
    if ([double]$pp.IODataBytesPersec -gt 0) {
        $ioTop += [ordered]@{ Name = "$($pp.Name)"; IoMBps = [math]::Round([double]$pp.IODataBytesPersec / 1MB, 2) }
    }
}
$d.Datentraegerlast = [ordered]@{ AktivProzent = $diskAvg; Warteschlange = $queueAvg; TopIo = $ioTop }
if ($null -ne $diskAvg -and $diskAvg -ge (Get-Threshold 'diskAktivWarnProzent' 80)) {
    $topIo = @($ioTop | Select-Object -First 3 | ForEach-Object { "{0} {1} MB/s" -f $_.Name, $_.IoMBps }) -join ', '
    Add-Finding $f 'DISK_BUSY' 'warnung' ("Datentraeger {0}% aktiv, Warteschlange {1}. Top-I/O: {2}" -f $diskAvg, $queueAvg, $topIo)
}

# ---- memory
$os = Get-Cim Win32_OperatingSystem
$cs = Get-Cim Win32_ComputerSystem
$mem = @(Get-Cim Win32_PerfFormattedData_PerfOS_Memory) | Select-Object -First 1
$totalMB = $null; $freeMB = $null; $usedPct = $null; $commitPct = $null
if ($os) {
    $totalMB = [math]::Round([double]$os.TotalVisibleMemorySize / 1KB, 0)
    $freeMB = [math]::Round([double]$os.FreePhysicalMemory / 1KB, 0)
    if ($totalMB -gt 0) { $usedPct = [math]::Round(100 - ($freeMB / $totalMB * 100), 0) }
}
if ($mem -and [double]$mem.CommitLimit -gt 0) { $commitPct = [math]::Round([double]$mem.CommittedBytes / [double]$mem.CommitLimit * 100, 0) }
$pageFiles = @()
foreach ($pf in @(Get-Cim Win32_PageFileUsage)) {
    $pageFiles += [ordered]@{ Datei = "$($pf.Name)"; GroesseMB = $pf.AllocatedBaseSize; BelegtMB = $pf.CurrentUsage; SpitzeMB = $pf.PeakUsage }
}
$autoPagefile = $(if ($cs) { $cs.AutomaticManagedPagefile } else { $null })
$d.Arbeitsspeicher = [ordered]@{
    GesamtMB = $totalMB; FreiMB = $freeMB; BelegtProzent = $usedPct; CommitProzent = $commitPct
    SeitenProSek = $(if ($mem) { $mem.PagesPersec } else { $null })
    AuslagerungAutomatisch = $autoPagefile; Auslagerungsdateien = $pageFiles
}
if ($null -ne $usedPct -and $usedPct -ge (Get-Threshold 'ramBelegtWarnProzent' 85)) {
    $top = @($ramByName | Select-Object -First 4 | ForEach-Object { "{0} {1} MB" -f $_.Name, $_.RamMB }) -join ', '
    $sev = $(if ($usedPct -ge 93 -or ($null -ne $commitPct -and $commitPct -ge 90)) { 'kritisch' } else { 'warnung' })
    Add-Finding $f 'RAM_PRESSURE' $sev ("RAM {0}% belegt ({1} MB frei), Commit {2}%. Top: {3}" -f $usedPct, $freeMB, $commitPct, $top)
}
if ($null -ne $autoPagefile -and -not $autoPagefile) {
    $pfInfo = @($pageFiles | ForEach-Object { "{0} {1} MB" -f $_.Datei, $_.GroesseMB }) -join ', '
    if ($pageFiles.Count -eq 0) { Add-Finding $f 'PAGEFILE_DISABLED' 'warnung' 'Auslagerungsdatei ist deaktiviert.' }
    else { Add-Finding $f 'PAGEFILE_MANUAL' 'hinweis' ("Manuell konfiguriert: {0}" -f $pfInfo) }
}

# ---- power plan, CPU limits
$plan = @(Get-Cim Win32_PowerPlan 'root\cimv2\power' -Filter 'IsActive=TRUE') | Select-Object -First 1
$planGuid = $null; $planName = $null
if ($plan) {
    $planName = "$($plan.ElementName)"
    $m = [regex]::Match("$($plan.InstanceID)", '\{([0-9a-fA-F-]{36})\}')
    if ($m.Success) { $planGuid = $m.Groups[1].Value.ToLower() }
}
$throttle = $null
if (Test-IsWindowsHost) {
    $q = Invoke-Exe 'powercfg.exe' '/query SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX' 20
    $hex = @([regex]::Matches("$($q.StdOut)", '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value, 16) })
    if ($hex.Count -ge 2) { $throttle = [ordered]@{ NetzProzent = $hex[$hex.Count - 2]; AkkuProzent = $hex[$hex.Count - 1] } }
}
$freq = @(Get-Cim Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'") | Select-Object -First 1
$d.Energie = [ordered]@{
    Plan = $planName; PlanGuid = $planGuid; MaxProzessorleistung = $throttle
    FrequenzProzentAktuell = $(if ($freq) { $freq.PercentofMaximumFrequency } else { $null })
    Schnellstart = (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled')
}
if ($planGuid -eq 'a1841308-3541-4fab-bc81-f71556f20b4a') { Add-Finding $f 'POWERPLAN_SAVER' 'warnung' ("Aktiver Energiesparplan: {0}" -f $planName) }
if ($throttle -and [int]$throttle.NetzProzent -lt 100) { Add-Finding $f 'CPU_THROTTLE_LIMIT' 'warnung' ("Maximaler Leistungszustand des Prozessors am Netz: {0}%" -f $throttle.NetzProzent) }

# ---- temperature (often not exposed by firmware)
$temps = @()
if ($isAdmin) {
    foreach ($z in @(Get-Cim MSAcpi_ThermalZoneTemperature 'root\wmi')) {
        $c = [math]::Round(([double]$z.CurrentTemperature / 10) - 273.15, 0)
        if ($c -gt 0 -and $c -lt 130) { $temps += $c }
    }
}
$d.TemperaturenC = $temps
if ($temps.Count -gt 0 -and (($temps | Measure-Object -Maximum).Maximum) -ge (Get-Threshold 'temperaturWarnC' 85)) {
    Add-Finding $f 'TEMP_HIGH' 'warnung' ("ACPI-Thermalzonen: {0} Grad C" -f ($temps -join ', '))
}

# ---- boot duration (Diagnostics-Performance log, admin)
$boots = @(); $degraders = @()
$bootEvents = @(Invoke-Safe { Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 5 -ErrorAction Stop } @())
foreach ($ev in $bootEvents) {
    $x = Invoke-Safe { [xml]$ev.ToXml() }
    if (-not $x) { continue }
    $h = @{}
    foreach ($n in $x.Event.EventData.Data) { $h[$n.Name] = $n.'#text' }
    $boots += [ordered]@{
        Zeit = ConvertTo-Iso $ev.TimeCreated
        Gesamt_s = [math]::Round([double]$h['BootTime'] / 1000, 0)
        BisDesktop_s = [math]::Round([double]$h['MainPathBootTime'] / 1000, 0)
        NachDesktop_s = [math]::Round([double]$h['BootPostBootTime'] / 1000, 0)
    }
}
$degEvents = @(Invoke-Safe { Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 101, 102, 103, 106, 109; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 60 -ErrorAction Stop } @())
$degMap = @{}
foreach ($ev in $degEvents) {
    $x = Invoke-Safe { [xml]$ev.ToXml() }
    if (-not $x) { continue }
    $h = @{}
    foreach ($n in $x.Event.EventData.Data) { $h[$n.Name] = $n.'#text' }
    $name = $h['FriendlyName']
    if (-not $name) { $name = $h['Name'] }
    if (-not $name) { $name = $h['FileName'] }
    if (-not $name) { continue }
    $ms = 0.0
    if ($h['DegradationTime']) { $ms = [double]$h['DegradationTime'] }
    if (-not $degMap.ContainsKey($name) -or $degMap[$name] -lt $ms) { $degMap[$name] = $ms }
}
foreach ($kv in @($degMap.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8)) {
    $degraders += [ordered]@{ Name = $kv.Key; Verzoegerung_s = [math]::Round($kv.Value / 1000, 1) }
}
$d.Startzeit = [ordered]@{ LetzteStarts = $boots; Bremser = $degraders }
$lastBootSec = $null
if ($boots.Count -gt 0) {
    $lastBootSec = $boots[0].Gesamt_s
    if ($lastBootSec -ge (Get-Threshold 'bootzeitWarnSekunden' 90)) {
        $deg = @($degraders | Select-Object -First 3 | ForEach-Object { "{0} (+{1}s)" -f $_.Name, $_.Verzoegerung_s }) -join ', '
        Add-Finding $f 'BOOT_SLOW' 'warnung' ("Letzter Start {0}s (bis Desktop {1}s). Bremser: {2}" -f $lastBootSec, $boots[0].BisDesktop_s, $deg)
    }
} elseif (-not $isAdmin) { $notes += 'Startzeiten (Diagnostics-Performance-Log) nur mit Administratorrechten.' }

# ---- services that matter on old hardware, visual settings
$tu = Get-TargetUser
$svc = [ordered]@{}
foreach ($name in @('SysMain', 'WSearch', 'DiagTrack')) {
    $s = @(Get-Cim Win32_Service -Filter "Name='$name'") | Select-Object -First 1
    if ($s) { $svc[$name] = [ordered]@{ Status = "$($s.State)"; Start = "$($s.StartMode)" } }
}
$d.Dienste = $svc
$d.Darstellung = [ordered]@{
    VisualFXSetting = (Get-RegValue ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects') 'VisualFXSetting')
    Transparenz     = (Get-RegValue ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') 'EnableTransparency')
    HintergrundAppsAus = (Get-RegValue ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications') 'GlobalUserDisabled')
}

# ---- browsers (tabs/extensions eat RAM on old machines)
$browsers = @()
foreach ($b in @('chrome', 'msedge', 'firefox', 'brave', 'opera')) {
    $g = @($procNow | Where-Object { $_.ProcessName -eq $b })
    if ($g.Count -gt 0) {
        $browsers += [ordered]@{ Name = $b; Prozesse = $g.Count; RamMB = [math]::Round((($g | Measure-Object WorkingSet64 -Sum).Sum) / 1MB, 0) }
    }
}
$d.Browser = $browsers
$browserRam = 0
foreach ($b in $browsers) { $browserRam += $b.RamMB }
if ($totalMB -and $browserRam -gt 0 -and ($browserRam / $totalMB) -ge 0.4) {
    Add-Finding $f 'BROWSER_RAM_HEAVY' 'hinweis' ("Browser belegen {0} MB von {1} MB RAM" -f $browserRam, $totalMB)
}

# ---- low-end tuning hint
$sysDisk = Get-SystemDiskInfo
$ramGB = $(if ($totalMB) { [math]::Round($totalMB / 1024, 1) } else { $null })
if ($sysDisk.MediaType -eq 'HDD' -or ($null -ne $ramGB -and $ramGB -lt 7.5)) {
    $vfx = $d.Darstellung.VisualFXSetting
    if ($null -eq $vfx -or [int]$vfx -lt 2) {
        Add-Finding $f 'LOWEND_TUNING' 'hinweis' ("Altgeraet ({0}, {1} GB RAM): visuelle Effekte/Hintergrund-Apps noch nicht reduziert" -f $sysDisk.MediaType, $ramGB)
    }
}

$k = [ordered]@{
    CpuProzent = $cpuAvg; RamBelegtProzent = $usedPct; RamFreiMB = $freeMB; DiskAktivProzent = $diskAvg
    Prozesse = $procNow.Count; Startzeit_s = $lastBootSec
}
New-ModuleResult -Module 'performance' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
