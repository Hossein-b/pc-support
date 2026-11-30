# Ablauf eines Einsatzes

Der Skill `/pc-support` führt Claude durch diese Phasen. Dieses Dokument erklärt, was in jeder Phase passiert und worauf der Techniker achtet.

## Phase 1: Aufnahme (5 Minuten)

- Anliegen in den Worten des Kunden: Was ist langsam, seit wann, wobei? Welche Fehlermeldungen?
- **Backup-Frage.** Ohne aktuelle Sicherung nur Stufe 1 und unkritische Stufe-2-Punkte; bei Datenträgerwarnungen zuerst sichern.
- Was muss unangetastet bleiben (Branchensoftware, Abos, Einstellungen)?
- Zeitrahmen, Neustart möglich?
- Claude liest `kunden/<Name>.md` und den letzten Bericht zum Gerät.

## Phase 2: Diagnose (3 bis 10 Minuten, auf HDD-Geräten länger)

`scripts\Invoke-Diagnose.ps1` startet neun Module. Keines verändert etwas.

| Modul | Liefert | Dauer |
|---|---|---|
| inventory | Gerät, Windows, Support-Status, RAM-Slots, Datenträger, SMART, Akku, Geräteklasse | Sekunden |
| performance | Lastmessung über einige Sekunden, Top-Prozesse, Startzeiten, Energie | 10 bis 20 s |
| startup | Autostart, Aufgaben, Fremddienste mit Einstufung und Signaturprüfung | 10 bis 60 s |
| apps | Programme, Nutzungsschätzung, Bloatware, veraltete Software | 10 bis 60 s |
| storage | Freier Platz, Datenmüll je Kategorie | 0,5 bis 5 min |
| security | Virenschutz, Funde, verdächtige Einstellungen | Sekunden |
| network | Netzwerk, Netzlaufwerke, NAS-Tests | 10 bis 40 s |
| updates | Offene Updates (Online-Suche), Treiber, Problemgeräte, winget | 1 bis 4 min |
| health | Ereignisprotokoll, Abstürze, Dateisystem | 10 bis 60 s |

Ergebnis im Sitzungsordner `berichte\<PC>\<Datum>\`:

```
sitzung.json              Kopf: Gerät, Kunde, Läufe
befunde-vorher.json       alle Befunde mit Titel, Nachweis, Empfehlung, Stufe
kennzahlen-vorher.json    Messwerte für den Vergleich
raw\vorher\<modul>.json   vollständige Daten je Modul
```

Schalter: `-Quick` (ohne Online-Suche nach Updates), `-Deep` (Profilordner-Größen, WinSxS-Analyse), `-Module a,b`, `-NasTarget \\nas\freigabe`.

## Phase 3: Plan und Freigabe

Claude legt eine Übersicht vor: Lage, Standardpaket (Stufe 1), nummerierte Einzelmaßnahmen (Stufe 2) mit Wirkung, Dauer und Rückweg, Empfehlungen (Stufe 3, Hardware), bewusst Unberührtes.

Der Techniker entscheidet, bei Bedarf mit dem Kunden. Abgelehnte Punkte werden als „blockiert“ mit Grund protokolliert und erscheinen im Bericht.

Zusätzlich fragt Claude Code vor jedem Aktionsskript technisch nach (Berechtigungsabfrage). Das ist gewollt: zweite Kontrolle, dass genau das Freigegebene läuft.

## Phase 4: Umsetzung

Reihenfolge:

1. **Wiederherstellungspunkt** (`New-SafetyPoint.ps1`)
2. **Standardpaket:** Bereinigung `standard`, Signaturen und Schnellscan, bei NAS-Themen DNS-Cache und Dienste
3. **Deinstallationen** (erst weg, was nicht gebraucht wird; spart Updates und Autostarts)
4. **Autostart** ausdünnen
5. **Tuning** passend zur Geräteklasse
6. **Bereinigung Stufe 2** (Papierkorb, Browser-Cache, Update-Cache, alte Windows-Installation)
7. **NAS und Netzwerk**
8. **Updates und Treiber** (zuletzt: lange Laufzeit, Neustart)
9. **Reparaturen** (DISM, SFC) nur bei entsprechendem Befund

Niemals parallel: zwei installierende oder reparierende Vorgänge.

## Phase 5: Nachmessung

Nach Neustart (falls nötig) drei bis fünf Minuten warten, dann `Invoke-Diagnose.ps1 -Phase nachher -Quick`. Der Vergleich der Kennzahlen zeigt die Wirkung: freier Speicher, RAM-Belegung, Leerlauf-Last, Autostart-Anzahl, Startzeit (erst nach einem weiteren Start aussagekräftig), offene Updates.

## Phase 6: Bericht

`New-Report.ps1` erzeugt den Entwurf aus Befunden, Protokoll und Kennzahlen. Claude formuliert Zusammenfassung, Empfehlungen und Kundenhinweise und exportiert nach HTML und PDF. Der Kunde bekommt die Kopie auf den Desktop.

Inhalt des Berichts: Gerät, Zusammenfassung, festgestellte Probleme mit Stand (behoben, offen, neu), durchgeführte Maßnahmen mit Rückweg, nicht durchgeführte oder blockierte Maßnahmen mit Grund, Vorher-Nachher-Werte, Empfehlungen.

## Phase 7: Abschluss

`/pc-abschluss`: offene Enden prüfen, Kundendatei aktualisieren, `/logout`, Claude beenden, `Abschluss.cmd`. Beim Ein-Befehl-Start packt `Abschluss.cmd` Berichte, Kundendatei und `docs/ERFAHRUNGEN.md` als ZIP auf einen eingesteckten USB-Stick (sonst auf den Desktop) und löscht danach den Arbeitsordner `C:\ProgramData\pc-support`. Das ZIP kommt ins eigene private Archiv, nie in dieses Repo.

## Mehrere PCs an einem Standort

Jeder PC bekommt seinen eigenen Arbeitsordner, Sitzungsordner und Bericht; der Start-Befehl läuft auf jedem Gerät getrennt. Lange Läufe (Updates) an einem PC anstoßen und währenddessen am nächsten beginnen. Die Kundendatei vom ersten PC kann per Stick auf die weiteren übernommen werden.

## Folgebesuch

Frühere Berichte und die Kundendatei liegen im eigenen Archiv. Sollen sie berücksichtigt werden, nach dem Start-Befehl in `C:\ProgramData\pc-support\berichte\<PC>\` bzw. `kunden\` legen; Claude vergleicht dann: Was wurde empfohlen, was umgesetzt, was ist neu?
