---
name: pc-nas
description: NAS- und Netzlaufwerk-Probleme an einem Windows-PC eingrenzen und beheben - Laufwerk getrennt, rotes X, Zugriff verweigert, Kennwortabfrage, NAS nicht sichtbar, langsame Übertragung.
argument-hint: "[\\\\nas\\freigabe oder IP] [Symptom]"
---

# NAS und Netzlaufwerke

Lies zuerst `docs/playbooks/nas.md` (Entscheidungsbaum und typische Ursachen). Argumente: $ARGUMENTS

## 1 Fakten sammeln

- Symptom genau: Seit wann? Nur dieser PC oder alle? Fehlermeldung oder Fehlercode (z. B. 0x80070035, 0x80004005, Systemfehler 53, 67, 86, 1219, 1326, 1272, 1909)?
- NAS-Adresse und Freigabe aus `kunden/<Name>.md` oder vom Kunden.

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Invoke-Diagnose.ps1 -Module network,inventory -NasTarget \\<nas>\<freigabe>
```

Lies `raw\<phase>\network.json`: `NasHosts` (Auflösung, Ping, Port 445, Dialekt), `Netzlaufwerke`, `SMB`, `Netzwerkprofile`, `Dienste`, `GespeicherteAnmeldungen`.

## 2 Eingrenzen von unten nach oben

1. **Erreichbar?** Name aufgelöst, Ping, Port 445. Wenn nicht: Problem liegt im Netz oder am NAS, nicht an Windows.
2. **Anmeldung?** Server erreichbar, Zugriff scheitert: Zugangsdaten, gespeicherte falsche Anmeldung, Kontosperre am NAS, Gastzugriff.
3. **Protokoll?** SMB1-only-NAS, Signierung, Gast-Blockade ab Windows 11 24H2.
4. **Komfort?** Laufwerk nach Neustart getrennt, NAS nicht in der Netzwerkumgebung, langsam.

Beachte die Falle aus `CLAUDE.md`: In der erhöhten Shell sind die Laufwerke des Benutzers nicht verbunden. Teste mit UNC-Pfaden und lass den Kunden im Explorer gegenprüfen.

## 3 Beheben (kleinster Eingriff zuerst)

| Ursache | Maßnahme | Stufe |
|---|---|---|
| Namensauflösung, Cache | `Repair-Nas.ps1 -Action FlushDns` | 1 |
| Dienste aus | `-Action StartServices` | 1 |
| Netzwerk „Öffentlich“ | `-Action SetPrivateProfile` | 2 |
| Falsche oder alte Zugangsdaten | `-Action Remap -DriveLetter Z -Path \\nas\freigabe -User <name>` (Kennwort tippt der Kunde im geöffneten Fenster) | 2 |
| Name nicht auflösbar, IP geht | `-Action AddHostsEntry -HostName nas -Ip x.x.x.x` und feste IP am Router empfehlen | 2 |
| Rotes X nach dem Start | `-Action WaitForNetwork` | 2 |
| Laufwerke für Admin-Programme unsichtbar | `-Action EnableLinkedConnections` | 2 |
| NAS verlangt Gast, kein Signing, SMB1 | Erst NAS-Einstellungen und Firmware prüfen. Nur wenn unmöglich: `-Action AllowInsecureGuest`, `DisableSigningRequirement`, `EnableSmb1` mit `-Bestaetigt` | 3 |

Einstellungen am NAS selbst (SMB-Version, Benutzer, Rechte, Firmware) nimmt der Techniker in der Weboberfläche vor; sag ihm konkret, was zu prüfen ist, und protokolliere es mit `Add-ActionLog.ps1`.

## 4 Prüfen und festhalten

Diagnose-Modul `network` erneut laufen lassen und den Kunden im Explorer eine Datei öffnen und speichern lassen. Trage NAS-Modell, Adresse, Freigaben, Benutzername (kein Kennwort) und die gefundene Ursache in `kunden/<Name>.md` ein.
