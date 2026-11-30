# Read-only: everything that starts with Windows (Run keys, startup folders, tasks, services). ASCII only.
[CmdletBinding()]
param()

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$f = New-FindingList
$notes = @()
$tu = Get-TargetUser
$hive = $tu.HiveRoot
$hints = Read-JsonFile (Join-Path $SupportConfigDir 'autostart-hinweise.json')

function Get-ApprovedState {
    # Task Manager stores enable/disable here: first byte even = enabled, odd = disabled.
    param([string]$ApprovedPath, [string]$Name)
    $b = Get-RegValue $ApprovedPath $Name
    if ($null -eq $b) { return $true }
    $bytes = @($b)
    if ($bytes.Count -lt 1) { return $true }
    return (([int]$bytes[0] % 2) -eq 0)
}

function Get-Einstufung {
    param([string]$Name, [string]$Command, [string]$Publisher)
    $text = "$Name $Command $Publisher"
    if ($hints -and $hints.regeln) {
        foreach ($r in $hints.regeln) {
            if ($text -match $r.muster) { return [pscustomobject]@{ Einstufung = "$($r.einstufung)"; Hinweis = "$($r.hinweis)" } }
        }
    }
    return [pscustomobject]@{ Einstufung = 'unbekannt'; Hinweis = '' }
}

function Get-Flags {
    param([string]$ExePath)
    $flags = @()
    if (-not $ExePath) { return $flags }
    if ($ExePath -match '\\AppData\\Local\\Temp\\|\\Windows\\Temp\\|\\Users\\Public\\|\\ProgramData\\[^\\]+\.(exe|bat|cmd|vbs|js)$') { $flags += 'ungewoehnlicher_pfad' }
    if ($ExePath -match '\.(vbs|js|bat|cmd|ps1|scr)$') { $flags += 'skript' }
    $exists = Invoke-Safe { Test-Path -LiteralPath $ExePath } $false
    if (-not $exists) {
        if ($ExePath -match '^[A-Za-z]:\\') { $flags += 'datei_fehlt' }
    } elseif ($ExePath -match '\.(exe|dll|scr)$') {
        $sig = Invoke-Safe { (Get-AuthenticodeSignature -LiteralPath $ExePath -ErrorAction Stop).Status.ToString() }
        if ($sig -and $sig -ne 'Valid') { $flags += ('signatur_' + $sig) }
    }
    return $flags
}

$items = New-Object System.Collections.ArrayList

function Add-StartupEntry {
    param([string]$Name, [string]$Command, [string]$Location, [bool]$Enabled, [string]$Art)
    $exe = Get-ExePathFromCommand $Command
    $pub = Get-FileCompany $exe
    $e = Get-Einstufung $Name $Command $pub
    [void]$items.Add([pscustomobject][ordered]@{
            Name = $Name; Ort = $Location; Art = $Art; Aktiv = $Enabled; Befehl = $Command; Datei = $exe
            Hersteller = $pub; Einstufung = $e.Einstufung; Hinweis = $e.Hinweis; Auffaellig = @(Get-Flags $exe)
        })
}

# ---- registry Run keys
$approvedLM = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
$approvedCU = $hive + '\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
$runKeys = @(
    @{ Loc = 'HKLM_Run'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = ($approvedLM + '\Run') },
    @{ Loc = 'HKLM_Run32'; Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = ($approvedLM + '\Run32') },
    @{ Loc = 'HKCU_Run'; Path = ($hive + '\Software\Microsoft\Windows\CurrentVersion\Run'); Approved = ($approvedCU + '\Run') }
)
foreach ($rk in $runKeys) {
    $key = Invoke-Safe { Get-Item -LiteralPath $rk.Path -ErrorAction Stop }
    if (-not $key) { continue }
    foreach ($vn in @($key.GetValueNames())) {
        if (-not $vn) { continue }
        $cmd = "$($key.GetValue($vn))"
        Add-StartupEntry -Name $vn -Command $cmd -Location $rk.Loc -Enabled (Get-ApprovedState $rk.Approved $vn) -Art 'Registry'
    }
}

# ---- startup folders
$folders = @(
    @{ Loc = 'UserFolder'; Path = (Join-Path $tu.ProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'); Approved = ($approvedCU + '\StartupFolder') }
)
if ($env:ProgramData) {
    $folders += @{ Loc = 'CommonFolder'; Path = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'); Approved = ($approvedLM + '\StartupFolder') }
}
$shell = Invoke-Safe { New-Object -ComObject WScript.Shell }
foreach ($fo in $folders) {
    foreach ($file in @(Invoke-Safe { Get-ChildItem -LiteralPath $fo.Path -File -Force -ErrorAction Stop } @())) {
        if ($file.Name -eq 'desktop.ini') { continue }
        $target = $file.FullName
        if ($file.Extension -eq '.lnk' -and $shell) {
            $t = Invoke-Safe { $shell.CreateShortcut($file.FullName).TargetPath }
            if ($t) { $target = $t }
        }
        Add-StartupEntry -Name $file.Name -Command ('"' + $target + '"') -Location $fo.Loc -Enabled (Get-ApprovedState $fo.Approved $file.Name) -Art 'Autostart-Ordner'
    }
}

# ---- scheduled tasks (non-Microsoft, enabled)
$tasks = @()
foreach ($t in @(Invoke-Safe { Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } } @())) {
    $trig = @($t.Triggers | ForEach-Object { "$($_.CimClass.CimClassName)" -replace 'MSFT_Task', '' -replace 'Trigger', '' })
    $act = @($t.Actions | ForEach-Object { ("{0} {1}" -f $_.Execute, $_.Arguments).Trim() })
    $exe = Get-ExePathFromCommand ($act | Select-Object -First 1)
    $atLogon = (@($trig | Where-Object { $_ -match 'Logon|Boot' }).Count -gt 0)
    $tasks += [pscustomobject][ordered]@{
        Name = "$($t.TaskName)"; Pfad = "$($t.TaskPath)"; Status = "$($t.State)"; Ausloeser = $trig; BeiAnmeldung = $atLogon
        Aktion = $act; Autor = "$($t.Author)"; Auffaellig = @(Get-Flags $exe)
    }
}

# ---- auto-start services not from Microsoft
$services = @()
foreach ($s in @(Get-Cim Win32_Service -Filter "StartMode='Auto'")) {
    $exe = Get-ExePathFromCommand "$($s.PathName)"
    $company = Get-FileCompany $exe
    if ("$company" -match 'Microsoft') { continue }
    if ("$exe" -match '\\Windows\\System32\\svchost\.exe$') { continue }
    $e = Get-Einstufung "$($s.DisplayName)" "$($s.PathName)" $company
    $services += [pscustomobject][ordered]@{
        Name = "$($s.Name)"; Anzeigename = "$($s.DisplayName)"; Status = "$($s.State)"; Hersteller = $company; Datei = $exe
        Einstufung = $e.Einstufung; Hinweis = $e.Hinweis
    }
}

# ---- findings
$active = @($items | Where-Object { $_.Aktiv })
$entbehrlich = @($active | Where-Object { $_.Einstufung -eq 'entbehrlich' })
$unbekannt = @($active | Where-Object { $_.Einstufung -eq 'unbekannt' -or $_.Einstufung -eq 'pruefen' })
$suspicious = @($items | Where-Object { @($_.Auffaellig | Where-Object { $_ -eq 'ungewoehnlicher_pfad' -or $_ -like 'signatur_*' -or $_ -eq 'skript' }).Count -gt 0 })
$broken = @($items | Where-Object { $_.Auffaellig -contains 'datei_fehlt' })
$suspTasks = @($tasks | Where-Object { $_.Status -ne 'Disabled' -and @($_.Auffaellig | Where-Object { $_ -eq 'ungewoehnlicher_pfad' -or $_ -eq 'skript' }).Count -gt 0 })

if ($entbehrlich.Count -gt 0) {
    Add-Finding $f 'STARTUP_UNNEEDED' 'warnung' ("{0} entbehrliche Autostarts aktiv: {1}" -f $entbehrlich.Count, (@($entbehrlich | ForEach-Object { $_.Name }) -join ', ')) @($entbehrlich | Select-Object Name, Ort, Hinweis)
}
if ($active.Count -ge (Get-Threshold 'autostartWarnAnzahl' 8)) {
    Add-Finding $f 'STARTUP_MANY' 'warnung' ("{0} aktive Autostart-Eintraege, davon {1} nicht eingestuft" -f $active.Count, $unbekannt.Count)
}
if ($suspicious.Count -gt 0) {
    Add-Finding $f 'STARTUP_SUSPICIOUS' 'warnung' (@($suspicious | ForEach-Object { "{0} [{1}] {2}" -f $_.Name, ($_.Auffaellig -join '+'), $_.Datei }) -join ' | ')
}
if ($broken.Count -gt 0) {
    Add-Finding $f 'STARTUP_BROKEN' 'hinweis' ("Ziel fehlt: {0}" -f (@($broken | ForEach-Object { $_.Name }) -join ', '))
}
if ($suspTasks.Count -gt 0) {
    Add-Finding $f 'TASKS_SUSPICIOUS' 'warnung' (@($suspTasks | ForEach-Object { "{0}: {1}" -f $_.Name, ($_.Aktion -join ' ; ') }) -join ' | ')
}
if ($services.Count -ge (Get-Threshold 'fremddiensteWarnAnzahl' 15)) {
    Add-Finding $f 'SERVICES_MANY' 'hinweis' ("{0} automatisch startende Dienste von Drittanbietern" -f $services.Count)
}

$d = [ordered]@{
    Autostart = @($items)
    Aufgaben  = @($tasks)
    Dienste   = @($services)
}
$k = [ordered]@{ AutostartAktiv = $active.Count; AutostartEntbehrlich = $entbehrlich.Count; FremdDiensteAuto = $services.Count }
New-ModuleResult -Module 'startup' -Data $d -Findings $f -Kennzahlen $k -Notes $notes
