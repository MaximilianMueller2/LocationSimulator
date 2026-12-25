# Plan

Stand: Phase 0, 25.12.2026. Entwurf bis zur Freigabe.

## 1. Ausgangslage

| Thema | Angabe | Folge für den Plan |
| --- | --- | --- |
| Heimserver | Laptop mit Proxmox | Eigene kleine Linux-VM nur für dieses Projekt |
| Domain | eigene Domain vorhanden | Unteradresse, z. B. `api.example.com` |
| Webserver | Caddy läuft bereits | Er behält Port 443, wir ersetzen ihn nicht |
| Internet | öffentliche IPv4, wechselt | DynDNS nötig, IP-Prüfung mit wechselndem Sollwert |
| PCs | Windows und macOS, Admin-Rechte möglich | PC-Helfer zuerst für diese beiden, Linux danach |
| Handys | 2–3 Android, 3 iPhones (Annahme: iPhone 15 Pro oder neuer) | eines der iPhones gehört dem Anführer |
| Apple | MacBook Pro und bezahltes Entwicklerkonto | iOS-App ist möglich |

Der Anführer simuliert nie. Sein iPhone braucht deshalb **keinen** PC, die beiden anderen schon.

## 2. Gesamtbild

```mermaid
flowchart LR
    subgraph unterwegs[Handys und PCs]
        P[Apps]
        H[PC-Helfer]
    end
    subgraph heim[Heimnetz]
        R[Router]
        C[vorhandener Caddy]
        subgraph vm[Neue VM GroupLocation]
            IC[interner Caddy]
            S[server]
            DB[(PostgreSQL)]
            G[gateway: WireGuard, Firewall, DNS]
        end
    end
    P -- UDP 51820 --> R --> G
    P -- "TCP 443 (nur Beitritt)" --> R
    H -- TCP 443 --> R
    R --> C -- nur api-Unteradresse --> S
    G -- "Tunnel: nur 443" --> IC --> S
    G -- Internetverkehr --> R
    S --> DB
    S -- "Socket: Peer hinzufügen/entfernen" --> G
```

Von außen kommen nur UDP 51820 und das schon genutzte TCP 443 an.

## 3. Entscheidungen

### Server

1. **Eigene Debian-VM statt LXC-Container.** Eine VM trennt das Projekt sauber vom Rest. WireGuard und
   Firewall laufen in ihrem eigenen Kernel, am Proxmox-Host ändern wir nichts. Vorschlag: 2 Kerne,
   2 GB RAM, 20 GB Platte.
2. **.NET 10** ist die aktuelle LTS-Version (Support bis 14.11.2028; .NET 11 ist nur STS). Dazu PostgreSQL.
3. **Vorhandener Caddy bekommt genau einen neuen Eintrag** für die API-Unteradresse. Du trägst ihn
   nach Anleitung ein, nichts anderes wird angefasst.
4. **Zweiter Caddy in der VM, nur aus dem Tunnel erreichbar.** Würden Mitglieder durch den Tunnel den
   vorhandenen Caddy nutzen, kämen sie mit einer Heimnetz-Adresse dort an und könnten Seiten öffnen,
   die nur fürs Heimnetz gedacht sind. Der interne Caddy kennt nur die API. Die Apps nutzen überall
   dieselbe Adresse, der DNS im Tunnel liefert dafür die interne IP.
   Das Zertifikat kommt per
   [DNS-Challenge](https://caddyserver.com/docs/automatic-https#dns-challenge). Sie braucht keinen
   offenen Port, aber einen API-Zugang beim Domain-Anbieter (offener Punkt).
5. **Docker Compose** mit `server`, `gateway`, `caddy-internal`, `db`, `backup`. Alle starten automatisch
   neu und haben Healthchecks. Nur `gateway` bekommt `NET_ADMIN`; `server` läuft ohne Root-Rechte.

### Gateway

6. **Kleiner Dienst in Go** mit der offiziellen WireGuard-Bibliothek `wgctrl`. Er steuert den Kernel
   direkt und ruft keine Shell-Befehle auf. Er kann nur: Peer setzen, Peer entfernen, Status lesen.
   Erreichbar ist er nur über einen lokalen Socket, nicht übers Netz.
7. Die Datenbank ist maßgeblich. Nach einem Neustart gleicht das Gateway alle Peers damit ab.
8. **Firewall, Grundregel „alles verboten“.** Erlaubt ist aus dem Tunnel nur: DNS am Gateway, API am
   internen Caddy, Internet. Gesperrt sind andere Mitglieder, alle privaten Netze, die VM selbst und
   auch die eigene öffentliche IP. Sonst käme man über den Router von hinten ins Heimnetz.
9. **IPv6 wird blockiert.** Das Handy schickt es in den Tunnel, das Gateway weist es sofort ab. So läuft
   nichts am VPN vorbei und Apps wechseln schnell auf IPv4.
10. Vorgeschlagener Tunnel-Bereich: `10.77.0.0/24`. Er darf nicht mit deinem Heimnetz kollidieren.

### Wechselnde IP und Heim-WLAN

11. Der DynDNS-Name zeigt immer auf den Anschluss. Bricht der Tunnel ab, löst die App den Namen neu auf.
12. **IP-Prüfung:** Server und App fragen jeweils einen externen „Wie ist meine IP“-Dienst, mit einem
    zweiten als Reserve. Die App fragt durch den Tunnel und vergleicht auf dem Gerät. Der Dienst sieht
    dabei nur deine Heim-IP. Ohne externen Dienst geht es nicht zuverlässig.
13. Im WLAN des Servers erreicht das Handy die öffentliche Adresse je nach Router nicht (NAT-Loopback).
    Die App kennt darum zwei Adressen, öffentlich und lokal, und probiert beide.
    Die erste Einrichtung kann in so einem WLAN mobile Daten brauchen.

### Anmeldung

14. Keine Passwörter. Ein Gerät ist ein Konto. Access-Token 10 Minuten, Refresh-Token 90 Tage und nur
    einmal gültig. In der Datenbank liegen nur Hashwerte.
15. Die erste Gruppe braucht einen Einrichtungscode, der auf dem Server erzeugt wird. Verliert der
    Anführer sein Handy, bekommt er dort auch einen neuen Zugang.

### Android

16. `com.wireguard.android:tunnel` (derzeit 1.0.20260102). Der Fused-Testprovider geht erst ab Android 12
    (API 31), darunter nur GPS und Netzwerk.
17. Für den Dienst im Hintergrund erlaubt Android VPN-Apps den Typ `systemExempted`. Für Live-GPS des
    Anführers kommt `location` dazu. `specialUse` ist die Reserve. Das testen wir in Phase 3.

### iPhone und PC-Helfer

18. **Wahrscheinlich keine Admin-Rechte nötig.** pymobiledevice3 baut den Tunnel ab
    [iOS 17.4](https://github.com/doronz88/pymobiledevice3/blob/master/docs/guides/ios17-tunnels.md) selbst
    auf, ohne Admin. Vorschlag: iOS 17.4 als Mindestversion, dann entfällt der Admin-Teil.
19. Ein eigener Prozess je iPhone, weil die Bibliothek nur einen solchen Tunnel pro Prozess erlaubt. Der
    Prozess hält die Verbindung dauerhaft offen. Der Setz-Befehl des Werkzeugs lässt seine Sitzung
    ebenfalls offen, bis man ihn abbricht.
20. Windows: iTunes von der Apple-Website, nicht die Store-App „Apple-Geräte“. Laut
    [Doku](https://github.com/doronz88/pymobiledevice3/blob/master/docs/installation.md) findet die
    Store-Version iPhones nicht über WLAN.
21. **„VPN aktiv“ muss doppelt stimmen:** Die App meldet es *und* das Gateway sieht einen frischen
    Handshake. iOS kann die App im Hintergrund anhalten, dann wäre ihre Meldung allein veraltet.
22. Der Helfer bekommt neue Standorte direkt vom Server, nicht über die iPhone-App. Nur so sind unter
    5 Sekunden möglich, wenn die App im Hintergrund ist.
23. iPhone-VPN ohne `includeAllNetworks` und `enforceRoutes`. Beide erzwingen strengeres Routing und
    gefährden den Zugriff aufs lokale Netz, den der Helfer per WLAN braucht. Ob dabei Lecks entstehen,
    prüfen wir in Phase 6.
24. Verteilung der iOS-App: Vorschlag „Ad Hoc“ über dein Entwicklerkonto, Regeln werden vor Phase 5
    geprüft.

## 4. Verhalten, das ich so verstanden habe

| Situation | Verhalten |
| --- | --- |
| Anführer pausiert | Mitglieder halten den letzten Punkt, es kommen keine neuen |
| VPN fällt während der Simulation aus | Punkt halten, deutlich warnen, neu verbinden. Der echte Standort kommt erst mit „Stopp“ zurück |
| Server nicht erreichbar | Punkt halten, als veraltet anzeigen |
| Rolle wird übertragen | Modus springt auf „pausiert“. Der neue Anführer wählt selbst, was er sendet |
| Anführer will austreten | Erst Rolle übertragen oder Gruppe auflösen |
| Neues Handy | Anführer erzeugt einen Ersatz-Code, der alte Zugang wird gesperrt |

## 5. Phasen und Abnahme

| Phase | Ergebnis | Fertig, wenn |
| --- | --- | --- |
| 1a | VM, WireGuard, Firewall-Entwurf | Offizielle WireGuard-App zeigt über Mobilfunk die Heim-IP; Heimnetz nicht erreichbar; Test auch im Heim-WLAN |
| 1b | Test-Skript für iPhones | Setzen, Ändern, Zurücksetzen mit USB, WLAN, VPN und Abbruch dokumentiert in `spike.md` |
| 2 | Server und Gateway | Integrationstests grün, inklusive aller verbotenen Zugriffe und Backup-Wiederherstellung |
| 3 | Android-App | Signierte APK läuft auf deinen Geräten, Keystore gesichert |
| 4 | PC-Helfer | Zwei iPhones gleichzeitig, Autostart auf Windows und macOS |
| 5 | iOS-App | Kompletter Ablauf auf echtem iPhone |
| 6 | Prüfbericht | Befundliste, danach freigegebene Korrekturen |

### Wer testet was?

| Claude (Cloud-Umgebung) | Du |
| --- | --- |
| Server, Gateway-Logik, Firewall-Regeln in einer Testumgebung | Proxmox, Router, Domain, echter Caddy |
| Android-Build und Tests ohne Gerät | Android-App auf echten Handys |
| Helfer-Logik mit nachgebautem iPhone | Alles mit echtem iPhone, USB und WLAN |
| Swift-Code schreiben | iOS-Build in Xcode auf dem MacBook |
