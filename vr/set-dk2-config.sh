#!/usr/bin/env bash
# vr/set-dk2-config.sh — ADD a correct DP-1 entry to kwin's output config.
#
# Why: DRM flags the DK2 connector "non-desktop" (verified via drm_info), so
# kwin never auto-creates an output for it. The Dec-17 evidence shows kwin
# creates the output ONLY when a config entry exists — and that is what let
# the SteamVR compositor acquire the display (panel lit). The stale Lenovo
# entry accidentally provided this; this script provides it DELIBERATELY,
# with the DK2's real preferred mode (1080x1920@75) instead of the CVT that
# forced the output disabled.
#
# Stop→patch→start via the systemd user unit, retried 3x (Relogin races).
# LAUNCH DETACHED (a session terminal dies with the kwin stop):
#   systemd-run --user --unit=dk2-config ~/Documents/code/bc250ChrisDevServer/vr/set-dk2-config.sh apply
#   journalctl --user -u dk2-config -f
set -uo pipefail

CFG="$HOME/.config/kwinoutputconfig.json"
CONNECTOR_SYSFS="/sys/class/drm/card1-DP-1"
KWIN_BIN="kwin_wayland"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

MODE="${1:---check}"
case "$MODE" in --check|apply) ;; *) die "usage: $0 [--check|apply]" ;; esac

# EDID guard — refuse unless the DK2 is the connected display
[ -d "$CONNECTOR_SYSFS" ] || die "no $CONNECTOR_SYSFS"
status="$(cat "$CONNECTOR_SYSFS/status" 2>/dev/null || true)"
[[ "$status" == "connected" ]] || die "DP-1 status is '$status' (need connected)"
sig="$(xxd -p -l 10 "$CONNECTOR_SYSFS/edid" 2>/dev/null || true)"
[[ "$sig" == 00ffffffffffff003ed2* ]] || die "EDID '$sig' is not an Oculus panel — refusing"

# the EDID hash hypothesis: md5 of the raw EDID bytes (kwin's hash format is
# unverified — if the entry is ignored, retry variants live in the git history)
EDID_HASH="$(md5sum "$CONNECTOR_SYSFS/edid" | awk '{print $1}')"
log "DK2 present ✓ — EDID hash hypothesis: $EDID_HASH"

if [[ "$MODE" == "--check" ]]; then
    log "would ADD a DP-1 outputs entry: mode basic 1080x1920@75000 (preferred), enabled via the existing setups index-1"
    grep -c '"connectorName": "DP-1"' "$CFG" 2>/dev/null | awk '{print "current DP-1 entries: "$1}'
    exit 0
fi

SUCCESS=0
for CYCLE in 1 2 3; do
    log "=== cycle $CYCLE: stopping plasma-kwin_wayland.service (RDP blips) ==="
    systemctl --user stop plasma-kwin_wayland.service 2>/dev/null || true
    gone=0
    for _ in $(seq 1 50); do
        if ! pgrep -x "$KWIN_BIN" > /dev/null; then gone=1; break; fi
        sleep 0.2
    done
    [[ "$gone" == 1 ]] || { log "[!] kwin still running — skipping cycle $CYCLE"; continue; }
    log "kwin stopped — patch window open"

    python3 - "$CFG" "$EDID_HASH" << 'PYEOF' || exit 1
import json, sys
p, edid_hash = sys.argv[1], sys.argv[2]
d = json.load(open(p))
for top in d:
    if top.get('name') != 'outputs':
        continue
    entries = top.get('data', [])
    # drop any existing DP-1 entries, then add the correct one
    entries = [o for o in entries if o.get('connectorName') != 'DP-1']
    entries.append({
        "connectorName": "DP-1",
        "edidHash": edid_hash,
        "edidIdentifier": "OVR 3 0 10 2024 0",
        "mode": {"basic": {"height": 1920, "refreshRate": 75000, "width": 1080}, "flags": 1},
        "replicationSource": "",
        "scale": 1,
    })
    top['data'] = entries
    names = [o.get('connectorName') for o in entries]
    print("  outputs now:", names)
import os
tmp = p + ".tmp-set"
open(tmp, 'w').write(json.dumps(d, indent=4))
os.replace(tmp, p)
print("  DP-1 entry added ✓")
PYEOF

    log "starting plasma-kwin_wayland.service"
    systemctl --user start plasma-kwin_wayland.service 2>/dev/null || true
    newkwin=""
    for _ in $(seq 1 75); do
        if pgrep -x "$KWIN_BIN" > /dev/null; then newkwin=1; break; fi
        sleep 0.2
    done
    [ -n "$newkwin" ] || { log "[!] kwin did not return (cycle $CYCLE) — retrying"; sleep 5; continue; }
    sleep 3

    FOUND=""
    for wl in wayland-0 wayland-1 wayland-2; do
        if WAYLAND_DISPLAY="$wl" XDG_RUNTIME_DIR="/run/user/$(id -u)" kscreen-doctor -o 2>/dev/null | grep -aq "DP-1"; then
            FOUND="$wl"; break
        fi
    done
    if [ -n "$FOUND" ]; then
        log "✓✓ kwin now enumerates DP-1 (socket $FOUND) — cycle $CYCLE"
        SUCCESS=1
        break
    fi
    log "[!] DP-1 still absent after cycle $CYCLE — Relogin may have raced; retrying"
done

if [ "$SUCCESS" != 1 ]; then
    log "[x] DP-1 not enumerated after 3 cycles — the entry may need a different edidHash form; check ~/.config/kwinoutputconfig.json"
fi
log "final state:"
for wl in wayland-0 wayland-1 wayland-2; do
    out="$(WAYLAND_DISPLAY="$wl" XDG_RUNTIME_DIR="/run/user/$(id -u)" kscreen-doctor -o 2>/dev/null | grep -aE "Output:|connected|disabled|Modes:" | head -10)"
    [ -n "$out" ] && { echo "$out"; break; }
done
log "if DP-1 is listed (even disabled) the compositor can acquire it — launch SteamVR"
