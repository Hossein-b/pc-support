# PC-Support mit Claude

Vorbereiteter Werkzeugkasten für Vor-Ort-Support an Windows-PCs: Der Techniker verbindet Claude Code mit dem Rechner, Claude diagnostiziert, schlägt Maßnahmen vor, führt Freigegebenes aus und schreibt einen Kurzbericht pro Gerät. Alles Wiederkehrende (Skripte, Regeln, Schwellwerte, Berichtsvorlage, Ablauf) liegt hier fertig bereit.

**Stand:** Die Skripte sind syntaktisch geprüft, statisch analysiert und durch automatische Tests abgedeckt (unter Linux mit PowerShell 7 ausgeführt). Sie wurden noch **nicht auf einem echten Windows-PC ausgeführt**. Vor dem ersten Kundeneinsatz: Probelauf am eigenen Rechner (siehe [docs/EINRICHTUNG.md](docs/EINRICHTUNG.md)).

## So läuft ein Einsatz

```
USB-Stick einstecken ─► Start-Support.cmd ─► /pc-support
                                                │
   1 Aufnahme      Anliegen, Backup-Frage, Kundendatei, frühere Berichte
   2 Diagnose      9 Module, nur lesend ─► Befunde mit Schwere und Nachweis
   3 Plan          Maßnahmen nach Sicherheitsstufe ─► Techniker gibt frei
   4 Umsetzung     Wiederherstellungspunkt, Standardpaket, Einzelmaßnahmen
   5 Nachmessung   zweite Diagnose ─► Vorher-Nachher-Kennzahlen
   6 Bericht       Bericht.md / .html / .pdf, Kopie auf den Desktop des Kunden
   7 Abschluss     /logout, Abschluss.cmd, Berichte später committen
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

1. Einmalig vorbereiten: [docs/EINRICHTUNG.md](docs/EINRICHTUNG.md) (privates Repo, Support-Stick, Probelauf).
2. Am Kunden-PC: Stick einstecken, `Start-Support.cmd` doppelklicken, in Claude Code `/login`, dann `/pc-support`.
3. Zum Schluss: `/pc-abschluss`, Claude beenden, `Abschluss.cmd`.
4. Zurück am eigenen Rechner: `berichte/` und `kunden/` committen.

Läuft Claude Code auf einem Gerät nicht (32 Bit, Windows älter als 10 1809, kein Internet): `Nur-Diagnose.cmd` sammelt die Daten auf den Stick, die Auswertung macht Claude später mit `/pc-diagnose`.

## Aufbau

```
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
kunden/                    eine Datei je Kunde: NAS, Besonderheiten, offene Punkte
berichte/<PC>/<Datum>/     Ergebnisse je Gerät und Besuch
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

`berichte/` und `kunden/` enthalten Kundendaten (Gerätenamen, Benutzernamen, installierte Software). Das Repo muss **privat** bleiben. Die umfangreichen Rohdaten (`raw/`, `logs/`) sind per `.gitignore` vom Commit ausgenommen; wer gar keine Berichte im Repo möchte, trägt dort `berichte/*/` ein.
