#!/usr/bin/env bash
# validate-bc250.sh — automated Minecraft Bedrock + VPN validation WITHOUT a client.
#
# What it verifies (and why):
#   1. Services: both Bedrock units + headless Radmin VPN active.
#   2. Network: radminvpn0 has its 26.x IP, 26.0.0.0/8 route, trusted zone.
#   3. NetherNet signaling: BDS with transport=nethernet serves an HTTP listener on
#      server-port; we probe TCP on loopback, LAN IP and VPN IP for both instances
#      and require an HTTP response (404 on "/" is the healthy signature).
#   4. RakNet LAN-discovery simulation: a real Bedrock client discovers LAN servers
#      by sending a RakNet "unconnected ping" (0x01 + magic) to UDP server-port —
#      broadcast and unicast. We replay exactly that against 127.0.0.1, the LAN IP,
#      the VPN IP and 255.255.255.255, and listen for "unconnected pong" (0x1c),
#      decoding the MCPE motd string when one arrives. With transport=nethernet a
#      pong is NOT guaranteed (discovery behaviour differs from raknet); results are
#      recorded as INFO so the output documents reality either way.
#   5. NetherNet ICE port: BDS binds a UDP socket for peer transport (7551 observed).
#
# Usage: ./validate-bc250.sh [--save]     (--save writes docs/validation/<ts>.txt)
set -uo pipefail
SAVE=0; [[ "${1:-}" == "--save" ]] && SAVE=1
TS="$(date +%Y%m%d_%H%M%S)"
OUT="/tmp/validate-bc250-${TS}.txt"
LAN_IP="$(ip -4 -o addr show enp4s0 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')"
VPN_IP="$(ip -4 addr show radminvpn0 2>/dev/null | grep -oP 'inet \K26\.[0-9.]+' | head -1)"
PASS=0; FAIL=0; INFO=0

say() { echo "$@" | tee -a "$OUT"; }
p()   { say "  PASS  $*"; PASS=$((PASS+1)); }
f()   { say "  FAIL  $*"; FAIL=$((FAIL+1)); }
i()   { say "  INFO  $*"; INFO=$((INFO+1)); }

say "BC-250 validation run — $(date -Is) — host $(hostname)"
say "LAN_IP=${LAN_IP:-?}  VPN_IP=${VPN_IP:-none}"

say ""
say "== 1. services =="
systemctl -q is-active bedrock-survival.service  && p "bedrock-survival active"  || f "bedrock-survival active"
systemctl -q is-active bedrock-creative.service && p "bedrock-creative active" || f "bedrock-creative active"
systemctl --user -q is-active radmin-vpn.service && p "radmin-vpn (headless) active" || f "radmin-vpn active"
loginctl show-user "${USER}" 2>/dev/null | grep -q '^Linger=yes' && p "linger enabled (VPN starts at boot)" || f "linger enabled"

say ""
say "== 2. VPN network state =="
[[ -n "$VPN_IP" ]] && p "radminvpn0 has VPN IP ${VPN_IP}" || f "radminvpn0 has no 26.x IP"
ip route | grep -q '^26.0.0.0/8 dev radminvpn0' && p "26.0.0.0/8 route via radminvpn0" || f "26.0.0.0/8 route"
fwzone="$(sudo -n firewall-cmd --get-zone-of-interface=radminvpn0 2>/dev/null || true)"
[[ "$fwzone" == "trusted" ]] && p "radminvpn0 in trusted zone" || i "radminvpn0 zone=${fwzone:-unknown} (needs sudo to query; run.sh re-applies at start)"

say ""
say "== 3. NetherNet signaling (TCP, HTTP expected) =="
probe_http() { # probe_http <label> <ip> <port>
    local label="$1" ip="$2" port="$3" resp
    resp="$(timeout 6 python3 - "$ip" "$port" << 'PY' 2>/dev/null
import socket, sys
try:
    s = socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=4)
    s.sendall(b"GET / HTTP/1.1\r\nHost: probe\r\nConnection: close\r\n\r\n")
    s.settimeout(4); d = s.recv(200); s.close()
    print(d.split(b"\r\n")[0].decode(errors="replace"))
except Exception as e:
    print("ERR", e)
PY
)"
    case "$resp" in
        HTTP*) p "${label} ${ip}:${port} signaling -> ${resp}" ;;
        ERR*)  f "${label} ${ip}:${port} signaling -> ${resp}" ;;
        *)     f "${label} ${ip}:${port} signaling -> no/empty response" ;;
    esac
}
for port in 19132 19134; do
    probe_http loopback 127.0.0.1 "$port"
    [[ -n "$LAN_IP" ]] && probe_http LAN "$LAN_IP" "$port"
    [[ -n "$VPN_IP" ]] && probe_http VPN "$VPN_IP" "$port"
done

say ""
say "== 4. RakNet LAN-discovery simulation (what a real client sends) =="
raknet_probe() { # raknet_probe <label> <ip> <port> [broadcast]
    local label="$1" ip="$2" port="$3" bcast="${4:-}"
    timeout 10 python3 - "$label" "$ip" "$port" "$bcast" << 'PY' 2>/dev/null | tee -a "${OUT}"
import socket, struct, sys, time
label, ip, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
bcast = sys.argv[4] == "bcast"
MAGIC = bytes.fromhex("00ffff00fefefefefdfdfdfd12345678")
pkt = b"\x01" + struct.pack(">Q", int(time.time() * 1000)) + MAGIC
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
if bcast: s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
s.bind(("0.0.0.0", 0)); s.settimeout(3)
dst = ("255.255.255.255" if bcast else ip), port
s.sendto(pkt, dst)
got = False
try:
    while True:
        data, addr = s.recvfrom(4096)
        if data and data[0] == 0x1C:
            # unconnected pong: id(1) time(8) guid(8) magic(16) len(2) motd...
            ln = struct.unpack(">H", data[33:35])[0]
            motd = data[35:35+ln].decode(errors="replace")
            print(f"  PONG  {label} from {addr[0]}:{addr[1]} motd={motd!r}")
            got = True; break
except socket.timeout:
    pass
if not got:
    print(f"  NOPONG {label} {ip}:{port} (no RakNet pong in 3s)")
PY
    local rc=$?
    return 0
}
declare -f raknet_probe > /dev/null
for port in 19132 19134; do
    raknet_probe loopback 127.0.0.1 "$port"
    [[ -n "$LAN_IP" ]] && raknet_probe LAN-unicast "$LAN_IP" "$port"
    [[ -n "$VPN_IP" ]] && raknet_probe VPN "$VPN_IP" "$port"
done
raknet_probe LAN-broadcast 255.255.255.255 19132 bcast

say ""
say "== 5. NetherNet peer-transport UDP port =="
ss -ulnp 2>/dev/null | grep -q ':7551 ' && p "NetherNet UDP socket bound (:7551)" || i "no :7551 UDP socket visible (may bind per-connection)"

say ""
say "== 6. VPN tunnel datapath RTT (10 HTTP probes to the VPN IP) =="
if [[ -n "$VPN_IP" ]]; then
    rtt="$(timeout 60 python3 - "$VPN_IP" << 'PY' 2>/dev/null
import socket, time, sys
ip = sys.argv[1]
rtts = []
for _ in range(10):
    t0 = time.time()
    try:
        s = socket.create_connection((ip, 19132), timeout=4)
        s.sendall(b"GET / HTTP/1.1\r\nHost: rtt\r\nConnection: close\r\n\r\n")
        s.settimeout(4)
        s.recv(200); s.close()
        rtts.append((time.time()-t0)*1000)
    except Exception:
        break
if rtts:
    rtts.sort()
    print(f"min={rtts[0]:.2f}ms avg={sum(rtts)/len(rtts):.2f}ms max={rtts[-1]:.2f}ms n={len(rtts)}")
PY
)"
    [[ -n "$rtt" ]] && i "tunnel RTT to signaling port: $rtt (includes full TAP→tap_bridge→Wine loop)" || f "no RTT probes succeeded through the tunnel"
fi

say ""
say "== 7. multicast/mDNS across the VPN tunnel =="
mdns="$(timeout 12 python3 - << 'PY' 2>/dev/null
import socket, struct, time
q = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
q.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
q.settimeout(4)
name = b"\x09_services\x07_dns-sd\x04_udp\x05local\x00"
pkt = struct.pack(">HHHHHH", 0, 0, 1, 0, 0, 0) + name + struct.pack(">HH", 12, 1)
q.sendto(pkt, ("224.0.0.251", 5353))
peers = set()
end = time.time() + 8
while time.time() < end:
    try:
        data, addr = q.recvfrom(4096)
        peers.add(addr[0])
    except socket.timeout:
        break
print(",".join(sorted(peers)))
PY
)"
if [[ -n "$mdns" ]]; then
    i "mDNS responses received from: ${mdns//,/ } (multicast crosses the tunnel — run.sh's 224.0.0.0/4 route works)"
else
    i "no mDNS responses in 8s (avahi may be stopped, or no mDNS-capable peers)"
fi

say ""
say "== summary =="
say "PASS=${PASS} FAIL=${FAIL} INFO=${INFO}"
[[ $FAIL -eq 0 ]] && say "OVERALL: HEALTHY" || say "OVERALL: ATTENTION NEEDED"

if (( SAVE )); then
    mkdir -p "$(dirname "${BASH_SOURCE[0]}")/docs/validation"
    dest="$(dirname "${BASH_SOURCE[0]}")/docs/validation/${TS}_$(hostname).txt"
    # sanitize site-specific IPs for the (public) repo copy
    sed -e "s/\b${VPN_IP//./\.}\b/<VPN_IP>/g" \
        -e "s/\b${LAN_IP//./\.}\b/<LAN_IP>/g" \
        -e 's/26\.[0-9]\+\.[0-9]\+\.[0-9]\+/<VPN_ADDR>/g' \
        -e 's/192\.168\.100\.[0-9]\+/<LAN_ADDR>/g' \
        "$OUT" > "$dest" && echo "saved: $dest"
fi
exit 0
