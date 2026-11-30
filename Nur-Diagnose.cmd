@echo off
rem PC-Support ohne Claude Code: fuehrt nur die lesende Diagnose aus (aendert nichts am PC).
rem Fuer Rechner, auf denen Claude Code nicht laeuft (32 Bit, sehr altes Windows, kein Internet).
rem Ergebnis: Ordner berichte\<PC-Name>\<Datum> - spaeter mit Claude auswerten.
setlocal
title PC-Support: Nur Diagnose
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

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Invoke-Diagnose.ps1" -Phase vorher
echo.
echo Fertig. Die Daten liegen im Ordner "berichte".
pause
