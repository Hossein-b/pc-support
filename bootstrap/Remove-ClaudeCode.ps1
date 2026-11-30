# Cleanup after the visit: removes the technician's login and - only if we installed it - Claude Code itself.
# Run through Abschluss.cmd AFTER Claude Code was closed. ASCII only.
# Paths as documented at https://code.claude.com/docs/en/setup (uninstall) and .../authentication.
[CmdletBinding()]
param(
    [switch]$KeepInstall   # only remove the login, keep the program (e.g. for a follow-up visit)
)

$marker = Join-Path $env:USERPROFILE '.pc-support-claude-installiert'
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$cred = Join-Path $claudeDir '.credentials.json'

if (Get-Process -Name claude -ErrorAction SilentlyContinue) {
    Write-Host 'Claude Code laeuft noch. Bitte zuerst beenden (/exit) und Abschluss.cmd erneut starten.' -ForegroundColor Yellow
    exit 1
}

function Remove-PathQuiet {
    param([string]$Path)
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        try { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop; Write-Host ("entfernt: {0}" -f $Path) }
        catch { Write-Host ("NICHT entfernt: {0} ({1})" -f $Path, $_.Exception.Message) -ForegroundColor Yellow }
    }
}

# 1) the login always goes
Remove-PathQuiet $cred

if (-not (Test-Path -LiteralPath $marker)) {
    Write-Host ''
    Write-Host 'Claude Code war auf diesem Konto schon vor dem Support-Einsatz vorhanden: Programm und Einstellungen bleiben.' -ForegroundColor Yellow
    Write-Host 'Nur die Anmeldedatei wurde entfernt. Der Besitzer meldet sich mit /login wieder an.'
    exit 0
}
if ($KeepInstall) {
    Write-Host 'Anmeldung entfernt, Programm bleibt installiert (-KeepInstall).'
    exit 0
}

# 2) settings, history, program - installed by us
Remove-PathQuiet $claudeDir
Remove-PathQuiet (Join-Path $env:USERPROFILE '.claude.json')
Remove-PathQuiet (Join-Path $env:USERPROFILE '.local\bin\claude.exe')
Remove-PathQuiet (Join-Path $env:USERPROFILE '.local\share\claude')
if ($env:APPDATA) { Remove-PathQuiet (Join-Path $env:APPDATA 'Anthropic') }
$winget = Get-Command winget.exe -ErrorAction SilentlyContinue
if ($winget) {
    $listed = (& $winget.Source list --id Anthropic.ClaudeCode --exact --accept-source-agreements 2>$null | Out-String)
    if ($listed -match 'Anthropic\.ClaudeCode') { & $winget.Source uninstall --id Anthropic.ClaudeCode --exact --silent | Out-Null; Write-Host 'winget-Paket Anthropic.ClaudeCode deinstalliert.' }
}
Remove-PathQuiet (Join-Path $env:PUBLIC 'pc-support-nas')
Remove-PathQuiet $marker

Write-Host ''
Write-Host 'Fertig. Noch von Hand pruefen:' -ForegroundColor Green
Write-Host ' - Liegt eine Kopie dieses Repos auf dem PC (nicht auf dem Stick)? Dann den Ordner loeschen.'
Write-Host ' - Berichte liegen im Ordner "berichte" auf dem Stick; der Kunde hat seine Kopie auf dem Desktop.'
Write-Host ' - Browser: Wurde fuer die Claude-Anmeldung ein Konto im Browser des Kunden angemeldet? Dort abmelden.'
exit 0
