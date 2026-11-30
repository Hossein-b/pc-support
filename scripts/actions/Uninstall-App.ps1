# Stufe 2: uninstalls ONE program silently - only after the customer agreed to exactly this program. ASCII only.
#
#   -Name   exact display name as listed by Get-Apps.ps1 (Programme[].Name)
#   -Appx   instead: full package name of a store app (StoreApps[].Paket)
#   -Force  needed for drivers, runtimes and other protected names
#
# Order of methods: QuietUninstallString -> msiexec /x /qn -> winget. If none works silently the action is
# logged as 'blockiert' together with the interactive uninstall command.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Name = '',
    [string]$Appx = '',
    [switch]$Force,
    [int]$TimeoutMin = 20,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Programme'
if (-not $Name -and -not $Appx) { Write-Host 'Parameter -Name oder -Appx angeben.'; exit 1 }

# ---- store app
if ($Appx) {
    $aktion = "Store-App entfernen: $Appx"
    if (-not $PSCmdlet.ShouldProcess($Appx, 'Remove-AppxPackage')) { Write-Host "Simulation: $aktion"; exit 0 }
    try {
        Remove-AppxPackage -Package $Appx -ErrorAction Stop
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Rueckgaengig 'Neuinstallation ueber den Microsoft Store'
        exit 0
    } catch {
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details "$($_.Exception.Message)"
        exit 1
    }
}

$aktion = "Deinstallation: $Name"
$protected = 'Microsoft Visual C\+\+|\.NET|Microsoft Edge|WebView2|Windows (Driver|SDK|App Runtime)|Intel.*(Chipset|Management Engine|Graphics|Rapid|Serial IO|Wireless|Bluetooth)|Realtek|NVIDIA (Graphics|PhysX|Grafik)|AMD (Chipset|Software|Radeon)|Synaptics|ELAN|Microsoft Update Health|Windows PC Health'
if ("$Name" -match $protected -and -not $Force) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe 2 -Details 'Geschuetzter Name (Treiber/Laufzeit/Systemkomponente). Nur mit -Force nach bewusster Entscheidung.'
    exit 2
}

$tu = Get-TargetUser
$roots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Uninstall')
)
$hits = @()
foreach ($root in $roots) {
    foreach ($key in @(Invoke-Safe { Get-ChildItem -LiteralPath $root -ErrorAction Stop } @())) {
        $p = Invoke-Safe { Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop }
        if ($p -and "$($p.DisplayName)" -eq $Name) { $hits += [pscustomobject]@{ KeyPath = $key.PSPath; Id = (Split-Path -Leaf $key.Name); Props = $p } }
    }
}
if ($hits.Count -eq 0) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details 'Programm mit genau diesem Anzeigenamen nicht gefunden.'
    exit 1
}
$hit = $hits[0]
$p = $hit.Props
$perUser = ($hit.KeyPath -notmatch 'HKEY_LOCAL_MACHINE')
if (-not $perUser -and -not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich $bereich -Stufe 2)) { exit 2 }

# ---- choose the method
$method = $null; $file = $null; $arguments = $null
$quiet = "$($p.QuietUninstallString)".Trim()
$normal = "$($p.UninstallString)".Trim()
$guid = $null
if ($hit.Id -match '^\{[0-9A-Fa-f-]{36}\}$') { $guid = $hit.Id }
elseif ($normal -match '(\{[0-9A-Fa-f-]{36}\})') { $guid = $Matches[1] }
$winget = Invoke-Safe { (Get-Command winget.exe -ErrorAction Stop).Source }

if ($quiet) { $method = 'QuietUninstallString'; $file = $env:ComSpec; $arguments = '/d /s /c "' + $quiet + '"' }
elseif ($guid -and ($p.WindowsInstaller -eq 1 -or $normal -match 'msiexec')) { $method = 'msiexec'; $file = 'msiexec.exe'; $arguments = "/x $guid /qn /norestart" }
elseif ($winget) { $method = 'winget'; $file = $winget; $arguments = 'uninstall --name "' + ($Name -replace '"', '') + '" --exact --silent --accept-source-agreements --disable-interactivity' }

if (-not $method) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe 2 `
        -Details ("Kein stiller Deinstallationsweg. Interaktiv ausfuehren (Einstellungen > Apps oder): {0}" -f $normal)
    exit 2
}

if (-not $PSCmdlet.ShouldProcess($Name, "Deinstallieren via $method")) { Write-Host ("Simulation: {0} via {1}: {2} {3}" -f $aktion, $method, $file, $arguments); exit 0 }

$size = $(if ($p.EstimatedSize) { [math]::Round([double]$p.EstimatedSize / 1024, 0) } else { $null })
$r = Invoke-Exe $file $arguments ($TimeoutMin * 60)
# some uninstallers re-launch themselves from %TEMP% and return at once: wait for the entry to disappear
$deadline = (Get-Date).AddSeconds(90)
do {
    Start-Sleep -Seconds 3
    $stillThere = Invoke-Safe { Test-Path -LiteralPath $hit.KeyPath } $false
} while ($stillThere -and -not $r.TimedOut -and [int]$r.ExitCode -eq 0 -and (Get-Date) -lt $deadline)
$code = $r.ExitCode
$details = "Methode {0}, ExitCode {1}, Version {2}, ca. {3} MB" -f $method, $code, $p.DisplayVersion, $size
if ($r.TimedOut) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 -Details ("Zeitueberschreitung nach {0} Minuten (wartet evtl. auf eine Eingabe). {1}" -f $TimeoutMin, $details)
    exit 1
}
if (-not $stillThere) {
    if ($code -eq 3010) { $details += ' - Neustart erforderlich' }
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe 2 -Details $details -Rueckgaengig 'Neuinstallation (Wiederherstellungspunkt vorhanden)'
    exit 0
}
Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe 2 `
    -Details ("Eintrag ist noch vorhanden. {0}. Ausgabe: {1}" -f $details, (Get-TextTail ("$($r.StdOut)`n$($r.StdErr)") 4))
exit 1
