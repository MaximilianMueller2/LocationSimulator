# Risikoliste

Stand: Phase 0. Stufe = Wahrscheinlichkeit und Schaden zusammen.

## Kann das Projekt oder einen Teil kippen

| # | Risiko | Stufe | Umgang | Klärung |
| --- | --- | --- | --- | --- |
| R1 | **iPhones brauchen dauerhaft einen erreichbaren PC.** Ohne PC keine Simulation. Was nach dem Trennen passiert, ist offen. | hoch | Klar in der App anzeigen. Alternativen: PC mitnehmen, iPhone bleibt zu Hause, Teilnahme nur mit Android | Phase 1b |
| R2 | Standort-Simulation per WLAN klappt nicht oder nicht stabil, vor allem mit aktivem VPN | hoch | Dann nur USB | Phase 1b |
| R3 | Apple ändert mit einem iOS-Update die Entwicklerdienste | mittel | Version festlegen, Updates erst auf einem Gerät testen. Kein Ausschluss möglich | laufend |
| R4 | WireGuardKit wird kaum gepflegt: letzter Stand Februar 2023, Bauanleitung nennt Go 1.19 | mittel | Früh in Phase 5 nur den leeren Tunnel bauen. Sonst eigene, geprüfte Kopie mit Korrekturen | Anfang Phase 5 |
| R5 | Router leitet UDP 51820 nicht weiter oder Anbieter blockiert | mittel | Test über Mobilfunk | Phase 1a |

## Sicherheit und Datenschutz

| # | Risiko | Stufe | Umgang |
| --- | --- | --- | --- |
| R6 | **Der gesamte Internetverkehr der Mitglieder läuft über deinen Anschluss.** Nach außen bist du der Absender. | hoch | Nur vertraute Personen. Zugang sofort sperrbar. Rechtliche Fragen musst du selbst klären |
| R7 | Mitglieder erreichen über den Tunnel Heimnetz oder andere Dienste | hoch | Firewall sperrt alles außer DNS, API, Internet; auch die eigene öffentliche IP. Automatische Tests in Phase 2, erneut in Phase 6 |
| R8 | Entferntes Mitglied bleibt verbunden | mittel | Tokens, WebSocket, Peer und laufende Verbindungen kappen; Test in Phase 2 |
| R9 | DNS- oder IPv6-Leck, besonders beim Netzwechsel | mittel | Tests in Phase 3, 5, 6. Android zusätzlich „Durchgehend aktives VPN“ empfehlen |
| R10 | Das Repo ist öffentlich, jemand trägt versehentlich Geheimnisse ein | hoch | `.gitignore`, nur Platzhalter. Empfehlung: Repo auf privat stellen |
| R11 | Standorte oder Tokens landen in Logs, auch im vorhandenen Caddy | mittel | Tokens nie in der URL, Log-Filter mit Test, für die API kein Zugriffsprotokoll |
| R12 | Live-GPS überträgt den echten Standort des Anführers an alle | mittel | Nur nach bewusster Auswahl, sichtbar in der App, Standard ist der feste Punkt |
| R13 | Entwicklermodus und „Diesem Computer vertrauen“ schwächen den Schutz des iPhones | mittel | Nur eigene PCs koppeln, in der Anleitung erklären, Rückweg beschreiben |

## Technik und Betrieb

| # | Risiko | Stufe | Umgang |
| --- | --- | --- | --- |
| R14 | Öffentliche IP wechselt: kurz kein VPN, IP-Prüfung schlägt fehl | hoch | Kurze DNS-Gültigkeit, Name neu auflösen, Sollwert live verteilen |
| R15 | NAT-Loopback fehlt im Heim-WLAN | mittel | Zweite, lokale Adresse; Test in Phase 1a |
| R16 | Laptop als Server: Deckel zu, Akku, Stromsparen, WLAN statt Kabel | mittel | Per LAN-Kabel anschließen, Ruhezustand prüfen |
| R17 | Kein DNS-API-Zugang für das interne Zertifikat | mittel | Nur die Prüf-Unteradresse an einen anderen DNS-Anbieter abgeben oder Alternative vorlegen |
| R18 | Änderung am vorhandenen Caddy stört andere Seiten | mittel | Vorher sichern, Konfiguration prüfen, Rückweg nennen, nur mit deinem OK |
| R19 | Manche Apps erkennen simulierte Standorte und verweigern den Dienst | mittel | Ist so. Wir verbergen nichts. Nutzungsbedingungen der Apps beachten |
| R20 | Android-Apps mischen echte WLAN- oder Google-Standorte dazu | mittel | Alle drei Provider setzen, Test auf echten Geräten |
| R21 | Akku-Sparfunktionen beenden den Android-Dienst | mittel | Im Assistenten prüfen, Anleitung je Hersteller |
| R22 | Android erlaubt nur ein aktives VPN | niedrig | Assistent weist auf andere VPN-Apps hin |
| R23 | Upload-Geschwindigkeit zu Hause begrenzt alle Mitglieder | mittel | In Phase 1a messen |
| R24 | Datenverlust | mittel | Tägliches Backup, Kopie außerhalb der VM, Wiederherstellung testen |

## Lizenzen

| Baustein | Lizenz | Folge |
| --- | --- | --- |
| pymobiledevice3 11.84.0 | GPL-3.0-or-later | Der PC-Helfer nutzt es direkt. Gibst du ihn weiter, muss er unter GPL-3.0 mit Quellcode stehen. Vorschlag: `/pc-helper` unter GPL-3.0 |
| WireGuardKit | MIT | Lizenztext beilegen |

## Offene Punkte

1. Domain- bzw. DNS-Anbieter: Gibt es dort eine API? Aktualisiert schon etwas die wechselnde IP?
2. Wo läuft der vorhandene Caddy (VM, Container, Host) und lauscht er auf 443?
3. Ist UDP 51820 frei? Welcher Router? Welcher Adressbereich im Heimnetz?
4. Genaue iOS- und Android-Versionen (iOS mindestens 17.4?).
5. Ist die PC-Pflicht für die beiden Mitglieder-iPhones in Ordnung (R1)?
