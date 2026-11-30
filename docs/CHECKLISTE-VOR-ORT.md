# Checkliste vor Ort

## Vor der Abfahrt

- [ ] Stick aktuell (`git pull`), BitLocker-Kennwort parat
- [ ] Kundendatei vorhanden oder `_VORLAGE.md` kopiert
- [ ] Eigenes Handy oder Notebook für die Claude-Anmeldung
- [ ] Bei Hardware-Themen: Druckluft, Schraubendreher, ggf. SSD, RAM, SATA-USB-Adapter, LAN-Kabel

## Am Gerät

- [ ] Kunde nach Anliegen, Backup und Tabus gefragt
- [ ] Laptop am Netzteil
- [ ] Offene Arbeit des Kunden gespeichert, Programme geschlossen
- [ ] `Start-Support.cmd` gestartet, UAC bestätigt (Konto notiert, falls anderes Admin-Konto)
- [ ] `/login` über eigenes Gerät, nicht im Browser des Kunden
- [ ] `/pc-support` gestartet

## Während der Arbeit

- [ ] Plan gelesen, Stufe 1 freigegeben, Stufe 2 einzeln entschieden
- [ ] Wiederherstellungspunkt erstellt (steht im Protokoll)
- [ ] Deinstallationen und Autostart-Änderungen mit dem Kunden abgestimmt
- [ ] NAS-Kennwort nur im geöffneten Fenster eingegeben, nie im Chat
- [ ] Neustart angekündigt, bevor er passiert

## Vor dem Gehen

- [ ] Nachmessung gelaufen
- [ ] Kunde hat Hauptanliegen selbst geprüft (Programm starten, Datei vom NAS öffnen, drucken)
- [ ] Bericht erstellt, Kopie auf dem Desktop des Kunden, kurz erklärt
- [ ] Laufende Hintergrundvorgänge und offener Neustart dem Kunden genannt
- [ ] `/pc-abschluss`, `/logout`, Claude beendet, `Abschluss.cmd` gelaufen
- [ ] Keine Repo-Kopie auf dem PC, Stick abgezogen

## Zurück im Büro

- [ ] `git add berichte kunden docs/ERFAHRUNGEN.md`, commit, push
- [ ] Empfehlungen mit Angebotsbedarf (SSD, RAM, Neugerät) nachverfolgen
