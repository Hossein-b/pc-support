# Playbook: Langsamer PC und Altgeräte

Ziel: die eine oder zwei Ursachen finden, die den Rechner wirklich bremsen, statt alle Stellschrauben zu drehen.

## 1 Ursache nach Symptom

| Symptom | Zuerst prüfen (Modul, Feld) | Typische Ursache |
|---|---|---|
| Alles zäh, Datenträger-LED dauernd an | `performance.Datentraegerlast`, `inventory.Systemdisk`, `Arbeitsspeicher` | HDD als Systemlaufwerk, zu wenig RAM (Auslagerung), Update oder Scan im Hintergrund |
| Start dauert Minuten | `performance.Startzeit` (Bremser), `startup.Autostart` | Zu viele Autostarts, HDD, hängender Dienst, Netzlaufwerk nicht erreichbar |
| Nach dem Start erst langsam, dann normal | `startup`, `performance.CPU.TopProzesse` | Autostart-Stau, Updater, Cloud-Synchronisation |
| Wird über den Tag langsamer | `performance.Arbeitsspeicher`, `Browser`, `inventory.Windows.LaufzeitTage` | RAM voll durch Browser, Speicherleck, wochenlang kein Neustart |
| Lüfter laut, ruckelt unter Last | `performance.TemperaturenC`, `Energie`, `FrequenzProzentAktuell` | Staub, alte Wärmeleitpaste, Drosselung |
| Oberfläche ruckelt, Videos stocken | `inventory.Grafik`, `updates.ProblemGeraete` | Basis-Grafiktreiber, fehlender Chipsatztreiber |
| Plötzlich langsam seit Datum X | `health`, `updates.Verlauf`, `apps` (InstalliertAm) | Neues Programm, fehlgeschlagenes Update, sterbender Datenträger |
| Internet langsam, PC sonst normal | `network.Adapter`, `WLAN`, `security.Proxy` | WLAN-Signal, 100-Mbit-Link, Proxy oder Adware, DNS |
| Programme hängen beim Öffnen und Speichern | `network.Netzlaufwerke`, `health` | Totes Netzlaufwerk, Datenträgerfehler, Virenscanner |

## 2 Erst ausschließen: Hardware am Ende

Bei `DISK_HEALTH_BAD`, `DISK_SMART_FAIL`, `HEALTH_DISK_ERRORS`, `DISK_READ_ERRORS` oder `HEALTH_VOLUME_REPAIR`:

- Keine Bereinigung großer Mengen, keine Defragmentierung, keine Funktionsupdates.
- Sofort Datensicherung mit dem Kunden klären, dann Datenträger tauschen (Klonen nur, wenn die Quelle noch fehlerfrei liest).
- Im Bericht ganz oben nennen.

Unerwartete Abschaltungen, WHEA-Fehler und Bluescreens mit wechselnden Codes deuten auf Netzteil, RAM oder Hitze. Software-Tuning hilft dann nicht.

## 3 Messwerte richtig lesen

- **Messzeitpunkt:** In den ersten Minuten nach dem Start und während `TiWorker`, `TrustedInstaller`, `MsMpEng`, `SearchIndexer`, `CompatTelRunner` oder `OneDrive` arbeiten, ist hohe Last normal. Notieren, warten oder den Vorgang abschließen lassen (Updates installieren!), dann erneut `-Module performance`.
- **RAM:** Unter 4 GB ist mit aktuellem Windows und Browser immer am Limit. `CommitProzent` über 90 heißt: Es wird ausgelagert; auf HDD ist das der Hauptgrund für „hängt“.
- **Datenträger-Aktivität 100 % auf HDD** mit niedrigem Durchsatz ist typisch für HDD plus Auslagerung plus Hintergrunddienste. Auf SSD wäre es ein Warnsignal (Zustand prüfen).
- **Freier Speicher:** Unter 10 bis 15 % werden Updates, Auslagerung und SSDs deutlich langsamer.
- **Startzeit:** Die Zahl stammt aus dem Windows-Diagnoseprotokoll und bezieht sich auf den letzten echten Start. Erst der zweite Start nach den Änderungen zeigt den Gewinn.

## 4 Maßnahmen nach Wirkung

1. **Platz schaffen**, wenn knapp: `Clear-Junk.ps1 -Kategorie standard`, dann große Stufe-2-Posten; große Ordner mit dem Kunden ansehen (`Invoke-Diagnose.ps1 -Module storage -Deep`).
2. **Dauerläufer beenden:** hängende Prozesse, doppelte Virenscanner (`SEC_MULTI_AV`), Tuning-Tools, Krypto- oder Adware-Verdacht (siehe `sicherheit.md`).
3. **Autostart ausdünnen:** alles mit Einstufung `entbehrlich` nach Rücksprache; `pruefen` und `unbekannt` einzeln klären. Deaktivieren, nicht löschen.
4. **Ungenutztes deinstallieren:** Bloatware, abgelaufene Testversionen, veraltete Software. Weniger Programme heißt weniger Updater, Dienste und Aufgaben.
5. **Ausstehende Updates fertigstellen** und neu starten. Ein halb installiertes Update bremst dauerhaft.
6. **Treiber:** Grafik und Chipsatz, wenn Basistreiber oder Problemgeräte gemeldet sind.
7. **Tuning** (`Set-PerformanceTweak.ps1`), siehe unten.
8. **Browser:** Erweiterungen ausmisten, Speichersparmodus (Chrome: „Arbeitsspeicher-Sparmodus“, Edge: „Tabs im Ruhezustand“) einschalten, Start mit „Neuer Tab“ statt 30 wiederhergestellten Tabs. Das stellt der Techniker in der Oberfläche ein.
9. **Datenträger optimieren:** SSD TRIM; HDD-Defragmentierung nur bei gesundem Laufwerk und Zeit.

## 5 Tuning-Katalog

`Set-PerformanceTweak.ps1 -List` zeigt alle Einträge. Alle sind umkehrbar (`-Undo -Id ...`).

| Geräteklasse | Empfehlung |
|---|---|
| `aktuell` | Nur bei Befund: `powerplan-balanced`, `cpu-max-100`, `pagefile-auto`. Optional Profil `Standard` (Werbe-Apps, Game DVR, Speicheroptimierung). |
| `altgeraet` | Profil `Altgeraet` (visuelle Effekte, Transparenz, Hintergrund-Apps, Werbe-Apps, Game DVR, Speicheroptimierung). Bei Edge als Hauptbrowser und knappem RAM `edge-background-off`. |
| `altgeraet_kritisch` | Zusätzlich abwägen: `compat-appraiser-off`, bei reiner HDD-Dauerlast `search-index-off` oder `sysmain-off` (jeweils erklären, was schlechter wird). |
| Desktop mit kleinem Laufwerk | `hibernate-off` gibt mehrere GB frei. Nicht auf Laptops. |
| Updates oder Treiber greifen nicht, Uptime wochenlang | `faststartup-off` |

Nicht tun, auch wenn es in Foren steht: Auslagerungsdatei abschalten, Windows Update oder Defender deaktivieren, Dienste pauschal nach Listen abschalten, Registry-Cleaner, „RAM-Optimierer“, Prefetch-Ordner leeren, MSConfig „Prozessoranzahl“ setzen.

## 6 Wenn Software nicht reicht: Empfehlung in den Bericht

| Befund | Empfehlung | Hinweis |
|---|---|---|
| HDD als Systemlaufwerk | SATA-SSD (oder NVMe, wenn Steckplatz vorhanden), Klonen oder Neuinstallation | Größter Einzelgewinn; Start oft von Minuten auf unter 30 Sekunden |
| Unter 8 GB RAM | Auf 8 bis 16 GB aufrüsten | Typ, Takt und freie Slots stehen in `inventory.RAM`; bei verlötetem RAM nicht möglich |
| Hohe Temperatur, Drosselung | Reinigen, Wärmeleitpaste, Lüfter prüfen | Bei Laptops ab etwa fünf Jahren Standard |
| Windows ohne Support, Windows 11 nicht möglich | Ersatzgerät oder bewusste Weiternutzung mit ESU oder offline | Nicht selbst entscheiden; Risiko erklären |
| 32-Bit-Windows auf 64-Bit-CPU | Neuinstallation 64 Bit | Nur mit Backup und Lizenzklärung |
| CPU mit 2 Threads, 4 GB, HDD | Ehrliche Einschätzung: Aufrüstung lohnt nur begrenzt | Wirtschaftlichkeit ansprechen |

## 7 Sonderfall Windows 10 nach Support-Ende

Sicherheitsupdates gibt es nur noch mit ESU. Prüfen, ob das Gerät Updates erhält (`updates.LetztesUpdate`, Einstellungen > Windows Update). Ist Windows 11 möglich (`WIN11_POSSIBLE`), Upgrade als eigene Maßnahme mit Backup einplanen; es dauert auf Altgeräten ein bis drei Stunden und gehört nicht in einen normalen Wartungstermin ohne Absprache. Umgehungen der Hardwareprüfung nicht anwenden.
