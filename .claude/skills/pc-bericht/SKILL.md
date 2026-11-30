---
name: pc-bericht
description: Kurzbericht für einen Rechner erstellen - Probleme, Verbesserungen, durchgeführte und blockierte Maßnahmen, Vorher-Nachher-Werte, Empfehlungen. Am Ende eines Einsatzes oder wenn der Techniker "Bericht" sagt.
argument-hint: "[Sitzungsordner]"
---

# Bericht

Argumente: $ARGUMENTS (ohne Angabe: Sitzungsordner von heute, `berichte\<HOST>\<Datum>`)

## 1 Vollständigkeit prüfen

- Gibt es `befunde-nachher.json`? Wenn nach Änderungen noch nicht gemessen wurde: `scripts\Invoke-Diagnose.ps1 -Phase nachher -Quick`.
- Steht alles im Protokoll (`aktionen.jsonl`)? Handgriffe, eigene Befehle, abgelehnte und nicht mögliche Punkte mit `scripts\actions\Add-ActionLog.ps1` nachtragen. Jede vorgeschlagene, aber nicht umgesetzte Maßnahme braucht einen Eintrag `blockiert` oder `uebersprungen` mit Grund.

## 2 Entwurf erzeugen

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\report\New-Report.ps1
```

Kopiere `Bericht-Entwurf.md` nach `Bericht.md` und bearbeite nur `Bericht.md`.

## 3 Ausformulieren

- **Zusammenfassung** (3 bis 5 Sätze, Alltagssprache): Hauptproblem und ob es gelöst ist, messbare Verbesserung mit Zahlen aus der Tabelle, was der Kunde noch entscheiden muss.
- **Festgestellte Probleme:** auf die relevanten Zeilen kürzen (höchstens etwa acht), technische Nachweise verständlich fassen.
- **Maßnahmen:** gleichartige Zeilen zusammenfassen (z. B. „Datenmüll entfernt: 7,9 GB“, „5 Autostarts deaktiviert: …“). Umschriften (ae, ue, ss) zu Umlauten korrigieren, Skriptpfade aus Kundensicht weglassen; der Rückweg darf als kurzer Hinweis bleiben.
- **Nicht durchgeführt oder blockiert:** vollständig lassen, Grund in einem Halbsatz.
- **Empfehlungen:** nach Wirkung sortieren, höchstens sechs, konkret (RAM-Typ und freie Slots, SSD-Größe, Windows-Upgrade-Weg, NAS-Einstellung).
- **Hinweise für den Kunden:** nur Zutreffendes.

Regeln: nichts beschönigen, keine Werte schätzen, eine Seite anstreben. Wenn eine Kennzahl schlechter wurde, steht das drin, mit Erklärung.

## 4 Export und Übergabe

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\report\Export-Report.ps1 -Pdf -CopyToDesktop
```

Zeige dem Techniker die Zusammenfassung im Chat und nenne den Pfad der Dateien.
