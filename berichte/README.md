# Berichte

Während eines Einsatzes entsteht hier ein Ordner je Gerät und Besuch: `berichte/<PC-Name>/<Datum>/`.

| Datei | Inhalt |
|---|---|
| `Bericht.md`, `Bericht.html`, `Bericht.pdf` | Kurzbericht für den Kunden |
| `Bericht-Entwurf.md` | automatisch erzeugter Entwurf |
| `befunde-vorher.json`, `befunde-nachher.json` | Befunde der Diagnose |
| `kennzahlen-*.json` | Messwerte für den Vergleich |
| `aktionen.jsonl` | Protokoll aller Maßnahmen (durchgeführt, blockiert, übersprungen, fehlgeschlagen) |
| `tweaks-undo.json` | Ausgangswerte geänderter Einstellungen |
| `raw/`, `logs/` | Rohdaten und Protokolle |

**Diese Ordner werden nie in dieses (öffentliche) Repo committet**; `.gitignore` schließt sie aus. `Abschluss.cmd` packt sie beim Ein-Befehl-Start als ZIP auf den USB-Stick oder den Desktop. Bewahre die ZIPs in deinem eigenen, privaten Archiv auf.
