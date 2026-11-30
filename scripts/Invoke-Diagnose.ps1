# Runs all read-only diagnose modules and writes the results into the session folder:
#   berichte/<HOST>/<Datum>/raw/<Phase>/<modul>.json   full data per module
#   berichte/<HOST>/<Datum>/befunde-<Phase>.json       all findings with German title/recommendation
#   berichte/<HOST>/<Datum>/kennzahlen-<Phase>.json    key figures for the before/after comparison
#   berichte/<HOST>/<Datum>/sitzung.json               session meta data
# Changes nothing on the machine. ASCII only.
#
# Examples:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Phase nachher -Quick
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Module network -NasTarget \\nas\daten
[CmdletBinding()]
param(
    [ValidateSet('vorher', 'nachher')][string]$Phase = 'vorher',
    # inventory performance startup apps storage security network updates health (comma separated, default: all)
    [string[]]$Module = @(),
    [string]$SessionDir = '',
    [string]$Kunde = '',
    [string[]]$NasTarget = @(),
    [switch]$Quick,    # skips the Windows Update online search
    [switch]$Deep      # additionally: profile folder sizes, component store analysis
)

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$rawDir = Join-Path (Join-Path $session 'raw') $Phase
if (-not (Test-Path -LiteralPath $rawDir)) { [void](New-Item -ItemType Directory -Path $rawDir -Force) }
$diagDir = Join-Path $PSScriptRoot 'diagnose'
$catalog = Read-JsonFile (Join-Path $SupportConfigDir 'befunde.de.json')

$scripts = [ordered]@{
    inventory = 'Get-Inventory.ps1'; performance = 'Get-Performance.ps1'; startup = 'Get-Startup.ps1'
    apps = 'Get-Apps.ps1'; storage = 'Get-Storage.ps1'; security = 'Get-Security.ps1'
    network = 'Get-Network.ps1'; updates = 'Get-Updates.ps1'; health = 'Get-Health.ps1'
}

# powershell.exe -File passes "a,b" as ONE string, so lists are split here.
$Module = @($Module | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
if ($Module.Count -eq 0) { $Module = @($scripts.Keys) }
$unknown = @($Module | Where-Object { -not $scripts.Contains($_) })
if ($unknown.Count -gt 0) { Write-Host ("Unbekanntes Modul: {0}. Erlaubt: {1}" -f ($unknown -join ', '), (@($scripts.Keys) -join ', ')); exit 1 }
$NasTarget = @($NasTarget | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$allFindings = New-Object System.Collections.ArrayList
$kenn = [ordered]@{}
$moduleStatus = [ordered]@{}
$started = Get-Date
Write-Host ("== Diagnose ({0}) auf {1} - Admin: {2} ==" -f $Phase, (Get-HostNameSafe), (Test-IsAdmin))

foreach ($name in $scripts.Keys) {
    if ($Module -notcontains $name) { continue }
    $path = Join-Path $diagDir $scripts[$name]
    $args2 = @{}
    if ($name -eq 'network' -and $NasTarget.Count -gt 0) { $args2['NasTarget'] = $NasTarget }
    if ($name -eq 'updates' -and $Quick) { $args2['SkipOnlineSearch'] = $true }
    if ($name -eq 'storage' -and $Deep) { $args2['Deep'] = $true }
    $t0 = Get-Date
    Write-Host ("-> {0} ..." -f $name) -NoNewline
    $res = $null; $err = $null
    try { $res = & $path @args2 | Select-Object -Last 1 } catch { $err = "$($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
    $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 0)
    if ($null -eq $res -or $err) {
        Write-Host (" FEHLER nach {0}s: {1}" -f $secs, $err) -ForegroundColor Yellow
        $moduleStatus[$name] = [ordered]@{ Ok = $false; Sekunden = $secs; Fehler = $err }
        [void]$allFindings.Add([pscustomobject][ordered]@{ Id = 'DIAG_MODULE_FAILED'; Severity = 'hinweis'; Evidence = ("Modul {0}: {1}" -f $name, $err); Data = $null; Module = $name })
        continue
    }
    Write-JsonFile -Path (Join-Path $rawDir ($name + '.json')) -Object $res
    Write-Host (" ok ({0}s, {1} Befunde)" -f $secs, @($res.Findings).Count)
    $moduleStatus[$name] = [ordered]@{ Ok = $true; Sekunden = $secs; Befunde = @($res.Findings).Count; Hinweise = @($res.Notes) }
    $kenn[$name] = $res.Kennzahlen
    foreach ($fi in @($res.Findings)) {
        [void]$allFindings.Add([pscustomobject][ordered]@{ Id = $fi.Id; Severity = $fi.Severity; Evidence = $fi.Evidence; Data = $fi.Data; Module = $name })
    }
}

# ---- enrich findings with the German catalog texts
$rank = @{ kritisch = 0; warnung = 1; hinweis = 2 }
$enriched = @()
foreach ($fi in @($allFindings | Sort-Object { $rank["$($_.Severity)"] }, Module, Id)) {
    $c = $null
    if ($catalog -and $catalog.befunde) {
        $prop = $catalog.befunde.PSObject.Properties[$fi.Id]
        if ($prop) { $c = $prop.Value }
    }
    $enriched += [ordered]@{
        Id = $fi.Id; Schwere = $fi.Severity; Modul = $fi.Module
        Bereich = $(if ($c) { $c.bereich } else { $fi.Module })
        Titel = $(if ($c) { $c.titel } else { $fi.Id })
        Nachweis = $fi.Evidence
        Empfehlung = $(if ($c) { $c.empfehlung } else { '' })
        Aktion = $(if ($c) { $c.aktion } else { '' })
        Stufe = $(if ($c) { $c.stufe } else { $null })
        Daten = $fi.Data
    }
}
# a partial run (-Module ...) keeps the findings of the modules that were not run again
$bfPath = Join-Path $session ("befunde-{0}.json" -f $Phase)
$bfOld = Read-JsonFile $bfPath
if ($bfOld -and $Module.Count -lt $scripts.Count) {
    $keep = @($bfOld.Befunde | Where-Object { $_ -and ($Module -notcontains "$($_.Modul)") })
    $enriched = @(@($keep) + @($enriched) | Sort-Object { $rank["$($_.Schwere)"] }, { "$($_.Modul)" }, { "$($_.Id)" })
}
$counts = [ordered]@{
    kritisch = @($enriched | Where-Object { $_.Schwere -eq 'kritisch' }).Count
    warnung  = @($enriched | Where-Object { $_.Schwere -eq 'warnung' }).Count
    hinweis  = @($enriched | Where-Object { $_.Schwere -eq 'hinweis' }).Count
}
$kenn['befunde'] = $counts

Write-JsonFile -Path $bfPath -Object ([ordered]@{ Phase = $Phase; Erstellt = (ConvertTo-Iso (Get-Date)); Anzahl = $counts; Befunde = $enriched })

# key figures: merge so that a partial re-run (-Module ...) keeps the other modules
$kennPath = Join-Path $session ("kennzahlen-{0}.json" -f $Phase)
$kennOld = Read-JsonFile $kennPath
if ($kennOld -and $Module.Count -lt $scripts.Count) {
    $merged = [ordered]@{}
    foreach ($p in $kennOld.PSObject.Properties) { $merged[$p.Name] = $p.Value }
    foreach ($key in $kenn.Keys) { $merged[$key] = $kenn[$key] }
    $kenn = $merged
}
Write-JsonFile -Path $kennPath -Object $kenn

# ---- session file (created once, updated per run)
$sessionPath = Join-Path $session 'sitzung.json'
$meta = Read-JsonFile $sessionPath
$tu = Get-TargetUser
$s = [ordered]@{
    Hostname = Get-HostNameSafe
    Kunde = $Kunde
    Datum = (Get-Date -Format 'yyyy-MM-dd')
    Begonnen = (ConvertTo-Iso $started)
    Benutzer = $tu.Name
    Laeufe = @()
}
if ($meta) {
    if (-not $Kunde -and $meta.Kunde) { $s.Kunde = $meta.Kunde }
    if ($meta.Begonnen) { $s.Begonnen = $meta.Begonnen }
    $s.Laeufe = @($meta.Laeufe)
}
$s.Laeufe = @($s.Laeufe) + @([ordered]@{ Phase = $Phase; Zeit = (ConvertTo-Iso (Get-Date)); Admin = (Test-IsAdmin); Module = $moduleStatus })
Write-JsonFile -Path $sessionPath -Object $s

# ---- console summary (this is what Claude reads first)
Write-Host ''
Write-Host ("== Befunde: {0} kritisch, {1} Warnungen, {2} Hinweise ==" -f $counts.kritisch, $counts.warnung, $counts.hinweis)
foreach ($e in $enriched) {
    $tag = switch ($e.Schwere) { 'kritisch' { '[KRITISCH]' } 'warnung' { '[WARNUNG] ' } default { '[Hinweis] ' } }
    $ev = "$($e.Nachweis)"
    if ($ev.Length -gt 300) { $ev = $ev.Substring(0, 300) + ' ...' }
    Write-Host ("{0} {1} ({2}): {3}" -f $tag, $e.Titel, $e.Id, $ev)
}
Write-Host ''
Write-Host ("Sitzungsordner: {0}" -f $session)
Write-Host ("Details: raw\{0}\<modul>.json | Befunde: befunde-{0}.json | Kennzahlen: kennzahlen-{0}.json" -f $Phase)
Write-Host ("Dauer: {0}s" -f [math]::Round(((Get-Date) - $started).TotalSeconds, 0))
