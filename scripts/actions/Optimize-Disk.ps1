# Stufe 2: optimizes a volume according to its media type. ASCII only.
#   SSD -> TRIM (seconds to minutes)          HDD -> analysis; defragmentation only with -AllowDefrag (can take hours)
#   -EnableTrim   switches TRIM on when it is disabled (fsutil behavior set DisableDeleteNotify 0)
# Refuses to defragment when the disk reports problems: back up first.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$DriveLetter = '',
    [switch]$AllowDefrag,
    [switch]$EnableTrim,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Datentraeger'
if (-not $DriveLetter) { $DriveLetter = "$($env:SystemDrive)" }
$DriveLetter = $DriveLetter.TrimEnd(':', '\').ToUpper()
if ($DriveLetter -notmatch '^[A-Z]$') { Write-Host '-DriveLetter muss ein einzelner Buchstabe sein.'; exit 1 }
$aktion = "Laufwerk optimieren: ${DriveLetter}:"
if (-not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich $bereich -Stufe 2)) { exit 2 }

# ---- media type and health of the disk behind this volume
$media = 'Unbekannt'; $health = ''; $model = ''
$part = Invoke-Safe { Get-Partition -DriveLetter $DriveLetter -ErrorAction Stop | Select-Object -First 1 }
if ($part) {
    $pd = Invoke-Safe { Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$($part.DiskNumber)" } | Select-Object -First 1 }
    if ($pd) {
        $model = "$($pd.FriendlyName)"; $health = "$($pd.HealthStatus)"
        if ("$($pd.MediaType)" -match 'SSD|^4$' -or "$($pd.BusType)" -match 'NVMe|^17$') { $media = 'SSD' }
        elseif ("$($pd.MediaType)" -match 'HDD|^3$') { $media = 'HDD' }
    }
}
Write-Host ("Laufwerk {0}: {1} ({2}), Zustand {3}" -f $DriveLetter, $media, $model, $health)

if (-not $PSCmdlet.ShouldProcess("${DriveLetter}:", "Optimieren ($media)")) { Write-Host "Simulation: $aktion als $media"; exit 0 }

try {
    if ($EnableTrim) {
        $r = Invoke-Exe 'fsutil.exe' 'behavior set DisableDeleteNotify 0' 20
        Add-ActionLog -SessionDir $session -Aktion 'TRIM aktivieren' -Status $(if ([int]$r.ExitCode -eq 0) { 'durchgefuehrt' } else { 'fehlgeschlagen' }) -Bereich $bereich -Stufe 2 `
            -Details ("fsutil ExitCode {0}" -f $r.ExitCode) -Rueckgaengig 'fsutil behavior set DisableDeleteNotify 1'
    }
    if ($media -eq 'SSD') {
        Optimize-Volume -DriveLetter $DriveLetter -ReTrim -ErrorAction Stop
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details ("SSD {0}: TRIM ausgefuehrt." -f $model)
        exit 0
    }
    if ($media -eq 'HDD') {
        if ($health -and $health -notmatch '^(Healthy|0)$') {
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe 2 -Details ("Festplatte meldet Zustand '{0}': keine Defragmentierung, zuerst Daten sichern." -f $health)
            exit 2
        }
        $an = Invoke-Exe 'defrag.exe' ("{0}: /A" -f $DriveLetter) 900
        $analysis = Get-TextTail ("$($an.StdOut)" -replace '[^\x20-\x7E\r\n]', '?') 8
        if (-not $AllowDefrag) {
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status uebersprungen -Bereich $bereich -Stufe 2 `
                -Details ("HDD nur analysiert (Defragmentierung kann Stunden dauern, mit -AllowDefrag starten). Analyse: {0}" -f $analysis)
            exit 0
        }
        $started = Get-Date
        Optimize-Volume -DriveLetter $DriveLetter -Defrag -ErrorAction Stop
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 `
            -Details ("HDD {0} defragmentiert in {1} Minuten." -f $model, [math]::Round(((Get-Date) - $started).TotalMinutes, 0))
        exit 0
    }
    # unknown media type (RAID controller, VM, USB): let Windows decide, it knows the right method
    Optimize-Volume -DriveLetter $DriveLetter -ErrorAction Stop
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details 'Medientyp unbekannt: Standardoptimierung von Windows ausgefuehrt.'
    exit 0
} catch {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details "$($_.Exception.Message)"
    exit 1
}
