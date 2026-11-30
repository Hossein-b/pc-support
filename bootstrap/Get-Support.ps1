# One-command start on a customer PC. ASCII only. Runs under Windows PowerShell 5.1 via "irm ... | iex".
#
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm -UseBasicParsing https://raw.githubusercontent.com/Hossein-b/pc-support/main/bootstrap/Get-Support.ps1 | iex"
#
# What it does:
#   1. asks for administrator rights (UAC)
#   2. downloads this repository as ZIP into C:\ProgramData\pc-support (temporary working folder)
#   3. starts Start-Support.cmd (installs Claude Code if needed and starts it)
# Running it again (e.g. after a reboot) updates the scripts and KEEPS berichte\ and kunden\.
# Abschluss.cmd saves the reports and removes the folder again.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $repo = 'Hossein-b/pc-support'
    $branch = 'main'
    $self = "https://raw.githubusercontent.com/$repo/$branch/bootstrap/Get-Support.ps1"
    $zipUrl = "https://github.com/$repo/archive/refs/heads/$branch.zip"
    $target = Join-Path $env:ProgramData 'pc-support'

    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        if ($env:PCSUPPORT_ELEVATED -eq '1') {
            Write-Host 'Keine Administratorrechte erhalten. Bitte mit einem Administratorkonto bestaetigen.' -ForegroundColor Yellow
            return
        }
        Write-Host 'Fordere Administratorrechte an ...'
        $cmd = '$env:PCSUPPORT_ELEVATED=1; irm -UseBasicParsing ' + $self + ' | iex'
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-Command', $cmd)
        return
    }

    $work = Join-Path ([System.IO.Path]::GetTempPath()) ('pc-support-dl-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $work -Force)
        $zip = Join-Path $work 'repo.zip'
        Write-Host ("Lade {0} ..." -f $zipUrl)
        Invoke-WebRequest -Uri $zipUrl -OutFile $zip -UseBasicParsing
        Expand-Archive -LiteralPath $zip -DestinationPath $work -Force
        $src = Get-ChildItem -LiteralPath $work -Directory | Select-Object -First 1
        if (-not $src -or -not (Test-Path -LiteralPath (Join-Path $src.FullName 'Start-Support.cmd'))) { throw 'Das heruntergeladene Archiv enthaelt kein Start-Support.cmd.' }

        if (-not (Test-Path -LiteralPath $target)) { [void](New-Item -ItemType Directory -Path $target -Force) }
        # copy over the existing folder: scripts are refreshed, berichte\ and kunden\ of a running visit stay
        Copy-Item -Path (Join-Path $src.FullName '*') -Destination $target -Recurse -Force
        Set-Content -LiteralPath (Join-Path $target '.temporaer-geladen') -Value ("Geladen am {0} von {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $zipUrl) -Encoding ASCII
    } catch {
        Write-Host ("Download fehlgeschlagen: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        Write-Host 'Internet, Proxy oder Virenscanner pruefen. Alternative: Repo auf einem USB-Stick mitbringen.'
        return
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Host ''
    Write-Host ("Arbeitsordner: {0}" -f $target) -ForegroundColor Green
    Write-Host 'Nach einem Neustart weitermachen mit:  C:\ProgramData\pc-support\Start-Support.cmd'
    Write-Host 'Am Ende aufraeumen mit:                C:\ProgramData\pc-support\Abschluss.cmd'
    Write-Host ''
    Set-Location -LiteralPath $target
    & (Join-Path $target 'Start-Support.cmd') elevated
}
