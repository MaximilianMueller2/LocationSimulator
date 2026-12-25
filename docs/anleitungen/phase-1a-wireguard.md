# Phase 1a: VPN-Test auf dem Heimserver

**Ziel:** Dein Handy surft über Mobilfunk mit der IP von zu Hause, kommt aber nicht ins Heimnetz.

Wir ändern dabei genau zwei Dinge: Es kommt **eine neue VM** auf Proxmox dazu und **eine neue
Weiterleitung** (UDP 51820) in den Router. Caddy, andere VMs und bestehende Regeln bleiben unberührt.

Zeichen für „alles gut“ ist immer das genannte Ergebnis. Kommt etwas anderes, hier aufhören und mir
die Ausgabe schicken. Deine öffentliche IP kannst du darin durch `X` ersetzen.

## Schritt 0: Kurz prüfen (nichts ändern)

- **Router:** Gibt es schon eine Weiterleitung für **UDP 51820**, oder läuft dort ein eigenes
  WireGuard (z. B. FRITZ!Box)? Falls ja: **stopp**, bitte melden.
- **Laptop:** Hängt er per LAN-Kabel am Router? Über WLAN funktionieren Proxmox-VMs meist nicht ohne
  Umwege. Bitte melden, falls nur WLAN möglich ist.
- **Laptop-Deckel:** Geht der Server beim Zuklappen aus? Dann vorerst offen lassen.

## Schritt 1: VM anlegen

1. Auf [debian.org](https://www.debian.org/distrib/netinst) das kleine „netinst“-Image für `amd64`
   (Debian 13) herunterladen.
2. In Proxmox links auf den Speicher `local` > **ISO-Images** > **Hochladen**.
3. Oben rechts **Erstelle VM**:

| Reiter | Einstellung |
| --- | --- |
| Allgemein | Name: `grouplocation` |
| OS | das Debian-Image auswählen |
| System | so lassen, Haken bei „Qemu Agent“ |
| Disks | 20 GB |
| CPU | 2 Kerne |
| Speicher | 2048 MB |
| Netzwerk | Bridge `vmbr0`, wie bei deinen anderen VMs |

4. VM starten, **Konsole** öffnen, Debian installieren. Wichtig dabei:
   - **Root-Passwort leer lassen.** Dann darf dein Benutzer `sudo` nutzen.
   - Bei der Software-Auswahl **nur** „SSH server“ und „Standard-Systemwerkzeuge“, keine Desktop-Umgebung.
5. Nach dem Neustart in der Konsole anmelden und die Adresse der VM anzeigen:

```bash
ip -4 -brief addr
```

Die Adresse neben `ens18` (z. B. `192.168.x.y`) notieren. Im Router dieser VM **immer die gleiche
Adresse** zuweisen (FRITZ!Box: Heimnetz > Netzwerk > Gerät bearbeiten).

## Schritt 2: Test-Skript holen und starten

In der Konsole **der neuen VM**, nicht auf dem Proxmox-Host:

```bash
sudo apt-get update && sudo apt-get install -y curl
```

```bash
curl -fsSLO https://raw.githubusercontent.com/MaximilianMueller2/LocationSimulator/claude/hopeful-cerf-7ujha5/spike/wireguard/gl-spike.sh
```

```bash
chmod +x gl-spike.sh && sudo ./gl-spike.sh setup
```

(Ist das Repo inzwischen privat, klappt der zweite Befehl nicht. Dann die Datei
`spike/wireguard/gl-spike.sh` von Hand auf die VM kopieren.)

**Erwartet:** fünfmal `[ok]`, kein `[PROBLEM]`, und am Ende die Zeile für den Router.

## Schritt 3: Router

Eine **neue** Portfreigabe anlegen, nichts Bestehendes ändern:

| Feld | Wert |
| --- | --- |
| Protokoll | **UDP** (nicht TCP) |
| Port außen und innen | 51820 |
| Ziel | die VM aus Schritt 1 |

## Schritt 4: Handy einrichten

1. App **WireGuard** aus dem App Store oder Play Store installieren.
2. **+** > „Selbst erstellen“. Name: `Zuhause`.
3. **Schlüsselpaar erzeugen** tippen. Der private Schlüssel bleibt auf dem Handy.
4. Den **öffentlichen** Schlüssel kopieren und dir an den PC schicken (z. B. per Notiz oder Mail). Er
   ist nicht geheim. Den *privaten* bitte nie verschicken.
5. Auf der VM eintragen, mit deinem Schlüssel statt `SCHLÜSSEL`:

```bash
sudo ./gl-spike.sh add testhandy SCHLÜSSEL
```

6. Das Skript zeigt alle Werte an. Diese in die App übertragen und speichern. Tipp: Die Werte dir
   selbst schicken und auf dem Handy kopieren, vor allem den Schlüssel des Servers.

Bequemer geht es mit SSH, dann kannst du auf dem PC kopieren und einfügen (`benutzer` und Adresse anpassen):

```bash
ssh benutzer@192.168.x.y
```

## Schritt 5: Testen

Zuerst **WLAN aus, mobile Daten an**, dann den VPN-Schalter in WireGuard einschalten.

| Nr. | Test | Erwartet |
| --- | --- | --- |
| 1 | `https://api.ipify.org` im Browser öffnen, vorher den Wert **ohne** VPN merken | mit VPN eine andere Adresse, und zwar die deines Anschlusses |
| 2 | `https://browserleaks.com/dns` öffnen | nur DNS-Server von Quad9 oder Cloudflare, nicht dein Mobilfunkanbieter |
| 3 | `https://browserleaks.com/ipv6` öffnen | keine IPv6-Adresse |
| 4 | Router-Adresse (z. B. `http://192.168.x.1`) öffnen | lädt **nicht** |
| 5 | Proxmox (`https://...:8006`) öffnen | lädt **nicht** |
| 6 | Speedtest im Browser | Werte notieren |
| 7 | VPN anlassen, WLAN an- und wieder ausschalten | Internet geht nach spätestens 1 Minute wieder |

Jetzt **ins Heim-WLAN** wechseln, VPN aus und wieder an:

| Nr. | Test | Erwartet |
| --- | --- | --- |
| 8 | Internet mit VPN | geht. Falls nicht: in der App als Endpunkt die lokale Adresse eintragen, die `add` angezeigt hat, und erneut testen |

Test 4 und 5 sagen im Heim-WLAN nichts aus, weil das Handy dort direkt im Heimnetz ist.

Zum Schluss auf der VM, während das VPN über Mobilfunk an ist:

```bash
sudo ./gl-spike.sh status
```

```bash
sudo ./gl-spike.sh remove testhandy
```

| Nr. | Test | Erwartet |
| --- | --- | --- |
| 9 | Internet auf dem Handy direkt nach `remove` | geht mit eingeschaltetem VPN **nicht** mehr |
| 10 | VM neu starten, dann `status` | wieder alles `[ok]` |

Danach das Handy mit demselben Schlüssel wieder hinzufügen, denn für den iPhone-Test brauchen wir das VPN noch.

## Falls es nicht klappt

| Problem | Prüfen |
| --- | --- |
| `status` zeigt „noch nie verbunden“ | Router: UDP statt TCP? Richtige VM? Schlüssel vollständig? |
| Verbunden, aber kein Internet | DNS-Server in der App genau `10.77.0.1`? Erlaubte IPs genau `0.0.0.0/0, ::/0`? |
| Ging gestern, heute nicht | Deine öffentliche IP hat gewechselt. Neuen Endpunkt eintragen. Später übernimmt das die Domain |

## Alles wieder entfernen

Weiterleitung im Router löschen, VM in Proxmox stoppen und entfernen. Mehr wurde nicht verändert.
