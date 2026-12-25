# GroupLocation – Projektregeln

Private App für Android (APK) und iOS, bis zu 10 Personen je Gruppe, genau ein Anführer.
Nach der Einrichtung laufen beim Öffnen automatisch: VPN -> IP-Prüfung -> Gruppe -> Standort -> Aktiv.

Mit dem Nutzer wird Deutsch gesprochen. Anleitungen so schreiben, dass Laien sie verstehen.
Details: `docs/plan.md`, `docs/risks.md`, `docs/api/`.

## Arbeitsweise (verbindlich)

- Strikt in Phasen arbeiten. Nach jeder Phase stoppen, zeigen, was zu testen ist, auf das OK warten.
- Vor der Nutzung einer API die aktuelle Doku prüfen, nicht aus dem Gedächtnis arbeiten.
- Scheitert ein Machbarkeitstest: stoppen und Alternativen nennen.
- Nichts als funktionierend melden, was nicht getestet wurde. Immer trennen: „von Claude getestet“
  und „muss der Nutzer testen“.
- Kleine Commits.
- Vorhandene Dienste, Ports, Firewall- und Router-Regeln nie ohne Rückfrage ändern. Das gilt
  besonders für den vorhandenen Caddy und den Proxmox-Host.
- Das Repo ist öffentlich: keine Domain, IP-Adressen, Personennamen, Geräte-IDs oder Secrets.
  Beispiele nutzen `example.com` und Dokumentations-Adressen (`192.0.2.0/24`, `203.0.113.0/24`).

## Phasen

0. Plan, CLAUDE.md, API-Vertrag, Risikoliste. Kein Feature-Code.
1. Machbarkeit: (a) WireGuard auf dem Heimserver, Test über Mobilfunk mit der offiziellen App.
   (b) iPhone-Standort per pymobiledevice3 setzen, ändern, zurücksetzen; mit USB, WLAN, aktivem VPN
   und Verbindungsabbruch. Ergebnisse in `docs/spike.md`.
2. Server und Gateway mit Integrationstests.
3. Android-App, signierte APK, Keystore-Backup erklären.
4. PC-Helfer.
5. iOS-App, Test auf echtem iPhone.
6. Prüfung auf Rechtefehler, DNS-/IPv6-Lecks, Netzwechsel, Neustart, Absturz, Serverausfall.
   Befunde erst auflisten, nach Freigabe beheben.

## Struktur

| Ordner | Inhalt |
| --- | --- |
| `/server` | ASP.NET Core (aktuelle LTS), PostgreSQL, WebSocket |
| `/gateway` | WireGuard und kleiner Verwaltungsdienst |
| `/android` | Kotlin, Jetpack Compose, minSdk 29 |
| `/ios` | Swift, SwiftUI, Packet-Tunnel-Extension |
| `/pc-helper` | Python für Windows, macOS, Linux |
| `/docs` | API-Vertrag (OpenAPI, JSON-Schema), Anleitungen |

## Anforderungen

### Gruppe
- Ersteller ist Anführer, die Rolle ist übertragbar.
- Beitritt per QR-Code oder Einmalcode (24 h), der Anführer bestätigt.
- Entfernen sperrt Konto und VPN-Zugang sofort. Mitglieder können jederzeit selbst austreten.

### Standort
- Modi des Anführers: fester Punkt (Standard, passend zur Heim-IP), Live-GPS, pausiert.
- Änderungen kommen bei verbundenen Mitgliedern in unter 5 Sekunden an.
- Nur der Anführer darf senden, serverseitig geprüft. Nur der letzte Standort wird gespeichert.
- Der Anführer simuliert nie. Bei Rollenwechsel erst Simulation beenden, dann echtes GPS lesen.

### VPN
- WireGuard, eigene feste Tunnel-IP je Gerät. Private Schlüssel entstehen auf dem Gerät und
  verlassen es nie.
- Peers ohne Neustart hinzufügen und entfernen.
- Gesamter IPv4-Verkehr und DNS laufen durch den Tunnel. IPv6 korrekt tunneln oder blockieren.
- Mitglieder erreichen weder einander noch das Heimnetz noch andere Dienste auf dem Server.
  Einzige Ausnahmen: DNS und die API.
- Muss auch im selben WLAN wie der Server funktionieren (NAT-Loopback berücksichtigen).

### Apps
- Einrichtungsassistent, der jeden Schritt wirklich prüft.
- Zustandsautomat VPN -> IP-Prüfung -> Gruppe -> Standort -> Aktiv. Jeder Schritt sichtbar, mit
  Fehlertext und „Erneut versuchen“.
- Ohne aktives VPN keine Simulation. Fällt es später aus: deutlich warnen und neu verbinden.
- Bei Verbindungsabbruch letzten Standort halten und als veraltet anzeigen.
- Stopp-Button beendet Simulation und VPN und stellt den echten Standort wieder her.
- Karte, Mitgliederliste, Status für VPN/Gruppe/GPS. Deutsch und Englisch.

### Android
- `com.wireguard.android:tunnel`, `VpnService.prepare()` in der Einrichtung.
- LocationManager-Testprovider für GPS, Netzwerk und, wo unterstützt, Fused. Auswahl als App für
  simulierte Standorte per AppOpsManager prüfen.
- Foreground-Service mit Benachrichtigung. Alte Testprovider nach Absturz entfernen.

### iOS
- WireGuardKit mit separatem Build-Target für wireguard-go-bridge. Network-Extensions-Entitlement
  für App und Extension, App Group, Keychain.
- Die App kann GPS nicht selbst simulieren und zeigt daher den Status des PC-Helfers.
- Lokales Netz bleibt trotz VPN erreichbar.

### PC-Helfer
- Setzt den Gruppenstandort per pymobiledevice3 auf iPhones, per USB und, falls der Test es
  bestätigt, per WLAN.
- Bedient mehrere iPhones, jedes per QR-Code mit seinem Konto gekoppelt.
- Simuliert erst, wenn die App „VPN aktiv“ meldet. Setzt beim Beenden den echten Standort zurück.
- Autostart je System. Nur der Tunnel-Teil läuft mit Admin-Rechten (falls überhaupt nötig).
- Windows: Apple-USB-Treiber prüfen.

### Sicherheit und Datenschutz
- Echte Standorte von Mitgliedern werden nie übertragen.
- Keine Standorte, Tokens oder Schlüssel in Logs. Keine Secrets im Repo.
- Kurzlebige Access-Tokens, rotierende Refresh-Tokens, Rate-Limits.
- Kein Root, kein Jailbreak, keine Funktionen zum Verbergen der Simulation vor anderen Apps.

### Betrieb
- Docker Compose auf dem Heimserver, HTTPS über Caddy mit automatischem Zertifikat.
- Von außen nur UDP 51820 und TCP 443.
- Automatischer Neustart, Healthchecks, tägliches Datenbank-Backup mit getesteter Wiederherstellung.
- Der Webserver hat keine Root-Rechte. Nur der Gateway-Dienst darf WireGuard ändern.

## API-Vertrag

`docs/api/` ist die Quelle der Wahrheit. Erst den Vertrag ändern, dann Server und Clients.
Neue Felder sind optional; Clients ignorieren unbekannte Felder und Nachrichtentypen.
