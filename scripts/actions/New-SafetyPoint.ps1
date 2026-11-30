# Stufe 1: creates a system restore point before any change is made. ASCII only.
#   -EnableIfDisabled  turns System Restore on for the system drive when it is off
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Description = '',
    [switch]$EnableIfDisabled,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$aktion = 'Wiederherstellungspunkt erstellen'
if (-not $Description) { $Description = 'PC-Support ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') }
if (-not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich 'Sicherung' -Stufe 1)) { exit 2 }

$drive = $env:SystemDrive + '\'
$srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$interval = Get-RegValue $srKey 'RPSessionInterval'
$enabled = ($null -ne $interval -and [int]$interval -ne 0)

if (-not $PSCmdlet.ShouldProcess($drive, $aktion)) {
    Write-Host ("Simulation: Systemwiederherstellung aktiv={0}; Wiederherstellungspunkt '{1}' wuerde erstellt." -f $enabled, $Description)
    exit 0
}

if (-not $enabled) {
    if (-not $EnableIfDisabled) {
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich 'Sicherung' -Stufe 1 `
            -Details 'Systemwiederherstellung ist ausgeschaltet. Mit -EnableIfDisabled aktivieren (braucht einige GB Platz) oder ohne Wiederherstellungspunkt nur Stufe-1-Aktionen ausfuehren.'
        exit 2
    }
    try {
        if (Get-Command Enable-ComputerRestore -ErrorAction SilentlyContinue) { Enable-ComputerRestore -Drive $drive -ErrorAction Stop }
        else { [void](Invoke-CimMethod -Namespace 'root/default' -ClassName SystemRestore -MethodName Enable -Arguments @{ Drive = $drive } -ErrorAction Stop) }
        Add-ActionLog -SessionDir $session -Aktion 'Systemwiederherstellung aktivieren' -Status durchgefuehrt -Bereich 'Sicherung' -Stufe 1 `
            -Details ("Aktiviert fuer {0}" -f $drive) -Rueckgaengig ("Disable-ComputerRestore -Drive {0}" -f $drive)
    } catch {
        Add-ActionLog -SessionDir $session -Aktion 'Systemwiederherstellung aktivieren' -Status fehlgeschlagen -Bereich 'Sicherung' -Stufe 1 -Details "$($_.Exception.Message)"
        exit 1
    }
}

# Windows allows only one restore point per 24 hours unless this value is 0.
$freqOld = Get-RegValue $srKey 'SystemRestorePointCreationFrequency'
try { Set-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -ErrorAction Stop } catch { }
$ok = $false; $msg = ''
try {
    if (Get-Command Checkpoint-Computer -ErrorAction SilentlyContinue) {
        Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        $ok = $true
    } else {
        $r = Invoke-CimMethod -Namespace 'root/default' -ClassName SystemRestore -MethodName CreateRestorePoint `
            -Arguments @{ Description = $Description; RestorePointType = [uint32]12; EventType = [uint32]100 } -ErrorAction Stop
        $ok = ([int]$r.ReturnValue -eq 0)
        $msg = "ReturnValue=$($r.ReturnValue)"
    }
} catch { $msg = "$($_.Exception.Message)" }
finally {
    try {
        if ($null -eq $freqOld) { Remove-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -ErrorAction Stop }
        else { Set-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value $freqOld -Type DWord -ErrorAction Stop }
    } catch { }
}

if ($ok) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich 'Sicherung' -Stufe 1 -Details $Description `
        -Rueckgaengig 'rstrui.exe (Systemwiederherstellung) und diesen Punkt waehlen'
    exit 0
}
Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich 'Sicherung' -Stufe 1 -Details $msg
exit 1
