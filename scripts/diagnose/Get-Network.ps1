# Read-only: network basics and NAS / network drive diagnosis (SMB). ASCII only.
#   -NasTarget  optional host names, IPs or \\host\share paths that should be tested in addition
#               to the network drives found on the machine.
[CmdletBinding()]
param(
    [string[]]$NasTarget = @()
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$d = [ordered]@{}
$isAdmin = Test-IsAdmin
$tu = Get-TargetUser
$build = [int](Invoke-Safe { [System.Environment]::OSVersion.Version.Build } 0)

function Test-TcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 2000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
            try { $client.EndConnect($iar); return $true } catch { return $false }
        }
        return $false
    } catch { return $false }
    finally { try { $client.Close() } catch { } }
}

function Test-PingHost {
    param([string]$HostName)
    try {
        $ping = New-Object System.Net.NetworkInformation.Ping
        $r = $ping.Send($HostName, 1500)
        if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { return [int]$r.RoundtripTime }
    } catch { }
    return $null
}

# ---- adapters
$adapters = @()
foreach ($a in @(Invoke-Safe { Get-NetAdapter -Physical -ErrorAction Stop } @())) {
    $isWifi = ("$($a.PhysicalMediaType)" -match '802\.11|Wireless') -or ("$($a.InterfaceDescription)" -match 'Wi-?Fi|Wireless|WLAN')
    $mbps = $null
    if ($a.Speed) { $mbps = [math]::Round([double]$a.Speed / 1000000, 0) }
    $adapters += [ordered]@{ Name = "$($a.Name)"; Beschreibung = "$($a.InterfaceDescription)"; Status = "$($a.Status)"; WLAN = $isWifi; Mbit = $mbps; Treiber = "$($a.DriverVersion)"; TreiberDatum = "$($a.DriverDate)" }
}
$d.Adapter = $adapters
$up = @($adapters | Where-Object { $_.Status -eq 'Up' })
$upLan = @($up | Where-Object { -not $_.WLAN })
foreach ($a in $upLan) {
    if ($null -ne $a.Mbit -and $a.Mbit -gt 0 -and $a.Mbit -le 100) {
        Add-Finding $f 'NET_LINK_SLOW' 'warnung' ("{0}: nur {1} Mbit/s ausgehandelt" -f $a.Name, $a.Mbit)
    }
}

# ---- IP configuration
$ipcfg = @()
$gateway = $null; $dnsServers = @()
foreach ($c in @(Get-Cim Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE')) {
    $gw = @($c.DefaultIPGateway) | Where-Object { $_ } | Select-Object -First 1
    if ($gw -and -not $gateway) { $gateway = "$gw" }
    $dnsServers += @($c.DNSServerSearchOrder | Where-Object { $_ })
    $ipcfg += [ordered]@{ Adapter = "$($c.Description)"; IP = @($c.IPAddress | Where-Object { $_ }); Gateway = "$gw"; DNS = @($c.DNSServerSearchOrder | Where-Object { $_ }); DHCP = $c.DHCPEnabled }
}
$d.IPKonfiguration = $ipcfg

# ---- connectivity
$gwPing = $(if ($gateway) { Test-PingHost $gateway } else { $null })
$dnsOk = [bool](Invoke-Safe { @([System.Net.Dns]::GetHostAddresses('www.microsoft.com')).Count -gt 0 } $false)
$internetOk = (Test-TcpPort 'www.msftconnecttest.com' 80 3000)
if (-not $internetOk) { $internetOk = (Test-TcpPort '1.1.1.1' 443 3000) }
$d.Verbindung = [ordered]@{ Gateway = $gateway; GatewayPing_ms = $gwPing; DnsAufloesung = $dnsOk; Internet = $internetOk }
if ($up.Count -gt 0 -and -not $internetOk) { Add-Finding $f 'NET_NO_INTERNET' 'warnung' ("Gateway {0} Ping={1}ms, DNS={2}" -f $gateway, $gwPing, $dnsOk) }
elseif ($internetOk -and -not $dnsOk) { Add-Finding $f 'NET_DNS_BROKEN' 'warnung' ("DNS-Server: {0}" -f ($dnsServers -join ', ')) }

# ---- WLAN signal (netsh output is localized; only language independent parts are parsed)
if (@($up | Where-Object { $_.WLAN }).Count -gt 0 -and (Test-IsWindowsHost)) {
    $w = Invoke-Exe 'netsh.exe' 'wlan show interfaces' 15
    $signal = $null; $ssid = $null
    $m = [regex]::Match("$($w.StdOut)", '(\d{1,3})\s*%')
    if ($m.Success) { $signal = [int]$m.Groups[1].Value }
    $m2 = [regex]::Match("$($w.StdOut)", '(?m)^\s*SSID\s*:\s*(.+)$')
    if ($m2.Success) { $ssid = $m2.Groups[1].Value.Trim() }
    $d.WLAN = [ordered]@{ SSID = $ssid; SignalProzent = $signal }
    if ($null -ne $signal -and $signal -lt (Get-Threshold 'wlanSignalWarnProzent' 50)) {
        Add-Finding $f 'NET_WIFI_WEAK' 'warnung' ("WLAN '{0}' Signal {1}%" -f $ssid, $signal)
    }
}

# ---- network profile (Public blocks discovery and file sharing)
$profiles = @()
foreach ($p in @(Invoke-Safe { Get-NetConnectionProfile -ErrorAction Stop } @())) {
    $profiles += [ordered]@{ Name = "$($p.Name)"; Adapter = "$($p.InterfaceAlias)"; Kategorie = "$($p.NetworkCategory)" }
}
$d.Netzwerkprofile = $profiles

# ---- SMB client configuration
$lanman = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters'
$smbCfg = Invoke-Safe { Get-SmbClientConfiguration -ErrorAction Stop }
$smb1Driver = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10' 'Start'
$smb1Feature = $null
if ($isAdmin) { $smb1Feature = Invoke-Safe { "$((Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol-Client -ErrorAction Stop).State)" } }
$d.SMB = [ordered]@{
    UnsichereGastanmeldung = $(if ($smbCfg) { [bool]$smbCfg.EnableInsecureGuestLogons } else { (Get-RegValue $lanman 'AllowInsecureGuestAuth') })
    SignierungErforderlich = $(if ($smbCfg) { [bool]$smbCfg.RequireSecuritySignature } else { (Get-RegValue $lanman 'RequireSecuritySignature') })
    GastRichtlinie         = (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LanmanWorkstation' 'AllowInsecureGuestAuth')
    Smb1ClientFeature      = $smb1Feature
    Smb1TreiberStart       = $smb1Driver
    LmCompatibilityLevel   = (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'LmCompatibilityLevel')
    EnableLinkedConnections = (Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLinkedConnections')
    WartenAufNetzwerkBeiAnmeldung = (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Winlogon' 'SyncForegroundPolicy')
    WindowsBuild           = $build
}
$smb1On = ("$smb1Feature" -eq 'Enabled') -or ($null -eq $smb1Feature -and $null -ne $smb1Driver -and [int]$smb1Driver -ne 4)

# ---- services needed for SMB / discovery
$svcState = [ordered]@{}
foreach ($name in @('LanmanWorkstation', 'Dnscache', 'lmhosts', 'fdPHost', 'FDResPub', 'SSDPSRV', 'WebClient')) {
    $s = @(Get-Cim Win32_Service -Filter "Name='$name'") | Select-Object -First 1
    if ($s) { $svcState[$name] = [ordered]@{ Status = "$($s.State)"; Start = "$($s.StartMode)" } }
}
$d.Dienste = $svcState
if ($svcState.Contains('LanmanWorkstation') -and $svcState['LanmanWorkstation'].Status -ne 'Running') {
    Add-Finding $f 'NET_WORKSTATION_SERVICE' 'kritisch' 'Dienst "Arbeitsstationsdienst" (LanmanWorkstation) laeuft nicht.'
}

# ---- network drives of the logged-on user (persistent ones live in <hive>\Network)
$drives = New-Object System.Collections.ArrayList
foreach ($key in @(Invoke-Safe { Get-ChildItem -LiteralPath ($tu.HiveRoot + '\Network') -ErrorAction Stop } @())) {
    $letter = (Split-Path -Leaf $key.Name).ToUpper() + ':'
    [void]$drives.Add([pscustomobject][ordered]@{
            Laufwerk = $letter; Pfad = "$(Get-RegValue $key.PSPath 'RemotePath')"; Benutzer = "$(Get-RegValue $key.PSPath 'UserName')"
            Dauerhaft = $true; StatusLautWindows = $null; Erreichbar = $null
        })
}
foreach ($m in @(Invoke-Safe { Get-SmbMapping -ErrorAction Stop } @())) {
    $existing = @($drives | Where-Object { $_.Laufwerk -eq "$($m.LocalPath)" -and $_.Pfad -eq "$($m.RemotePath)" }) | Select-Object -First 1
    if ($existing) { $existing.StatusLautWindows = "$($m.Status)" }
    else {
        [void]$drives.Add([pscustomobject][ordered]@{ Laufwerk = "$($m.LocalPath)"; Pfad = "$($m.RemotePath)"; Benutzer = ''; Dauerhaft = $false; StatusLautWindows = "$($m.Status)"; Erreichbar = $null })
    }
}

# ---- SMB connections currently open (shows the dialect the NAS speaks)
$conns = @()
if ($isAdmin) {
    foreach ($c in @(Invoke-Safe { Get-SmbConnection -ErrorAction Stop } @())) {
        $conns += [ordered]@{ Server = "$($c.ServerName)"; Freigabe = "$($c.ShareName)"; Dialekt = "$($c.Dialect)"; Benutzer = "$($c.UserName)" }
    }
}
$d.SmbVerbindungen = $conns

# ---- stored credentials (names only, vault of the account that runs this script)
$creds = @()
if (Test-IsWindowsHost) {
    $ck = Invoke-Exe 'cmdkey.exe' '/list' 15
    $creds = @([regex]::Matches("$($ck.StdOut)", 'target=(\S+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
}
$d.GespeicherteAnmeldungen = $creds

# ---- test every NAS host
$hostsToTest = @{}
foreach ($dr in $drives) {
    $m = [regex]::Match("$($dr.Pfad)", '^\\\\([^\\]+)')
    if ($m.Success) { $hostsToTest[$m.Groups[1].Value.ToLower()] = $true }
}
foreach ($t in @($NasTarget | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() })) {
    if (-not $t) { continue }
    $m = [regex]::Match("$t", '^\\\\([^\\]+)')
    if ($m.Success) { $hostsToTest[$m.Groups[1].Value.ToLower()] = $true } else { $hostsToTest["$t".ToLower()] = $true }
}
$hostResults = @{}
$nasHosts = @()
foreach ($h in @($hostsToTest.Keys | Sort-Object)) {
    $isIp = ($h -match '^\d{1,3}(\.\d{1,3}){3}$')
    $ips = @()
    if ($isIp) { $ips = @($h) }
    else { $ips = @(Invoke-Safe { [System.Net.Dns]::GetHostAddresses($h) | ForEach-Object { $_.IPAddressToString } } @()) }
    $resolved = ($ips.Count -gt 0)
    $ping = $null; $p445 = $false; $p139 = $false; $web = @()
    if ($resolved) {
        $ping = Test-PingHost $h
        $p445 = Test-TcpPort $h 445
        if (-not $p445) { $p139 = Test-TcpPort $h 139 }
        foreach ($port in @(80, 443, 5000, 5001, 8080)) { if (Test-TcpPort $h $port 800) { $web += $port } }
    }
    $dialect = @($conns | Where-Object { $_.Server -eq $h }) | Select-Object -First 1
    $res = [ordered]@{
        Host = $h; Aufgeloest = $resolved; IPs = $ips; Ping_ms = $ping; Port445 = $p445; Port139 = $p139; WebOberflaechePorts = $web
        SmbDialekt = $(if ($dialect) { $dialect.Dialekt } else { $null })
        AnmeldungGespeichert = (@($creds | Where-Object { $_ -ieq $h }).Count -gt 0)
    }
    $hostResults[$h] = $res
    $nasHosts += $res

    if (-not $resolved) { Add-Finding $f 'NAS_NAME_UNRESOLVED' 'kritisch' ("Name '{0}' laesst sich nicht aufloesen" -f $h) }
    elseif ($null -eq $ping -and -not $p445 -and $web.Count -eq 0) { Add-Finding $f 'NAS_UNREACHABLE' 'kritisch' ("{0} ({1}) antwortet weder auf Ping noch auf SMB/Web-Ports" -f $h, ($ips -join ',')) }
    elseif (-not $p445) { Add-Finding $f 'NAS_SMB_PORT_CLOSED' 'kritisch' ("{0} ist erreichbar (Ping {1}ms, Web-Ports {2}), aber Port 445 ist zu" -f $h, $ping, ($web -join ',')) }
    if ($dialect -and "$($dialect.Dialekt)" -match '^1') { Add-Finding $f 'NAS_SMB1_IN_USE' 'warnung' ("{0} spricht nur SMB {1}" -f $h, $dialect.Dialekt) }
}
$d.NasHosts = $nasHosts

# ---- check every drive (only when SMB port answers, otherwise Test-Path blocks for a long time)
$brokenDrives = @()
foreach ($dr in $drives) {
    $m = [regex]::Match("$($dr.Pfad)", '^\\\\([^\\]+)')
    if (-not $m.Success) { continue }
    $hr = $hostResults[$m.Groups[1].Value.ToLower()]
    if ($hr -and $hr.Port445) {
        if ($tu.IsCurrentUser) { $dr.Erreichbar = [bool](Invoke-Safe { Test-Path -LiteralPath $dr.Pfad -ErrorAction Stop } $false) }
        else { $dr.Erreichbar = $null }
    } else { $dr.Erreichbar = $false }
    if ($dr.Erreichbar -eq $false -or ("$($dr.StatusLautWindows)" -and "$($dr.StatusLautWindows)" -ne 'OK')) {
        $brokenDrives += $dr
        if ($hr -and $hr.Port445) {
            Add-Finding $f 'NAS_DRIVE_ACCESS' 'warnung' ("{0} -> {1}: Server erreichbar, Zugriff schlaegt fehl (Status {2}, Benutzer '{3}', Anmeldung gespeichert: {4})" -f $dr.Laufwerk, $dr.Pfad, $dr.StatusLautWindows, $dr.Benutzer, $hr.AnmeldungGespeichert)
        }
    }
}
$d.Netzlaufwerke = @($drives)
if (-not $tu.IsCurrentUser) { $notes += 'Shell laeuft unter anderem Konto: Zugriff auf Netzlaufwerke des angemeldeten Benutzers nicht direkt pruefbar.' }
if ($isAdmin -and $tu.IsCurrentUser -and $drives.Count -gt 0 -and -not $d.SMB.EnableLinkedConnections) {
    $notes += 'Erhoehte Shell: Netzlaufwerke des Benutzers sind hier evtl. nicht verbunden (getrennte Anmeldesitzung); UNC-Pfade testen.'
}

# ---- context findings that explain typical NAS trouble
$hasNas = ($hostsToTest.Count -gt 0)
if ($hasNas) {
    $public = @($profiles | Where-Object { $_.Kategorie -eq 'Public' })
    if ($public.Count -gt 0) { Add-Finding $f 'NET_PROFILE_PUBLIC' 'warnung' ("Netzwerk '{0}' ist als Oeffentlich eingestuft" -f (@($public | ForEach-Object { $_.Name }) -join ', ')) }
    $discOff = @(@('fdPHost', 'FDResPub') | Where-Object { $svcState.Contains($_) -and $svcState[$_].Start -eq 'Disabled' })
    if ($discOff.Count -gt 0) { Add-Finding $f 'NET_DISCOVERY_OFF' 'hinweis' ("Deaktiviert: {0}" -f ($discOff -join ', ')) }
    if ($brokenDrives.Count -gt 0 -and $build -ge 26100) {
        Add-Finding $f 'NAS_WIN11_24H2_HARDENING' 'hinweis' ("Build {0}: SMB-Signierung erforderlich={1}, unsichere Gastanmeldung erlaubt={2}" -f $build, $d.SMB.SignierungErforderlich, $d.SMB.UnsichereGastanmeldung)
    }
    if ($smb1On) { Add-Finding $f 'NAS_SMB1_CLIENT_ON' 'hinweis' ("SMB1-Client ist aktiv (Feature={0}, Treiberstart={1})" -f $smb1Feature, $smb1Driver) }
    if (@($up | Where-Object { $_.WLAN }).Count -gt 0 -and $upLan.Count -eq 0) {
        Add-Finding $f 'NAS_OVER_WIFI' 'hinweis' 'NAS-Zugriff laeuft ueber WLAN (Tempo und Stabilitaet begrenzt).'
    }
} else {
    $notes += 'Keine Netzlaufwerke gefunden. NAS gezielt pruefen: -NasTarget \\nas\freigabe oder IP.'
}

$k = [ordered]@{ Internet = $internetOk; Netzlaufwerke = $drives.Count; NetzlaufwerkeDefekt = $brokenDrives.Count; NasHosts = $nasHosts.Count }
New-ModuleResult -Module 'network' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
