# Stufe 2: performance settings, mainly for older / weak machines. Every tweak is reversible. ASCII only.
#
#   -List                         show all tweaks
#   -Id <id>[,<id>]               apply single tweaks
#   -Profil Altgeraet | Standard  apply a predefined set
#   -Undo -Id <id>[,<id>]         restore the values saved in <session>\tweaks-undo.json
#   -WhatIf                       show only
#
# User settings (HKCU) are written into the registry hive of the logged-on user, even from an elevated shell.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string[]]$Id = @(),
    [ValidateSet('', 'Altgeraet', 'Standard')][string]$Profil = '',
    [switch]$Undo,
    [switch]$List,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$bereich = 'Leistung'
$cdm = 'Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$adv = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'

function New-Reg { param($Hive, $Path, $Name, $Type, $Value) return @{ Kind = 'reg'; Hive = $Hive; Path = $Path; Name = $Name; Type = $Type; Value = $Value } }

$catalog = [ordered]@{
    'visuals-performance' = @{ Info = 'Animationen und Schatten aus, Schriftglaettung und Miniaturansichten bleiben (wirkt nach Ab-/Anmeldung)'; Admin = $false; Items = @(
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 'DWord' 3),
            (New-Reg 'HKCU' 'Control Panel\Desktop' 'UserPreferencesMask' 'Binary' ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00))),
            (New-Reg 'HKCU' 'Control Panel\Desktop\WindowMetrics' 'MinAnimate' 'String' '0'),
            (New-Reg 'HKCU' 'Control Panel\Desktop' 'DragFullWindows' 'String' '0'),
            (New-Reg 'HKCU' 'Control Panel\Desktop' 'FontSmoothing' 'String' '2'),
            (New-Reg 'HKCU' $adv 'TaskbarAnimations' 'DWord' 0),
            (New-Reg 'HKCU' $adv 'ListviewAlphaSelect' 'DWord' 0),
            (New-Reg 'HKCU' $adv 'ListviewShadow' 'DWord' 0),
            (New-Reg 'HKCU' $adv 'IconsOnly' 'DWord' 0),
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\DWM' 'EnableAeroPeek' 'DWord' 0)) }
    'transparency-off'    = @{ Info = 'Transparenzeffekte aus'; Admin = $false; Items = @(
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 'DWord' 0)) }
    'background-apps-off' = @{ Info = 'Hintergrundausfuehrung von Store-Apps aus (Windows 10)'; Admin = $false; Items = @(
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 'DWord' 1),
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 'DWord' 0)) }
    'gamedvr-off'         = @{ Info = 'Spieleaufzeichnung im Hintergrund (Game DVR) aus'; Admin = $false; Items = @(
            (New-Reg 'HKCU' 'System\GameConfigStore' 'GameDVR_Enabled' 'DWord' 0),
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 'DWord' 0)) }
    'tips-ads-off'        = @{ Info = 'Automatisch installierte Werbe-Apps, Tipps und Vorschlaege aus'; Admin = $false; Items = @(
            (New-Reg 'HKCU' $cdm 'SilentInstalledAppsEnabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'SystemPaneSuggestionsEnabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'SoftLandingEnabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'PreInstalledAppsEnabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'OemPreInstalledAppsEnabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'SubscribedContent-338388Enabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'SubscribedContent-338389Enabled' 'DWord' 0),
            (New-Reg 'HKCU' $cdm 'SubscribedContent-310093Enabled' 'DWord' 0)) }
    'storage-sense-on'    = @{ Info = 'Speicheroptimierung an: temporaere Dateien werden monatlich automatisch entfernt'; Admin = $false; Items = @(
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01' 'DWord' 1),
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '04' 'DWord' 1),
            (New-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '2048' 'DWord' 30)) }
    'faststartup-off'     = @{ Info = 'Schnellstart aus: Herunterfahren ist wieder ein echter Neustart (hilft bei Update- und Treiberproblemen)'; Admin = $true; Items = @(
            (New-Reg 'HKLM' 'SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 'DWord' 0)) }
    'edge-background-off' = @{ Info = 'Edge: Startup-Boost und Hintergrundbetrieb aus (Richtlinie; Edge zeigt "von Organisation verwaltet")'; Admin = $true; Items = @(
            (New-Reg 'HKLM' 'SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 'DWord' 0),
            (New-Reg 'HKLM' 'SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 'DWord' 0)) }
    'powerplan-balanced'  = @{ Info = 'Energiesparplan "Ausbalanciert" aktivieren'; Admin = $true; Items = @(@{ Kind = 'powerplan'; Guid = '381b4222-f694-41f0-9685-ff5bb260df2e' }) }
    'powerplan-high'      = @{ Info = 'Energiesparplan "Hoechstleistung" (nur Desktop-PCs am Netz)'; Admin = $true; Items = @(@{ Kind = 'powerplan'; Guid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }) }
    'cpu-max-100'         = @{ Info = 'Maximalen Leistungszustand des Prozessors auf 100 % (Netz und Akku)'; Admin = $true; Items = @(@{ Kind = 'cpumax'; Value = 100 }) }
    'pagefile-auto'       = @{ Info = 'Auslagerungsdatei automatisch verwalten (Neustart)'; Admin = $true; Items = @(@{ Kind = 'pagefile' }) }
    'hibernate-off'       = @{ Info = 'Ruhezustand aus: gibt hiberfil.sys frei, schaltet auch den Schnellstart ab (nur Desktop-PCs)'; Admin = $true; Items = @(@{ Kind = 'hibernate' }) }
    'search-index-off'    = @{ Info = 'Windows-Suchindex aus (nur sehr schwache HDD-Geraete; Suche in Outlook/Startmenue wird langsamer)'; Admin = $true; Items = @(@{ Kind = 'service'; Name = 'WSearch' }) }
    'sysmain-off'         = @{ Info = 'SysMain/Superfetch aus (nur bei dauerhaft 100 % Datentraegerlast durch SysMain)'; Admin = $true; Items = @(@{ Kind = 'service'; Name = 'SysMain' }) }
    'compat-appraiser-off' = @{ Info = 'Geplante Aufgabe "Microsoft Compatibility Appraiser" aus (CompatTelRunner-Last auf Altgeraeten)'; Admin = $true; Items = @(@{ Kind = 'task'; Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' }) }
}
$profiles = @{
    'Altgeraet' = @('visuals-performance', 'transparency-off', 'background-apps-off', 'gamedvr-off', 'tips-ads-off', 'storage-sense-on')
    'Standard'  = @('gamedvr-off', 'tips-ads-off', 'storage-sense-on')
}

if ($List) {
    foreach ($k in $catalog.Keys) { Write-Host ("{0,-22} {1}{2}" -f $k, $catalog[$k].Info, $(if ($catalog[$k].Admin) { ' [Admin]' } else { '' })) }
    Write-Host ''
    foreach ($p in $profiles.Keys) { Write-Host ("Profil {0}: {1}" -f $p, ($profiles[$p] -join ', ')) }
    exit 0
}

$ids = @()
if ($Profil) { $ids += $profiles[$Profil] }
foreach ($i in $Id) { foreach ($part in ("$i" -split ',')) { if ($part.Trim()) { $ids += $part.Trim().ToLower() } } }
$ids = @($ids | Select-Object -Unique)
if ($ids.Count -eq 0) { Write-Host 'Nichts gewaehlt: -List, -Id oder -Profil angeben.'; exit 1 }
foreach ($i in $ids) { if (-not $catalog.Contains($i)) { Write-Host "Unbekannter Tweak: $i (siehe -List)"; exit 1 } }

$session = Get-SessionDir -SessionDir $SessionDir
$tu = Get-TargetUser
$isAdmin = Test-IsAdmin
$undoPath = Join-Path $session 'tweaks-undo.json'
$undoData = [ordered]@{}
$old = Read-JsonFile $undoPath
if ($old) { foreach ($p in $old.PSObject.Properties) { $undoData[$p.Name] = $p.Value } }

function Get-RegRoot { param($Hive) if ($Hive -eq 'HKLM') { return 'HKLM:' } return $tu.HiveRoot }

function Get-CpuMax {
    $q = Invoke-Exe 'powercfg.exe' '/query SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX' 20
    $hex = @([regex]::Matches("$($q.StdOut)", '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value, 16) })
    if ($hex.Count -ge 2) { return @($hex[$hex.Count - 2], $hex[$hex.Count - 1]) }
    return @(100, 100)
}
function Set-CpuMax {
    param([int]$Ac, [int]$Dc)
    [void](Invoke-Exe 'powercfg.exe' ("/setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX {0}" -f $Ac) 20)
    [void](Invoke-Exe 'powercfg.exe' ("/setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX {0}" -f $Dc) 20)
    [void](Invoke-Exe 'powercfg.exe' '/setactive SCHEME_CURRENT' 20)
}
function Get-ActivePlanGuid {
    $plan = @(Get-Cim Win32_PowerPlan 'root\cimv2\power' -Filter 'IsActive=TRUE') | Select-Object -First 1
    if ($plan) { $m = [regex]::Match("$($plan.InstanceID)", '\{([0-9a-fA-F-]{36})\}'); if ($m.Success) { return $m.Groups[1].Value } }
    return $null
}

function Set-TweakItem {
    # Applies one item and returns the undo record.
    param($Item)
    switch ($Item.Kind) {
        'reg' {
            $path = (Get-RegRoot $Item.Hive) + '\' + $Item.Path
            $existed = $false; $oldValue = $null; $oldKind = $null
            $key = Invoke-Safe { Get-Item -LiteralPath $path -ErrorAction Stop }
            if ($key -and (@($key.GetValueNames()) -contains $Item.Name)) {
                $existed = $true; $oldValue = $key.GetValue($Item.Name, $null, 'DoNotExpandEnvironmentNames'); $oldKind = "$($key.GetValueKind($Item.Name))"
            }
            if (-not $key) { [void](New-Item -Path $path -Force -ErrorAction Stop) }
            Set-ItemProperty -LiteralPath $path -Name $Item.Name -Value $Item.Value -Type $Item.Type -ErrorAction Stop
            return @{ Kind = 'reg'; Hive = $Item.Hive; Path = $Item.Path; Name = $Item.Name; Existed = $existed; OldValue = $oldValue; OldKind = $oldKind }
        }
        'powerplan' {
            $prev = Get-ActivePlanGuid
            $r = Invoke-Exe 'powercfg.exe' ("/setactive {0}" -f $Item.Guid) 20
            if ([int]$r.ExitCode -ne 0) { throw ("powercfg /setactive ExitCode {0} (Plan auf diesem Geraet evtl. nicht vorhanden)" -f $r.ExitCode) }
            return @{ Kind = 'powerplan'; Guid = $prev }
        }
        'cpumax' {
            $prev = Get-CpuMax
            Set-CpuMax -Ac $Item.Value -Dc $Item.Value
            return @{ Kind = 'cpumax'; Ac = $prev[0]; Dc = $prev[1] }
        }
        'pagefile' {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $prev = [bool]$cs.AutomaticManagedPagefile
            Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
            return @{ Kind = 'pagefile'; Auto = $prev; Hinweis = 'Manuelle Groessen werden nicht automatisch wiederhergestellt.' }
        }
        'hibernate' {
            $enabled = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled' 1
            $r = Invoke-Exe 'powercfg.exe' '/hibernate off' 30
            if ([int]$r.ExitCode -ne 0) { throw ("powercfg /hibernate off ExitCode {0}" -f $r.ExitCode) }
            return @{ Kind = 'hibernate'; Enabled = [int]$enabled }
        }
        'service' {
            $svc = Get-CimInstance -ClassName Win32_Service -Filter ("Name='{0}'" -f $Item.Name) -ErrorAction Stop
            if (-not $svc) { throw "Dienst $($Item.Name) nicht vorhanden." }
            $prev = "$($svc.StartMode)"
            Set-Service -Name $Item.Name -StartupType Disabled -ErrorAction Stop
            try { Stop-Service -Name $Item.Name -Force -ErrorAction Stop } catch { }
            return @{ Kind = 'service'; Name = $Item.Name; StartMode = $prev }
        }
        'task' {
            $t = Get-ScheduledTask -TaskPath $Item.Path -TaskName $Item.Name -ErrorAction Stop
            $prev = "$($t.State)"
            [void](Disable-ScheduledTask -InputObject $t -ErrorAction Stop)
            return @{ Kind = 'task'; Path = $Item.Path; Name = $Item.Name; State = $prev }
        }
    }
}

function Restore-TweakItem {
    param($Rec)
    switch ("$($Rec.Kind)") {
        'reg' {
            $path = (Get-RegRoot $Rec.Hive) + '\' + $Rec.Path
            if ($Rec.Existed) {
                $type = "$($Rec.OldKind)"
                $value = $Rec.OldValue
                if ($type -eq 'Binary') { $value = [byte[]]@($value | ForEach-Object { [byte]$_ }) }
                Set-ItemProperty -LiteralPath $path -Name $Rec.Name -Value $value -Type $type -ErrorAction Stop
            } else {
                Remove-ItemProperty -LiteralPath $path -Name $Rec.Name -ErrorAction SilentlyContinue
            }
        }
        'powerplan' { if ($Rec.Guid) { [void](Invoke-Exe 'powercfg.exe' ("/setactive {0}" -f $Rec.Guid) 20) } }
        'cpumax' { Set-CpuMax -Ac ([int]$Rec.Ac) -Dc ([int]$Rec.Dc) }
        'pagefile' {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = [bool]$Rec.Auto } -ErrorAction Stop
        }
        'hibernate' { if ([int]$Rec.Enabled -ne 0) { [void](Invoke-Exe 'powercfg.exe' '/hibernate on' 30) } }
        'service' {
            $mode = switch ("$($Rec.StartMode)") { 'Auto' { 'Automatic' } 'Disabled' { 'Disabled' } default { 'Manual' } }
            Set-Service -Name $Rec.Name -StartupType $mode -ErrorAction Stop
        }
        'task' { if ("$($Rec.State)" -ne 'Disabled') { [void](Enable-ScheduledTask -TaskPath $Rec.Path -TaskName $Rec.Name -ErrorAction Stop) } }
    }
}

$exit = 0
foreach ($i in $ids) {
    $tw = $catalog[$i]
    $aktion = $(if ($Undo) { "Tweak zuruecknehmen: $i" } else { "Tweak: $i" })
    $needsAdmin = $tw.Admin -or (-not $tu.IsCurrentUser)
    if (-not $PSCmdlet.ShouldProcess($i, $aktion)) { Write-Host ("[SIMULATION] {0} - {1}" -f $aktion, $tw.Info); continue }
    if ($needsAdmin -and -not $isAdmin) {
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe 2 -Details 'Keine Administratorrechte.'
        $exit = 2; continue
    }
    try {
        if ($Undo) {
            if (-not $undoData.Contains($i)) { throw 'Keine gespeicherten Ausgangswerte in tweaks-undo.json dieser Sitzung.' }
            foreach ($rec in @($undoData[$i])) { Restore-TweakItem $rec }
            $undoData.Remove($i)
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details 'Ausgangswerte wiederhergestellt.'
        } else {
            $records = @()
            try { foreach ($item in @($tw.Items)) { $records += (Set-TweakItem $item) } }
            finally {
                # keep the ORIGINAL values when applied twice; save even if a later item failed
                if ($records.Count -gt 0 -and -not $undoData.Contains($i)) { $undoData[$i] = $records; Write-JsonFile -Path $undoPath -Object $undoData }
            }
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details $tw.Info `
                -Rueckgaengig ("scripts\actions\Set-PerformanceTweak.ps1 -Undo -Id {0}" -f $i)
        }
        Write-JsonFile -Path $undoPath -Object $undoData
    } catch {
        $exit = 1
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details "$($_.Exception.Message)"
    }
}
exit $exit
