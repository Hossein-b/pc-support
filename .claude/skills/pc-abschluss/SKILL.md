---
name: pc-abschluss
description: Einsatz an einem Kunden-PC sauber beenden - offene Punkte prüfen, Kundendatei aktualisieren, Abmelden und Aufräumen vorbereiten. Nach dem Bericht oder wenn der Techniker "fertig" sagt.
---

# Abschluss am Kunden-PC

## 1 Offene Enden

- Laufen noch Hintergrundvorgänge (Updates, Vollscan, DISM, Defragmentierung)? Status nennen; was weiterläuft, gehört in die Kundenhinweise des Berichts.
- Steht ein Neustart aus? Mit dem Kunden klären, im Bericht vermerken.
- Liegt `Bericht.md` samt Export im Sitzungsordner und die Kopie auf dem Desktop des Kunden?
- Wurden temporäre Lockerungen gesetzt, die wieder zurückmüssen (Stufe 3, Testeinstellungen)? Jetzt zurücknehmen oder ausdrücklich im Bericht nennen.

## 2 Wissen sichern

Aktualisiere `kunden/<Name>.md` (bei neuem Kunden aus `kunden/_VORLAGE.md` anlegen): Gerät mit Hostname und Eckdaten, NAS und Freigaben, Besonderheiten, was der Kunde nicht verändert haben möchte, offene Empfehlungen für den nächsten Besuch. Keine Passwörter.

Ist dir im Einsatz etwas aufgefallen, das die Werkzeuge verbessert (neues Autostart-Muster, Skriptfehler, fehlender Befund)? Trage es in `docs/ERFAHRUNGEN.md` ein (Datum, Gerät ohne Kundennamen, Beobachtung, Vorschlag). Skriptkorrekturen, die du vor Ort gemacht hast, dort ebenfalls nennen, damit sie ins Repo übernommen werden.

## 3 Abmelden und aufräumen

Sag dem Techniker die verbleibenden Handgriffe:

1. In Claude Code `/logout` eingeben und Claude beenden.
2. `Abschluss.cmd` im Repo-Ordner starten: entfernt die Anmeldung und Claude Code von diesem PC, falls es für den Einsatz installiert wurde.
3. Wurde die Anmeldung im Browser des Kunden durchgeführt: dort von claude.ai abmelden.
4. Liegt das Repo als Kopie auf dem PC statt auf dem Stick: Ordner `berichte` sichern, dann die Kopie löschen.
5. Später am eigenen Rechner: `berichte/` und `kunden/` committen und pushen.
