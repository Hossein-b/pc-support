@echo off
rem PC-Support: startet eine Administrator-Konsole im Repo-Ordner und darin Claude Code.
rem Per Doppelklick vom USB-Stick oder aus dem lokalen Ordner starten.
setlocal
title PC-Support
cd /d "%~dp0"

rem Administratorrechte pruefen (fltmc funktioniert auch bei deaktiviertem Serverdienst)
fltmc >nul 2>&1
if errorlevel 1 (
  if "%~1"=="elevated" (
    echo Keine Administratorrechte erhalten. Bitte mit einem Administratorkonto bestaetigen.
    pause
    exit /b 1
  )
  echo Fordere Administratorrechte an ...
  powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList 'elevated' -Verb RunAs"
  exit /b
)

where claude >nul 2>&1
if errorlevel 1 if exist "%USERPROFILE%\.local\bin\claude.exe" set "PATH=%USERPROFILE%\.local\bin;%PATH%"
where claude >nul 2>&1
if errorlevel 1 goto :install
goto :run

:install
echo.
echo Claude Code ist auf diesem PC (Konto %USERNAME%) noch nicht installiert.
choice /c JN /m "Jetzt installieren (Internet noetig)"
if errorlevel 2 goto :noclaude
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bootstrap\Install-ClaudeCode.ps1"
if errorlevel 1 goto :noclaude
set "PATH=%USERPROFILE%\.local\bin;%PATH%"

:run
echo.
echo Ordner: %CD%
echo Konto:  %USERNAME%  (Administrator)
echo.
echo In Claude Code zuerst anmelden (/login), dann:  /pc-support
echo Zum Abschluss: /pc-abschluss, Claude beenden, danach Abschluss.cmd starten.
echo.
call claude
echo.
echo Claude Code wurde beendet. Aufraeumen auf diesem PC: Abschluss.cmd
pause
goto :eof

:noclaude
echo.
echo Ohne Claude Code: Nur-Diagnose.cmd sammelt die Daten in den Ordner "berichte".
echo Die Auswertung kann spaeter an einem anderen Rechner erfolgen.
pause
