# Converts <session>\Bericht.md into a printable Bericht.html (and optionally a PDF through Edge). ASCII only.
# Supports the Markdown subset used by the report: headings, tables, bullet lists, paragraphs, **bold**, `code`, ---.
#
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\report\Export-Report.ps1 [-SessionDir <dir>] [-Pdf] [-CopyToDesktop]
[CmdletBinding()]
param(
    [string]$SessionDir = '',
    [string]$File = 'Bericht.md',
    [switch]$Pdf,
    [switch]$CopyToDesktop
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'lib') 'Common.ps1')

$session = Get-SessionDir -SessionDir $SessionDir
$src = Join-Path $session $File
if (-not (Test-Path -LiteralPath $src)) { Write-Host ("Nicht gefunden: {0}" -f $src); exit 1 }
$md = Get-Content -LiteralPath $src -Raw -Encoding UTF8
$md = [regex]::Replace($md, '(?s)<!--.*?-->', '')

function ConvertTo-HtmlText {
    param([string]$Text)
    $t = $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
    $t = [regex]::Replace($t, '\*\*(.+?)\*\*', '<strong>$1</strong>')
    $t = [regex]::Replace($t, '`([^`]+)`', '<code>$1</code>')
    return $t
}

$html = New-Object System.Text.StringBuilder
$title = 'PC-Support-Bericht'
$inList = $false; $inTable = $false; $tableRow = 0
$para = New-Object System.Collections.ArrayList

function Close-Blocks {
    if ($para.Count -gt 0) { [void]$html.AppendLine('<p>' + (ConvertTo-HtmlText ($para -join ' ')) + '</p>'); $para.Clear() }
    if ($script:inList) { [void]$html.AppendLine('</ul>'); $script:inList = $false }
    if ($script:inTable) { [void]$html.AppendLine('</tbody></table>'); $script:inTable = $false; $script:tableRow = 0 }
}

foreach ($raw in ($md -split "`r?`n")) {
    $line = $raw.TrimEnd()
    if (-not $line.Trim()) { Close-Blocks; continue }
    if ($line -match '^(#{1,4})\s+(.*)$') {
        Close-Blocks
        $level = $Matches[1].Length
        if ($level -eq 1) { $title = $Matches[2] }
        [void]$html.AppendLine(("<h{0}>{1}</h{0}>" -f $level, (ConvertTo-HtmlText $Matches[2])))
        continue
    }
    if ($line -match '^-{3,}$') { Close-Blocks; [void]$html.AppendLine('<hr>'); continue }
    if ($line.TrimStart().StartsWith('|')) {
        if ($para.Count -gt 0 -or $inList) { Close-Blocks }
        $cells = @($line.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
        if (@($cells | Where-Object { $_ -notmatch '^:?-{3,}:?$' }).Count -eq 0) { continue }   # separator row
        if (-not $inTable) { [void]$html.AppendLine('<table><tbody>'); $inTable = $true; $tableRow = 0 }
        $tag = $(if ($tableRow -eq 0 -and @($cells | Where-Object { $_ }).Count -gt 0) { 'th' } else { 'td' })
        if ($tableRow -eq 0 -and $tag -eq 'td') { $tableRow++; continue }   # empty header row of the key/value table
        [void]$html.AppendLine('<tr>' + ((@($cells | ForEach-Object { "<$tag>" + (ConvertTo-HtmlText $_) + "</$tag>" })) -join '') + '</tr>')
        $tableRow++
        continue
    }
    if ($line -match '^\s*[-*]\s+(.*)$') {
        if ($para.Count -gt 0 -or $inTable) { Close-Blocks }
        if (-not $inList) { [void]$html.AppendLine('<ul>'); $inList = $true }
        [void]$html.AppendLine('<li>' + (ConvertTo-HtmlText $Matches[1]) + '</li>')
        continue
    }
    if ($inList -or $inTable) { Close-Blocks }
    [void]$para.Add($line.Trim())
}
Close-Blocks

$css = @'
body { font-family: "Segoe UI", Arial, sans-serif; font-size: 11pt; line-height: 1.45; color: #1c1c1c; max-width: 920px; margin: 24px auto; padding: 0 16px; }
h1 { font-size: 20pt; border-bottom: 2px solid #1c1c1c; padding-bottom: 6px; }
h2 { font-size: 13.5pt; margin-top: 26px; border-bottom: 1px solid #bbb; padding-bottom: 3px; }
table { border-collapse: collapse; width: 100%; margin: 8px 0 14px; font-size: 10pt; }
th, td { border: 1px solid #c8c8c8; padding: 5px 8px; text-align: left; vertical-align: top; }
th { background: #efefef; }
tr { page-break-inside: avoid; }
code { background: #f1f1f1; padding: 1px 4px; font-size: 9.5pt; }
hr { border: 0; border-top: 1px solid #bbb; margin: 24px 0 8px; }
@media print { body { margin: 0; max-width: none; } }
'@

$doc = "<!doctype html>`n<html lang=`"de`"><head><meta charset=`"utf-8`"><title>" + (ConvertTo-HtmlText $title) + "</title>`n<style>`n" + $css + "`n</style></head>`n<body>`n" + $html.ToString() + "</body></html>`n"
$target = Join-Path $session ([System.IO.Path]::GetFileNameWithoutExtension($File) + '.html')
Write-TextFile -Path $target -Text $doc
Write-Host ("HTML geschrieben: {0}" -f $target)
$outputs = @($target)

if ($Pdf) {
    $candidates = @()
    foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ($base) { $candidates += ($base + '\Microsoft\Edge\Application\msedge.exe') }
    }
    $edge = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($edge) {
        $pdfPath = [System.IO.Path]::ChangeExtension($target, '.pdf')
        $uri = (New-Object System.Uri($target)).AbsoluteUri
        # own profile folder: otherwise headless Edge hands over to an already running Edge and writes nothing
        $profileDir = Join-Path ([System.IO.Path]::GetTempPath()) ('pc-support-edge-' + [guid]::NewGuid().ToString('N'))
        $r = Invoke-Exe $edge ("--headless --disable-gpu --no-first-run --user-data-dir=`"{0}`" --no-pdf-header-footer --print-to-pdf=`"{1}`" `"{2}`"" -f $profileDir, $pdfPath, $uri) 90
        Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $pdfPath) { Write-Host ("PDF geschrieben: {0}" -f $pdfPath); $outputs += $pdfPath }
        else { Write-Host ("PDF-Erzeugung fehlgeschlagen (ExitCode {0}). HTML im Browser oeffnen und als PDF drucken." -f $r.ExitCode) }
    } else { Write-Host 'Microsoft Edge nicht gefunden: HTML im Browser oeffnen und als PDF drucken.' }
}

if ($CopyToDesktop) {
    $tu = Get-TargetUser
    $desktop = Join-Path $tu.ProfilePath 'Desktop'
    if (Test-Path -LiteralPath $desktop) {
        foreach ($o in $outputs) {
            $name = 'PC-Support-Bericht ' + (Get-Date -Format 'yyyy-MM-dd') + [System.IO.Path]::GetExtension($o)
            Copy-Item -LiteralPath $o -Destination (Join-Path $desktop $name) -Force
            Write-Host ("Kopie fuer den Kunden: {0}" -f (Join-Path $desktop $name))
        }
    } else { Write-Host 'Desktop des Benutzers nicht gefunden (OneDrive-Umleitung?): Bericht von Hand uebergeben.' }
}
