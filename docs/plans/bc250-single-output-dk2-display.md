# The single-video-output problem: DK2 + monitor on one DisplayPort

**Status:** solved on paper — three workarounds, one already installed ·
**Created:** 2026-12-11 · **Related:** [oculus-dk2-vr-on-bc250.md](oculus-dk2-vr-on-bc250.md)

## The constraint (verified)

The BC-250's Cyan Skillfish GPU exposes **two logical DP connectors**
(`card1-DP-1` connected = your monitor, `card1-DP-2` disconnected) but the
board wires **only one physical video output**. Whatever is plugged in IS the
display: monitor *or* DK2, never both at once — unless you add hardware.

**And: no, USB 3.x ports cannot output video natively.** USB 3 is data-only.
(A DisplayLink USB→HDMI *adapter* can fake it — see Option 5.)

## What needs video, and when (the phase table)

| Phase | Needs the DK2 display? | Needs the monitor? | Action |
|---|---|---|---|
| 0-3 (prereqs, deps, build, udev) | no | keep as is | change nothing |
| **4 (tracking sanity)** | **NO — USB only** | keep as is | `vr/40` is pure USB+CPU; the DK2 display cable is irrelevant. **Unpack and test tracking without touching your monitor.** |
| 5 (SteamVR install) | no | keep | software only |
| **6 (SteamVR + driver, first VR image)** | **YES** | optional (see options) | the DK2 panel becomes SteamVR's to drive |
| dk2-revive extended-mode experiments | YES (as a real desktop display) | optional | see Option 4 below |
| Living room | YES | TV optional (see options) | §10 revised below |

## Option 1 (RECOMMENDED, $0 — already installed): krfb-virtualmonitor / RDP

Plasma 6.8 (this box: 6.8.4) ships **`krfb-virtualmonitor`** — a virtual
desktop monitor served over RDP. Your desktop continues to exist with **zero
physical outputs**; you see and control it from your laptop via RDP.

**Commands (persistent service — implemented 2026-12-16):**
```sh
systemctl --user status krfb-virtual.service   # enabled + running, port 3390
# unit: ~/.config/systemd/user/krfb-virtual.service (Restart=always,
# WantedBy=graphical-session.target — survives crashes, reboots and hotplugs;
# kwin NEVER has zero outputs while it runs, so krdp 3389 also survives swaps)
```
(The earlier ad-hoc `krfb-virtualmonitor &` arming died at every reboot/crash —
which is exactly why the 2026-12-15 3390 attempt failed: the box had rebooted
that morning and nothing was listening. The service fixes it permanently.)

**Expected:** kwin keeps running with a virtual output; you RDP in from the
laptop and have a full desktop; the DK2 is free for SteamVR to lease.

**Why this works with SteamVR:** Plasma 6's **kwin supports DRM leasing** —
when SteamVR starts, kwin leases the DK2's connector to SteamVR's compositor,
which drives the panel directly (this is the mechanism Plasma added exactly
for VR HMDs). The desktop survives on the virtual/RDP output.

**Recovery path if everything display-side breaks:** SSH (`ssh c@192.168.100.112`) — works with zero displays; from there all the diagnostics and config fixes in this document are runnable (see also docs/disaster-recovery.md).

**Troubleshooting:** SteamVR says "display lost" → check kwin version ≥ 6.8
(have 6.8.4) and that the DK2 shows as a connector (`ls /sys/class/drm/` —
you should see a *connected* DP or HDMI connector once the control box is
powered); RDP won't connect → krdp service state (`systemctl --user status
krdp`); no keyboard in RDP → Plasma krdp settings (virtual monitor mode).

## Option 2 — Direct mode via DRM lease (what Option 1 enables)

Once SteamVR runs (Phase 6), the flow is: kwin owns the DP output → SteamVR
requests a **DRM lease** of the HMD connector → SteamVR's compositor drives
the DK2 panel directly (low-latency, no desktop compositing in the VR path) →
kwin continues on the virtual/RDP output.

**Expected:** the DK2 lights up with SteamVR's room view when SteamVR starts;
the desktop mirror disappears from the panel (it's now VR-only); RDP desktop
keeps working.

**Troubleshooting:** SteamVR "compositor failed" → RADV + SteamVR is the
least-tested link (document and report upstream — this is Phase 6's known
risk); lease failures → check `journalctl --user -u kwin` for lease errors
and try `--drm` direct rendering as an experiment.

## Option 3 — hardware: DP 1.4 MST hub (monitor + DK2 simultaneously)

A **DisplayPort 1.4 MST hub** (1× DP in → 2× HDMI/DP out, ~$30-60) creates two
*independent* displays from the single port — not just mirroring.

**Bandwidth math (this is where cheap hubs fail):**
- DK2 panel: 1080p75 ≈ 3.5 Gbps
- Monitor 4K60 ≈ 15.4 Gbps → **3.5 + 15.4 = 18.9 Gbps > 17.28 Gbps (DP 1.2/HBR2)** ✗
- Monitor 1440p60 ≈ 7 Gbps → 3.5 + 7 = 10.5 ✓ (fits HBR2)
- Both fit if the port + hub support **HBR3 (DP 1.4, 25.9 Gbps)** — the
  BC-250's RDNA1 output supports HBR3; buy a **DP 1.4-certified MST hub**.

**Expected:** monitor + DK2 both alive simultaneously; SteamVR leases the DK2
from kwin; the desktop stays on the physical monitor.

**Troubleshooting:** monitor drops to 30 Hz → the hub negotiated HBR2 only
(buy a DP 1.4 hub); DK2 not detected through the hub → some hubs don't pass
EDID/timing cleanly to weird sinks — the DK2 control box is a weird sink;
try the DK2 on the hub's primary port. **Note:** DRM-lease of an MST-branch
connector is the experimental corner — if SteamVR can't lease through the
hub, fall back to Option 1 (krdp) with the hub removed.

## Option 4 — REMOVED: the DK2 has NO HDMI pass-through

**Correction (2026-12-14):** an earlier version of this document claimed the
DK2 control box has an HDMI pass-through output. **The owner's physical
inspection disproved this**: the control box has only two circular ports (DC
power barrel + 3.5 mm sync jack) with the cable assembly molded through it.
The DK1's breakout box had a pass-through; the DK2 dropped it. See the
dk2-revive wiki (dk2-hardware page) for the verified connector inventory.

The spectator/monitor need is covered by Option 1 (krdp virtual monitor) or
Option 3 (MST hub).

## Option 5 — DisplayLink USB→HDMI adapter (desktop fallback)

USB 3 can't do native video, but **DisplayLink adapters** (evdi driver +
DisplayLink manager software, proprietary) render a compressed desktop over
USB 3 — giving your monitor a real output while the DP serves the DK2.

- Fine for: desktop use, RDP-free desk sessions, terminal windows.
- Not for: anything fast (video/VR — it's a compressed software pipeline).
- Fedora: `dnf install evdi displaylink` (the displaylink package may need the
  RPM Fusion-adjacent repo; evdi is in Fedora).

## The 2026-12-15 incident, analyzed (journal + kernel evidence)

What happened when the DK2 chain replaced the monitor:
1. **RDP death** = kwin ended up with **zero outputs** → krdp's screencast
   portal failed (`Could not start screencast session, error code 2`, repeated
   on every reconnect attempt 12:39-12:44). Not a crash — the session lived;
   it just had no display to encode. Reconnect succeeded the moment the
   monitor returned (12:40+ powerdevil events).
2. **DK2 panel dark** — underdetermined from logs (kernel doesn't log routine
   HPD events, and powerdevil entries can't distinguish which display). The
   decisive measurement: read `/sys/class/drm/card1-DP-1/status` with the
   DK2 chain connected — the agent can do this live from its own session
   (no RDP needed). **Update:** the 3390 RDP endpoint failure had a separate
   cause — the ad-hoc arming died at the box's power-cycle and nothing was
   listening; the persistent service (above) resolves it.

## Live-diagnostic procedure (agent runs; owner swaps cables)

1. Agent arms `krfb-virtualmonitor` (port 3390) — kwin always has an output.
2. Owner unplugs the monitor DP, connects the DK2 chain (adapter → control
   box, AC + USB connected).
3. Agent reads (no RDP required):
   ```sh
   cat /sys/class/drm/card1-DP-1/status   # connected = EDID negotiation OK
   cat /sys/class/drm/card1-DP-1/modes    # 1920x1080@75 present?
   ```
4. Interpretation:
   - `connected` + 1080p75 → signal chain fine; kwin drives it; proceed to
     SteamVR (which DRM-leases the connector).
   - `disconnected` → the adapter↔control-box negotiation fails. Isolate:
     adapter + normal TV (owner-verified OK) → so the control-box side is the
     variable → test the box on the iMac reference rig (known-good host).

**Owner note:** also isolate the ADAPTER from the BOX using the control box's
own **HDMI pass-through output** → desk monitor: if the pass-through shows the
desktop while the box is fed by the adapter, the box relays fine and the
headset panel path is the question.

## dk2-revive extended-mode experiments (why the DK2-as-desktop matters)

Older 0.3/0.4-extended apps render a **pre-distorted** image meant for the
panel as-is. Under kwin, the DK2 as a display shows that image directly —
connect the adapter → control box, let kwin drive it, run the demo on that
output, wear the headset. The image is rotated (portrait panel): kwin can
rotate the output (`kscreen-doctor --output DP-2.rotation.left` style) or the
demo may handle it. This is Phase 7 research territory — the harness for it is
exactly Options 1+4 combined.

## Living-room revision (single-output reality)

§10 assumed two DP outputs (TV + DK2) — **corrected**: with one output, the
living room is:

- DK2 on the DP (via adapter); TV mirror: SteamVR's desktop
  mirror (via krdp/RDP) — the DK2 has no pass-through (corrected).
- Spectator/TV desktop: RDP from the TV-side laptop, or an RDP-capable TV
  app, or the MST-hub route above.
- The 80 W box + TV + VR: smart plug for "VR mode" still applies.

## Decision matrix

| Situation | Use |
|---|---|
| Phase 4 tracking test (now) | nothing — USB only |
| Phase 5-6 SteamVR (desk) | Option 1 (krdp virtual monitor) — recommended, $0 |
| Want monitor + DK2 simultaneously on the desk | Option 3 (DP 1.4 MST hub) — $30-60 |
| Spectator mirror only | ~~Option 4~~ (DK2 has no pass-through — corrected) |
| Desktop on the second screen without the VR stack | Option 5 (DisplayLink) |
| dk2-revive extended-mode research | Option 1 + DK2-as-desktop (Option 4 chain) |
| Living room | DK2 on DP + pass-through to TV + RDP for control |
