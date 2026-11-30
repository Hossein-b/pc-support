---
name: pc-support
description: Kompletter Support-Einsatz an einem Windows-PC - Aufnahme, Diagnose, Maßnahmenplan, Umsetzung nach Freigabe, Nachmessung, Bericht. Verwenden, wenn der Techniker an einem Kunden-PC startet oder "PC prüfen", "Rechner ist langsam", "Wartung" sagt.
argument-hint: "[Kundenname] [Anliegen]"
---

# Support-Einsatz

Arbeite die Phasen der Reihe nach ab. Halte dich an die Sicherheitsstufen aus `CLAUDE.md`. Nach jeder Phase kurz den Stand nennen; nur an den markierten Stellen auf den Techniker warten.

Argumente: $ARGUMENTS

## 1 Aufnahme (wartet auf Antwort)

Frage in einer Nachricht, soweit nicht aus den Argumenten bekannt:
- Kunde bzw. Standort (für `kunden/<Name>.md` und den Bericht)
- Anliegen in den Worten des Kunden (langsam seit wann, wobei, Fehlermeldungen, NAS-Probleme)
- Gibt es eine aktuelle Datensicherung?
- Was darf auf keinen Fall verändert werden (Branchensoftware, Abos)? Wie viel Zeit ist da, ist ein Neustart möglich?

Lies danach, falls vorhanden, `kunden/<Name>.md` und den letzten Bericht unter `berichte/<HOSTNAME>/`. Der Hostname steht in `$env:COMPUTERNAME`.

## 2 Diagnose

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Kunde "<Name>"
```

Im Hintergrund starten (Update-Suche dauert). NAS-Ziele aus der Kundendatei mit `-NasTarget` mitgeben. Meldet die Ausgabe `CTX_NOT_ADMIN`, den Techniker bitten, über `Start-Support.cmd` neu zu starten.

Lies danach gezielt die Rohdaten zu den wichtigsten Befunden (`raw\vorher\<modul>.json`), vor allem `inventory` (Geräteklasse), `performance` (Top-Prozesse), `startup` (Liste mit Einstufung) und das Modul zum Anliegen des Kunden.

## 3 Plan (wartet auf Freigabe)

Lege dem Techniker eine kompakte Übersicht vor:
- **Lage** in zwei bis drei Sätzen: Gerät, Hauptursache des Anliegens, was sonst auffällt.
- **Stufe 1, Standardpaket** als ein Block zur Sammelfreigabe.
- **Stufe 2** als nummerierte Liste: Maßnahme, erwartete Wirkung, Dauer, Rückweg. Autostarts und Programme einzeln benennen.
- **Stufe 3 und Hardware** nur als Empfehlung mit Risiko bzw. Kostenrahmen.
- **Nicht anfassen:** was du bewusst lässt und warum.

Frage: „Stufe 1 komplett? Welche Nummern aus Stufe 2?“ Abgelehnte Punkte sofort mit `Add-ActionLog.ps1 -Status blockiert` und Grund eintragen.

## 4 Umsetzung

1. `actions\New-SafetyPoint.ps1` (bei ausgeschalteter Systemwiederherstellung nach `-EnableIfDisabled` fragen).
2. Stufe 1: `Clear-Junk.ps1 -Kategorie standard`, `Invoke-DefenderScan.ps1 -Type Quick -UpdateSignatures` (Hintergrund), bei NAS-Themen `Repair-Nas.ps1 -Action FlushDns` und `StartServices`.
3. Freigegebene Stufe-2-Punkte in dieser Reihenfolge: Deinstallationen, Autostart, Tuning, Bereinigung Stufe 2, NAS, Updates und Treiber (zuletzt, weil sie lange laufen und einen Neustart brauchen), Reparaturen.
4. Nach jedem Punkt Ergebnis prüfen. Fehlgeschlagenes einmal mit anderem Weg versuchen, sonst im Protokoll belassen und weitermachen.

Lange Läufe im Hintergrund starten und währenddessen andere Punkte erledigen, aber nie zwei installierende Vorgänge gleichzeitig (Updates, Deinstallation, DISM, SFC).

## 5 Nachmessung

Falls ein Neustart ansteht: Zustimmung holen, Techniker startet danach `Start-Support.cmd` erneut und ruft `/pc-support` auf; mache dann hier weiter. Warte nach dem Start drei bis fünf Minuten, bevor du misst.

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Phase nachher -Quick
```

Vergleiche `kennzahlen-vorher.json` und `kennzahlen-nachher.json`. Ist das Anliegen des Kunden gelöst? Wenn nicht: einmal gezielt nachfassen (Playbook lesen), sonst ehrlich als offen berichten.

## 6 Bericht

Weiter mit dem Skill `pc-bericht`.

## 7 Abschluss

Weiter mit dem Skill `pc-abschluss`.
