# PC-Support mit Claude

Vorbereiteter Werkzeugkasten für Vor-Ort-Support an Windows-PCs: Der Techniker verbindet Claude Code mit dem Rechner, Claude diagnostiziert, schlägt Maßnahmen vor, führt Freigegebenes aus und schreibt einen Kurzbericht pro Gerät. Alles Wiederkehrende (Skripte, Regeln, Schwellwerte, Berichtsvorlage, Ablauf) liegt hier fertig bereit.

**Stand:** Bei jedem Push laufen die Tests und ein Probelauf auf einem Windows-System von GitHub (Windows PowerShell 5.1 und PowerShell 7): Diagnose mit allen neun Modulen, Bereinigung und Tuning im Simulationsmodus, ein Tweak mit Rücknahme, Bericht und Abschluss-ZIP. **Noch nicht erprobt** sind der Ein-Befehl-Start selbst, die Zusammenarbeit mit Claude Code und die echten Eingriffe (Deinstallation, Updates, NAS, Reparaturen) auf einem normalen PC. Vor dem ersten Kundeneinsatz: Probelauf am eigenen Rechner (siehe [docs/EINRICHTUNG.md](docs/EINRICHTUNG.md)).

## So läuft ein Einsatz

```
Ein Befehl am PC (oder Stick) ─► Claude Code ─► /pc-support
                                                │
   1 Aufnahme      Anliegen, Backup-Frage, Kundendatei, frühere Berichte
   2 Diagnose      9 Module, nur lesend ─► Befunde mit Schwere und Nachweis
   3 Plan          Maßnahmen nach Sicherheitsstufe ─► Techniker gibt frei
   4 Umsetzung     Wiederherstellungspunkt, Standardpaket, Einzelmaßnahmen
   5 Nachmessung   zweite Diagnose ─► Vorher-Nachher-Kennzahlen
   6 Bericht       Bericht.md / .html / .pdf, Kopie auf den Desktop des Kunden
   7 Abschluss     /logout, Abschluss.cmd: Berichte als ZIP sichern, alles vom PC entfernen
```

Ausführlich: [docs/ABLAUF.md](docs/ABLAUF.md). So sieht das Ergebnis aus: [docs/BEISPIEL-Bericht.md](docs/BEISPIEL-Bericht.md). Zum Abhaken vor Ort: [docs/CHECKLISTE-VOR-ORT.md](docs/CHECKLISTE-VOR-ORT.md).

## Was abgedeckt ist

| Bereich | Diagnose (lesend) | Maßnahmen |
|---|---|---|
| Gerät und Windows | Hardware, RAM-Slots, HDD/SSD, SMART, Akku, Support-Ende der Windows-Version, Windows-11-Tauglichkeit, Geräteklasse | Empfehlungen für Aufrüstung und Upgrade |
| Warum ist der PC langsam | CPU-, RAM- und Datenträgerlast mit Verursachern, Startzeit und Bremser, Energieplan, Drosselung, Temperatur, Browser-Last | Tuning-Katalog mit Rückweg, Profil für Altgeräte |
| Autostart | Run-Schlüssel, Autostart-Ordner, geplante Aufgaben, Fremddienste, Einstufung behalten/entbehrlich/prüfen, auffällige Einträge | Deaktivieren wie im Task-Manager, umkehrbar |
| Programme | Installierte Software mit Nutzungsschätzung (Prefetch, UserAssist), Bloatware, Software ohne Sicherheitsupdates | Stille Deinstallation einzelner Programme |
| Speicherplatz | Freier Platz, Datenmüll je Kategorie, alte Installer, Ruhezustandsdatei, TRIM | Bereinigung in zwei Stufen, TRIM, Defragmentierung |
| Viren und Sicherheit | Virenschutz-Status, Funde, Ausschlüsse, Firewall, UAC, hosts, Proxy, erzwungene Browser-Erweiterungen, Fernwartungs-Tools | Signaturen, Schnell-, Voll- und Offline-Scan |
| NAS und Netzwerk | Adapter, Link-Tempo, WLAN, Profil, Netzlaufwerke, Erreichbarkeit je NAS, SMB-Einstellungen, gespeicherte Anmeldungen | DNS, Dienste, Profil, Laufwerk neu verbinden, hosts-Eintrag, SMB-Sonderfälle |
| Updates und Treiber | Offene Updates, Update-Historie, Problemgeräte, alte Treiber, Hersteller-Tool, winget | Windows-, Treiber- und App-Updates ohne automatischen Neustart |
| Systemzustand | Ereignisprotokoll, Bluescreens, Datenträgerfehler, Abstürze, Wiederherstellung | DISM und SFC, Wiederherstellungspunkt |

## Sicherheitsprinzip

| Stufe | Bedeutung | Beispiele |
|---|---|---|
| 0 | Nur lesen, läuft ohne Rückfrage | gesamte Diagnose, Berichtserstellung |
| 1 | Standardpaket, einmalige Sammelfreigabe | Wiederherstellungspunkt, Temp-Bereinigung, Schnellscan |
| 2 | Einzelfreigabe je Maßnahme | Autostart, Deinstallation, Updates, Tuning, Netzlaufwerk |
| 3 | Ausdrückliche Freigabe mit Risikohinweis; Skripte verlangen `-Bestaetigt` | SMB1, Gastzugriff, Firmware |

Jede Maßnahme landet mit Status (durchgeführt, blockiert, übersprungen, fehlgeschlagen) und Rückweg im Protokoll des Einsatzes; daraus entsteht der Bericht. Persönliche Dateien, Download-Ordner, Passwörter und Browser-Daten werden nie angefasst.

## Schnellstart

Am Kunden-PC `Win+R` drücken, diesen Befehl einfügen und mit Enter starten:

```
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm -UseBasicParsing https://raw.githubusercontent.com/Hossein-b/pc-support/main/bootstrap/Get-Support.ps1 | iex"
```

Tipp: Diese Seite im Browser des Kunden öffnen (`github.com/Hossein-b/pc-support`, keine Anmeldung nötig) und den Befehl von hier kopieren.

1. Der Befehl fragt nach Administratorrechten, lädt das Repo nach `C:\ProgramData\pc-support` und startet Claude Code (wird bei Bedarf installiert).
2. In Claude Code `/login` (Link auf dem eigenen Handy öffnen), dann `/pc-support`.
3. Zum Schluss `/pc-abschluss`, Claude beenden, `C:\ProgramData\pc-support\Abschluss.cmd` starten: entfernt Anmeldung und Claude Code, sichert die Berichte als ZIP auf einen eingesteckten USB-Stick (sonst auf den Desktop) und löscht den Arbeitsordner.

Nach einem Neustart mitten im Einsatz: `C:\ProgramData\pc-support\Start-Support.cmd` oder denselben Befehl erneut ausführen; die bisherigen Ergebnisse bleiben erhalten.

Ohne Internet oder als Alternative: das Repo auf einem USB-Stick mitbringen und `Start-Support.cmd` doppelklicken. Einmalige Vorbereitung und Probelauf: [docs/EINRICHTUNG.md](docs/EINRICHTUNG.md).

Läuft Claude Code auf einem Gerät nicht (32 Bit, Windows älter als 10 1809, kein Internet): `Nur-Diagnose.cmd` sammelt die Daten in den Ordner `berichte`, die Auswertung macht Claude später mit `/pc-diagnose`.

## Aufbau

```
bootstrap/Get-Support.ps1  Ein-Befehl-Start: laden, Adminrechte, starten
Start-Support.cmd  Nur-Diagnose.cmd  Abschluss.cmd   Einstieg per Doppelklick
CLAUDE.md                  Regeln und Arbeitsweise für Claude
.claude/skills/            /pc-support /pc-diagnose /pc-nas /pc-bericht /pc-abschluss
.claude/settings.json      Diagnose läuft ohne Rückfrage, Aktionen fragen nach
scripts/Invoke-Diagnose.ps1   startet alle Diagnose-Module
scripts/diagnose/          ein Modul je Bereich (nur lesend)
scripts/actions/           Maßnahmen, alle mit -WhatIf und Protokoll
scripts/report/            Berichtsentwurf und Export
scripts/lib/               gemeinsame Funktionen
config/                    Befundkatalog, Schwellwerte, Autostart- und Bloatware-Regeln, Windows-Lebenszyklus
vorlagen/Bericht.md        Berichtsvorlage
kunden/                    Vorlage; Kundendateien nur lokal, nie im Repo
berichte/<PC>/<Datum>/     Ergebnisse je Gerät und Besuch, nur lokal, nie im Repo
docs/                      Einrichtung, Ablauf, Checkliste, Playbooks
tests/                     Pester-Tests
```

## Anpassen

- **Schwellwerte** (ab wann ist etwas ein Befund): `config/schwellwerte.json`
- **Texte und Empfehlungen** der Befunde: `config/befunde.de.json`
- **Welche Autostarts entbehrlich sind:** `config/autostart-hinweise.json`
- **Bloatware und veraltete Software:** `config/bloatware.json`
- **Berichtslayout:** `vorlagen/Bericht.md`
- **Vorgehen in Sonderfällen:** `docs/playbooks/`

Tests: `Invoke-Pester -Path tests` (Windows PowerShell 5.1 oder PowerShell 7). Bei jedem Push prüft GitHub Actions zusätzlich auf einem echten Windows-System, siehe `.github/workflows/test.yml`.

## Datenschutz

Dieses Repo ist **öffentlich** und enthält nur Werkzeuge: Skripte, Regeln, Vorlagen, Doku. Kundendaten (`berichte/<PC>/`, `kunden/<Name>.md`) entstehen nur im Arbeitsordner auf dem PC bzw. auf dem Stick und sind per `.gitignore` vom Commit ausgeschlossen. Die Berichte gehören in ein eigenes, privates Archiv.

Weil der Start-Befehl Code aus diesem Repo mit Administratorrechten auf Kunden-PCs ausführt, muss das GitHub-Konto gut geschützt sein: Zwei-Faktor-Anmeldung einschalten, niemandem sonst Schreibrechte geben, Änderungen nur nach grünem Testlauf übernehmen.
