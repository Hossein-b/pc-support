# Junk categories shared by diagnose/Get-Storage.ps1 and actions/Clear-Junk.ps1.
# Requires Common.ps1 to be dot-sourced first. ASCII only.

function Get-JunkCategories {
    # Stufe 1 = safe standard cleanup, Stufe 2 = needs individual approval.
    # MinAgeDays protects files of running installers / recent crash dumps.
    $win = $env:WINDIR
    if (-not $win) { $win = 'C:\Windows' }
    $pd = $env:ProgramData
    if (-not $pd) { $pd = 'C:\ProgramData' }
    $sys = $env:SystemDrive
    if (-not $sys) { $sys = 'C:' }
    $profiles = @(Get-UserProfileDirs)

    $userTemp = @(); $userWer = @(); $userDumps = @(); $browser = @()
    foreach ($p in $profiles) {
        $local = Join-Path $p 'AppData\Local'
        $userTemp += (Join-Path $local 'Temp')
        $userWer += (Join-Path $local 'Microsoft\Windows\WER')
        $userDumps += (Join-Path $local 'CrashDumps')
        $roots = @(
            (Join-Path $local 'Google\Chrome\User Data'),
            (Join-Path $local 'Microsoft\Edge\User Data'),
            (Join-Path $local 'BraveSoftware\Brave-Browser\User Data'),
            (Join-Path $local 'Vivaldi\User Data')
        )
        foreach ($root in $roots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            $profDirs = @(Invoke-Safe { Get-ChildItem -LiteralPath $root -Directory -ErrorAction Stop | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } } @())
            foreach ($pdir in $profDirs) {
                foreach ($leaf in @('Cache', 'Code Cache', 'GPUCache')) {
                    $browser += (Join-Path $pdir.FullName $leaf)
                }
            }
        }
        $ff = Join-Path $local 'Mozilla\Firefox\Profiles'
        if (Test-Path -LiteralPath $ff) {
            foreach ($pdir in @(Invoke-Safe { Get-ChildItem -LiteralPath $ff -Directory -ErrorAction Stop } @())) {
                $browser += (Join-Path $pdir.FullName 'cache2')
            }
        }
        $browser += (Join-Path $local 'Opera Software\Opera Stable\Cache')
    }

    $cats = @(
        [pscustomobject]@{ Id = 'user_temp'; Stufe = 1; MinAgeDays = 2; Handler = 'files'; Filter = '*'
            Paths = $userTemp; Info = 'Temp-Ordner aller Benutzerprofile' },
        [pscustomobject]@{ Id = 'win_temp'; Stufe = 1; MinAgeDays = 2; Handler = 'files'; Filter = '*'
            Paths = @((Join-Path $win 'Temp')); Info = 'Windows\Temp' },
        [pscustomobject]@{ Id = 'wer'; Stufe = 1; MinAgeDays = 7; Handler = 'files'; Filter = '*'
            Paths = @((Join-Path $pd 'Microsoft\Windows\WER\ReportArchive'), (Join-Path $pd 'Microsoft\Windows\WER\ReportQueue')) + $userWer
            Info = 'Windows-Fehlerberichte' },
        [pscustomobject]@{ Id = 'dumps'; Stufe = 1; MinAgeDays = 14; Handler = 'files'; Filter = '*'
            Paths = @((Join-Path $win 'Minidump'), (Join-Path $win 'MEMORY.DMP'), (Join-Path $win 'LiveKernelReports')) + $userDumps
            Info = 'Absturzabbilder (aelter als 14 Tage)' },
        [pscustomobject]@{ Id = 'win_logs'; Stufe = 1; MinAgeDays = 30; Handler = 'files'; Filter = 'CbsPersist*'
            Paths = @((Join-Path $win 'Logs\CBS')); Info = 'Alte CBS-Protokolle' },
        [pscustomobject]@{ Id = 'delivery_opt'; Stufe = 1; MinAgeDays = 0; Handler = 'delivery_opt'; Filter = '*'
            Paths = @((Join-Path $win 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'))
            Info = 'Cache der Uebermittlungsoptimierung' },
        [pscustomobject]@{ Id = 'wu_download'; Stufe = 2; MinAgeDays = 0; Handler = 'wu_download'; Filter = '*'
            Paths = @((Join-Path $win 'SoftwareDistribution\Download'))
            Info = 'Windows-Update-Downloadcache (nicht bei ausstehendem Neustart)' },
        [pscustomobject]@{ Id = 'browser_cache'; Stufe = 2; MinAgeDays = 0; Handler = 'browser_cache'; Filter = '*'
            Paths = $browser; Info = 'Browser-Cache (keine Cookies, Passwoerter, Verlaeufe); Browser muss geschlossen sein' },
        [pscustomobject]@{ Id = 'recycle_bin'; Stufe = 2; MinAgeDays = 0; Handler = 'recycle_bin'; Filter = '*'
            Paths = @(($sys + '\$Recycle.Bin')); Info = 'Papierkorb (Kunde fragen)' },
        [pscustomobject]@{ Id = 'component_store'; Stufe = 2; MinAgeDays = 0; Handler = 'component_store'; Filter = '*'
            Paths = @(); Info = 'WinSxS-Komponentenspeicher bereinigen (DISM, dauert 5-30 Minuten)' },
        [pscustomobject]@{ Id = 'windows_old'; Stufe = 2; MinAgeDays = 0; Handler = 'windows_old'; Filter = '*'
            Paths = @(($sys + '\Windows.old'), ($sys + '\$WINDOWS.~BT'), ($sys + '\$WINDOWS.~WS'))
            Info = 'Alte Windows-Installation (kein Zurueck zur Vorversion mehr moeglich)' }
    )
    return $cats
}

function Test-SafeJunkPath {
    # Second safety net: only paths that clearly are cache/temp locations may be cleaned by the file walker.
    param([string]$Path)
    if (-not $Path -or $Path.Length -lt 10) { return $false }
    $p = $Path.TrimEnd('\', '/')
    $patterns = @(
        '[\\/]Temp$', '[\\/]Cache$', '[\\/]Code Cache$', '[\\/]GPUCache$', '[\\/]cache2$',
        '[\\/]WER([\\/](ReportArchive|ReportQueue))?$', '[\\/]CrashDumps$', '[\\/]Minidump$', '[\\/]MEMORY\.DMP$',
        '[\\/]LiveKernelReports$', '[\\/]Logs[\\/]CBS$', '[\\/]SoftwareDistribution[\\/]Download$',
        '[\\/]DeliveryOptimization[\\/]Cache$'
    )
    foreach ($pat in $patterns) {
        if ($p -match $pat) { return $true }
    }
    return $false
}

function Remove-JunkTree {
    # Deletes files (older than MinAgeDays) below $Path, then empty sub folders. The root itself stays.
    # Locked files are skipped. Junctions/symlinks are never followed and never removed.
    param([string]$Path, [int]$MinAgeDays = 0, [string]$Filter = '*', [switch]$Simulate)
    $r = [ordered]@{ Path = $Path; Deleted = 0; Bytes = [long]0; Skipped = 0; Refused = $false }
    if (-not (Test-SafeJunkPath $Path)) { $r.Refused = $true; return [pscustomobject]$r }
    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]$r }
    $cutoff = (Get-Date).AddDays(-$MinAgeDays)

    $item = Invoke-Safe { Get-Item -LiteralPath $Path -Force -ErrorAction Stop }
    # the root itself must not be a junction/symlink either
    if ($item -and (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) { $r.Refused = $true; return [pscustomobject]$r }
    if ($item -and -not $item.PSIsContainer) {
        if ($MinAgeDays -le 0 -or (Get-FileStamp $item) -lt $cutoff) {
            $len = [long]$item.Length
            if ($Simulate) { $r.Deleted = 1; $r.Bytes = $len }
            else {
                try { $item.Delete(); $r.Deleted = 1; $r.Bytes = $len } catch { $r.Skipped = 1 }
            }
        }
        return [pscustomobject]$r
    }

    $dirs = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push((New-Object System.IO.DirectoryInfo($Path)))
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        [void]$dirs.Add($dir)
        try {
            foreach ($fi in $dir.GetFiles($Filter)) {
                if ($MinAgeDays -gt 0 -and (Get-FileStamp $fi) -ge $cutoff) { continue }
                $len = $fi.Length
                if ($Simulate) { $r.Deleted++; $r.Bytes += $len; continue }
                try {
                    if ($fi.IsReadOnly) { $fi.IsReadOnly = $false }
                    $fi.Delete()
                    $r.Deleted++; $r.Bytes += $len
                } catch { $r.Skipped++ }
            }
        } catch { }
        try {
            foreach ($sub in $dir.GetDirectories()) {
                if (($sub.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) { $stack.Push($sub) }
            }
        } catch { }
    }
    if (-not $Simulate -and $Filter -eq '*') {
        # deepest first; never the root (index 0)
        for ($i = $dirs.Count - 1; $i -ge 1; $i--) {
            $d = $dirs[$i]
            try {
                if ($MinAgeDays -gt 0 -and $d.LastWriteTime -ge $cutoff) { continue }
                if (@($d.GetFileSystemInfos()).Count -eq 0) { $d.Delete() }
            } catch { }
        }
    }
    return [pscustomobject]$r
}
