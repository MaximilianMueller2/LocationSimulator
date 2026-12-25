#!/usr/bin/env bash
# GroupLocation, Phase 1a: WireGuard-Testaufbau für eine frische Debian-VM.
#
#   sudo ./gl-spike.sh setup                      einrichten (mehrfach ausführbar)
#   sudo ./gl-spike.sh add NAME ÖFFENTL_SCHLÜSSEL Handy hinzufügen, ohne Neustart
#   sudo ./gl-spike.sh remove NAME                Handy sofort sperren, ohne Neustart
#   sudo ./gl-spike.sh status                     Selbstprüfung
#
# Nur ein Test. In Phase 2 ersetzt das richtige Gateway dieses Skript.
set -euo pipefail

DIR=/etc/grouplocation-spike
PEERS=$DIR/peers
WG=wg0
PORT=51820
NET4=10.77.0
NET6=fd77:6c6f:6361:
MTU=1380
DNS_UPSTREAM=(9.9.9.9 1.1.1.1)
IP_SERVICES=(https://api.ipify.org https://ipv4.icanhazip.com)
# Alles, was nicht zum öffentlichen Internet gehört.
PRIVATE_NETS="0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.0.0.0/24, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3"

die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }
ok()   { printf '  [ok]      %s\n' "$*"; }
bad()  { printf '  [PROBLEM] %s\n' "$*"; }
info() { printf '%s\n' "$*"; }

lan_if() { ip -4 route show default | awk '{for (i=1;i<NF;i++) if ($i=="dev") {print $(i+1); exit}}'; }
lan_ip() { ip -4 -o addr show dev "$(lan_if)" scope global | awk '{split($4,a,"/"); print a[1]; exit}'; }

public_ip() {
  local url ip
  for url in "${IP_SERVICES[@]}"; do
    ip=$(curl -4 -fsS --max-time 8 "$url" 2>/dev/null | tr -d '[:space:]') || continue
    if [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then printf '%s\n' "$ip"; return 0; fi
  done
  return 1
}

need_root()  { [[ $EUID -eq 0 ]] || die "Bitte mit sudo starten."; }
need_setup() { [[ -f $DIR/server.key ]] || die "Noch nicht eingerichtet. Zuerst: sudo $0 setup"; }

guard() {
  [[ ! -d /etc/pve ]] || die "Das ist der Proxmox-Host. Bitte nur in der neuen VM ausführen."
  if [[ ! -f $DIR/server.key ]]; then
    [[ ! -e /etc/wireguard/$WG.conf ]] || die "Hier gibt es schon ein WireGuard ($WG). Ich ändere nichts. Bitte eine frische VM nehmen."
    if ss -Huln "sport = :$PORT" | grep -q .; then die "UDP $PORT ist auf dieser Maschine schon belegt. Ich ändere nichts."; fi
  fi
  [[ -n $(lan_if) ]] || die "Keine Netzwerkverbindung gefunden."
  if ip -4 route show | grep -vw "dev $WG" | grep -q "^${NET4//./\\.}\."; then
    die "Dein Heimnetz benutzt schon $NET4.x. Bitte melden, dann wählen wir einen anderen Bereich."
  fi
}

write_firewall() {
  local dev=$1 pub=$2 own=""
  if [[ -n $pub ]]; then own="elements = { $pub }"; fi
  cat > "$DIR/firewall.nft" <<EOF
table inet gl_spike
delete table inet gl_spike
table inet gl_spike {
  set private4 {
    type ipv4_addr; flags interval
    elements = { $PRIVATE_NETS }
  }
  # Eigene öffentliche IP: sonst käme man über den Router von hinten ins Heimnetz.
  set own_public4 {
    type ipv4_addr
    $own
  }
  chain prerouting {
    type filter hook prerouting priority filter; policy accept;
    # IPv6 aus dem Tunnel sofort abweisen, damit Apps gleich IPv4 nehmen.
    iifname "$WG" meta nfproto ipv6 meta l4proto tcp reject with tcp reset
    iifname "$WG" meta nfproto ipv6 reject with icmpv6 admin-prohibited
  }
  chain input {
    type filter hook input priority filter; policy accept;
    iifname "$WG" ip daddr $NET4.1 udp dport 53 accept
    iifname "$WG" ip daddr $NET4.1 tcp dport 53 accept
    iifname "$WG" reject with icmpx admin-prohibited
  }
  chain forward {
    type filter hook forward priority filter; policy drop;
    ct state established,related accept
    iifname "$WG" ip daddr @private4 reject with icmp admin-prohibited
    iifname "$WG" ip daddr @own_public4 reject with icmp admin-prohibited
    iifname "$WG" oifname "$dev" ip saddr $NET4.0/24 tcp flags syn tcp option maxseg size set rt mtu
    iifname "$WG" oifname "$dev" ip saddr $NET4.0/24 accept
  }
  chain postrouting {
    type nat hook postrouting priority srcnat; policy accept;
    ip saddr $NET4.0/24 oifname "$dev" masquerade
  }
}
EOF
}

write_wg_conf() {
  local f name key ip
  umask 077
  {
    printf '[Interface]\nPrivateKey = %s\nListenPort = %s\nAddress = %s.1/24, %s:1/64\nMTU = %s\n' \
      "$(<"$DIR/server.key")" "$PORT" "$NET4" "$NET6" "$MTU"
    printf 'PostUp = nft -f %s/firewall.nft\nPostDown = nft delete table inet gl_spike\n' "$DIR"
    for f in "$PEERS"/*; do
      [[ -f $f ]] || continue
      name=${f##*/}; read -r key ip < "$f"
      printf '\n# %s\n[Peer]\nPublicKey = %s\nAllowedIPs = %s.%s/32, %s:%x/128\n' "$name" "$key" "$NET4" "$ip" "$NET6" "$ip"
    done
  } > "/etc/wireguard/$WG.conf"
}

write_dns() {
  local s
  {
    printf 'interface=%s\nexcept-interface=lo\nlisten-address=%s.1\nbind-dynamic\nport=53\n' "$WG" "$NET4"
    printf 'no-resolv\nno-hosts\nno-poll\nfilter-AAAA\nstop-dns-rebind\ndomain-needed\nbogus-priv\ncache-size=1000\n'
    for s in "${DNS_UPSTREAM[@]}"; do printf 'server=%s\n' "$s"; done
  } > "$DIR/dnsmasq.conf"
  cat > /etc/systemd/system/grouplocation-spike-dns.service <<EOF
[Unit]
Description=GroupLocation Spike: DNS im Tunnel
After=wg-quick@$WG.service
Requires=wg-quick@$WG.service

[Service]
ExecStart=/usr/sbin/dnsmasq --keep-in-foreground --conf-file=$DIR/dnsmasq.conf --pid-file= --user=nobody
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
}

cmd_setup() {
  command -v ip >/dev/null || die "Bitte Debian 12 oder neuer verwenden."
  guard
  info "Pakete installieren ..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq wireguard-tools nftables dnsmasq-base conntrack curl >/dev/null
  install -d -m 700 "$DIR" "$PEERS"
  if [[ ! -s $DIR/server.key ]]; then (umask 077; wg genkey > "$DIR/server.key"); fi
  wg pubkey < "$DIR/server.key" > "$DIR/server.pub"

  local pub; pub=$(public_ip) || die "Öffentliche IP nicht ermittelbar. Hat die VM Internet?"
  write_firewall "$(lan_if)" "$pub"
  write_wg_conf
  write_dns
  printf 'net.ipv4.ip_forward = 1\n' > /etc/sysctl.d/90-grouplocation-spike.conf
  sysctl -q -p /etc/sysctl.d/90-grouplocation-spike.conf
  systemctl daemon-reload
  systemctl enable -q "wg-quick@$WG" grouplocation-spike-dns
  systemctl restart "wg-quick@$WG"
  systemctl restart grouplocation-spike-dns
  sleep 1
  cmd_status
  info ""
  info "Fertig. Jetzt im Router weiterleiten: UDP $PORT -> $(lan_ip), Port $PORT"
}

cmd_add() {
  need_setup
  local name=${1:-} key=${2:-} f k ip n
  [[ $name =~ ^[A-Za-z0-9_-]{1,30}$ ]] || die "Name: nur Buchstaben, Ziffern, - und _ (z. B. iphone-test)."
  [[ $key =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] || die "Der Schlüssel ist unvollständig. Er hat 44 Zeichen und endet mit =."
  [[ $key != "$(<"$DIR/server.pub")" ]] || die "Das ist der Schlüssel des Servers. Gebraucht wird der vom Handy."
  [[ ! -e $PEERS/$name ]] || die "'$name' gibt es schon. Zuerst: sudo $0 remove $name"
  local used=" "
  for f in "$PEERS"/*; do
    [[ -f $f ]] || continue
    read -r k ip < "$f"; used+="$ip "
    [[ $k != "$key" ]] || die "Dieser Schlüssel gehört schon zu '${f##*/}'."
  done
  for ((n=2; n<255; n++)); do [[ $used == *" $n "* ]] || break; done
  ((n<255)) || die "Keine freie Adresse mehr."
  wg set "$WG" peer "$key" allowed-ips "$NET4.$n/32,$NET6:$(printf %x "$n")/128"
  (umask 077; printf '%s %s\n' "$key" "$n" > "$PEERS/$name")
  write_wg_conf
  local pub; pub=$(public_ip) || pub="DEINE-ÖFFENTLICHE-IP"
  cat <<EOF

'$name' ist freigeschaltet. Diese Werte in der WireGuard-App eintragen:

  Schnittstelle (Interface)
    Adressen:               $NET4.$n/32, $NET6:$(printf %x "$n")/128
    MTU:                    $MTU
    DNS-Server:             $NET4.1

  Gegenstelle (Peer)
    Öffentlicher Schlüssel: $(<"$DIR/server.pub")
    Endpunkt:               $pub:$PORT
    Erlaubte IPs:           0.0.0.0/0, ::/0
    Keepalive:              25

  Nur falls es im Heim-WLAN nicht klappt, anderer Endpunkt: $(lan_ip):$PORT
EOF
}

cmd_remove() {
  need_setup
  local name=${1:-} key ip
  [[ $name =~ ^[A-Za-z0-9_-]{1,30}$ && -f $PEERS/$name ]] || die "'$name' gibt es nicht."
  read -r key ip < "$PEERS/$name"
  wg set "$WG" peer "$key" remove
  conntrack -D -s "$NET4.$ip" >/dev/null 2>&1 || true
  rm -- "${PEERS:?}/${name:?}"
  write_wg_conf
  info "'$name' ist gesperrt."
}

cmd_status() {
  need_setup
  local pub f name key ip hs now age
  info "Selbstprüfung"
  if wg show "$WG" >/dev/null 2>&1; then ok "WireGuard läuft auf UDP $PORT"; else bad "WireGuard läuft nicht (systemctl status wg-quick@$WG)"; fi
  if [[ $(sysctl -n net.ipv4.ip_forward) == 1 ]]; then ok "Weiterleitung ist an"; else bad "Weiterleitung ist aus"; fi
  if nft list table inet gl_spike >/dev/null 2>&1; then ok "Firewall ist geladen"; else bad "Firewall fehlt"; fi
  if ss -Huln "sport = :53" | grep -qF "$NET4.1"; then ok "DNS im Tunnel läuft"; else bad "DNS läuft nicht (systemctl status grouplocation-spike-dns)"; fi
  if pub=$(public_ip); then
    ok "Öffentliche IP ermittelt: $pub (nicht öffentlich posten)"
    # Nach einem IP-Wechsel die Sperre der eigenen Adresse nachziehen.
    write_firewall "$(lan_if)" "$pub"
    if nft list table inet gl_spike >/dev/null 2>&1; then
      nft "flush set inet gl_spike own_public4; add element inet gl_spike own_public4 { $pub }"
    fi
  else
    bad "Öffentliche IP nicht ermittelbar"
  fi
  info "Handys"
  now=$(date +%s)
  for f in "$PEERS"/*; do
    [[ -f $f ]] || { info "  (noch keine)"; break; }
    name=${f##*/}; read -r key ip < "$f"
    hs=$(wg show "$WG" latest-handshakes 2>/dev/null | awk -v k="$key" '$1==k {print $2}')
    if [[ -z $hs || $hs == 0 ]]; then
      bad "$name ($NET4.$ip): noch nie verbunden"
    else
      age=$((now - hs))
      if ((age <= 180)); then ok "$name ($NET4.$ip): verbunden, letzter Kontakt vor $age s"
      else bad "$name ($NET4.$ip): nicht verbunden, letzter Kontakt vor $age s"; fi
    fi
  done
}

need_root
cmd=${1:-}; shift || true
case $cmd in
  setup)  cmd_setup ;;
  add)    cmd_add "$@" ;;
  remove) cmd_remove "$@" ;;
  status) cmd_status ;;
  *)      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
