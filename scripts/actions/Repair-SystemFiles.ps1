# Stufe 2: repairs Windows system files. Takes 15-60 minutes on old machines: run in the background. ASCII only.
#   -Mode Check    DISM /ScanHealth only (no changes)
#   -Mode Repair   DISM /RestoreHealth, then sfc /scannow   (default)
#   -Mode Sfc      sfc /scannow only (when DISM has no internet / source)
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Check', 'Repair', 'Sfc')][string]$Mode = 'Repair',
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Systemzustand'
$aktion = "Systemdateien pruefen/reparieren ($Mode)"
if (-not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich $bereich -Stufe 2)) { exit 2 }
if (-not $PSCmdlet.ShouldProcess('Windows-Systemdateien', $aktion)) { Write-Host "Simulation: $aktion"; exit 0 }

$exit = 0
$logDir = Join-Path $session 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { [void](New-Item -ItemType Directory -Path $logDir -Force) }

if ($Mode -eq 'Check' -or $Mode -eq 'Repair') {
    $arg = $(if ($Mode -eq 'Check') { '/Online /Cleanup-Image /ScanHealth /English' } else { '/Online /Cleanup-Image /RestoreHealth /English' })
    Write-Host "dism.exe $arg (dauert) ..."
    $r = Invoke-Exe 'dism.exe' $arg 5400
    Write-TextFile -Path (Join-Path $logDir 'dism.txt') -Text "$($r.StdOut)`n$($r.StdErr)"
    $tail = Get-TextTail "$($r.StdOut)" 4
    $ok = (-not $r.TimedOut -and [int]$r.ExitCode -eq 0)
    if (-not $ok) { $exit = 1 }
    Add-ActionLog -SessionDir $session -Aktion ("DISM {0}" -f $(if ($Mode -eq 'Check') { 'ScanHealth' } else { 'RestoreHealth' })) -Status $(if ($ok) { 'durchgefuehrt' } else { 'fehlgeschlagen' }) `
        -Bereich $bereich -Stufe 2 -Details ("ExitCode {0}, Timeout {1}. {2}" -f $r.ExitCode, $r.TimedOut, $tail)
}

if ($Mode -eq 'Repair' -or $Mode -eq 'Sfc') {
    Write-Host 'sfc /scannow (dauert) ...'
    # sfc writes UTF-16 to redirected output
    $r = Invoke-Exe 'sfc.exe' '/scannow' 5400 ([System.Text.Encoding]::Unicode)
    Write-TextFile -Path (Join-Path $logDir 'sfc.txt') -Text "$($r.StdOut)"
    # exit code 0 = no violations or all repaired; other codes = could not repair everything. Text is localized.
    $ok = (-not $r.TimedOut -and [int]$r.ExitCode -eq 0)
    if (-not $ok) { $exit = 1 }
    Add-ActionLog -SessionDir $session -Aktion 'SFC /scannow' -Status $(if ($ok) { 'durchgefuehrt' } else { 'fehlgeschlagen' }) -Bereich $bereich -Stufe 2 `
        -Details ("ExitCode {0}, Timeout {1}. Volltext: logs\sfc.txt, Details in C:\Windows\Logs\CBS\CBS.log" -f $r.ExitCode, $r.TimedOut)
}
exit $exit
