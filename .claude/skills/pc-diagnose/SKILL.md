---
name: pc-diagnose
description: Nur lesende Diagnose eines Windows-PCs ohne jede Änderung - für eine schnelle Einschätzung, ein Angebot oder die Auswertung von Daten, die mit Nur-Diagnose.cmd gesammelt wurden.
argument-hint: "[Modul oder Sitzungsordner]"
---

# Diagnose ohne Eingriff

Es wird nichts verändert. Keine Aktionsskripte, keine eigenen schreibenden Befehle.

Argumente: $ARGUMENTS

## Am PC

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1
```

Einzelne Bereiche: `-Module performance` (auch `startup`, `apps`, `storage`, `security`, `network`, `updates`, `health`, `inventory`; mehrere mit Komma). Schneller ohne Update-Suche: `-Quick`. Gründlicher beim Speicherplatz: `-Deep`.

## Vorhandene Daten auswerten

Wurde die Diagnose mit `Nur-Diagnose.cmd` gesammelt (auch von einem anderen Rechner oder in der Cloud-Sitzung), arbeite direkt mit dem Sitzungsordner `berichte/<HOST>/<Datum>/`: `befunde-vorher.json`, `kennzahlen-vorher.json`, `raw/vorher/*.json`.

## Ergebnis

Gib dem Techniker eine Einschätzung in dieser Form:

1. **Gerät:** Modell, Alter, CPU, RAM, Datenträgertyp, Windows-Version und Support-Status, Geräteklasse.
2. **Hauptursachen** für das Anliegen (höchstens drei), jeweils mit Nachweis aus den Daten.
3. **Was sich mit Software lösen lässt** (Maßnahme, Stufe, erwartete Wirkung, Dauer).
4. **Was Hardware oder eine Entscheidung braucht** (SSD, RAM, Windows-Upgrade, NAS-Einstellung).
5. **Risiken**, die sofort Aufmerksamkeit brauchen (Datenträger, kein Virenschutz, Schadsoftware-Spuren, kein Backup).

Wenn daraus ein Bericht werden soll: Skill `pc-bericht`.
