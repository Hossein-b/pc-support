@echo off
rem PC-Support: Aufraeumen nach dem Einsatz. Erst starten, wenn Claude Code beendet ist.
rem Entfernt die Anmeldung des Technikers und (falls vom Support installiert) Claude Code von diesem PC.
rem Wurde das Repo per Ein-Befehl-Start geladen: sichert die Berichte als ZIP und loescht den Arbeitsordner.
setlocal
title PC-Support: Abschluss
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

rem Alles in EINER Zeile: der Ordner (und damit diese Datei) wird beim temporaeren Einsatz danach geloescht.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bootstrap\Remove-ClaudeCode.ps1" & cd /d "%SystemRoot%" & echo. & pause & exit /b
