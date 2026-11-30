# Installs Claude Code for the current account (no admin rights needed for the install itself). ASCII only.
# Called by Start-Support.cmd. Leaves a marker so that Remove-ClaudeCode.ps1 only removes what we installed.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$marker = Join-Path $env:USERPROFILE '.pc-support-claude-installiert'
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$exe = Join-Path $env:USERPROFILE '.local\bin\claude.exe'

# ---- requirements (see https://code.claude.com/docs/en/setup)
$build = [System.Environment]::OSVersion.Version.Build
if (-not [System.Environment]::Is64BitOperatingSystem) {
    Write-Host 'Claude Code unterstuetzt kein 32-Bit-Windows. Bitte Nur-Diagnose.cmd verwenden.' -ForegroundColor Yellow
    exit 1
}
if ($build -lt 17763) {
    Write-Host ("Claude Code braucht Windows 10 1809 oder neuer (gefunden: Build {0}). Bitte Nur-Diagnose.cmd verwenden." -f $build) -ForegroundColor Yellow
    exit 1
}
$ramGB = 0
try { $ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1) } catch { }
if ($ramGB -gt 0 -and $ramGB -lt 3.5) { Write-Host ("Hinweis: nur {0} GB RAM, Claude Code laeuft hier zaeh. Alternative: Nur-Diagnose.cmd." -f $ramGB) -ForegroundColor Yellow }

$hadClaudeBefore = (Test-Path -LiteralPath $claudeDir) -or (Test-Path -LiteralPath $exe) -or [bool](Get-Command claude -ErrorAction SilentlyContinue)
if (Get-Command claude -ErrorAction SilentlyContinue) { Write-Host 'Claude Code ist bereits installiert.'; exit 0 }

try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$ok = $false
try {
    Write-Host 'Installiere Claude Code (offizieller Installer von claude.ai) ...'
    Invoke-RestMethod -Uri 'https://claude.ai/install.ps1' -UseBasicParsing | Invoke-Expression
    $ok = (Test-Path -LiteralPath $exe) -or [bool](Get-Command claude -ErrorAction SilentlyContinue)
} catch {
    Write-Host ("Installer fehlgeschlagen: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
}
if (-not $ok) {
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host 'Versuche winget install Anthropic.ClaudeCode ...'
        & $winget.Source install --id Anthropic.ClaudeCode --exact --silent --accept-package-agreements --accept-source-agreements
        $ok = ($LASTEXITCODE -eq 0)
    }
}
if (-not $ok) {
    Write-Host 'Claude Code konnte nicht installiert werden (Internet, Proxy, Virenscanner pruefen).' -ForegroundColor Yellow
    exit 1
}
if (-not $hadClaudeBefore) {
    Set-Content -LiteralPath $marker -Value ("Installiert vom PC-Support am {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm')) -Encoding ASCII
}
Write-Host 'Claude Code ist installiert.' -ForegroundColor Green
exit 0
