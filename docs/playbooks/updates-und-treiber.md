# Playbook: Windows-Updates, Treiber und Programme

## 1 Vor jedem Update-Lauf

- Laptop am Netzteil (das Skript blockiert sonst).
- Mindestens 10 bis 15 GB frei auf dem Systemlaufwerk; sonst erst bereinigen.
- Wiederherstellungspunkt vorhanden.
- Ausstehender Neustart (`REBOOT_PENDING`): erst neu starten.
- Zeit: Auf HDD-Geräten können kumulative Updates 30 bis 90 Minuten und der Neustart weitere 10 bis 30 Minuten dauern. Mit dem Kunden absprechen; notfalls nur herunterladen lassen und den Rest dem Kunden für den Feierabend überlassen (im Bericht vermerken).

## 2 Windows-Updates

`Install-Updates.ps1` installiert Qualitäts- und Sicherheitsupdates über den Windows-Update-Agenten. Ausgenommen sind Vorschau-Updates, Funktionsupgrades, Firmware und alles, was Eingaben verlangt. `-WhatIf` zeigt die Auswahl.

| Situation | Vorgehen |
|---|---|
| `UPD_SERVICE_DISABLED` | Ursache suchen (Tuning-Tool, „Update-Blocker“): Tool deinstallieren, `Set-Service wuauserv -StartupType Manual`, auch `UsoSvc` und `BITS` prüfen |
| `UPD_PAUSED` | Einstellungen > Windows Update > Updates fortsetzen |
| `UPD_MANAGED` (WSUS, Richtlinie) | Nicht umgehen; zuständigen Administrator fragen |
| `UPD_SEARCH_FAILED` oder `UPD_FAILED_RECENT` | 1. Platz und Neustart prüfen. 2. `Clear-Junk.ps1 -Kategorie wu_download`. 3. `Repair-SystemFiles.ps1 -Mode Repair`. 4. Erneut installieren. 5. Bleibt ein einzelnes KB hängen: Fehlercode aus dem Protokoll nachschlagen, Update aus dem Microsoft Update-Katalog von Hand installieren. |
| Gerät seit Monaten ohne Updates | Mehrere Durchläufe mit Neustarts einplanen; nach jedem Neustart erneut suchen |
| Windows 10 22H2 | Prüfen, ob ESU-Updates ankommen; sonst nur Hinweis im Bericht |

Funktionsupgrades (z. B. Windows 11 23H2 auf 25H2, Windows 10 auf 11) sind eine eigene Maßnahme: Backup, Zeitfenster, Kompatibilität der Branchensoftware klären. `-FeatureUpgrade` versucht es über Windows Update; zuverlässiger ist der Installationsassistent von Microsoft unter Aufsicht des Technikers.

## 3 Treiber

Reihenfolge der Quellen:

1. **Windows Update** (`Install-Updates.ps1 -Drivers`): signiert, passend, kein Zusatzprogramm.
2. **Hersteller-Tool** des Geräts (steht in `updates.HerstellerTool`): Dell Command | Update, Lenovo System Update oder Vantage, HP Support Assistant, MyASUS. Installation über `winget` oder die Herstellerseite nach Freigabe; nach dem Lauf muss es nicht im Autostart bleiben.
3. **Hersteller der Komponente** (Intel, AMD, NVIDIA, Realtek) für Grafik und Netzwerk, wenn 1 und 2 nichts liefern und ein Problem besteht.

Nie: Treiber-Updater-Programme, Treiberpakete aus unbekannten Quellen.

Wann überhaupt aktualisieren:

- Immer: Basis-Grafiktreiber (`GPU_BASIC_DRIVER`), Geräte mit Fehlercode (`DRV_PROBLEM_DEVICES`).
- Bei passendem Symptom: WLAN-Abbrüche, Bluescreens mit Treibernamen, Ruckeln, Ton- und Dock-Probleme.
- Sonst: funktionierende alte Treiber dürfen bleiben (`DRV_OLD` ist nur ein Hinweis).

Unbekannte Geräte: Hardware-ID aus `updates.ProblemGeraete[].Id` (`VEN_xxxx&DEV_xxxx`) nachschlagen; oft fehlt nur der Chipsatz- oder Management-Engine-Treiber vom Hersteller.

Nach Treiberinstallation mit Problemen: Geräte-Manager > Treiber > „Vorheriger Treiber“ oder Wiederherstellungspunkt.

## 4 BIOS und Firmware (Stufe 3)

Nur mit ausdrücklicher Freigabe und nur, wenn ein konkreter Grund vorliegt (Sicherheitslücke, Stabilitätsproblem, Voraussetzung für Windows 11, Akku- oder Dock-Fehler):

- Netzteil angeschlossen, Akku über 30 %, keine Unterbrechung.
- BitLocker: Wiederherstellungsschlüssel muss vorliegen (Microsoft-Konto des Kunden oder Ausdruck); sonst kann der PC danach den Schlüssel verlangen. Status in `inventory.BitLocker`.
- Über Hersteller-Tool oder Windows Update (`-IncludeFirmware -Bestaetigt`), nie über fremde Quellen.
- SSD-Firmware nur mit Hersteller-Tool und Backup.

## 5 Programme aktualisieren

`Install-Updates.ps1 -Apps` ruft `winget upgrade --all` auf.

- Vorher die Liste ansehen (`-Apps -WhatIf` oder `updates.WingetUpgrades`). Ausnehmen: lizenzgebundene Versionen (ein Upgrade kann eine neue Lizenz verlangen), Branchensoftware, alles, was der Kunde auf einem bestimmten Stand halten will. Dann einzeln: `winget upgrade --id <Id> --silent`.
- `winget` gehört zum Benutzerkonto. In einer Admin-Shell unter anderem Konto fehlt es oder sieht nur maschinenweite Installationen; dann im Benutzerkontext ausführen lassen oder die Programme über ihre eigene Update-Funktion aktualisieren.
- Sicherheitsrelevant und zuerst: Browser, PDF-Reader, Office, Java-Laufzeit, Packprogramme, Fernwartungssoftware.
- Software ohne Updates (`APPS_EOL`) ersetzen oder entfernen, nicht „aktualisieren“.

## 6 Nach dem Lauf

- Neustart mit dem Kunden abstimmen; ohne Neustart sind Updates nicht abgeschlossen und der PC bleibt träge.
- `Invoke-Diagnose.ps1 -Module updates,health -Phase nachher` zeigt, was offen blieb.
- Fehlgeschlagene Updates mit Code im Protokoll lassen; sie gehören in den Bericht.
