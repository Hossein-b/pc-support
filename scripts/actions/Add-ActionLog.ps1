# Writes a manual entry into the action log of the session (aktionen.jsonl). ASCII only.
# Use it for everything that was NOT done through one of the action scripts:
#   - manual steps (settings changed by hand, hardware cleaned, customer instructed)
#   - blocked actions (customer declined, no admin rights, policy, missing password, no time)
#
# Example:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\actions\Add-ActionLog.ps1 `
#       -Aktion "Deinstallation McAfee LiveSafe" -Status blockiert -Bereich Programme -Stufe 2 `
#       -Details "Kunde moechte das Abo bis Maerz behalten"
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Aktion,
    [Parameter(Mandatory = $true)][ValidateSet('durchgefuehrt', 'blockiert', 'uebersprungen', 'fehlgeschlagen')][string]$Status,
    [string]$Details = '',
    [string]$Bereich = '',
    [int]$Stufe = 0,
    [string]$Rueckgaengig = '',
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
Add-ActionLog -SessionDir $session -Aktion $Aktion -Status $Status -Details $Details -Bereich $Bereich -Stufe $Stufe -Rueckgaengig $Rueckgaengig
