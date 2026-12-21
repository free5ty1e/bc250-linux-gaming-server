---
updated: 2026-12-08
tags: [firewalld, mdns, network, discovery]
---
# Networking facts (verified)

## firewalld
| Interface | Zone | Note |
|---|---|---|
| LAN (enp4s0) | FedoraWorkstation (default) | 1025-65535 tcp/udp open → Minecraft ports fine |
| radminvpn0 | trusted | applied RUNTIME at every Radmin start by run.sh (self-healing; no permanent zone XML) |
| docker0 | docker | docker-desktop |

## Multicast / mDNS
- **mDNS crosses the Radmin VPN tunnel** (verified: DNS-SD answers from a remote
  peer over 26.x). run.sh's `ip route add 224.0.0.0/4 dev radminvpn0` + TAP
  allmulticast make this work.
- avahi answers on all interfaces — including the VPN (kdeconnect advertises
  there). Harmless but noisy in captures.

## Bedrock LAN discovery (open question)
Real Bedrock clients DO discover the servers via port-19132 pings (user
verified: entry appears only while a server runs), but synthetic RakNet probes
from this host never got a pong, and 60-90 s passive listens on 8+ UDP ports
caught no announcements. The discovery mechanism is NOT fully characterized;
root tcpdump during a client browse would resolve it. See [minecraft-bedrock](minecraft-bedrock.md)
for the reliable manual-Add path and the `initialconnection-145` mystery.

## Diagnostics without root
- `/proc/net/tcp(6)`, `/proc/net/udp(6)` show ALL sockets + states + uids
  (watch connection attempts live while a client retries).
- `/proc/net/snmp` Udp In/Out/Err counters — deltas prove (non-)traffic.
- `ss -tulnp` (process names only for own uid; uid column always visible via
  /proc/net/*).
- Sudo on this box is a **strict allowlist** (radmin commands + dmesg +
  cpupower) — arbitrary root needs the user's password. Plan diagnostics around
  it, or ask.
