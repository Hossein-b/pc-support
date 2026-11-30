# Builds <session>\Bericht-Entwurf.md from the diagnose results and the action log. ASCII only.
# All German wording comes from vorlagen\Bericht.md and config\befunde.de.json; this script only fills in data.
# Claude then copies the draft to Bericht.md and writes the prose parts (marked with <!-- CLAUDE: ... -->).
#
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\report\New-Report.ps1 [-SessionDir <dir>]
[CmdletBinding()]
param(
    [string]$SessionDir = ''
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$template = Get-Content -LiteralPath (Join-Path (Join-Path $SupportRepoRoot 'vorlagen') 'Bericht.md') -Raw -Encoding UTF8
$catalog = Read-JsonFile (Join-Path $SupportConfigDir 'befunde.de.json')
$meta = Read-JsonFile (Join-Path $session 'sitzung.json')
$bv = Read-JsonFile (Join-Path $session 'befunde-vorher.json')
$bn = Read-JsonFile (Join-Path $session 'befunde-nachher.json')
$kv = Read-JsonFile (Join-Path $session 'kennzahlen-vorher.json')
$kn = Read-JsonFile (Join-Path $session 'kennzahlen-nachher.json')
$inv = Read-JsonFile (Join-Path (Join-Path (Join-Path $session 'raw') 'vorher') 'inventory.json')
$actions = @(Read-ActionLog -SessionDir $session)

if (-not $bv) { Write-Host 'Keine befunde-vorher.json im Sitzungsordner: zuerst scripts\Invoke-Diagnose.ps1 ausfuehren.'; exit 1 }

function Format-Cell {
    param($Text, [int]$Max = 0)
    $t = "$Text" -replace '\r?\n', ' ' -replace '\|', '/' -replace '\s+', ' '
    $t = $t.Trim()
    if ($Max -gt 0 -and $t.Length -gt $Max) { $t = $t.Substring(0, $Max).TrimEnd() + ' ...' }
    if (-not $t) { $t = '-' }
    return $t
}
function Get-Text {
    param([string]$Group, [string]$Key)
    if ($catalog -and $catalog.texte) {
        $g = $catalog.texte.PSObject.Properties[$Group]
        if ($g) { $p = $g.Value.PSObject.Properties[$Key]; if ($p) { return "$($p.Value)" } }
    }
    return $Key
}
function Get-Prop {
    param($Object, [string]$Path)
    $cur = $Object
    foreach ($part in ($Path -split '\.')) {
        if ($null -eq $cur) { return $null }
        $p = $cur.PSObject.Properties[$part]
        if (-not $p) { return $null }
        $cur = $p.Value
    }
    return $cur
}

# ---- header
$d = $(if ($inv) { $inv.Data } else { $null })
$geraet = Format-Cell ("{0} {1} ({2}), S/N {3}" -f (Get-Prop $d 'Geraet.Hersteller'), (Get-Prop $d 'Geraet.Modell'), (Get-Prop $d 'Geraet.Typ'), (Get-Prop $d 'Geraet.Seriennummer'))
$windows = Format-Cell ("{0}, Version {1}, Build {2}, Support: {3}" -f (Get-Prop $d 'Windows.Name'), (Get-Prop $d 'Windows.Version'), (Get-Prop $d 'Windows.Build'), (Get-Prop $d 'Windows.SupportStatus'))
$ausstattung = Format-Cell ("{0}; {1} GB RAM; Systemlaufwerk {2} {3} GB ({4})" -f (Get-Prop $d 'CPU.Name'), (Get-Prop $d 'RAM.GesamtGB'), (Get-Prop $d 'Systemdisk.MediaType'), (Get-Prop $d 'Systemdisk.SizeGB'), (Get-Prop $d 'Systemdisk.Model'))

# ---- findings: state compared with the second run
$afterIds = @{}
if ($bn) { foreach ($b in @($bn.Befunde)) { $afterIds["$($b.Id)"] = $b } }
$rows = @()
foreach ($b in @($bv.Befunde)) {
    if ("$($b.Id)" -like 'CTX_*' -or "$($b.Id)" -eq 'DIAG_MODULE_FAILED') { continue }
    $stand = '-'
    if ($bn) { $stand = $(if ($afterIds.ContainsKey("$($b.Id)")) { 'offen' } else { 'behoben' }) }
    $rows += ("| {0} | {1} | {2} | {3} | {4} |" -f (Get-Text 'schwere' "$($b.Schwere)"), (Format-Cell $b.Bereich), (Format-Cell $b.Titel), (Format-Cell $b.Nachweis 160), $stand)
}
if ($bn) {
    $beforeIds = @{}
    foreach ($b in @($bv.Befunde)) { $beforeIds["$($b.Id)"] = $true }
    foreach ($b in @($bn.Befunde)) {
        if ($beforeIds.ContainsKey("$($b.Id)") -or "$($b.Id)" -like 'CTX_*' -or "$($b.Id)" -eq 'DIAG_MODULE_FAILED') { continue }
        $rows += ("| {0} | {1} | {2} | {3} | {4} |" -f (Get-Text 'schwere' "$($b.Schwere)"), (Format-Cell $b.Bereich), (Format-Cell $b.Titel), (Format-Cell $b.Nachweis 160), 'neu')
    }
}
if ($rows.Count -eq 0) { $rows += '| - | - | - | - | - |' }

# ---- actions
$done = @(); $open = @()
foreach ($a in $actions) {
    if ("$($a.Status)" -eq 'durchgefuehrt') {
        $done += ("| {0} | {1} | {2} | {3} |" -f (Format-Cell $a.Bereich), (Format-Cell $a.Aktion 120), (Format-Cell $a.Details 200), (Format-Cell $a.Rueckgaengig 140))
    } else {
        $open += ("| {0} | {1} | {2} | {3} |" -f (Format-Cell $a.Bereich), (Format-Cell $a.Aktion 120), (Get-Text 'status' "$($a.Status)"), (Format-Cell $a.Details 220))
    }
}
if ($done.Count -eq 0) { $done += '| - | - | - | - |' }
if ($open.Count -eq 0) { $open += '| - | - | - | - |' }

# ---- key figures
$kRows = @()
if ($catalog -and $catalog.texte -and $catalog.texte.kennzahlen) {
    foreach ($p in $catalog.texte.kennzahlen.PSObject.Properties) {
        $before = Get-Prop $kv $p.Name
        $after = Get-Prop $kn $p.Name
        if ($null -eq $before -and $null -eq $after) { continue }
        $kRows += ("| {0} | {1} | {2} |" -f $p.Value, (Format-Cell $before), (Format-Cell $after))
    }
}
if ($kRows.Count -eq 0) { $kRows += '| - | - | - |' }

# ---- recommendations = findings that are still open (after the second run, otherwise all)
$source = $(if ($bn) { @($bn.Befunde) } else { @($bv.Befunde) })
$rec = @()
foreach ($b in $source) {
    if ("$($b.Id)" -like 'CTX_*' -or "$($b.Id)" -eq 'DIAG_MODULE_FAILED' -or -not $b.Empfehlung) { continue }
    $rec += ("- **{0}** ({1}): {2}" -f (Format-Cell $b.Titel), (Get-Text 'schwere' "$($b.Schwere)"), (Format-Cell $b.Empfehlung))
}
if ($rec.Count -eq 0) { $rec += '-' }

function Get-CountText {
    param($Befunde)
    if (-not $Befunde) { return '-' }
    return ("{0} kritisch / {1} Warnungen / {2} Hinweise" -f $Befunde.Anzahl.kritisch, $Befunde.Anzahl.warnung, $Befunde.Anzahl.hinweis)
}

$map = [ordered]@{
    '{{HOSTNAME}}'             = $(if ($meta) { "$($meta.Hostname)" } else { Get-HostNameSafe })
    '{{DATUM}}'                = $(if ($meta -and $meta.Datum) { "$($meta.Datum)" } else { (Get-Date -Format 'yyyy-MM-dd') })
    '{{KUNDE}}'                = $(if ($meta -and $meta.Kunde) { Format-Cell $meta.Kunde } else { '-' })
    '{{BENUTZER}}'             = $(if ($meta -and $meta.Benutzer) { Format-Cell $meta.Benutzer } else { '-' })
    '{{GERAET}}'               = $geraet
    '{{WINDOWS}}'              = $windows
    '{{AUSSTATTUNG}}'          = $ausstattung
    '{{GERAETEKLASSE}}'        = (Format-Cell (Get-Prop $d 'Geraeteklasse'))
    '{{ANZAHL_VORHER}}'        = (Get-CountText $bv)
    '{{ANZAHL_NACHHER}}'       = (Get-CountText $bn)
    '{{BEFUNDE_ZEILEN}}'       = ($rows -join "`n")
    '{{DURCHGEFUEHRT_ZEILEN}}' = ($done -join "`n")
    '{{OFFEN_ZEILEN}}'         = ($open -join "`n")
    '{{KENNZAHLEN_ZEILEN}}'    = ($kRows -join "`n")
    '{{EMPFEHLUNGEN_LISTE}}'   = ($rec -join "`n")
}
$out = $template
foreach ($k in $map.Keys) { $out = $out.Replace($k, "$($map[$k])") }

$target = Join-Path $session 'Bericht-Entwurf.md'
Write-TextFile -Path $target -Text $out
Write-Host ("Entwurf geschrieben: {0}" -f $target)
Write-Host 'Naechster Schritt: nach Bericht.md kopieren, CLAUDE-Kommentare durch Text ersetzen, kuerzen, dann scripts\report\Export-Report.ps1.'
