# Playbook: Viren, Adware und Betrugsfolgen

Die Diagnose liefert Indizien, kein Urteil. Dieses Playbook hilft beim Einordnen und legt fest, wie weit ein Support-Einsatz geht.

## 1 Einordnen

| Befund | Harmlos, wenn … | Verdächtig, wenn … |
|---|---|---|
| `SEC_REMOTE_TOOLS` | Kunde nutzt es bewusst (Hersteller-Support, Familie, eigener IT-Dienstleister) | Kunde kennt es nicht oder hatte einen Anruf von „Microsoft“, „Bank“, „Telekom“ |
| `SEC_HOSTS_MODIFIED` | Einträge für NAS, Drucker, Entwicklung | Banken, Suchmaschinen, Update- oder Antivirus-Server umgeleitet |
| `SEC_PROXY_SET` | Firmennetz | Privatgerät, unbekannte Adresse, `127.0.0.1:Port` |
| `SEC_EXCLUSIONS` | Einzelne Programmordner von Branchen- oder Backup-Software | Ganze Laufwerke, `C:\Users`, Temp, Dateitypen wie `.exe` |
| `SEC_FORCED_EXTENSIONS` | Domänen- oder Schulgerät | Privatgerät |
| `STARTUP_SUSPICIOUS`, `TASKS_SUSPICIOUS` | Bekanntes Programm ohne Signatur (kleine Hersteller, Skripte des Kunden) | Zufallsnamen, Start aus Temp oder `AppData`, PowerShell mit kodierten Befehlen, `mshta`, `wscript`, `rundll32` mit Pfad im Profil |
| `SEC_RTP_OFF`, `SEC_AV_OFF` | Abgelaufener Fremdscanner blockiert Defender | Lässt sich nicht einschalten, Einstellungen „von Organisation verwaltet“ auf Privatgerät |
| `SEC_THREATS_FOUND` | Alter Fund in einem Download, bereinigt | Wiederkehrend, nicht bereinigt, Fund in Autostart-Pfaden |

## 2 Standardvorgehen

1. `Invoke-DefenderScan.ps1 -Type Quick -UpdateSignatures` (Stufe 1).
2. Bei Verdacht aus der Tabelle oder Funden: Vollscan im Hintergrund (`-Type Full`), verdächtige Autostarts und Aufgaben deaktivieren (`Set-StartupItem.ps1`), danach erneut prüfen.
3. Nicht bereinigbare oder wiederkehrende Funde: Defender Offline (`-Type Offline`, startet neu) nach Zustimmung.
4. Zweitmeinung, wenn der Verdacht bleibt: Microsoft Safety Scanner (MSERT) von der Microsoft-Seite, einmalig ausführbar, keine Installation. Andere Scanner nur nach Absprache mit dem Techniker; nichts Dauerhaftes installieren.
5. Adware-Reste: unerwünschte Programme deinstallieren, Browser-Erweiterungen und Startseite prüfen (Oberfläche), Richtlinienschlüssel unter `HKLM\SOFTWARE\Policies\Google\Chrome` bzw. `Microsoft\Edge` nach Sicherung entfernen (Stufe 2, protokollieren), Proxy zurücksetzen.

Mehrere Virenscanner: einen behalten. Abgelaufene Testversionen (oft McAfee, Norton vom Hersteller) deinstallieren; danach übernimmt Defender automatisch. Hersteller-Entfernungstools nur nutzen, wenn die normale Deinstallation scheitert.

## 3 Nach einem Betrugsanruf oder Fernzugriff durch Fremde

Das ist kein reines PC-Problem. Reihenfolge:

1. Fernwartungssoftware feststellen und nach Rücksprache deinstallieren; auf unbeaufsichtigten Zugriff achten (Dienst läuft, festes Kennwort).
2. Autostart, Aufgaben, neue Benutzerkonten (`security.LokaleAdministratoren`), Proxy, hosts prüfen.
3. Vollscan.
4. Dem Kunden klar sagen (und in den Bericht schreiben): Online-Banking sperren und Bank anrufen, Passwörter von E-Mail, Bank, Shops von einem **anderen** Gerät ändern, Zwei-Faktor einschalten, Kontoauszüge prüfen, Anzeige erwägen.
5. Wurden Zahlungsdaten eingegeben oder Programme mit Admin-Rechten ausgeführt und bleibt Unsicherheit: Neuinstallation nach Datensicherung empfehlen. Diese Entscheidung trifft der Kunde.

## 4 Grenzen

- Kein Entfernen von Schadsoftware „von Hand“ durch Löschen von Systemdateien oder Registry-Zweigen außerhalb klarer Autostart-Einträge.
- Bei Ransomware (verschlüsselte Dateien, Erpresserhinweis): PC vom Netz trennen, nichts bereinigen, Techniker entscheidet über das weitere Vorgehen. Backups nicht anschließen.
- Firmengeräte mit zentraler Verwaltung: nur melden.
- Keine Passwörter auslesen, keine privaten Dateien öffnen, auch nicht „um sicherzugehen“.

## 5 Grundschutz zum Mitgeben (für den Bericht)

- Windows und Programme aktuell halten, unterstützte Windows-Version.
- Ein Virenscanner (Defender genügt), Manipulationsschutz an.
- Arbeiten mit Standardkonto, wenn es für den Kunden praktikabel ist.
- Regelmäßige Datensicherung auf ein getrenntes Medium oder NAS mit Versionierung.
- Browser: Erweiterungen nur aus dem Store und wenige; Benachrichtigungs-Erlaubnisse fremder Seiten entfernen (häufige Quelle von „Virenwarnungen“).
