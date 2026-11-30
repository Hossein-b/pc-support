# Playbook: NAS und Netzlaufwerke

## 1 Entscheidungsbaum

```
Diagnose: Invoke-Diagnose.ps1 -Module network -NasTarget \\nas\freigabe
│
├─ Name nicht auflösbar (NAS_NAME_UNRESOLVED)
│    ├─ IP des NAS aus dem Router holen, mit -NasTarget <IP> testen
│    ├─ IP geht ─► Namensproblem: FlushDns, sonst AddHostsEntry + feste IP im Router
│    └─ IP geht auch nicht ─► wie „antwortet nicht“
│
├─ Antwortet nicht (NAS_UNREACHABLE)
│    ├─ NAS an? LEDs, Weboberfläche von einem anderen Gerät?
│    ├─ PC im selben Netz? Gast-WLAN, zweiter Router, VPN aktiv, Mesh mit Client-Isolation
│    └─ IP des NAS geändert (kein fester DHCP-Eintrag)?
│
├─ Erreichbar, Port 445 zu (NAS_SMB_PORT_CLOSED)
│    └─ Am NAS: SMB/Windows-Dateidienst aktiv? NAS-Firewall? Dienst hängt ─► NAS neu starten
│
├─ Port 445 offen, Zugriff scheitert (NAS_DRIVE_ACCESS)
│    ├─ Fehler 1326 / 86 / Kennwortabfrage wiederholt ─► Zugangsdaten: Remap mit -User
│    ├─ Fehler 1219 ─► mehrere Anmeldungen am selben Server: alle Verbindungen trennen, neu verbinden
│    ├─ Fehler 0x80070035 / 53 trotz offenem Port ─► Namensauflösung oder SMB-Version
│    ├─ Fehler 1272 / „Gastzugriff blockiert“ ─► NAS verlangt Gast: Benutzer am NAS anlegen (richtig) oder Stufe 3
│    ├─ Fehler 0xc000a000 / Signierung ─► ab Windows 11 24H2: Signierung am NAS aktivieren oder Stufe 3
│    └─ Zugriff verweigert auf Unterordner ─► Rechte am NAS
│
└─ Funktioniert, aber …
     ├─ rotes X nach dem Start, Klick verbindet ─► WaitForNetwork; bei WLAN normal
     ├─ NAS fehlt in „Netzwerk“ ─► SetPrivateProfile, StartServices; Zugriff per \\name geht trotzdem
     ├─ Programme „als Administrator“ sehen das Laufwerk nicht ─► EnableLinkedConnections
     └─ langsam ─► Abschnitt 4
```

## 2 Wichtige Zusammenhänge

- **Benutzerkontext:** Netzlaufwerke und gespeicherte Anmeldungen gehören zur Anmeldesitzung des Benutzers. In der Admin-Konsole von Claude sind sie nicht sichtbar. Die Diagnose liest deshalb die dauerhaften Zuordnungen aus der Registry des Benutzers; `Remap` startet ein Fenster in der Sitzung des Benutzers.
- **Ein Server, eine Anmeldung:** Windows erlaubt pro Servername nur eine Anmeldung gleichzeitig. Zwei Freigaben mit verschiedenen Benutzern funktionieren nur über Umweg (einmal Name, einmal IP) und sind eine Fehlerquelle; besser am NAS einen Benutzer mit Rechten auf beide Freigaben.
- **Gespeicherte Anmeldungen** (Anmeldeinformationsverwaltung) mit altem Kennwort führen zu wiederholten Fehlversuchen und teils zur Kontosperre am NAS (Synology/QNAP Auto-Block). Nach einer Kennwortänderung immer `Remap` mit `-User`; bei Sperre am NAS die Blockliste leeren.
- **Windows 11 ab 24H2:** SMB-Signierung ist Pflicht und der Gast-Fallback ist je nach Edition abgeschaltet (Stand in `network.SMB` ablesen). Alte NAS und Router-USB-Freigaben ohne Kennwort brechen dadurch. Richtige Lösung: Benutzer mit Kennwort am NAS, aktuelle Firmware, SMB2/3 und Signierung zulassen. Die Lockerung in Windows ist Stufe 3.
- **SMB1:** In aktuellem Windows nicht installiert. Nur für sehr alte Geräte (alte WD My Book Live, alte Fritzbox-Firmware, XP-Ära-NAS) und nur als Übergang; im Bericht Ersatz empfehlen.
- **Fritzbox-NAS und Router-USB:** neuere Fritz!OS-Versionen (ab etwa 7.20) sprechen SMB2/3; ältere nur SMB1, also zuerst Fritz!OS aktualisieren; Zugriff braucht einen Fritzbox-Benutzer mit NAS-Recht. Tempo bleibt mäßig.
- **Uhrzeit:** Weicht die Uhr des PCs oder NAS stark ab, scheitern Anmeldungen. Zeit am NAS (NTP) und am PC prüfen.
- **Sicherheitssoftware:** Firewalls von Drittanbietern stufen das Heimnetz teils als öffentlich ein und blockieren SMB ausgehend oder die Erkennung.

## 3 Am NAS selbst prüfen (Techniker, Weboberfläche)

| Hersteller | Wo |
|---|---|
| Synology DSM | Systemsteuerung > Dateidienste > SMB: aktiviert, minimale Version SMB2, maximale SMB3; Erweitert: Signierung „automatisch/erzwingen“. Benutzer und Freigaberechte. Sicherheit > Schutz: Auto-Blockierung prüfen. |
| QNAP QTS | Systemsteuerung > Netzwerk- und Dateidienste > Win/Mac/NFS > Microsoft-Netzwerk: aktiviert, Erweiterte Optionen: höchste SMB-Version 3, niedrigste 2. Zugriffsschutz prüfen. |
| WD My Cloud | Einstellungen > Netzwerk > Windows-Dienste: SMB-Protokoll auf SMB2/3. Alte Modelle ohne Firmware-Support ersetzen. |
| Fritzbox | Heimnetz > USB/Speicher > Heimnetzfreigabe; System > Fritzbox-Benutzer mit Recht „Zugang zu NAS-Inhalten“. |

Firmware-Stand notieren. Ein NAS ohne Sicherheitsupdates, das aus dem Internet erreichbar ist (Portfreigaben, QuickConnect ohne 2FA), ist ein eigener Punkt für den Bericht.

## 4 Langsame Übertragung

1. `network.Adapter`: LAN mit 100 Mbit/s statt 1000 (`NET_LINK_SLOW`) bedeutet Kabel (vier statt acht Adern, Knick, alter Stecker), Switch- oder Router-Port. Anderes Kabel und anderen Port testen.
2. WLAN: Signal und Band. Für Backups und große Dateien Kabel empfehlen.
3. Viele kleine Dateien sind über SMB grundsätzlich langsam; als Archiv übertragen oder Synchronisations-Tool des NAS nutzen.
4. NAS-Seite: volle oder degradierte Volumes, laufender RAID-Rebuild, Indizierung, schwache CPU bei Verschlüsselung.
5. Virenscanner mit Netzwerkscan.
6. SMB1 in Benutzung (`NAS_SMB1_IN_USE`) ist deutlich langsamer.

## 5 Nach der Lösung

- Kunde öffnet und speichert selbst eine Datei auf jedem Laufwerk.
- Ein echter Neustart prüft, ob die Verbindung den Start übersteht (wenn zeitlich möglich).
- In `kunden/<Name>.md` eintragen: NAS-Modell, Firmware, Name und IP, Freigaben und Laufwerksbuchstaben, Benutzername (kein Kennwort), Ursache und Lösung.
- Im Bericht: ob eine Stufe-3-Lockerung gesetzt wurde und was die saubere Lösung wäre.
