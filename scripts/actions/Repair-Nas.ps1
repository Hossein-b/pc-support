# Fixes for NAS / network drive problems, one action per call. ASCII only.
# Run scripts\Invoke-Diagnose.ps1 -Module network [-NasTarget \\nas\share] first and pick the matching action.
#
# Stufe 1 (safe):
#   -Action FlushDns             clear DNS and NetBIOS name cache
#   -Action StartServices        repair start type and start: LanmanWorkstation, discovery services
# Stufe 2 (ask first):
#   -Action SetPrivateProfile    switch connected 'Public' networks to 'Private' (trusted home/office LAN only)
#   -Action Remap -DriveLetter Z -Path \\nas\share [-User name]
#                                reconnects the drive in the context of the logged-on user. A console window
#                                opens on the PC; the customer/technician types the NAS password THERE.
#                                The password never passes through this script or Claude.
#   -Action ClearCredential -HostName nas     remove a stored (wrong) login
#   -Action AddHostsEntry -HostName nas -Ip 192.168.1.20
#   -Action EnableLinkedConnections           drives also visible to elevated programs (reboot)
#   -Action WaitForNetwork       wait for the network at logon (fixes red X after boot; reboot)
#   -Action ResetNetworkStack    winsock + IP reset (reboot)
# Stufe 3 (lowers security, needs -Bestaetigt after explicit consent; fix the NAS instead whenever possible):
#   -Action AllowInsecureGuest          allow guest access without password
#   -Action DisableSigningRequirement   do not require SMB signing (Windows 11 24H2+)
#   -Action EnableSmb1                  install the SMB1 client for very old NAS devices (reboot)
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('FlushDns', 'StartServices', 'SetPrivateProfile', 'Remap', 'ClearCredential', 'AddHostsEntry', 'EnableLinkedConnections',
        'WaitForNetwork', 'ResetNetworkStack', 'AllowInsecureGuest', 'DisableSigningRequirement', 'EnableSmb1')]
    [string]$Action,
    [string]$DriveLetter = '',
    [string]$Path = '',
    [string]$User = '',
    [string]$HostName = '',
    [string]$Ip = '',
    [switch]$Bestaetigt,
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$bereich = 'NAS'
$stufen = @{ FlushDns = 1; StartServices = 1; SetPrivateProfile = 2; Remap = 2; ClearCredential = 2; AddHostsEntry = 2; EnableLinkedConnections = 2
    WaitForNetwork = 2; ResetNetworkStack = 2; AllowInsecureGuest = 3; DisableSigningRequirement = 3; EnableSmb1 = 3 }
$stufe = $stufen[$Action]
$aktion = "NAS/Netzwerk: $Action"
$tu = Get-TargetUser

if ($stufe -eq 3 -and -not $Bestaetigt) {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status blockiert -Bereich $bereich -Stufe 3 `
        -Details 'Stufe 3 senkt die Sicherheit: erst Loesung am NAS pruefen, Kunden das Risiko erklaeren, dann mit -Bestaetigt wiederholen.'
    exit 2
}
$userContextActions = @('Remap', 'ClearCredential')
if ($userContextActions -notcontains $Action) {
    if (-not (Assert-AdminOrBlock -SessionDir $session -Aktion $aktion -Bereich $bereich -Stufe $stufe)) { exit 2 }
}
if (-not $PSCmdlet.ShouldProcess($Action, 'NAS-Reparatur')) { Write-Host "Simulation: $aktion"; exit 0 }

function Test-HostNameValid { param([string]$Value) return ($Value -match '^[A-Za-z0-9][A-Za-z0-9\.\-]{0,62}$') }

try {
    $details = ''; $undo = ''
    switch ($Action) {
        'FlushDns' {
            [void](Invoke-Exe 'ipconfig.exe' '/flushdns' 30)
            [void](Invoke-Exe 'nbtstat.exe' '-R' 30)
            $details = 'DNS- und NetBIOS-Namenscache geleert.'
        }
        'StartServices' {
            $changed = @()
            $want = [ordered]@{ LanmanWorkstation = 'Automatic'; Dnscache = 'Automatic'; lmhosts = 'Manual'; fdPHost = 'Manual'; FDResPub = 'Automatic'; SSDPSRV = 'Manual'; upnphost = 'Manual' }
            foreach ($name in $want.Keys) {
                $svc = @(Get-Cim Win32_Service -Filter "Name='$name'") | Select-Object -First 1
                if (-not $svc) { continue }
                if ("$($svc.StartMode)" -eq 'Disabled') {
                    try { Set-Service -Name $name -StartupType $want[$name] -ErrorAction Stop; $changed += ("{0}: Disabled -> {1}" -f $name, $want[$name]) } catch { $changed += ("{0}: Starttyp nicht aenderbar" -f $name) }
                }
                if (@('LanmanWorkstation', 'fdPHost', 'FDResPub') -contains $name -and "$($svc.State)" -ne 'Running') {
                    try { Start-Service -Name $name -ErrorAction Stop; $changed += ("{0}: gestartet" -f $name) } catch { $changed += ("{0}: Start fehlgeschlagen" -f $name) }
                }
            }
            $details = $(if ($changed.Count -gt 0) { $changed -join '; ' } else { 'Alle Dienste waren bereits in Ordnung.' })
        }
        'SetPrivateProfile' {
            $changed = @()
            foreach ($p in @(Get-NetConnectionProfile -ErrorAction Stop | Where-Object { "$($_.NetworkCategory)" -eq 'Public' })) {
                Set-NetConnectionProfile -InterfaceIndex $p.InterfaceIndex -NetworkCategory Private -ErrorAction Stop
                $changed += "$($p.Name)"
            }
            if ($changed.Count -eq 0) { $details = 'Kein oeffentliches Netzwerkprofil gefunden.' }
            else { $details = "Auf Privat gestellt: {0}" -f ($changed -join ', '); $undo = 'Set-NetConnectionProfile -NetworkCategory Public' }
        }
        'Remap' {
            $DriveLetter = $DriveLetter.TrimEnd(':').ToUpper()
            if ($DriveLetter -notmatch '^[D-Z]$') { throw '-DriveLetter muss ein Buchstabe D-Z sein.' }
            if ($Path -notmatch '^\\\\[A-Za-z0-9][A-Za-z0-9\.\-]*\\[^"&|<>^%!]+$') { throw '-Path muss die Form \\server\freigabe haben (ohne Sonderzeichen " & | < > ^ % !).' }
            if ($User -and $User -notmatch '^[A-Za-z0-9_\.\-\\@ ]+$') { throw '-User enthaelt unzulaessige Zeichen.' }
            $server = ([regex]::Match($Path, '^\\\\([^\\]+)')).Groups[1].Value
            $work = Join-Path $env:PUBLIC 'pc-support-nas'
            if (-not (Test-Path -LiteralPath $work)) { [void](New-Item -ItemType Directory -Path $work -Force) }
            $cmdFile = Join-Path $work 'nas-verbinden.cmd'
            $resFile = Join-Path $work 'ergebnis.txt'
            if (Test-Path -LiteralPath $resFile) { Remove-Item -LiteralPath $resFile -Force }
            $lines = @(
                '@echo off',
                'title PC-Support: Netzlaufwerk verbinden',
                "echo === Netzlaufwerk ${DriveLetter}: mit $Path verbinden ===",
                "net use ${DriveLetter}: /delete /y >nul 2>&1"
            )
            if ($User) {
                $lines += @(
                    "cmdkey /delete:$server >nul 2>&1",
                    'echo.',
                    "echo Bitte jetzt das NAS-Kennwort fuer Benutzer $User eingeben (Eingabe bleibt unsichtbar):",
                    "cmdkey /add:$server /user:`"$User`" /pass"
                )
            }
            $lines += @(
                "net use ${DriveLetter}: `"$Path`" /persistent:yes <nul > `"$resFile.tmp`" 2>&1",
                'set RC=%errorlevel%',
                "type `"$resFile.tmp`"",
                ">> `"$resFile.tmp`" echo ExitCode=%RC%",
                "move /y `"$resFile.tmp`" `"$resFile`" >nul",
                'echo.',
                'if "%RC%"=="0" (echo OK: Laufwerk ist verbunden.) else (echo FEHLER: Verbindung fehlgeschlagen, Code %RC%.)',
                'echo Dieses Fenster kann geschlossen werden.',
                'timeout /t 20'
            )
            # cmd.exe reads batch files in the OEM code page (share names may contain umlauts)
            $oemCp = [int](Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' 'OEMCP' 850)
            [System.IO.File]::WriteAllLines($cmdFile, $lines, [System.Text.Encoding]::GetEncoding($oemCp))
            # explorer.exe starts the file as the logged-on desktop user without elevation,
            # so the drive appears in the customer's own session.
            Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ('"' + $cmdFile + '"')
            Write-Host 'Fenster "PC-Support: Netzlaufwerk verbinden" wurde auf dem Desktop geoeffnet. Warte bis zu 3 Minuten auf das Ergebnis ...'
            $deadline = (Get-Date).AddSeconds(180)
            while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $resFile)) { Start-Sleep -Seconds 2 }
            if (-not (Test-Path -LiteralPath $resFile)) { throw 'Kein Ergebnis innerhalb von 3 Minuten (Fenster nicht bedient oder Kennworteingabe offen).' }
            $out = (Get-Content -LiteralPath $resFile -ErrorAction SilentlyContinue) -join ' '
            Remove-Item -LiteralPath $cmdFile, $resFile -Force -ErrorAction SilentlyContinue
            if ($out -notmatch 'ExitCode=0') { throw ("net use meldet: {0}" -f $out) }
            $details = "{0}: -> {1} (Benutzer '{2}', dauerhaft)" -f $DriveLetter, $Path, $User
            $undo = "net use ${DriveLetter}: /delete"
        }
        'ClearCredential' {
            if (-not (Test-HostNameValid $HostName)) { throw '-HostName fehlt oder ist ungueltig.' }
            if (-not $tu.IsCurrentUser) { throw 'Shell laeuft unter anderem Konto: Anmeldeinformationen des Benutzers nur in dessen Sitzung loeschbar (Systemsteuerung > Anmeldeinformationsverwaltung).' }
            $r = Invoke-Exe 'cmdkey.exe' ("/delete:{0}" -f $HostName) 20
            $details = "Gespeicherte Anmeldung fuer {0} entfernt (ExitCode {1})." -f $HostName, $r.ExitCode
        }
        'AddHostsEntry' {
            if (-not (Test-HostNameValid $HostName)) { throw '-HostName fehlt oder ist ungueltig.' }
            $parsed = $null
            if (-not [System.Net.IPAddress]::TryParse($Ip, [ref]$parsed) -or $Ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw '-Ip muss eine IPv4-Adresse sein.' }
            $hosts = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
            Copy-Item -LiteralPath $hosts -Destination (Join-Path $session ('hosts-backup-' + (Get-Date -Format 'HHmmss') + '.txt')) -Force -ErrorAction Stop
            $content = @(Get-Content -LiteralPath $hosts -ErrorAction Stop)
            if (@($content | Where-Object { $_ -match ("^\s*[\d\.]+\s+{0}(\s|$)" -f [regex]::Escape($HostName)) }).Count -gt 0) { throw "Fuer '$HostName' existiert bereits ein hosts-Eintrag (bitte von Hand pruefen)." }
            # the file may lack a trailing newline: never glue the new entry onto the last line
            $raw = [System.IO.File]::ReadAllText($hosts)
            $nl = $(if ($raw.Length -gt 0 -and $raw[$raw.Length - 1] -ne [char]10) { "`r`n" } else { '' })
            [System.IO.File]::AppendAllText($hosts, $nl + ("{0}`t{1}`t# PC-Support {2}`r`n" -f $Ip, $HostName, (Get-Date -Format 'yyyy-MM-dd')), [System.Text.Encoding]::ASCII)
            [void](Invoke-Exe 'ipconfig.exe' '/flushdns' 30)
            $details = "{0} -> {1}. Voraussetzung: NAS behaelt diese IP (feste IP oder DHCP-Reservierung im Router)." -f $HostName, $Ip
            $undo = 'Zeile in C:\Windows\System32\drivers\etc\hosts entfernen (Backup im Sitzungsordner)'
        }
        'EnableLinkedConnections' {
            Set-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLinkedConnections' -Value 1 -Type DWord -ErrorAction Stop
            $details = 'EnableLinkedConnections=1 gesetzt; wirkt nach Neustart.'
            $undo = 'Wert EnableLinkedConnections unter HKLM\...\Policies\System loeschen'
        }
        'WaitForNetwork' {
            $k = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Winlogon'
            if (-not (Test-Path -LiteralPath $k)) { [void](New-Item -Path $k -Force -ErrorAction Stop) }
            Set-ItemProperty -LiteralPath $k -Name 'SyncForegroundPolicy' -Value 1 -Type DWord -ErrorAction Stop
            $details = 'Anmeldung wartet kuenftig auf das Netzwerk (SyncForegroundPolicy=1); wirkt nach Neustart.'
            $undo = 'Wert SyncForegroundPolicy unter HKLM\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Winlogon loeschen'
        }
        'ResetNetworkStack' {
            $a = Invoke-Exe 'netsh.exe' 'winsock reset' 60
            $b = Invoke-Exe 'netsh.exe' 'int ip reset' 60
            $details = "winsock reset (Code {0}), int ip reset (Code {1}); Neustart erforderlich. Statische IP-Einstellungen gehen verloren." -f $a.ExitCode, $b.ExitCode
        }
        'AllowInsecureGuest' {
            $old = (Get-SmbClientConfiguration -ErrorAction Stop).EnableInsecureGuestLogons
            Set-SmbClientConfiguration -EnableInsecureGuestLogons $true -Force -ErrorAction Stop
            $details = "EnableInsecureGuestLogons: {0} -> True. Risiko: unverschluesselter, unauthentifizierter Zugriff." -f $old
            $undo = 'Set-SmbClientConfiguration -EnableInsecureGuestLogons $false -Force'
        }
        'DisableSigningRequirement' {
            $old = (Get-SmbClientConfiguration -ErrorAction Stop).RequireSecuritySignature
            Set-SmbClientConfiguration -RequireSecuritySignature $false -Force -ErrorAction Stop
            $details = "RequireSecuritySignature: {0} -> False. Risiko: Verbindungen koennen manipuliert werden." -f $old
            $undo = 'Set-SmbClientConfiguration -RequireSecuritySignature $true -Force'
        }
        'EnableSmb1' {
            $r = Enable-WindowsOptionalFeature -Online -FeatureName 'SMB1Protocol-Client' -All -NoRestart -ErrorAction Stop
            $details = "SMB1-Client installiert (Neustart noetig: {0}). SMB1 ist unsicher: NAS-Firmware aktualisieren oder NAS ersetzen." -f $r.RestartNeeded
            $undo = 'Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol-Client -NoRestart'
        }
    }
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status durchgefuehrt -Bereich $bereich -Stufe $stufe -Details $details -Rueckgaengig $undo
    exit 0
} catch {
    Add-ActionLog -SessionDir $session -Aktion $aktion -Status fehlgeschlagen -Bereich $bereich -Stufe $stufe -Details "$($_.Exception.Message)"
    exit 1
}
