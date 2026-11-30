# Virus check with Microsoft Defender. ASCII only.
#   -Type Quick    Stufe 1, typically 2-15 minutes (runs in the foreground)
#   -Type Full     Stufe 2, can take hours on HDDs: started in the background, result via Get-Security.ps1
#   -Type Offline  Stufe 2, REBOOTS the PC into Defender Offline (about 15 minutes) - only with consent
#   -UpdateSignatures  load current signatures first (recommended)
#   -Type None -UpdateSignatures   only update the signatures
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Quick', 'Full', 'Offline', 'None')][string]$Type = 'Quick',
    [switch]$UpdateSignatures,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Sicherheit'
$stufe = $(if ($Type -eq 'Quick' -or $Type -eq 'None') { 1 } else { 2 })
$aktion = "Defender-Scan ($Type)"

$mp = Invoke-Safe { Get-MpComputerStatus -ErrorAction Stop }
if (-not $mp -or -not $mp.AntivirusEnabled) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe $stufe `
        -Details 'Microsoft Defender ist nicht aktiv (Drittanbieter-Virenscanner oder deaktiviert). Scan dort starten oder Defender aktivieren.'
    exit 2
}
if (-not $PSCmdlet.ShouldProcess('Microsoft Defender', $aktion)) { Write-Host "Simulation: $aktion, Signaturen aktualisieren=$UpdateSignatures"; exit 0 }

if ($UpdateSignatures) {
    try {
        Update-MpSignature -ErrorAction Stop
        $mp2 = Invoke-Safe { Get-MpComputerStatus -ErrorAction Stop }
        Add-ActionLog -SessionDir $session -Aktion 'Defender-Signaturen aktualisieren' -Status durchgefuehrt -Bereich $bereich -Stufe 1 -Details ("Version {0}" -f $mp2.AntivirusSignatureVersion)
    } catch {
        Add-ActionLog -SessionDir $session -Aktion 'Defender-Signaturen aktualisieren' -Status fehlgeschlagen -Bereich $bereich -Stufe 1 -Details "$($_.Exception.Message)"
    }
}
if ($Type -eq 'None') { exit 0 }

$started = Get-Date
try {
    switch ($Type) {
        'Quick' {
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
        }
        'Full' {
            $exe = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
            if (-not (Test-Path -LiteralPath $exe)) { throw 'MpCmdRun.exe nicht gefunden.' }
            Start-Process -FilePath $exe -ArgumentList '-Scan -ScanType 2' -WindowStyle Hidden
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 `
                -Details 'Vollstaendiger Scan im Hintergrund gestartet. Ergebnis spaeter mit Invoke-Diagnose.ps1 -Module security pruefen (LetzterVollscan, Funde90Tage).'
            exit 0
        }
        'Offline' {
            Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details 'Defender Offline angefordert: der PC startet jetzt neu.'
            Start-MpWDOScan -ErrorAction Stop
            exit 0
        }
    }
} catch {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe $stufe -Details "$($_.Exception.Message)"
    exit 1
}

# ---- result of the quick scan
$minutes = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
$names = @{}
foreach ($t in @(Invoke-Safe { Get-MpThreat -ErrorAction Stop } @())) { $names["$($t.ThreatID)"] = "$($t.ThreatName)" }
$found = @()
foreach ($det in @(Invoke-Safe { Get-MpThreatDetection -ErrorAction Stop } @())) {
    if ($det.InitialDetectionTime -and $det.InitialDetectionTime -ge $started.AddMinutes(-1)) {
        $found += [ordered]@{ Name = $names["$($det.ThreatID)"]; Bereinigt = $det.ActionSuccess; Ressourcen = @($det.Resources | Select-Object -First 3 | ForEach-Object { "$_" }) }
    }
}
if ($found.Count -eq 0) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 1 -Details ("Keine Funde. Dauer {0} Minuten." -f $minutes)
} else {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 1 `
        -Details ("{0} FUNDE in {1} Minuten: {2}. Vollstaendigen Scan und ggf. Defender Offline einplanen." -f $found.Count, $minutes, (@($found | ForEach-Object { $_.Name }) -join ', ')) -Daten $found
}
ConvertTo-Json -InputObject $found -Depth 4
exit 0
