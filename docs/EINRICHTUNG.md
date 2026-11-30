# Einmalige Einrichtung

## 1 Repo ablegen

1. Auf GitHub ein **privates** Repository anlegen und diesen Stand hineinpushen.
2. Prüfen, dass der erste Lauf von GitHub Actions (Reiter „Actions“, Workflow „Tests“) grün ist. Er führt die Tests unter Windows PowerShell 5.1 und PowerShell 7 aus und lässt die Diagnose einmal auf einem echten Windows-System laufen; das Ergebnis hängt als Artefakt `diagnose-probelauf` am Lauf.

## 2 Support-Stick vorbereiten

Empfohlen ist ein USB-Stick (oder eine externe SSD), auf dem das Repo liegt. Vorteile: Auf dem Kunden-PC wird kein Git und kein GitHub-Zugang gebraucht, und die Berichte verlassen den PC zusammen mit dem Stick.

1. Am eigenen Rechner: `git clone <repo> E:\pc-support` (E: = Stick).
2. Vor jedem Einsatztag: `git pull`.
3. Nach jedem Einsatztag: `git add berichte kunden docs/ERFAHRUNGEN.md`, `git commit`, `git push`.

Der Stick enthält Kundendaten. BitLocker To Go aktivieren (Rechtsklick auf das Laufwerk, „BitLocker aktivieren“).

## 3 Claude-Zugang

Claude Code braucht ein Konto mit Claude-Abo (Pro, Max, Team oder Enterprise) oder einen API-Zugang. `Start-Support.cmd` installiert Claude Code bei Bedarf mit dem offiziellen Installer für das angemeldete Windows-Konto; Git oder Node.js sind nicht nötig.

Anmelden am Kunden-PC:
- In Claude Code `/login` eingeben. Den angezeigten Link **nicht** im Browser des Kunden öffnen, sondern auf dem eigenen Handy oder Notebook, dort anmelden und den Code zurück in Claude Code eintippen. So bleibt keine claude.ai-Sitzung im Browser des Kunden zurück.
- Am Ende `/logout` und `Abschluss.cmd`.

Voraussetzungen von Claude Code unter Windows: Windows 10 Version 1809 oder neuer, 64 Bit (x64 oder ARM64), mindestens 4 GB RAM, Internet. Für alles andere gibt es `Nur-Diagnose.cmd`.

### Varianten der Verbindung

| Variante | Wann | Wie |
|---|---|---|
| **Direkt am PC** (Standard) | Techniker sitzt am Gerät | `Start-Support.cmd`, im Terminal mit Claude arbeiten |
| **Fernsteuerung vom eigenen Gerät** | PC steht unbequem, Kunde arbeitet am Bildschirm weiter, oder lange Läufe | Am PC in der Admin-Konsole im Repo-Ordner `claude remote-control` starten, dann die Sitzung auf claude.ai/code oder in der Claude-App öffnen. PC und Prozess müssen an bleiben; braucht die Anmeldung mit Claude-Abo (kein API-Schlüssel). Vor dem ersten Kundeneinsatz am eigenen Rechner ausprobieren. |
| **Nur Daten sammeln** | Claude Code läuft dort nicht | `Nur-Diagnose.cmd`, Auswertung später |

## 4 Probelauf am eigenen Rechner (Pflicht vor dem ersten Kunden)

1. `Nur-Diagnose.cmd` starten. Erwartung: neun Module mit „ok“, Ordner `berichte\<PC>\<Datum>` gefüllt, keine Zeile „FEHLER nach“.
2. `Start-Support.cmd` starten, `/pc-diagnose` ausführen und die Einschätzung mit der eigenen Kenntnis des Rechners vergleichen.
3. Ungefährliche Aktionen testen:
   - `scripts\actions\Clear-Junk.ps1 -Kategorie standard -WhatIf`, danach ohne `-WhatIf`
   - `scripts\actions\New-SafetyPoint.ps1`
   - `scripts\actions\Set-PerformanceTweak.ps1 -Id transparency-off`, dann `-Undo -Id transparency-off`
   - `scripts\actions\Set-StartupItem.ps1` mit einem unwichtigen Eintrag: `-Disable`, im Task-Manager kontrollieren, `-Enable`
   - `/pc-bericht` und den erzeugten Bericht ansehen
4. Prüfen, ob die Regeln in `.claude/settings.json` greifen: Die Diagnose sollte ohne Rückfrage laufen, jede Aktion nachfragen. Falls auch die Diagnose nachfragt, einmal „immer erlauben“ wählen; die Regel landet dann in `.claude/settings.local.json`.
5. Auffälligkeiten in `docs/ERFAHRUNGEN.md` notieren und in einer Entwicklungssitzung beheben lassen.

## 5 Kundendateien

Für jeden Kunden bzw. Standort eine Datei `kunden/<Name>.md` aus `kunden/_VORLAGE.md` anlegen: NAS-Adressen, Freigaben, Benutzernamen (keine Passwörter), Software, die bleiben muss. Claude liest sie zu Beginn des Einsatzes und aktualisiert sie am Ende.

## 6 Pflege

- Nach Einsätzen: `docs/ERFAHRUNGEN.md` durchgehen und Regeln ergänzen (neue Autostart-Muster, Bloatware, Sonderfälle in den Playbooks).
- Halbjährlich: `config/windows-lifecycle.json` gegen die Microsoft-Lifecycle-Seiten prüfen (neue Windows-Versionen, Support-Enden).
- Änderungen an Skripten immer mit `Invoke-Pester -Path tests` prüfen.
