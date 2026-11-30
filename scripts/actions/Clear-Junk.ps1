# Removes junk by category. ASCII only.
#   -Kategorie standard            all Stufe-1 categories (temp, error reports, old dumps, old CBS logs, delivery optimization)
#   -Kategorie <id>[,<id>]         single categories, see scripts\lib\Junk.ps1 / Get-Storage output:
#                                  user_temp win_temp wer dumps win_logs delivery_opt        (Stufe 1)
#                                  wu_download browser_cache recycle_bin component_store windows_old   (Stufe 2: ask first)
#   -WhatIf                        only shows what would be removed
# Never touches documents, downloads, cookies, passwords or browser history. Junctions are never followed.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string[]]$Kategorie = @('standard'),
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Junk.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'Speicherplatz'
$all = @(Get-JunkCategories)
$wanted = @()
foreach ($k in $Kategorie) {
    foreach ($part in ("$k" -split ',')) {
        $id = $part.Trim().ToLower()
        if (-not $id) { continue }
        if ($id -eq 'standard') { $wanted += @($all | Where-Object { $_.Stufe -eq 1 } | ForEach-Object { $_.Id }) }
        elseif (@($all | Where-Object { $_.Id -eq $id }).Count -eq 1) { $wanted += $id }
        else { Write-Host ("Unbekannte Kategorie: {0}. Erlaubt: standard, {1}" -f $id, (@($all | ForEach-Object { $_.Id }) -join ', ')); exit 1 }
    }
}
$wanted = @($wanted | Select-Object -Unique)
$needAdmin = @('win_temp', 'wer', 'dumps', 'win_logs', 'delivery_opt', 'wu_download', 'component_store', 'windows_old')
$isAdmin = Test-IsAdmin

function Get-FreeBytes {
    $v = @(Get-Cim Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $env:SystemDrive)) | Select-Object -First 1
    if ($v) { return [long]$v.FreeSpace }
    return [long]0
}

$browserProc = @{ 'Google\\Chrome' = 'chrome'; 'Microsoft\\Edge' = 'msedge'; 'BraveSoftware' = 'brave'; 'Vivaldi' = 'vivaldi'; 'Mozilla\\Firefox' = 'firefox'; 'Opera Software' = 'opera' }
$summary = @()
$freeStart = Get-FreeBytes

foreach ($id in $wanted) {
    $cat = $all | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    $aktion = "Bereinigung: $id"
    $simulate = -not $PSCmdlet.ShouldProcess($cat.Info, $aktion)

    if (-not $simulate -and -not $isAdmin -and ($needAdmin -contains $id)) {
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe $cat.Stufe -Details 'Keine Administratorrechte.'
        continue
    }

    $deleted = 0; $bytes = [long]0; $skipped = 0; $note = ''; $status = 'durchgefuehrt'
    $before = Get-FreeBytes
    try {
        switch ($cat.Handler) {
            'files' {
                foreach ($p in @($cat.Paths)) {
                    $r = Remove-JunkTree -Path $p -MinAgeDays $cat.MinAgeDays -Filter $cat.Filter -Simulate:$simulate
                    $deleted += $r.Deleted; $bytes += $r.Bytes; $skipped += $r.Skipped
                }
            }
            'browser_cache' {
                $running = @(Invoke-Safe { Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLower() } | Select-Object -Unique } @())
                $blockedBrowsers = @()
                foreach ($p in @($cat.Paths)) {
                    $proc = $null
                    foreach ($key in $browserProc.Keys) { if ($p -match $key) { $proc = $browserProc[$key] } }
                    if ($proc -and ($running -contains $proc)) { $blockedBrowsers += $proc; continue }
                    $r = Remove-JunkTree -Path $p -MinAgeDays 0 -Simulate:$simulate
                    $deleted += $r.Deleted; $bytes += $r.Bytes; $skipped += $r.Skipped
                }
                $blockedBrowsers = @($blockedBrowsers | Select-Object -Unique)
                if ($blockedBrowsers.Count -gt 0) {
                    $note = "Uebersprungen, weil Browser laeuft: {0} (bitte schliessen und erneut starten)" -f ($blockedBrowsers -join ', ')
                    if ($deleted -eq 0) { $status = 'blockiert' }
                }
            }
            'recycle_bin' {
                # only the system drive is measured and shown, so only that bin is emptied
                $s = Get-DirStats -Path ($cat.Paths | Select-Object -First 1)
                $bytes = $s.Bytes; $deleted = $s.Files
                if (-not (Get-TargetUser).IsCurrentUser) {
                    $status = 'blockiert'; $note = 'Shell laeuft unter anderem Konto: Papierkorb in der Sitzung des Benutzers leeren (Rechtsklick > Papierkorb leeren).'
                } elseif (-not $simulate -and $s.Files -gt 0) {
                    Clear-RecycleBin -DriveLetter ($env:SystemDrive.TrimEnd(':')) -Force -ErrorAction Stop
                }
            }
            'delivery_opt' {
                $s = Get-DirStats -Path ($cat.Paths | Select-Object -First 1)
                $bytes = $s.Bytes; $deleted = $s.Files
                if (-not $simulate) {
                    if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop }
                    else { $status = 'uebersprungen'; $note = 'Cmdlet Delete-DeliveryOptimizationCache nicht vorhanden.' }
                }
            }
            'wu_download' {
                $pending = Invoke-Safe { Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' } $false
                if ($pending) { $status = 'blockiert'; $note = 'Neustart fuer Updates steht aus: erst neu starten, dann Cache leeren.' }
                elseif ($simulate) {
                    $s = Get-DirStats -Path ($cat.Paths | Select-Object -First 1)
                    $bytes = $s.Bytes; $deleted = $s.Files
                } else {
                    $wasRunning = @()
                    foreach ($svc in @('wuauserv', 'bits', 'dosvc')) {
                        $st = Invoke-Safe { (Get-Service -Name $svc -ErrorAction Stop).Status.ToString() }
                        if ($st -eq 'Running') {
                            $wasRunning += $svc
                            try { Stop-Service -Name $svc -Force -ErrorAction Stop } catch { $note += "Dienst $svc liess sich nicht stoppen. " }
                        }
                    }
                    foreach ($p in @($cat.Paths)) {
                        $r = Remove-JunkTree -Path $p -MinAgeDays 0
                        $deleted += $r.Deleted; $bytes += $r.Bytes; $skipped += $r.Skipped
                    }
                    foreach ($svc in $wasRunning) { try { Start-Service -Name $svc -ErrorAction Stop } catch { } }
                }
            }
            'component_store' {
                if ($simulate) { $note = 'DISM /StartComponentCleanup wuerde gestartet.' }
                else {
                    $r = Invoke-Exe 'dism.exe' '/Online /Cleanup-Image /StartComponentCleanup /English' 5400
                    $note = Get-TextTail "$($r.StdOut)" 3
                    if ($r.TimedOut -or [int]$r.ExitCode -ne 0) { $status = 'fehlgeschlagen'; $note = ("ExitCode {0}, Timeout {1}: {2}" -f $r.ExitCode, $r.TimedOut, $note) }
                }
            }
            'windows_old' {
                $s = [long]0
                foreach ($p in @($cat.Paths)) { $s += (Get-DirStats -Path $p).Bytes }
                $bytes = $s
                $cleanmgr = Join-Path $env:WINDIR 'System32\cleanmgr.exe'
                if ($s -eq 0) { $status = 'uebersprungen'; $note = 'Keine alte Windows-Installation vorhanden.' }
                elseif ($simulate) { $note = 'Datentraegerbereinigung fuer vorherige Windows-Installation wuerde gestartet.' }
                elseif (-not (Test-Path -LiteralPath $cleanmgr)) { $status = 'blockiert'; $note = 'cleanmgr.exe fehlt: Einstellungen > System > Speicher > Temporaere Dateien verwenden.' }
                else {
                    $vc = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
                    $handlers = @('Previous Installations', 'Temporary Setup Files', 'Windows Upgrade Log Files')
                    foreach ($h in $handlers) {
                        try { Set-ItemProperty -LiteralPath (Join-Path $vc $h) -Name 'StateFlags0777' -Value 2 -Type DWord -ErrorAction Stop } catch { }
                    }
                    $r = Invoke-Exe $cleanmgr '/sagerun:777' 3600
                    foreach ($h in $handlers) {
                        try { Remove-ItemProperty -LiteralPath (Join-Path $vc $h) -Name 'StateFlags0777' -ErrorAction Stop } catch { }
                    }
                    if ($r.TimedOut) { $status = 'fehlgeschlagen'; $note = 'cleanmgr lief laenger als 60 Minuten.' }
                }
            }
        }
    } catch {
        $status = 'fehlgeschlagen'; $note = "$($_.Exception.Message)"
    }

    $after = Get-FreeBytes
    $freedMB = ConvertTo-MB ([math]::Max([long]0, $after - $before))
    $entry = [ordered]@{ Kategorie = $id; Stufe = $cat.Stufe; Dateien = $deleted; GemessenMB = (ConvertTo-MB $bytes); FreigegebenMB = $freedMB; Uebersprungen = $skipped; Status = $status; Hinweis = $note }
    if ($simulate) {
        $entry.Status = 'simulation'
        Write-Host ("[SIMULATION] {0}: {1} Dateien, {2} MB {3}" -f $id, $deleted, (ConvertTo-MB $bytes), $note)
    } else {
        $details = "{0} Dateien / {1} MB erfasst, {2} MB auf dem Laufwerk frei geworden, {3} gesperrte Dateien uebersprungen. {4}" -f $deleted, (ConvertTo-MB $bytes), $freedMB, $skipped, $note
        Add-ActionLog -SessionDir $session -Aktion $aktion -Status $status -Bereich $bereich -Stufe $cat.Stufe -Details $details.Trim() -Daten $entry
    }
    $summary += $entry
}

$freeEnd = Get-FreeBytes
Write-Host ''
Write-Host ("Freier Speicher {0}: vorher {1} GB, nachher {2} GB" -f $env:SystemDrive, (ConvertTo-GB $freeStart 2), (ConvertTo-GB $freeEnd 2))
ConvertTo-Json -InputObject $summary -Depth 4
