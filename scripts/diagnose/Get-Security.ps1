# Read-only: antivirus state, detected threats, typical traces of adware / tech-support scams. ASCII only.
# Findings are indicators that must be judged by a human; nothing is removed here.
[CmdletBinding()]
param()

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin
$tu = Get-TargetUser

# ---- registered antivirus products (client Windows only)
$avs = @()
foreach ($a in @(Get-Cim AntiVirusProduct 'root\SecurityCenter2')) {
    $state = [int]$a.productState
    $hex = $state.ToString('X6')
    $enabled = ($hex.Substring(2, 2) -in @('10', '11'))
    $upToDate = ($hex.Substring(4, 2) -eq '00')
    $avs += [ordered]@{ Name = "$($a.displayName)"; Aktiv = $enabled; Aktuell = $upToDate; Zustand = $hex }
}
$d.Virenscanner = $avs
$thirdParty = @($avs | Where-Object { $_.Name -notmatch 'Defender' })
$activeAv = @($avs | Where-Object { $_.Aktiv })
if (@($thirdParty | Where-Object { $_.Aktiv }).Count -ge 2) {
    Add-Finding $f 'SEC_MULTI_AV' 'warnung' ("Mehrere aktive Virenscanner: {0}" -f (@($activeAv | ForEach-Object { $_.Name }) -join ', '))
}
if ($avs.Count -gt 0 -and $activeAv.Count -eq 0) {
    Add-Finding $f 'SEC_AV_OFF' 'kritisch' ("Kein aktiver Virenscanner. Registriert: {0}" -f (@($avs | ForEach-Object { $_.Name }) -join ', '))
}
foreach ($a in @($thirdParty | Where-Object { $_.Aktiv -and -not $_.Aktuell })) {
    Add-Finding $f 'SEC_AV_OUTDATED' 'warnung' ("{0} meldet veraltete Signaturen (z. B. abgelaufene Testversion)" -f $a.Name)
}

# ---- Microsoft Defender
$mp = Invoke-Safe { Get-MpComputerStatus -ErrorAction Stop }
if ($mp) {
    $sigAge = $null
    if ($mp.AntivirusSignatureLastUpdated) { $sigAge = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalDays, 0) }
    $quickAge = $mp.QuickScanAge
    $d.Defender = [ordered]@{
        Aktiv = [bool]$mp.AntivirusEnabled; Echtzeitschutz = [bool]$mp.RealTimeProtectionEnabled; Manipulationsschutz = [bool]$mp.IsTamperProtected
        SignaturVersion = "$($mp.AntivirusSignatureVersion)"; SignaturAlterTage = $sigAge
        LetzterSchnellscan = (ConvertTo-Iso $mp.QuickScanEndTime); LetzterVollscan = (ConvertTo-Iso $mp.FullScanEndTime)
        Modus = "$($mp.AMRunningMode)"
    }
    $defenderPrimary = ($thirdParty.Count -eq 0 -or @($thirdParty | Where-Object { $_.Aktiv }).Count -eq 0)
    if ($defenderPrimary) {
        if (-not $mp.AntivirusEnabled -or -not $mp.RealTimeProtectionEnabled) {
            Add-Finding $f 'SEC_RTP_OFF' 'kritisch' ("Defender aktiv={0}, Echtzeitschutz={1}" -f $mp.AntivirusEnabled, $mp.RealTimeProtectionEnabled)
        }
        if ($null -ne $sigAge -and $sigAge -ge (Get-Threshold 'signaturAlterWarnTage' 7)) {
            Add-Finding $f 'SEC_SIG_OLD' 'warnung' ("Defender-Signaturen {0} Tage alt" -f $sigAge)
        }
        $noScan = ($null -eq $mp.QuickScanEndTime -and $null -eq $mp.FullScanEndTime)
        if ($noScan -or ($null -ne $quickAge -and [long]$quickAge -ge (Get-Threshold 'scanAlterWarnTage' 30) -and [long]$quickAge -lt 100000)) {
            Add-Finding $f 'SEC_NO_RECENT_SCAN' 'hinweis' ("Letzter Schnellscan: {0}" -f $d.Defender.LetzterSchnellscan)
        }
        if (-not $mp.IsTamperProtected) { Add-Finding $f 'SEC_TAMPER_OFF' 'hinweis' 'Manipulationsschutz ist aus.' }
    }
} else { $notes += 'Defender-Status nicht abrufbar (Drittanbieter-AV, Server oder Dienst aus).' }

# ---- detections of the last 90 days
$threats = @()
$since = (Get-Date).AddDays(-90)
$names = @{}
foreach ($t in @(Invoke-Safe { Get-MpThreat -ErrorAction Stop } @())) { $names["$($t.ThreatID)"] = "$($t.ThreatName)" }
foreach ($det in @(Invoke-Safe { Get-MpThreatDetection -ErrorAction Stop } @())) {
    if ($det.InitialDetectionTime -and $det.InitialDetectionTime -lt $since) { continue }
    $threats += [ordered]@{
        Zeit = (ConvertTo-Iso $det.InitialDetectionTime); Name = $names["$($det.ThreatID)"]; Erfolgreich = $det.ActionSuccess
        Ressourcen = @($det.Resources | Select-Object -First 3 | ForEach-Object { "$_" })
    }
}
$d.Funde90Tage = $threats
if ($threats.Count -gt 0) {
    $failed = @($threats | Where-Object { $_.Erfolgreich -eq $false })
    $sev = $(if ($failed.Count -gt 0) { 'kritisch' } else { 'warnung' })
    Add-Finding $f 'SEC_THREATS_FOUND' $sev ("{0} Funde in 90 Tagen, {1} nicht bereinigt: {2}" -f $threats.Count, $failed.Count, (@($threats | ForEach-Object { $_.Name } | Where-Object { $_ } | Select-Object -Unique -First 5) -join ', '))
}

# ---- Defender exclusions (malware likes to add itself)
if ($isAdmin) {
    $pref = Invoke-Safe { Get-MpPreference -ErrorAction Stop }
    if ($pref) {
        $ex = @($pref.ExclusionPath) + @($pref.ExclusionProcess) + @($pref.ExclusionExtension) | Where-Object { $_ }
        $d.DefenderAusschluesse = @($ex)
        if (@($ex).Count -gt 0) { Add-Finding $f 'SEC_EXCLUSIONS' 'hinweis' ("{0} Ausschluesse: {1}" -f @($ex).Count, (@($ex | Select-Object -First 6) -join ' ; ')) }
    }
}

# ---- firewall, UAC, RDP
$fw = @()
foreach ($p in @(Invoke-Safe { Get-NetFirewallProfile -ErrorAction Stop } @())) { $fw += [ordered]@{ Profil = "$($p.Name)"; Aktiv = ("$($p.Enabled)" -match 'True|1') } }
$d.Firewall = $fw
$fwOff = @($fw | Where-Object { -not $_.Aktiv })
if ($fwOff.Count -gt 0 -and $thirdParty.Count -eq 0) {
    Add-Finding $f 'SEC_FIREWALL_OFF' 'warnung' ("Windows-Firewall aus fuer: {0}" -f (@($fwOff | ForEach-Object { $_.Profil }) -join ', '))
}
$uac = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLUA'
$d.UAC = $uac
if ($null -ne $uac -and [int]$uac -eq 0) { Add-Finding $f 'SEC_UAC_OFF' 'warnung' 'Benutzerkontensteuerung (UAC) ist deaktiviert.' }
$rdpDeny = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'
$d.RemoteDesktopAktiv = ($null -ne $rdpDeny -and [int]$rdpDeny -eq 0)
if ($d.RemoteDesktopAktiv) { Add-Finding $f 'SEC_RDP_ON' 'hinweis' 'Remotedesktop-Zugriff ist eingeschaltet.' }

# ---- local administrators (well-known SID, language independent)
$admins = @(Invoke-Safe { Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | ForEach-Object { "$($_.Name)" } } @())
$d.LokaleAdministratoren = $admins

# ---- hosts file
$hostsEntries = @()
if ($env:WINDIR) {
    $hostsPath = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
    foreach ($line in @(Invoke-Safe { Get-Content -LiteralPath $hostsPath -ErrorAction Stop } @())) {
        $l = "$line".Trim()
        if (-not $l -or $l.StartsWith('#')) { continue }
        if ($l -match '^(127\.0\.0\.1|::1)\s+localhost') { continue }
        $hostsEntries += $l
    }
}
$d.HostsEintraege = $hostsEntries
if ($hostsEntries.Count -gt 0) {
    Add-Finding $f 'SEC_HOSTS_MODIFIED' 'hinweis' ("{0} Eintraege, z. B.: {1}" -f $hostsEntries.Count, (@($hostsEntries | Select-Object -First 4) -join ' | '))
}

# ---- proxy of the logged-on user (adware / scam hijacks)
$inet = $tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$proxyEnable = Get-RegValue $inet 'ProxyEnable'
$proxyServer = Get-RegValue $inet 'ProxyServer'
$autoConfig = Get-RegValue $inet 'AutoConfigURL'
$d.Proxy = [ordered]@{ Aktiv = $proxyEnable; Server = $proxyServer; AutoConfigURL = $autoConfig }
if (($null -ne $proxyEnable -and [int]$proxyEnable -eq 1 -and $proxyServer) -or $autoConfig) {
    Add-Finding $f 'SEC_PROXY_SET' 'warnung' ("Proxy={0} AutoConfig={1}" -f $proxyServer, $autoConfig)
}

# ---- browser extensions forced by policy
$forced = @()
foreach ($path in @('HKLM:\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist', 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallForcelist',
        ($tu.HiveRoot + '\Software\Policies\Google\Chrome\ExtensionInstallForcelist'), ($tu.HiveRoot + '\Software\Policies\Microsoft\Edge\ExtensionInstallForcelist'))) {
    $key = Invoke-Safe { Get-Item -LiteralPath $path -ErrorAction Stop }
    if ($key) { foreach ($vn in @($key.GetValueNames())) { $forced += ("{0}: {1}" -f ($path -replace '^.*Policies\\', ''), $key.GetValue($vn)) } }
}
$d.ErzwungeneBrowserErweiterungen = $forced
if ($forced.Count -gt 0 -and -not (Get-Cim Win32_ComputerSystem).PartOfDomain) {
    Add-Finding $f 'SEC_FORCED_EXTENSIONS' 'warnung' ($forced -join ' | ')
}

# ---- remote access tools (wanted by the customer? typical leftover of phone scams)
$remoteTools = @()
$pattern = 'AnyDesk|TeamViewer|UltraViewer|Supremo|RustDesk|ScreenConnect|ConnectWise|LogMeIn|Splashtop|GoToAssist|GoTo Resolve|Zoho Assist|Ammyy|RemotePC|Atera|NinjaRMM|NinjaOne|Iperius Remote|HopToDesk|DWService|Chrome Remote Desktop|pcvisit|ISL Light|TightVNC|UltraVNC|RealVNC'
foreach ($root in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Uninstall'))) {
    foreach ($key in @(Invoke-Safe { Get-ChildItem -LiteralPath $root -ErrorAction Stop } @())) {
        $n = Get-RegValue $key.PSPath 'DisplayName'
        if ($n -and "$n" -match $pattern) { $remoteTools += "$n" }
    }
}
foreach ($p in @(Invoke-Safe { Get-Process -ErrorAction Stop } @())) {
    if ($p.ProcessName -match '^(AnyDesk|TeamViewer|UltraViewer|rustdesk|ScreenConnect.*|Supremo.*|LMIGuardianSvc|SRService|AteraAgent|NinjaRMMAgent)$') { $remoteTools += ("laeuft: " + $p.ProcessName) }
}
$remoteTools = @($remoteTools | Select-Object -Unique)
$d.FernwartungsTools = $remoteTools
if ($remoteTools.Count -gt 0) { Add-Finding $f 'SEC_REMOTE_TOOLS' 'hinweis' ($remoteTools -join ', ') }

$k = [ordered]@{
    VirenscannerAktiv = ($activeAv.Count -gt 0); Funde90Tage = $threats.Count
    SignaturAlterTage = $(if ($d.Contains('Defender')) { $d.Defender.SignaturAlterTage } else { $null })
}
New-ModuleResult -Module 'security' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
