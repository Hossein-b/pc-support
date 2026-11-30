<!-- Beispiel mit erfundenen Daten: so sieht ein fertiger Bericht aus (erzeugt aus tests/fixtures/sitzung, Prosa ergänzt). -->

# PC-Support-Bericht: BUERO-PC-03

| | |
|---|---|
| Datum | 2026-11-30 |
| Kunde | Musterpraxis |
| Benutzer | BUERO-PC-03\empfang |
| Gerät | Dell Inc. OptiPlex 3050 (Desktop), S/N ABC1234 |
| Windows | Microsoft Windows 10 Pro, Version 22H2, Build 19045.5011, Support: abgelaufen |
| Ausstattung | Intel(R) Core(TM) i3-7100 CPU @ 3.90GHz; 4 GB RAM; Systemlaufwerk HDD 466 GB (TOSHIBA DT01ACA050) |
| Geräteklasse | Altgerät (HDD, 4 GB RAM) |

## Zusammenfassung

Der PC war vor allem deshalb so langsam, weil das Systemlaufwerk fast voll war (nur noch 6 GB frei) und beim Start 14 Programme gleichzeitig geladen wurden. Nach der Bereinigung sind knapp 42 GB frei, der Arbeitsspeicher ist im Leerlauf zu 64 % statt 91 % belegt und der Start dauert rund 1,5 statt 3,5 Minuten. Das Netzlaufwerk Z: zum NAS funktioniert wieder; Ursache war ein altes gespeichertes Kennwort. Offen bleiben zwei Entscheidungen: Windows 10 erhält keine Sicherheitsupdates mehr, und die mechanische Festplatte bremst das Gerät weiterhin spürbar.

**Befunde:** vorher 2 kritisch / 3 Warnungen / 1 Hinweise, nachher 1 kritisch / 1 Warnungen / 0 Hinweise

## Festgestellte Probleme

| Schwere | Bereich | Problem | Nachweis | Stand |
|---|---|---|---|---|
| Kritisch | Windows | Windows-Version erhält keine Sicherheitsupdates mehr | Windows 10 22H2 (Build 19045), Support-Ende 2025-10-14 | offen |
| Kritisch | Speicherplatz | Laufwerk fast voll | C: 6.2 GB frei von 466 GB (1%) | behoben |
| Warnung | Hardware | Windows läuft auf einer mechanischen Festplatte | Systemlaufwerk ist eine HDD: TOSHIBA DT01ACA050 (466 GB) | offen |
| Warnung | Autostart | Entbehrliche Programme starten mit Windows | 4 entbehrliche Autostarts aktiv: Spotify, Teams / Chat, AdobeAAMUpdater, jusched | behoben |
| Warnung | NAS | Netzlaufwerk verbunden, aber Zugriff schlägt fehl | Z: -> \\nas\praxis: Server erreichbar, Zugriff schlägt fehl | behoben |

## Durchgeführte Maßnahmen

| Bereich | Maßnahme | Ergebnis | Rückgängig machen |
|---|---|---|---|
| Sicherung | Wiederherstellungspunkt erstellen | Sicherungspunkt vor allen Änderungen | Systemwiederherstellung, Punkt „PC-Support 2026-11-30“ |
| Speicherplatz | Temporäre Dateien bereinigt | 7,9 GB temporäre Dateien entfernt | - |
| Autostart | 8 Autostarts deaktiviert (Spotify, Teams, Adobe-Updater, Java-Updater u. a.) | Wirkt ab der nächsten Anmeldung | Task-Manager > Autostart > Aktivieren |

## Nicht durchgeführt oder blockiert

| Bereich | Maßnahme | Status | Grund |
|---|---|---|---|
| Programme | Deinstallation: McAfee LiveSafe | blockiert | Kunde möchte das Abo bis März behalten |
| Updates | Firmware-/BIOS-Updates | blockiert | Nicht nötig und mit Risiko verbunden; nur bei konkretem Anlass |

## Vorher und nachher

| Kennzahl | Vorher | Nachher |
|---|---|---|
| Freier Speicher Systemlaufwerk (GB) | 6.2 | 41.7 |
| Gefahrlos löschbarer Datenmüll (MB) | 8421 | 112 |
| RAM-Belegung (%) | 91 | 64 |
| CPU-Last im Leerlauf (%) | 38 | 9 |
| Datenträger-Aktivität (%) | 97 | 21 |
| Laufende Prozesse | 182 | 131 |
| Letzte Startzeit (s) | 214 | 96 |
| Aktive Autostart-Einträge | 14 | 6 |
| Offene Windows-Updates | 7 | 0 |
| Offene Treiber-Updates | 1 | 0 |
| Geräte mit Treiberproblem | 0 | 0 |
| Kritische Befunde | 2 | 1 |
| Warnungen | 3 | 1 |

## Empfehlungen



- **SSD statt Festplatte** (größter Tempogewinn): SATA-SSD mit 500 GB einbauen und das System klonen. Lohnt sich nur, wenn der PC trotz Windows-10-Ende weiter genutzt werden soll.
- **Arbeitsspeicher auf 8 GB**: ein Steckplatz ist frei, passend ist ein DDR4-Modul mit 4 GB.
- **Windows 10 ohne Sicherheitsupdates**: Der Prozessor (Core i3 der 7. Generation) wird von Windows 11 nicht unterstützt. Mittelfristig Ersatzgerät einplanen; bis dahin kein Online-Banking und keine sensiblen Daten auf diesem PC, oder verlängerte Sicherheitsupdates (ESU) prüfen.
- **McAfee LiveSafe**: Das Abo läuft im März aus. Danach deinstallieren; der in Windows eingebaute Schutz übernimmt automatisch.

## Hinweise für den Kunden

- Bitte heute Abend einmal **neu starten** (nicht nur herunterfahren), damit die letzten Updates abgeschlossen werden.
- Spotify, Teams und die Adobe-Hilfsprogramme starten nicht mehr automatisch mit Windows. Sie lassen sich wie gewohnt über das Startmenü öffnen.
- Das NAS-Kennwort ist jetzt neu gespeichert. Nach einer Kennwortänderung am NAS muss das Laufwerk erneut verbunden werden.
- Eine regelmäßige Datensicherung auf das NAS ist eingerichtet? Bitte gelegentlich prüfen, ob sie noch läuft.

---
Erstellt mit dem PC-Support-Repo. Rohdaten der Diagnose liegen beim Techniker.
