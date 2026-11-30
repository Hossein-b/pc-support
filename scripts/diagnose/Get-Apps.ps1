# Read-only: installed programs, usage evidence (Prefetch + UserAssist), bloatware / end-of-life software.
# Usage data is a heuristic: 'unbekannt' never means 'unused'. Nothing is uninstalled here. ASCII only.
[CmdletBinding()]
param()

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$tu = Get-TargetUser
$unusedDays = [int](Get-Threshold 'appUngenutztTage' 180)
$rules = Read-JsonFile (Join-Path $SupportConfigDir 'bloatware.json')

# ---- usage evidence 1: Prefetch (last run per exe name, needs admin)
$lastRun = @{}
function Set-LastRun {
    param([string]$Key, [datetime]$When)
    if (-not $Key) { return }
    $k = $Key.ToUpper()
    if (-not $lastRun.ContainsKey($k) -or $lastRun[$k] -lt $When) { $lastRun[$k] = $When }
}
$prefetchOk = $false
if ($env:WINDIR) {
    $pfFiles = @(Invoke-Safe { Get-ChildItem -LiteralPath (Join-Path $env:WINDIR 'Prefetch') -Filter '*.pf' -ErrorAction Stop } @())
    foreach ($pf in $pfFiles) {
        $m = [regex]::Match($pf.Name, '^(.+)-[0-9A-F]{8}\.pf$', 'IgnoreCase')
        if ($m.Success) { Set-LastRun $m.Groups[1].Value $pf.LastWriteTime }
    }
    $prefetchOk = ($pfFiles.Count -gt 0)
}
if (-not $prefetchOk) { $notes += 'Prefetch nicht lesbar (Adminrechte noetig oder deaktiviert): Nutzungsdaten nur aus UserAssist.' }

# ---- usage evidence 2: UserAssist of the logged-on user (ROT13 names, FILETIME at offset 60)
function ConvertFrom-Rot13 {
    param([string]$Text)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        if ($c -ge 65 -and $c -le 90) { $c = (($c - 65 + 13) % 26) + 65 }
        elseif ($c -ge 97 -and $c -le 122) { $c = (($c - 97 + 13) % 26) + 97 }
        [void]$sb.Append([char]$c)
    }
    return $sb.ToString()
}
$uaRoot = $tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist'
$uaCount = 0
foreach ($guidKey in @(Invoke-Safe { Get-ChildItem -LiteralPath $uaRoot -ErrorAction Stop } @())) {
    $countKey = Invoke-Safe { Get-Item -LiteralPath ($guidKey.PSPath + '\Count') -ErrorAction Stop }
    if (-not $countKey) { continue }
    foreach ($vn in @($countKey.GetValueNames())) {
        $data = $countKey.GetValue($vn)
        if (-not ($data -is [byte[]]) -or $data.Length -lt 68) { continue }
        $ft = [System.BitConverter]::ToInt64($data, 60)
        if ($ft -le 0) { continue }
        $when = Invoke-Safe { [datetime]::FromFileTime($ft) }
        if (-not $when) { continue }
        $name = ConvertFrom-Rot13 $vn
        $leaf = ($name -split '[\\/]')[-1]
        if ($leaf -match '\.exe$') { Set-LastRun $leaf $when; $uaCount++ }
        elseif ($name -match '^([A-Za-z0-9\.\-]+_[a-z0-9]{13})!') { Set-LastRun $Matches[1] $when; $uaCount++ }
    }
}

# ---- installed programs (registry, never Win32_Product)
$roots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    ($tu.HiveRoot + '\Software\Microsoft\Windows\CurrentVersion\Uninstall')
)
$genericExe = '^(UNINS.*|UNINSTALL.*|SETUP|INSTALL.*|UPDATE.*|UPDATER|HELPER|CRASH.*|.*CRASHPAD.*|NOTIFICATION.*|ELEVAT.*)\.EXE$'
$apps = New-Object System.Collections.ArrayList
$seen = @{}
$now = Get-Date
foreach ($root in $roots) {
    foreach ($key in @(Invoke-Safe { Get-ChildItem -LiteralPath $root -ErrorAction Stop } @())) {
        $p = Invoke-Safe { Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop }
        if (-not $p -or -not $p.DisplayName) { continue }
        if ($p.SystemComponent -eq 1 -or $p.ParentKeyName -or $p.ReleaseType -match 'Update|Hotfix') { continue }
        if ("$($p.DisplayName)" -match '^(Security )?Update for|\(KB\d+\)') { continue }
        $id = Split-Path -Leaf $key.Name
        $dedupe = "$($p.DisplayName)|$($p.DisplayVersion)"
        if ($seen.ContainsKey($dedupe)) { continue }
        $seen[$dedupe] = $true

        $installDate = $null
        if ("$($p.InstallDate)" -match '^\d{8}$') {
            $installDate = Invoke-Safe { [datetime]::ParseExact("$($p.InstallDate)", 'yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture) }
        }
        # exe names that belong to this program
        $exeNames = @()
        $loc = "$($p.InstallLocation)".Trim('"', ' ')
        if ($loc -and $loc.Length -gt 3 -and (Invoke-Safe { Test-Path -LiteralPath $loc } $false)) {
            $exeNames = @(Invoke-Safe { Get-ChildItem -LiteralPath $loc -Filter '*.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 80 | ForEach-Object { $_.Name } } @())
        }
        if ($exeNames.Count -eq 0 -and $p.DisplayIcon) {
            $icon = ("$($p.DisplayIcon)" -split ',')[0].Trim('"', ' ')
            if ($icon -match '\.exe$') { $exeNames = @(Split-Path -Leaf $icon) }
        }
        $last = $null
        foreach ($en in $exeNames) {
            $u = "$en".ToUpper()
            if ($u -match $genericExe) { continue }
            if ($lastRun.ContainsKey($u) -and ($null -eq $last -or $lastRun[$u] -gt $last)) { $last = $lastRun[$u] }
        }
        $nutzung = 'unbekannt'
        if ($last) {
            $days = ($now - $last).TotalDays
            if ($days -le 30) { $nutzung = 'aktiv' }
            elseif ($days -le $unusedDays) { $nutzung = 'gelegentlich' }
            else { $nutzung = 'lange_nicht' }
        }
        $kategorie = $null; $grund = $null
        if ($rules -and $rules.regeln) {
            foreach ($r in $rules.regeln) {
                if ("$($p.DisplayName)" -match $r.muster) { $kategorie = "$($r.kategorie)"; $grund = "$($r.grund)"; break }
            }
        }
        $isMsi = ($p.WindowsInstaller -eq 1 -or "$($p.UninstallString)" -match 'msiexec')
        [void]$apps.Add([pscustomobject][ordered]@{
                Name = "$($p.DisplayName)"; Version = "$($p.DisplayVersion)"; Hersteller = "$($p.Publisher)"
                InstalliertAm = (ConvertTo-Iso $installDate); GroesseMB = $(if ($p.EstimatedSize) { [math]::Round([double]$p.EstimatedSize / 1024, 0) } else { $null })
                ZuletztGenutzt = (ConvertTo-Iso $last); Nutzung = $nutzung; Kategorie = $kategorie; Grund = $grund
                Id = $id; Msi = $isMsi; StillDeinstallierbar = [bool]($p.QuietUninstallString -or $isMsi)
            })
    }
}

# ---- store apps of the current user (listing only)
$appx = @()
foreach ($a in @(Invoke-Safe { Get-AppxPackage -ErrorAction Stop | Where-Object { -not $_.IsFramework -and "$($_.SignatureKind)" -ne 'System' -and -not $_.NonRemovable } } @())) {
    $fam = "$($a.PackageFamilyName)".ToUpper()
    $last = $null
    if ($lastRun.ContainsKey($fam)) { $last = $lastRun[$fam] }
    $appx += [ordered]@{ Name = "$($a.Name)"; Version = "$($a.Version)"; Paket = "$($a.PackageFullName)"; ZuletztGenutzt = (ConvertTo-Iso $last) }
}

# ---- findings
$oldEnough = $now.AddDays(-$unusedDays)
$unused = @($apps | Where-Object { $_.Nutzung -eq 'lange_nicht' -and -not $_.Kategorie })
$bloat = @($apps | Where-Object { $_.Kategorie -eq 'bloatware' -or $_.Kategorie -eq 'pup' })
$eol = @($apps | Where-Object { $_.Kategorie -eq 'eol' })
$check = @($apps | Where-Object { $_.Kategorie -eq 'pruefen' })
$neverSeen = @($apps | Where-Object { $_.Nutzung -eq 'unbekannt' -and $_.InstalliertAm -and ([datetime]$_.InstalliertAm) -lt $oldEnough -and $_.GroesseMB -ge 200 -and -not $_.Kategorie })

if ($eol.Count -gt 0) {
    Add-Finding $f 'APPS_EOL' 'warnung' (@($eol | ForEach-Object { "{0} {1}" -f $_.Name, $_.Version }) -join ', ') @($eol | Select-Object Name, Version, Grund)
}
if ($bloat.Count -gt 0) {
    Add-Finding $f 'APPS_BLOAT' 'warnung' (@($bloat | ForEach-Object { $_.Name }) -join ', ') @($bloat | Select-Object Name, Kategorie, Grund)
}
if ($check.Count -gt 0) {
    Add-Finding $f 'APPS_CHECK' 'hinweis' (@($check | ForEach-Object { $_.Name }) -join ', ') @($check | Select-Object Name, Grund)
}
if ($unused.Count -gt 0) {
    $top = @($unused | Sort-Object GroesseMB -Descending | Select-Object -First 12)
    Add-Finding $f 'APPS_UNUSED' 'hinweis' ("{0} Programme seit ueber {1} Tagen nicht gestartet: {2}" -f $unused.Count, $unusedDays, (@($top | ForEach-Object { "{0} ({1} MB)" -f $_.Name, $_.GroesseMB }) -join ', ')) @($unused | Select-Object Name, ZuletztGenutzt, GroesseMB)
}
if ($neverSeen.Count -gt 0) {
    Add-Finding $f 'APPS_NO_USAGE_DATA' 'hinweis' ("Grosse Programme ohne Nutzungsspur: {0}" -f (@($neverSeen | Sort-Object GroesseMB -Descending | Select-Object -First 8 | ForEach-Object { "{0} ({1} MB)" -f $_.Name, $_.GroesseMB }) -join ', '))
}

$d = [ordered]@{
    Programme = @($apps | Sort-Object Name)
    StoreApps = $appx
    Nutzungsquellen = [ordered]@{ Prefetch = $prefetchOk; UserAssistEintraege = $uaCount; SchwelleTage = $unusedDays }
}
$k = [ordered]@{ Programme = $apps.Count; LangeNichtGenutzt = $unused.Count; Bloatware = $bloat.Count; EolSoftware = $eol.Count }
New-ModuleResult -Module 'apps' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
