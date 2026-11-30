# Common helpers for all support scripts.
# RULES FOR THIS REPO: ASCII only in .ps1 files, compatible with Windows PowerShell 5.1,
# every data source wrapped so that a failing query never aborts a script.
# Usage: . (Join-Path $PSScriptRoot '..\lib\Common.ps1')   (dot-source)

# Console output as UTF-8 so that umlauts from the JSON catalogs survive when the output is captured.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$SupportRepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$SupportConfigDir = Join-Path $SupportRepoRoot 'config'

# ---------------------------------------------------------------- basics

function Test-IsWindowsHost {
    return ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
}

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return [bool]$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Invoke-Safe {
    # Runs a script block; returns $Default instead of throwing.
    param([scriptblock]$Script, $Default = $null)
    # Emits nothing (not $null) on failure without default, so @(Invoke-Safe {...}) is an empty array.
    $ErrorActionPreference = 'Stop'
    try { & $Script } catch { if ($null -ne $Default) { $Default } }
}

function Get-Cim {
    param([string]$Class, [string]$Namespace = 'root\cimv2', [string]$Filter = '')
    try {
        $p = @{ ClassName = $Class; Namespace = $Namespace; ErrorAction = 'Stop'; OperationTimeoutSec = 60 }
        if ($Filter) { $p['Filter'] = $Filter }
        Get-CimInstance @p
    } catch { }   # emits nothing, so @(Get-Cim ...) is an empty array on failure
}

function Get-RegValue {
    param([string]$Path, [string]$Name, $Default = $null)
    try {
        $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        $v = $item.$Name
        if ($null -eq $v) { return $Default }
        return $v
    } catch { return $Default }
}

function ConvertTo-Iso {
    param($Date)
    if ($null -eq $Date) { return $null }
    try { return ([datetime]$Date).ToString('yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) } catch { return $null }
}

function ConvertTo-GB {
    param($Bytes, [int]$Digits = 1)
    if ($null -eq $Bytes) { return $null }
    return [math]::Round(([double]$Bytes) / 1GB, $Digits)
}

function ConvertTo-MB {
    param($Bytes, [int]$Digits = 0)
    if ($null -eq $Bytes) { return $null }
    return [math]::Round(([double]$Bytes) / 1MB, $Digits)
}

function Get-HostNameSafe {
    if ($env:COMPUTERNAME) { return $env:COMPUTERNAME }
    return [System.Environment]::MachineName
}

# ---------------------------------------------------------------- json / config

function Read-JsonFile {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Write-JsonFile {
    param([string]$Path, $Object, [int]$Depth = 12)
    $json = ConvertTo-Json -InputObject $Object -Depth $Depth
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json, $enc)
}

function Write-TextFile {
    param([string]$Path, [string]$Text)
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

$script:SupportThresholds = $null
function Get-Threshold {
    # Reads config/schwellwerte.json (optional). Falls back to $Default.
    param([string]$Name, $Default)
    if ($null -eq $script:SupportThresholds) {
        $t = Read-JsonFile (Join-Path $SupportConfigDir 'schwellwerte.json')
        if ($null -eq $t) { $t = New-Object psobject }
        $script:SupportThresholds = $t
    }
    $p = $script:SupportThresholds.PSObject.Properties[$Name]
    if ($p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

# ---------------------------------------------------------------- findings

function New-FindingList {
    return ,(New-Object System.Collections.ArrayList)
}

function Add-Finding {
    # Id must exist in config/befunde.de.json (title + recommendation live there).
    param(
        [System.Collections.ArrayList]$List,
        [string]$Id,
        [ValidateSet('kritisch', 'warnung', 'hinweis')][string]$Severity,
        [string]$Evidence = '',
        $Data = $null
    )
    [void]$List.Add([pscustomobject][ordered]@{ Id = $Id; Severity = $Severity; Evidence = $Evidence; Data = $Data })
}

function New-ModuleResult {
    param([string]$Module, $Data, [System.Collections.ArrayList]$Findings, $Kennzahlen = $null, $Notes = $null)
    if ($null -eq $Kennzahlen) { $Kennzahlen = [ordered]@{} }
    return [pscustomobject][ordered]@{
        Module     = $Module
        Collected  = (ConvertTo-Iso (Get-Date))
        IsAdmin    = (Test-IsAdmin)
        Kennzahlen = $Kennzahlen
        Findings   = @($Findings)
        Notes      = @($Notes | Where-Object { $_ })
        Data       = $Data
    }
}

# ---------------------------------------------------------------- session / action log

function Get-SessionDir {
    # One folder per machine and day: berichte/<HOST>/<yyyy-MM-dd>
    param([string]$SessionDir = '')
    if (-not $SessionDir) {
        $base = Join-Path $SupportRepoRoot 'berichte'
        $SessionDir = Join-Path (Join-Path $base (Get-HostNameSafe)) (Get-Date -Format 'yyyy-MM-dd')
    }
    if (-not (Test-Path -LiteralPath $SessionDir)) {
        [void](New-Item -ItemType Directory -Path $SessionDir -Force -WhatIf:$false -Confirm:$false)
    }
    return (Resolve-Path -LiteralPath $SessionDir).Path
}

function Add-ActionLog {
    # Appends one line to <session>/aktionen.jsonl. Status values:
    #   durchgefuehrt | blockiert | uebersprungen | fehlgeschlagen
    param(
        [string]$SessionDir,
        [string]$Aktion,
        [ValidateSet('durchgefuehrt', 'blockiert', 'uebersprungen', 'fehlgeschlagen')][string]$Status,
        [string]$Details = '',
        [string]$Bereich = '',
        [int]$Stufe = 0,
        [string]$Rueckgaengig = '',
        $Daten = $null
    )
    if ($WhatIfPreference) {
        # -WhatIf runs must not leave entries that would later show up in the customer report
        Write-Host ("[SIMULATION] {0} -> {1}: {2}" -f $Aktion, $Status, $Details)
        return
    }
    $dir = Get-SessionDir -SessionDir $SessionDir
    $entry = [ordered]@{
        Zeit         = (ConvertTo-Iso (Get-Date))
        Bereich      = $Bereich
        Aktion       = $Aktion
        Status       = $Status
        Stufe        = $Stufe
        Details      = $Details
        Rueckgaengig = $Rueckgaengig
        Daten        = $Daten
    }
    $line = ConvertTo-Json -InputObject $entry -Depth 6 -Compress
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::AppendAllText((Join-Path $dir 'aktionen.jsonl'), $line + "`n", $enc)
    $color = 'Gray'
    if ($Status -eq 'durchgefuehrt') { $color = 'Green' }
    elseif ($Status -eq 'blockiert' -or $Status -eq 'fehlgeschlagen') { $color = 'Yellow' }
    Write-Host ("[{0}] {1}: {2}" -f $Status.ToUpper(), $Aktion, $Details) -ForegroundColor $color
}

function Read-ActionLog {
    param([string]$SessionDir)
    $path = Join-Path $SessionDir 'aktionen.jsonl'
    $list = New-Object System.Collections.ArrayList
    if (Test-Path -LiteralPath $path) {
        foreach ($line in (Get-Content -LiteralPath $path -Encoding UTF8)) {
            if ($line -and $line.Trim()) {
                try { [void]$list.Add(($line | ConvertFrom-Json)) } catch { }
            }
        }
    }
    return $list.ToArray()   # use as @(Read-ActionLog ...)
}

function Assert-AdminOrBlock {
    # For action scripts: logs a blocked action and returns $false when not elevated.
    param([string]$SessionDir, [string]$Aktion, [string]$Bereich = '', [int]$Stufe = 1)
    if (Test-IsAdmin) { return $true }
    Add-ActionLog -SessionDir $SessionDir -Aktion $Aktion -Status blockiert -Bereich $Bereich -Stufe $Stufe `
        -Details 'Keine Administratorrechte in dieser Sitzung (Start-Support.cmd als Administrator starten).'
    return $false
}

# ---------------------------------------------------------------- target user (the person sitting at the PC)

function Get-TargetUser {
    # When the shell is elevated with a different account than the logged-on user, HKCU, %TEMP%,
    # mapped drives etc. belong to the admin account. This resolves the interactive user instead.
    $r = [ordered]@{
        Name = $null; Sid = $null; ProfilePath = $null; HiveRoot = 'HKCU:'
        ProcessUser = $null; IsCurrentUser = $true; HiveLoaded = $true
    }
    $procUser = Invoke-Safe { [Security.Principal.WindowsIdentity]::GetCurrent().Name }
    $procSid = Invoke-Safe { [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    if (-not $procUser) { $procUser = [System.Environment]::UserName }
    $r.ProcessUser = $procUser

    $console = $null
    $cs = Get-Cim Win32_ComputerSystem
    if ($cs -and $cs.UserName) { $console = [string]$cs.UserName }
    if (-not $console) {
        $ex = @(Get-Cim Win32_Process -Filter "Name='explorer.exe'") | Select-Object -First 1
        if ($ex) {
            $o = Invoke-Safe { Invoke-CimMethod -InputObject $ex -MethodName GetOwner -ErrorAction Stop }
            if ($o -and $o.User) { $console = ('{0}\{1}' -f $o.Domain, $o.User) }
        }
    }
    if (-not $console) { $console = $procUser }

    $sid = Invoke-Safe {
        (New-Object System.Security.Principal.NTAccount($console)).Translate([System.Security.Principal.SecurityIdentifier]).Value
    }
    if (-not $sid) { $sid = $procSid; $console = $procUser }

    $r.Name = $console
    $r.Sid = $sid
    if ($sid -and $procSid -and ($sid -ne $procSid)) { $r.IsCurrentUser = $false }

    if ($sid) {
        $hive = 'Registry::HKEY_USERS\' + $sid
        if (Invoke-Safe { Test-Path -LiteralPath $hive } $false) { $r.HiveRoot = $hive }
        elseif (-not $r.IsCurrentUser) { $r.HiveLoaded = $false }
        $r.ProfilePath = Get-RegValue ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $sid) 'ProfileImagePath'
    }
    if (-not $r.ProfilePath) { $r.ProfilePath = $env:USERPROFILE }
    if (-not $r.ProfilePath) { $r.ProfilePath = [System.Environment]::GetFolderPath('UserProfile') }
    return [pscustomobject]$r
}

function Get-UserProfileDirs {
    # All real user profiles (S-1-5-21-*) with existing folders.
    $out = New-Object System.Collections.ArrayList
    $keys = Invoke-Safe { Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop } @()
    foreach ($k in @($keys)) {
        $sid = Split-Path -Leaf $k.Name
        if ($sid -notlike 'S-1-5-21-*') { continue }
        $p = Get-RegValue $k.PSPath 'ProfileImagePath'
        if ($p -and (Test-Path -LiteralPath $p)) { [void]$out.Add([string]$p) }
    }
    if ($out.Count -eq 0 -and $env:USERPROFILE) { [void]$out.Add($env:USERPROFILE) }
    return $out.ToArray()   # use as @(Get-UserProfileDirs)
}

# ---------------------------------------------------------------- processes

function Invoke-Exe {
    # Runs a console program with timeout, returns ExitCode/StdOut/StdErr/TimedOut. Never throws.
    param([string]$FilePath, [string]$Arguments = '', [int]$TimeoutSec = 120, [System.Text.Encoding]$Encoding = $null)
    $r = [ordered]@{ ExitCode = $null; StdOut = ''; StdErr = ''; TimedOut = $false; Error = $null }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        if ($Encoding) { $psi.StandardOutputEncoding = $Encoding; $psi.StandardErrorEncoding = $Encoding }
        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        [void]$p.Start()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            $r.TimedOut = $true
            try { $p.Kill() } catch { }
        }
        if ($outTask.Wait(5000)) { $r.StdOut = [string]$outTask.Result }
        if ($errTask.Wait(5000)) { $r.StdErr = [string]$errTask.Result }
        try { $r.ExitCode = $p.ExitCode } catch { }
    } catch {
        $r.Error = "$_"
    }
    return [pscustomobject]$r
}

function Get-TextTail {
    param([string]$Text, [int]$Lines = 25)
    if (-not $Text) { return '' }
    $all = @($Text -split "`r?`n" | Where-Object { $_ -and $_.Trim() })
    if ($all.Count -le $Lines) { return ($all -join "`n") }
    return ($all[($all.Count - $Lines)..($all.Count - 1)] -join "`n")
}

# ---------------------------------------------------------------- file system (never follows junctions)

function Get-FileStamp {
    # Age of a file for cleanup decisions: the NEWER of creation and last write time.
    # Files unpacked by an installer keep an old write time but have a fresh creation time.
    param($Info)
    if ($Info.CreationTime -gt $Info.LastWriteTime) { return $Info.CreationTime }
    return $Info.LastWriteTime
}

function Get-DirStats {
    # Size and file count below $Path. With -MinAgeDays only files older than that are counted.
    param([string]$Path, [int]$MinAgeDays = 0, [string]$Filter = '*')
    $bytes = [long]0; $files = 0
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Bytes = [long]0; Files = 0; Exists = $false }
    }
    $cutoff = (Get-Date).AddDays(-$MinAgeDays)
    $item = Invoke-Safe { Get-Item -LiteralPath $Path -Force -ErrorAction Stop }
    if ($item -and -not $item.PSIsContainer) {
        if ($MinAgeDays -le 0 -or (Get-FileStamp $item) -lt $cutoff) { $bytes = [long]$item.Length; $files = 1 }
        return [pscustomobject]@{ Bytes = $bytes; Files = $files; Exists = $true }
    }
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object System.IO.DirectoryInfo($Path)))
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try {
            foreach ($fi in $dir.GetFiles($Filter)) {
                if ($MinAgeDays -le 0 -or (Get-FileStamp $fi) -lt $cutoff) { $bytes += $fi.Length; $files++ }
            }
        } catch { }
        try {
            foreach ($sub in $dir.GetDirectories()) {
                if (($sub.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) { $stack.Push($sub) }
            }
        } catch { }
    }
    return [pscustomobject]@{ Bytes = $bytes; Files = $files; Exists = $true }
}

function Get-SystemDiskInfo {
    # Media type of the disk that holds the Windows volume: SSD | HDD | Unbekannt
    $r = [ordered]@{ MediaType = 'Unbekannt'; BusType = $null; Model = $null; DiskNumber = $null; SizeGB = $null; Health = $null }
    $drive = $env:SystemDrive
    if (-not $drive) { return [pscustomobject]$r }
    $letter = $drive.TrimEnd(':')
    $part = Invoke-Safe { Get-Partition -DriveLetter $letter -ErrorAction Stop | Select-Object -First 1 }
    if ($part) {
        $r.DiskNumber = $part.DiskNumber
        $pd = Invoke-Safe { Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$($part.DiskNumber)" } | Select-Object -First 1 }
        if ($pd) {
            $mt = "$($pd.MediaType)"
            if ($mt -eq 'SSD' -or $mt -eq '4') { $r.MediaType = 'SSD' }
            elseif ($mt -eq 'HDD' -or $mt -eq '3') { $r.MediaType = 'HDD' }
            $r.BusType = "$($pd.BusType)"
            if ($r.BusType -eq 'NVMe' -or $r.BusType -eq '17') { $r.MediaType = 'SSD' }
            $r.Model = "$($pd.FriendlyName)"
            $r.SizeGB = ConvertTo-GB $pd.Size 0
            $r.Health = "$($pd.HealthStatus)"
        }
    }
    return [pscustomobject]$r
}

function Get-ExePathFromCommand {
    # Extracts the executable path from a command line (quoted or unquoted), expands %VARS%.
    param([string]$Command)
    if (-not $Command) { return $null }
    $c = [System.Environment]::ExpandEnvironmentVariables($Command.Trim())
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 1) { return $c.Substring(1, $end - 1) }
    }
    $m = [regex]::Match($c, '^(.+?\.(exe|com|bat|cmd|vbs|js|ps1|lnk|scr))(\s|$)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    return ($c -split '\s+')[0]
}

function Get-FileCompany {
    param([string]$Path)
    if (-not $Path) { return $null }
    return (Invoke-Safe { (Get-Item -LiteralPath $Path -ErrorAction Stop).VersionInfo.CompanyName })
}
