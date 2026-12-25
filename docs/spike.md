# Phase 1: Machbarkeit

Stand: **vorbereitet, Ergebnisse von echter Hardware fehlen noch.** Eine Zeile gilt erst als erledigt,
wenn sie auf echten Geräten getestet wurde.

- Anleitungen: [1a WireGuard](anleitungen/phase-1a-wireguard.md), [1b iPhone](anleitungen/phase-1b-iphone.md)
- Code: `spike/`. Er ist nur für diesen Test und wird später ersetzt.

## Von Claude getestet (ohne echte Hardware)

Umgebung: Ubuntu 24.04 in einer VM, Kernel 6.8, WireGuard aus dem Kernel, nachgebautes Netz aus Internet,
Router, Heimnetz und drei Handys. **Nicht** getestet: Debian 13, dein Router, echter Mobilfunk.

| Test | Ergebnis |
| --- | --- |
| `spike/wireguard/test-netns.sh` | 42 von 42 Prüfungen bestanden |
| Verbindung von außen und aus dem Heim-WLAN, Heim-IP sichtbar, DNS im Tunnel | bestanden |
| Heimnetz, Router, VM, eigene öffentliche IP und andere Mitglieder gesperrt | bestanden |
| IPv6 abgewiesen, Mitschnitt zeigt keinen Verkehr am Tunnel vorbei | bestanden |
| Handy hinzufügen und sperren, während ein anderes ohne Paketverlust weiterläuft | bestanden |
| Gegenprobe ohne Firewall-Regeln: Test schlägt wie gewünscht an | 7 Prüfungen rot |
| Einrichtung mit systemd, danach VM-Neustart | alles wieder aktiv |
| iPhone-Skript: Ablauf und Fehlerfälle mit nachgebautem iPhone | bestanden, sagt nichts über echte iPhones |
| Fertige Python-Pakete für Windows und Mac (Apple-Chip), Python 3.13 | vorhanden, Installation dort nicht getestet |

## 1a: WireGuard auf dem Heimserver (testet der Nutzer)

| Nr. | Test | Ergebnis |
| --- | --- | --- |
| 1 | Mobilfunk: öffentliche IP ist die des Heimanschlusses | offen |
| 2 | Kein DNS-Leck | offen |
| 3 | Kein IPv6-Leck | offen |
| 4 | Router über VPN nicht erreichbar | offen |
| 5 | Proxmox über VPN nicht erreichbar | offen |
| 6 | Geschwindigkeit (Download / Upload) | offen |
| 7 | Wechsel WLAN / Mobilfunk | offen |
| 8 | Im Heim-WLAN, öffentliche oder lokale Adresse nötig? | offen |
| 9 | `remove` sperrt sofort | offen |
| 10 | Nach VM-Neustart alles wieder da | offen |

## 1b: iPhone-Standort (testet der Nutzer)

| Test | A: USB | B: USB + VPN | C: WLAN | D: WLAN + VPN |
| --- | --- | --- | --- | --- |
| Setzen | offen | offen | offen | offen |
| Ändern in unter 5 s | offen | offen | offen | offen |
| Hält 2 min bei gesperrtem iPhone | offen | offen | offen | offen |
| Standort nach Verbindungsabbruch | offen | offen | offen | offen |
| Neu verbinden | offen | offen | offen | offen |
| Zurücksetzen | offen | offen | offen | offen |
| Nach Programmabsturz zurücksetzbar | offen | offen | offen | offen |
| Ohne Admin-Rechte | offen | offen | offen | offen |

## Was die Ergebnisse entscheiden

| Ergebnis | Folge |
| --- | --- |
| 1a scheitert über Mobilfunk | Stopp. Alternativen: anderer UDP-Port, IPv4 beim Anbieter klären, kleiner Mietserver als Zwischenstation |
| Nur im Heim-WLAN scheitert die öffentliche Adresse | Kein Problem, die App bekommt eine zweite, lokale Adresse |
| USB klappt, WLAN nicht | PC-Helfer nur mit Kabel |
| WLAN klappt nur ohne VPN | Mit aktivem VPN nur Kabel, denn ohne VPN wird nicht simuliert |
| Auch USB klappt nicht | Stopp. Teilnahme nur mit Android |
| Standort springt nach Abbruch zurück | Die App muss deutlich warnen: ohne PC gilt wieder der echte Standort |
| Standort bleibt nach Abbruch stehen | Der Helfer muss nach jedem Start aufräumen können |
