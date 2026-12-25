#!/usr/bin/env bash
# Prüft gl-spike.sh in einem nachgebauten Netz (Linux-Network-Namespaces). Nur für Entwickler.
#
#   sudo WIREGUARD_GO=/pfad/zu/wireguard-go ./test-netns.sh     (WIREGUARD_GO nur ohne Kernel-WireGuard)
#
#   phone1, phone2 (Mobilfunk) --- inet --- router --- LAN: vm (gl-spike.sh), nas, phone3
#
# Ersetzt werden nur systemctl, apt-get und curl. Systemordner sind durch leere tmpfs verdeckt.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
if [[ ${GL_INNER:-} != 1 ]]; then exec env GL_INNER=1 unshare --mount --propagation private "$0"; fi

NS=(inet router vm nas phone1 phone2 phone3)
[[ -d /proc/sys/net/ipv6 ]] || { echo "Dieser Kernel hat kein IPv6, der Leck-Test wäre wertlos."; exit 1; }
T=$(mktemp -d); PASS=0; FAIL=0
cleanup() {
  [[ $BASHPID == "$$" ]] || return 0   # nicht aus Unterprozessen
  local n
  for n in "${NS[@]}"; do
    ip netns pids "gl-$n" 2>/dev/null | xargs -r kill 2>/dev/null
    ip netns del "gl-$n" 2>/dev/null
  done
}
trap cleanup EXIT
cleanup
for d in /etc/wireguard /etc/systemd/system /etc/sysctl.d /var/run/wireguard; do mkdir -p "$d"; mount -t tmpfs tmpfs "$d"; done
mkdir -p /etc/grouplocation-spike; mount -t tmpfs tmpfs /etc/grouplocation-spike

x() { local n=$1; shift; ip netns exec "gl-$n" "$@"; }
yes_() { local t=$1; shift; if "$@" >/dev/null 2>&1; then PASS=$((PASS+1)); echo "ok    $t"; else FAIL=$((FAIL+1)); echo "FEHLT $t"; fi; }
no_()  { local t=$1; shift; if "$@" >/dev/null 2>&1; then FAIL=$((FAIL+1)); echo "OFFEN $t"; else PASS=$((PASS+1)); echo "ok    $t"; fi; }
http() { x "$1" /usr/bin/curl -sf --noproxy '*' --max-time 3 "$2"; }
until_() { local e=$((SECONDS+$1)); shift; until "$@" >/dev/null 2>&1; do ((SECONDS<e)) || return 1; sleep .5; done; }
serve() { x "$1" python3 -I - "$2" <<'P' & }
import http.server, socket, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(self.client_address[0].encode())
    def log_message(self, *a): pass
class S(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6
S(("::", int(sys.argv[1])), H).serve_forever()
P

# --- Netz ---
for n in "${NS[@]}"; do ip netns add "gl-$n"; x "$n" ip link set lo up; done
x inet ip link add br0 type bridge; x inet ip link set br0 up
x inet sysctl -qw net.ipv4.ip_forward=1 net.ipv6.conf.all.forwarding=1
x router ip link add br0 type bridge; x router ip link set br0 up
wire() { ip link add "$2" netns "gl-$1" type veth peer name "$4" netns "gl-$3"; x "$1" ip link set "$2" up; x "$3" ip link set "$4" up; }
wire router wan inet r0
for p in phone1 phone2; do wire "$p" eth0 inet "$p"; x inet ip link set "$p" master br0; done
for h in vm nas phone3; do wire "$h" eth0 router "$h"; x router ip link set "$h" master br0; done
x inet ip addr add 203.0.113.1/24 dev r0; x inet ip addr add 100.64.1.1/24 dev br0; x inet ip addr add 2001:db8:1::1/64 dev br0 nodad
x inet ip addr add 2001:db8:80::1/128 dev lo
x inet ip addr add 9.9.9.9/32 dev lo; x inet ip addr add 1.1.1.1/32 dev lo; x inet ip addr add 20.0.0.80/32 dev lo
x router ip addr add 203.0.113.10/24 dev wan; x router ip addr add 192.168.50.1/24 dev br0; x router ip route add default via 203.0.113.1
i=11; for p in phone1 phone2; do
  x "$p" ip addr add "100.64.1.$i/24" dev eth0; x "$p" ip route add default via 100.64.1.1
  x "$p" ip addr add "2001:db8:1::$i/64" dev eth0 nodad; x "$p" ip -6 route add default via 2001:db8:1::1; i=$((i+1)); done
i=10; for h in vm nas phone3; do x "$h" ip addr add "192.168.50.$i/24" dev eth0; x "$h" ip route add default via 192.168.50.1; i=$((i+10)); done
x router sysctl -qw net.ipv4.ip_forward=1
x router nft -f - <<'N'
table ip nat {
  chain pre  { type nat hook prerouting priority dstnat;
    ip daddr 203.0.113.10 udp dport 51820 dnat to 192.168.50.10
    ip daddr 203.0.113.10 tcp dport 443 dnat to 192.168.50.20
  }
  chain post { type nat hook postrouting priority srcnat;
    oifname "wan" masquerade
    ip saddr 192.168.50.0/24 ip daddr 192.168.50.0/24 ct status dnat masquerade
  }
}
N
serve inet 80; serve nas 80; serve nas 443; serve router 80; serve vm 22; serve vm 8080
x inet dnsmasq -k --no-resolv --no-hosts --bind-dynamic --pid-file= --conf-file=/dev/null --address=/web.test/20.0.0.80 --address=/web.test/2001:db8:80::1 --address=/rebind.test/192.168.50.20 &

# --- Ersatzbefehle für das Skript ---
mkdir "$T/bin"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/apt-get"
printf '#!/bin/sh\necho 203.0.113.10\n' > "$T/bin/curl"
cat > "$T/bin/systemctl" <<'S'
#!/bin/bash
[[ $1 == restart ]] || exit 0
case $2 in
  wg-quick@*) wg-quick down wg0 2>/dev/null; wg-quick up wg0 ;;
  *) pkill -f 'conf-file=/etc/grouplocation-spike' ; sleep .3
     cmd=$(sed -n 's/^ExecStart=//p' "/etc/systemd/system/$2.service"); setsid $cmd >/dev/null 2>&1 & ;;
esac
S
chmod +x "$T"/bin/*
[[ -z ${WIREGUARD_GO:-} ]] || export WG_QUICK_USERSPACE_IMPLEMENTATION=$WIREGUARD_GO
export LOG_LEVEL=error
gl() { x vm env PATH="$T/bin:$PATH" "$HERE/gl-spike.sh" "$@"; }

gl setup > "$T/setup" 2>&1; yes_ "setup läuft durch" test $? = 0
if [[ $FAIL != 0 ]]; then cat "$T/setup"; exit 1; fi
yes_ "setup ist wiederholbar" gl setup
if grep -q PROBLEM "$T/setup"; then cat "$T/setup"; FAIL=$((FAIL+1)); fi

join() { # Namespace, Name, Endpunkt
  local key pub out; key=$(wg genkey); pub=$(wg pubkey <<<"$key"); out=$(gl add "$2" "$pub") || return 1
  # Werte so lesen, wie ein Mensch sie abtippt.
  { echo "[Interface]"; echo "PrivateKey = $key"
    echo "Address = $(sed -n 's/.*Adressen: *//p' <<<"$out")"; echo "MTU = $(sed -n 's/.*MTU: *//p' <<<"$out")"
    echo "[Peer]"; echo "PublicKey = $(sed -n 's/.*Öffentlicher Schlüssel: *//p' <<<"$out")"
    echo "Endpoint = ${3:-$(sed -n 's/.*Endpunkt:  *//p' <<<"$out" | head -1)}"
    echo "AllowedIPs = $(sed -n 's/.*Erlaubte IPs: *//p' <<<"$out")"; echo "PersistentKeepalive = 25"; } > "$T/$2.conf"
  x "$1" wg-quick up "$T/$2.conf" >/dev/null 2>&1
}
yes_ "vor dem VPN: phone1 hat Internet" until_ 15 http phone1 http://20.0.0.80/
yes_ "vor dem VPN: phone1 hat auch IPv6" until_ 5 http phone1 "http://[2001:db8:80::1]/"
yes_ "phone1 verbindet sich von außen" join phone1 p1
yes_ "phone2 verbindet sich von außen" join phone2 p2
yes_ "phone3 im Heim-WLAN über lokale Adresse" join phone3 p3 192.168.50.10:51820

echo "- erlaubt"
yes_ "Internet zeigt die Heim-IP" test "$(http phone1 http://20.0.0.80/)" = "::ffff:203.0.113.10"
yes_ "Heim-WLAN: Internet zeigt die Heim-IP" test "$(http phone3 http://20.0.0.80/)" = "::ffff:203.0.113.10"
yes_ "DNS im Tunnel antwortet" test "$(x phone1 dig +short +time=3 @10.77.0.1 web.test A)" = 20.0.0.80
yes_ "DNS über TCP antwortet" test "$(x phone1 dig +tcp +short +time=3 @10.77.0.1 web.test A)" = 20.0.0.80
yes_ "DNS liefert keine IPv6-Adressen" test -z "$(x phone1 dig +short +time=3 @10.77.0.1 web.test AAAA)"
yes_ "DNS liefert keine Heimnetz-Adressen" test -z "$(x phone1 dig +short +time=3 @10.77.0.1 rebind.test A)"

echo "- verboten"
yes_ "Gegenprobe: NAS läuft (aus dem LAN)" http vm http://192.168.50.20/
yes_ "Gegenprobe: öffentlicher Dienst läuft (ohne VPN)" http inet http://203.0.113.10:443/
yes_ "Gegenprobe: Dienst auf der VM läuft (aus dem LAN)" http nas http://192.168.50.10:22/
no_ "NAS im Heimnetz" http phone1 http://192.168.50.20/
no_ "Router-Oberfläche" http phone1 http://192.168.50.1/
no_ "VM über Heimnetz-Adresse" http phone1 http://192.168.50.10:22/
no_ "VM über Tunnel-Adresse" http phone1 http://10.77.0.1:8080/
no_ "eigene öffentliche IP (Umweg über den Router)" http phone1 http://203.0.113.10:443/
serve phone2 9000
yes_ "Gegenprobe: phone2-Dienst läuft" until_ 15 http phone2 http://10.77.0.3:9000/
no_ "anderes Mitglied" http phone1 http://10.77.0.3:9000/
no_ "anderes Mitglied (IPv6)" http phone1 "http://[fd77:6c6f:6361::3]:9000/"
no_ "Tunnel-Adresse der VM (IPv6)" http phone1 "http://[fd77:6c6f:6361::1]:8080/"

echo "- Lecks (Mitschnitt der Mobilfunk-Seite)"
ip netns exec gl-phone1 tcpdump -U -Z root -i eth0 -w "$T/leak.pcap" 2>/dev/null & D=$!
until_ 10 test -s "$T/leak.pcap"
start=$(date +%s%N); http phone1 "http://[2001:db8:80::1]/" ; six=$?; ms=$(( ($(date +%s%N)-start)/1000000 ))
no_ "IPv6 ins Internet" test $six = 0
yes_ "IPv6 wird schnell abgewiesen (${ms} ms)" test $ms -lt 1000
http phone1 http://20.0.0.80/ >/dev/null; x phone1 dig +short +time=2 +tries=1 @10.77.0.1 web.test >/dev/null
sleep 2; kill $D; wait $D 2>/dev/null
yes_ "Mitschnitt enthält Tunnel-Pakete" test "$(tcpdump -nr "$T/leak.pcap" 'udp port 51820' 2>/dev/null | wc -l)" -gt 0
yes_ "nichts läuft am Tunnel vorbei" test "$(tcpdump -nr "$T/leak.pcap" 'not udp port 51820 and not arp and not icmp6' 2>/dev/null | wc -l)" = 0

echo "- sperren und wieder zulassen"
x phone2 ping -i .2 -c 25 20.0.0.80 > "$T/ping" 2>&1 & P=$!
yes_ "remove p1" gl remove p1
no_ "p1 ist sofort gesperrt" http phone1 http://20.0.0.80/
wait $P; yes_ "phone2 läuft dabei ohne Paketverlust weiter" grep -q ' 0% packet loss' "$T/ping"
x phone1 wg-quick down "$T/p1.conf" >/dev/null 2>&1
yes_ "phone1 mit neuem Schlüssel wieder zugelassen" join phone1 p1
yes_ "phone1 hat wieder Internet" http phone1 http://20.0.0.80/
yes_ "nach Neustart des Tunnels" gl setup
yes_ "phone2 verbindet sich von selbst wieder" until_ 45 http phone2 http://20.0.0.80/
yes_ "nach Neustart bleibt das Heimnetz gesperrt" bash -c "! ip netns exec gl-phone2 curl -sf --noproxy '*' --max-time 3 http://192.168.50.20/"

echo "- Fehleingaben"
no_ "kaputter Schlüssel" gl add test abc
no_ "Name mit Pfad" gl add ../x "$(wg genkey | wg pubkey)"
no_ "doppelter Name" gl add p1 "$(wg genkey | wg pubkey)"
no_ "unbekannter Name entfernen" gl remove gibtsnicht
gl status > "$T/status"; yes_ "status zeigt phone2 verbunden" grep -q '\[ok\].*p2' "$T/status"
echo; echo "bestanden: $PASS, fehlgeschlagen: $FAIL"
[[ $FAIL = 0 ]]
