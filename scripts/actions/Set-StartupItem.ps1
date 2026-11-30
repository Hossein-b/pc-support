# Stufe 2: disables / enables one autostart entry. Fully reversible, nothing is deleted. ASCII only.
# Uses the same mechanism as Task Manager (StartupApproved), so the customer sees the state there too.
#
#   -Name      value name / file name / task name / service name exactly as shown by Get-Startup.ps1
#   -Location  HKLM_Run | HKLM_Run32 | HKCU_Run | UserFolder | CommonFolder | Task | Service
#   -Disable | -Enable
#   -TaskPath  only for -Location Task (default: search by name)
#
# Example:
#   ... -File scripts\actions\Set-StartupItem.ps1 -Name "Spotify" -Location HKCU_Run -Disable
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][ValidateSet('HKLM_Run', 'HKLM_Run32', 'HKCU_Run', 'UserFolder', 'CommonFolder', 'Task', 'Service')][string]$Location,
    [switch]$Disable,
    [switch]$Enable,
    [string]$TaskPath = '',
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Autostart'
if ($Disable -eq $Enable) { Write-Host 'Genau einen der Schalter -Disable oder -Enable angeben.'; exit 1 }
$verb = $(if ($Disable) { 'deaktivieren' } else { 'aktivieren' })
$aktion = "Autostart {0}: {1} [{2}]" -f $verb, $Name, $Location
$undoSwitch = $(if ($Disable) { '-Enable' } else { '-Disable' })
$undo = "scripts\actions\Set-StartupItem.ps1 -Name `"$Name`" -Location $Location $undoSwitch"

$tu = Get-TargetUser
$hive = $tu.HiveRoot
$needsAdmin = ($Location -in @('HKLM_Run', 'HKLM_Run32', 'CommonFolder', 'Task', 'Service')) -or (-not $tu.IsCurrentUser)
if ($needsAdmin -and -not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich $bereich -Stufe 2)) { exit 2 }

if (-not $PSCmdlet.ShouldProcess("$Name [$Location]", "Autostart $verb")) { Write-Host "Simulation: $aktion"; exit 0 }

try {
    switch ($Location) {
        'Task' {
            $tasks = @(Get-ScheduledTask -TaskName $Name -ErrorAction Stop)
            if ($TaskPath) {
                # accept the path with or without leading/trailing backslash ("\Vendor\" is awkward to quote)
                $tp = '\' + $TaskPath.Trim('\') + '\'
                if ($tp -eq '\\') { $tp = '\' }
                $tasks = @($tasks | Where-Object { $_.TaskPath -eq $tp })
            }
            if ($tasks.Count -ne 1) { throw ("Aufgabe nicht eindeutig gefunden ({0} Treffer); -TaskPath angeben." -f $tasks.Count) }
            if ($tasks[0].TaskPath -like '\Microsoft\*') { throw 'Microsoft-Systemaufgaben werden von diesem Skript nicht veraendert.' }
            if ($Disable) { [void](Disable-ScheduledTask -InputObject $tasks[0] -ErrorAction Stop) }
            else { [void](Enable-ScheduledTask -InputObject $tasks[0] -ErrorAction Stop) }
        }
        'Service' {
            $svc = @(Get-Cim Win32_Service -Filter ("Name='{0}'" -f ($Name -replace "'", ''))) | Select-Object -First 1
            if (-not $svc) { throw 'Dienst nicht gefunden.' }
            $company = Get-FileCompany (Get-ExePathFromCommand "$($svc.PathName)")
            if ("$company" -match 'Microsoft' -or "$($svc.PathName)" -match 'svchost\.exe') { throw 'Microsoft-/Systemdienste werden von diesem Skript nicht veraendert.' }
            $old = "$($svc.StartMode)"
            if ($Disable) { Set-Service -Name $Name -StartupType Manual -ErrorAction Stop }
            else { Set-Service -Name $Name -StartupType Automatic -ErrorAction Stop }
            $undo = "Set-Service -Name `"$Name`" -StartupType $(if ($old -eq 'Auto') { 'Automatic' } else { $old })"
        }
        default {
            $approvedLM = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
            $approvedCU = $hive + '\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
            $map = @{
                'HKLM_Run'     = @{ Source = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = ($approvedLM + '\Run'); Folder = $false }
                'HKLM_Run32'   = @{ Source = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = ($approvedLM + '\Run32'); Folder = $false }
                'HKCU_Run'     = @{ Source = ($hive + '\Software\Microsoft\Windows\CurrentVersion\Run'); Approved = ($approvedCU + '\Run'); Folder = $false }
                'UserFolder'   = @{ Source = (Join-Path $tu.ProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'); Approved = ($approvedCU + '\StartupFolder'); Folder = $true }
                'CommonFolder' = @{ Source = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'); Approved = ($approvedLM + '\StartupFolder'); Folder = $true }
            }
            $m = $map[$Location]
            if ($m.Folder) {
                if (-not (Test-Path -LiteralPath (Join-Path $m.Source $Name))) { throw "Datei '$Name' nicht im Autostart-Ordner gefunden." }
            } else {
                $key = Get-Item -LiteralPath $m.Source -ErrorAction Stop
                if (@($key.GetValueNames()) -notcontains $Name) { throw "Eintrag '$Name' nicht unter $($m.Source) gefunden." }
            }
            if (-not (Test-Path -LiteralPath $m.Approved)) { [void](New-Item -Path $m.Approved -Force -ErrorAction Stop) }
            $bytes = New-Object byte[] 12
            if ($Disable) {
                $bytes[0] = 3
                $ft = [System.BitConverter]::GetBytes((Get-Date).ToFileTime())
                [System.Array]::Copy($ft, 0, $bytes, 4, 8)
            } else { $bytes[0] = 2 }
            Set-ItemProperty -LiteralPath $m.Approved -Name $Name -Value $bytes -Type Binary -ErrorAction Stop
        }
    }
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details 'Wirkt ab der naechsten Anmeldung.' -Rueckgaengig $undo
    exit 0
} catch {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details "$($_.Exception.Message)"
    exit 1
}
