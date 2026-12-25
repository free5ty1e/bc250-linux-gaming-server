---
updated: 2026-12-08
tags: [minecraft, bds, nethernet, systemd, validation]
---
# Minecraft Bedrock Dedicated Servers (two instances)

BDS 1.26.66.1, `transport=nethernet` (the 1.26-era default): a single dual-stack
**TCP** socket on `server-port` serves an HTTP signaling handshake; gameplay is a
negotiated **UDP** (WebRTC/ICE) connection per client. Classic RakNet UDP
listeners do NOT exist in this mode. Bundled doc:
`/opt/bedrock-*/bedrock_server_how_to.html` ("Transport" section).

## Instances (system units, enabled at boot)
| Unit | World | TCP port | lan-visibility | server-udp-ports |
|---|---|---|---|---|
| `bedrock-survival` (tmux socket `-L bedrock-survival`, session `survival`) | Embermarsh | 19132 | true | 19132 |
| `bedrock-creative` (`-L bedrock-creative`, session `creative`) | SandyboxAlpha | 19134 | false | 19134 |

- Runs as user `minecraft` (uid 971). Only ONE instance can hold the NetherNet
  UDP port (7551 observed) — second instance's ICE may be degraded; unverified.
- Consoles (tmux socket is per-user — need sudo):
  `sudo -u minecraft tmux -L bedrock-survival capture-pane -p -t survival -S -400`
- Pre-launch backups go to the NAS (`bedrock-backup.sh` via ExecStartPre=+).
- `online-mode=true` requires Xbox Live auth; the household chose
  `online-mode=false` (private LAN/VPN only) so free/trial clients can join —
  applied to repo copies 2026-12-08; live files flip via guide §12.2 command.

## Connect paths (verified by probes + real client)
- **LAN client**: manual Add Server `<LAN_IP>:19132/19134` — WORKS (signaling
  HTTP 404-on-GET is the healthy signature on all interfaces).
- **VPN client**: Add Server `<VPN_IP>:19132/19134` — signaling verified; needs
  the client's own Radmin connection.
- **LAN discovery**: the Friends tab DOES find the server (real clients ping
  port 19132 and get answers — our synthetic RakNet probes did not reproduce
  this; mechanism not fully characterized). BUT joining the *discovered* entry
  failed with `initialconnection-145` while manual add to the same server
  worked — the discovered entry advertises an endpoint the client can't use
  (suspect: one of the machine's other IPs, e.g. the VPN IP; unconfirmed —
  would need root tcpdump). **Manual add is the reliable path.**
- If LAN discovery matters more than the new transport: `transport=raknet`
  fallback (guide §13.1).

## Validation without a client
`./validate-bc250.sh [--save]` — services, VPN state, HTTP signaling probes on
loopback/LAN/VPN for both ports, RakNet discovery simulation, NetherNet UDP port
check, mDNS-across-tunnel check, tunnel RTT. Healthy = PASS=14 FAIL=0.
Reports land in `docs/validation/` (sanitized on save).

## Power
`./minecraft-stack.sh on|off|status` — toggles both units + Radmin + boot
autostart + linger (see [hardware](hardware.md) for the 80 W rationale, [radmin-vpn](radmin-vpn.md) for
what Radmin's inclusion means for remote friends).

## Gotchas
- Restarting survival+creative concurrently is fine; their `ExecStartPre`
  backups are serialized by ordering creative after survival.
- `ss -tlnp` shows TCP 19132/19134; absence of UDP 19132 is NORMAL here.
- Client version must match BDS (1.26.66.1) — version mismatch surfaces as
  connection errors, possibly the same `initialconnection-*` family.
