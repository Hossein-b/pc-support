# Einmalige Einrichtung

## 1 Repo und Sicherheit

Das Repo `Hossein-b/pc-support` ist öffentlich, damit der Start-Befehl auf jedem PC ohne Anmeldung funktioniert. Es enthält nur Werkzeuge, keine Kundendaten.

1. Nach dem ersten Push prüfen, dass der Lauf von GitHub Actions (Reiter „Actions“, Workflow „Tests“) grün ist. Er führt die Tests unter Windows PowerShell 5.1 und PowerShell 7 aus und lässt die Diagnose einmal auf einem echten Windows-System laufen; das Ergebnis hängt als Artefakt `diagnose-probelauf` am Lauf.
2. GitHub-Konto absichern: Zwei-Faktor-Anmeldung einschalten. Der Start-Befehl führt den Stand des Zweigs `main` mit Administratorrechten auf Kunden-PCs aus; wer in dieses Repo schreiben kann, kann also auf diesen PCs Code ausführen.
3. Empfohlen: unter Settings > Branches eine Regel für `main` anlegen (Pull Request und grüner Testlauf vor dem Merge).

## 2 Start am Kunden-PC

**Standard: Ein-Befehl-Start.** `Win+R`, Befehl einfügen, Enter:

```
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm -UseBasicParsing https://raw.githubusercontent.com/Hossein-b/pc-support/main/bootstrap/Get-Support.ps1 | iex"
```

Am einfachsten die Repo-Seite im Browser des Kunden öffnen und den Befehl aus der README kopieren (keine Anmeldung nötig). Der Befehl lädt das Repo nach `C:\ProgramData\pc-support`, holt Administratorrechte und startet Claude Code. `Abschluss.cmd` sichert am Ende die Berichte als ZIP (USB-Stick, sonst Desktop) und löscht den Ordner wieder.

**Alternative: Support-Stick.** Für PCs ohne Internet oder wenn nichts auf die Platte des Kunden soll: Repo auf einen USB-Stick klonen (`git clone https://github.com/Hossein-b/pc-support E:\pc-support`), dort `Start-Support.cmd` doppelklicken. Die Berichte bleiben dann auf dem Stick. Stick mit BitLocker To Go schützen, weil er Kundendaten trägt.

**Berichte aufbewahren.** Die ZIPs bzw. der Ordner `berichte` gehören in ein eigenes privates Archiv (verschlüsselter Ordner, privater Cloud-Speicher oder ein separates privates Repo), nie in dieses Repo.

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

1. Den Start-Befehl aus Abschnitt 2 ausführen, Claude gleich wieder beenden und `C:\ProgramData\pc-support\Nur-Diagnose.cmd` starten. Erwartung: neun Module mit „ok“, Ordner `berichte\<PC>\<Datum>` gefüllt, keine Zeile „FEHLER nach“.
2. `Start-Support.cmd` starten, `/pc-diagnose` ausführen und die Einschätzung mit der eigenen Kenntnis des Rechners vergleichen.
3. Ungefährliche Aktionen testen:
   - `scripts\actions\Clear-Junk.ps1 -Kategorie standard -WhatIf`, danach ohne `-WhatIf`
   - `scripts\actions\New-SafetyPoint.ps1`
   - `scripts\actions\Set-PerformanceTweak.ps1 -Id transparency-off`, dann `-Undo -Id transparency-off`
   - `scripts\actions\Set-StartupItem.ps1` mit einem unwichtigen Eintrag: `-Disable`, im Task-Manager kontrollieren, `-Enable`
   - `/pc-bericht` und den erzeugten Bericht ansehen
4. Prüfen, ob die Regeln in `.claude/settings.json` greifen: Die Diagnose sollte ohne Rückfrage laufen, jede Aktion nachfragen. Falls auch die Diagnose nachfragt, einmal „immer erlauben“ wählen; die Regel landet dann in `.claude/settings.local.json`.
5. `Abschluss.cmd` testen: Das ZIP muss auf dem Stick bzw. Desktop liegen und `C:\ProgramData\pc-support` kurz danach verschwunden sein.
6. Auffälligkeiten notieren und in einer Entwicklungssitzung beheben lassen.

## 5 Kundendateien

Für jeden Kunden bzw. Standort legt Claude beim ersten Einsatz eine Datei `kunden/<Name>.md` aus `kunden/_VORLAGE.md` an: NAS-Adressen, Freigaben, Benutzernamen (keine Passwörter), Software, die bleiben muss. Sie landet beim Abschluss im ZIP. Beim Folgebesuch die Datei aus dem eigenen Archiv nach `C:\ProgramData\pc-support\kunden\` legen (oder Claude die Eckdaten nennen); dasselbe gilt für frühere Berichte unter `berichte\<PC>\`, wenn Claude vergleichen soll.

## 6 Pflege

- Nach Einsätzen: `docs/ERFAHRUNGEN.md` aus den ZIPs durchgehen und Regeln ergänzen (neue Autostart-Muster, Bloatware, Sonderfälle in den Playbooks).
- Halbjährlich: `config/windows-lifecycle.json` gegen die Microsoft-Lifecycle-Seiten prüfen (neue Windows-Versionen, Support-Enden).
- Änderungen an Skripten immer mit `Invoke-Pester -Path tests` prüfen.
