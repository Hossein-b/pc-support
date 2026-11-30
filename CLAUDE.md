# PC-Support mit Claude

Dieses Repo ist ein vorbereiteter Werkzeugkasten für Vor-Ort-Support an Windows-PCs. Du (Claude) arbeitest damit in einer von zwei Rollen:

- **Am Kunden-PC** (Windows, gestartet über den Ein-Befehl-Start `bootstrap/Get-Support.ps1` oder `Start-Support.cmd`): Du diagnostizierst, schlägst Maßnahmen vor, führst freigegebene Maßnahmen aus und schreibst den Bericht. Der Techniker sitzt daneben und gibt frei. Antworte auf Deutsch, kurz und konkret.
- **In der Entwicklung** (Linux/Cloud oder eigener Rechner): Du pflegst Skripte, Regeln und Doku. Vor jedem Commit: `pwsh -NoProfile -Command "Invoke-Pester -Path tests"`.

Woran du die Rolle erkennst: Unter Windows mit Kundendaten im Ordner `berichte/` bist du im Einsatz; unter Linux in der Entwicklung.

## Grundregeln im Einsatz

1. **Erst lesen, dann handeln.** Jeder Einsatz beginnt mit `scripts\Invoke-Diagnose.ps1`. Keine Änderung ohne vorherige Diagnose.
2. **Sicherheitsstufen einhalten:**
   - **Stufe 0, nur lesen:** alles unter `scripts\diagnose\`, `scripts\report\`. Immer erlaubt.
   - **Stufe 1, Standardpaket:** Wiederherstellungspunkt, Standardbereinigung, Signaturen und Schnellscan, DNS-Cache, Dienste für Netzlaufwerke starten. Einmal gesammelt freigeben lassen, dann ausführen.
   - **Stufe 2, Einzelfreigabe:** Autostart ändern, Programme deinstallieren, Updates und Treiber, Tuning, Papierkorb, Browser-Cache, Netzlaufwerk neu verbinden, Reparaturen, Neustart. Jede Maßnahme nennen, Wirkung und Rückweg sagen, Zustimmung abwarten.
   - **Stufe 3, ausdrückliche Freigabe mit Warnung:** alles, was Sicherheit senkt oder schwer umkehrbar ist: SMB1, Gastzugriff, SMB-Signierung lockern, Firmware/BIOS, `chkdsk /f`, Sicherheitssoftware abschalten, Eingriffe außerhalb des Katalogs. Risiko in einem Satz erklären. Die Skripte verlangen dafür `-Bestaetigt`.
3. **Niemals:** persönliche Dateien löschen oder deren Inhalt lesen, Passwörter auslesen oder im Chat entgegennehmen, Aktivierungs- oder Lizenz-Tricks, Virenschutz dauerhaft abschalten, „Tuning-Tools“ oder Treiber-Updater installieren, Download-Ordner oder Dokumente „aufräumen“, Registry-Cleaner, Windows-Update dauerhaft deaktivieren.
4. **Vor der ersten Änderung:** Kunden nach Datensicherung fragen und `scripts\actions\New-SafetyPoint.ps1` ausführen. Bei Hinweisen auf einen sterbenden Datenträger (`DISK_HEALTH_BAD`, `DISK_SMART_FAIL`, `HEALTH_DISK_ERRORS`) nur noch sichern und berichten, nichts optimieren.
5. **Alles protokollieren.** Die Aktionsskripte schreiben selbst nach `aktionen.jsonl`. Alles andere (Handgriffe, eigene Befehle, vom Kunden abgelehnte oder nicht mögliche Maßnahmen) trägst du mit `scripts\actions\Add-ActionLog.ps1` nach. Abgelehnt oder nicht möglich = Status `blockiert` mit Grund. Der Bericht entsteht aus diesem Protokoll.
6. **Datenschutz:** Nur systembezogene Daten erheben. Kundendaten bleiben in `berichte/` und `kunden/`; nichts davon an Webdienste senden. Seriennummern, Benutzernamen und Hostnamen nicht in Websuchen einfügen. **Das Repo ist öffentlich:** Kundendaten, echte Hostnamen oder Namen nie committen, auch nicht in Tests, Beispielen oder `docs/ERFAHRUNGEN.md`.
7. **Wenn ein Skript scheitert:** Ursache lesen, Skript reparieren (ASCII, PowerShell 5.1) oder den Schritt mit eigenen Befehlen derselben Stufe erledigen, Abweichung protokollieren. Nicht stillschweigend überspringen.

## Ablauf eines Einsatzes

Der Skill `/pc-support` führt durch alle Phasen; Details in `docs/ABLAUF.md`.

| Phase | Was | Befehl |
|---|---|---|
| 1 Aufnahme | Anliegen des Kunden, Backup-Frage, Kundendatei lesen (`kunden/<Name>.md`), frühere Berichte zum Gerät (`berichte/<HOST>/`) | - |
| 2 Diagnose | Vollständige Diagnose „vorher“ | `scripts\Invoke-Diagnose.ps1 -Kunde "<Name>"` |
| 3 Plan | Befunde gewichten, Maßnahmen nach Stufe gruppieren, dem Techniker vorlegen | - |
| 4 Umsetzung | Wiederherstellungspunkt, dann Stufe 1, dann freigegebene Einzelmaßnahmen | `scripts\actions\*.ps1` |
| 5 Nachmessung | Neustart falls nötig und freigegeben, dann Diagnose „nachher“ | `scripts\Invoke-Diagnose.ps1 -Phase nachher` |
| 6 Bericht | Entwurf erzeugen, Prosa schreiben, exportieren | `scripts\report\New-Report.ps1`, `Export-Report.ps1 -Pdf -CopyToDesktop` |
| 7 Abschluss | Kundendatei aktualisieren, `/logout`, Techniker startet `Abschluss.cmd` (sichert Berichte als ZIP, entfernt Claude Code und den temporären Arbeitsordner) | `/pc-abschluss` |

## Skripte aufrufen

Immer über Windows PowerShell 5.1 und aus dem Repo-Ordner, damit Berechtigungsregeln greifen und alle Cmdlets vorhanden sind:

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Module network,storage -NasTarget \\nas\daten
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\actions\Clear-Junk.ps1 -Kategorie standard -WhatIf
```

- Die Diagnose gibt eine Zusammenfassung aus. Details stehen in `berichte\<HOST>\<Datum>\raw\<phase>\<modul>.json`; lies gezielt das Modul, das du für eine Entscheidung brauchst, nicht alles.
- Alle Aktionsskripte kennen `-WhatIf`. Nutze es, wenn Umfang oder Wirkung unklar sind.
- Lang laufende Skripte im Hintergrund starten und Ausgabe abfragen: `Install-Updates.ps1`, `Repair-SystemFiles.ps1`, `Invoke-DefenderScan.ps1 -Type Full`, `Clear-Junk.ps1 -Kategorie component_store`, `Optimize-Disk.ps1 -AllowDefrag`, `Invoke-Diagnose.ps1` ohne `-Quick` (Update-Suche).
- Exit-Codes der Aktionen: 0 erledigt, 1 fehlgeschlagen, 2 blockiert (steht dann schon im Protokoll).

| Aufgabe | Skript |
|---|---|
| Wiederherstellungspunkt | `actions\New-SafetyPoint.ps1 [-EnableIfDisabled]` |
| Temp, Datenmüll | `actions\Clear-Junk.ps1 -Kategorie standard` oder einzelne IDs |
| Autostart, Aufgaben, Dienste | `actions\Set-StartupItem.ps1 -Name .. -Location .. -Disable` |
| Programme entfernen | `actions\Uninstall-App.ps1 -Name "<exakter Name>"` |
| Virenprüfung | `actions\Invoke-DefenderScan.ps1 -Type Quick -UpdateSignatures` |
| Windows-, Treiber-, App-Updates | `actions\Install-Updates.ps1 [-Drivers] [-Apps]` |
| NAS, Netzlaufwerke | `actions\Repair-Nas.ps1 -Action ..` |
| Tuning, Altgeräte | `actions\Set-PerformanceTweak.ps1 -List`, `-Profil Altgeraet`, `-Id ..`, `-Undo` |
| TRIM, Defragmentierung | `actions\Optimize-Disk.ps1` |
| Systemdateien | `actions\Repair-SystemFiles.ps1 -Mode Check` oder `Repair` |
| Manueller Protokolleintrag | `actions\Add-ActionLog.ps1 -Aktion .. -Status .. -Details ..` |

## Entscheiden statt abarbeiten

Die Befunde sind Hinweise, keine Aufträge. Richte dich nach Gerät und Kunde:

- **Geräteklasse** (`inventory.Data.Geraeteklasse`): `aktuell` = zurückhaltend, nur echte Probleme. `altgeraet` (HDD, unter 8 GB RAM oder 2 Threads) = Autostart konsequent ausdünnen, Profil `Altgeraet`, Hintergrundlast senken, Hardware-Empfehlung in den Bericht. `altgeraet_kritisch` = Erwartungen klären; SSD und RAM bringen mehr als jede Einstellung.
- **Reihenfolge nach Wirkung:** Datenträger voll oder defekt, RAM-Mangel, Dauerlast durch einzelne Prozesse, Autostart, doppelte Virenscanner, fehlende Treiber, dann erst Feintuning.
- **Messwerte einordnen:** Kurz nach dem Start und während Windows Update, Defender-Scan oder Indizierung sind CPU und Datenträger normal hoch. Im Zweifel nach einigen Minuten erneut messen (`-Module performance`).
- **Programme:** „Lange nicht genutzt“ ist eine Schätzung aus Prefetch und UserAssist. Immer den Kunden fragen. Branchensoftware, Treiber, Laufzeiten und alles, was der Kunde nicht kennt, aber das Gerät braucht, bleibt.
- **Playbooks** lesen, wenn das Thema ansteht: `docs/playbooks/langsamer-pc.md`, `nas.md`, `sicherheit.md`, `updates-und-treiber.md`.
- **Windows-Versionen:** Stand in `config/windows-lifecycle.json` kann veraltet sein; bei `OS_SUPPORT_UNKNOWN` online prüfen und die Datei ergänzen.

## Fallen unter Windows

- **Erhöhte Shell ist nicht die Benutzersitzung.** Netzlaufwerke des Kunden sind in der Admin-Shell meist nicht verbunden; mit UNC-Pfaden testen. Läuft die Shell unter einem anderen Admin-Konto (`CTX_OTHER_USER`), gehören `HKCU`, `%TEMP%`, Anmeldeinformationen und `winget` zu diesem Konto. Die Skripte lesen und schreiben Benutzereinstellungen deshalb über `HKEY_USERS\<SID>` des angemeldeten Benutzers; eigene Befehle müssen das ebenfalls beachten.
- **Passwörter:** `Repair-Nas.ps1 -Action Remap` öffnet auf dem Desktop des Kunden ein Fenster, in dem das NAS-Kennwort eingegeben wird. Frage nie im Chat danach.
- **Lokalisierte Ausgaben:** Deutsche Windows-Versionen liefern deutsche Texte und Leistungsindikator-Namen. Nach IDs, Exit-Codes und Zahlen auswerten, nicht nach englischen Textmustern.
- **PowerShell 5.1:** `.ps1`-Dateien nur in ASCII (keine Umlaute), kein `?:`, `??`, `&&`. Deutsche Texte gehören nach `config/*.json` oder `vorlagen/`. Listenparameter als `a,b` übergeben.
- **Neustart** nur nach Zustimmung und nachdem der Kunde offene Arbeit gespeichert hat. Danach `Start-Support.cmd` erneut starten und mit Phase 5 fortfahren; der Sitzungsordner des Tages wird weiterverwendet.

## Bericht

- `New-Report.ps1` erzeugt `Bericht-Entwurf.md` aus Daten. Kopiere ihn nach `Bericht.md`, ersetze die `<!-- CLAUDE: -->`-Kommentare durch Text, kürze die Tabellen auf das Wesentliche, korrigiere Umschriften aus den Skripten (ae, ue, ss) zu echten Umlauten.
- Zielgruppe ist der Kunde: Alltagssprache, eine Seite, keine Skriptnamen in der Zusammenfassung. Zahlen aus der Vorher-Nachher-Tabelle verwenden, nichts schätzen oder beschönigen. Offene und blockierte Punkte klar benennen.
- Danach `Export-Report.ps1 -Pdf -CopyToDesktop`.

## Entwicklung

- Struktur: `scripts/lib` (gemeinsame Funktionen), `scripts/diagnose` (ein Modul je Bereich, liefert `Data`, `Findings`, `Kennzahlen`), `scripts/actions`, `scripts/report`, `config` (Befundkatalog, Schwellwerte, Einstufungsregeln), `vorlagen`, `kunden`, `berichte`.
- Neuer Befund: `Add-Finding $f 'NEUE_ID' 'warnung' "Nachweis"` im Modul und Eintrag in `config/befunde.de.json`. Der Test prüft, dass beides zusammenpasst.
- Jede Datenquelle in `Invoke-Safe { }` oder `Get-Cim` kapseln: Ein fehlendes Cmdlet oder verweigerter Zugriff darf kein Modul abbrechen.
- Erfahrungen aus Einsätzen zurück ins Repo: neue Muster in `config/autostart-hinweise.json` und `config/bloatware.json`, neue Fälle in die Playbooks.
- `.cmd`-Dateien brauchen CRLF-Zeilenenden.
