#!/usr/bin/env bash
# vr/enable-dk2-output.sh — light up the DK2 panel on the BC-250.
#
# Problem: kwin's saved config for DP-1 pins the Lenovo monitor's 2560x1440
# CVT mode + EDID hash. When the DK2 is connected, that mode doesn't exist on
# the connector, so kwin fails the output and leaves the panel dark — and
# kwin rewrites kwinoutputconfig.json from memory, so live edits get clobbered.
#
# Fix: while kwin is STOPPED (after the graphical session is terminated, before
# plasmalogin autologins back in), delete the stale DP-1 entry from
# kwinoutputconfig.json. KWin then enumerates the DK2 fresh at startup and
# enables it at its native preferred mode (1080x1920, EDID manufacturer "OVR").
# The Virtual-bc250-virtual output entry is preserved, so RDP survives.
#
# EDID-conditional: only patches if DP-1 is connected AND its EDID carries the
# Oculus manufacturer ID (bytes 8-9 = 3e d2 -> "OVR"). With the Lenovo
# connected, the script refuses — monitor-safe.
#
# Usage:
#   vr/enable-dk2-output.sh --check   # dry-run: show what it would do
#   vr/enable-dk2-output.sh apply     # stop kwin (systemd) + patch + restart
#
# LAUNCH DETACHED — a terminal inside the graphical session DIES when kwin
# stops (observed: script killed mid-run, config unpatched). The robust way:
#   systemd-run --user --unit=dk2-enable \
#     ~/Documents/code/bc250ChrisDevServer/vr/enable-dk2-output.sh apply
#   journalctl --user -u dk2-enable -f
# A transient user unit survives the session teardown. The script retries the
# stop→patch→start cycle up to 3 times in case plasmalogin's Relogin races the
# patch window.
#
# IMPORTANT (F45/plasmalogin): kwin runs as the systemd user unit
# plasma-kwin_wayland.service under user@1000.service — loginctl
# terminate-session does NOT stop it (session processes live outside the
# session scope) and raw kills wedge the stack. The correct way is
# systemctl --user stop/start of that unit.
#
# WARNING (apply): the graphical session restarts (RDP drops for a few
# seconds; krfb-virtual and plasmalogin Relogin=true restore it). Safe to run
# from SSH or from a terminal inside the session (app.slice shells survive).
set -uo pipefail

CFG="$HOME/.config/kwinoutputconfig.json"
CONNECTOR_SYSFS="/sys/class/drm/card1-DP-1"
KWIN_BIN="kwin_wayland"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

MODE="${1:---check}"
case "$MODE" in --check|apply) ;; *) die "usage: $0 [--check|apply]" ;; esac

# ---- 1. EDID-conditional guard -------------------------------------------
[[ -d "$CONNECTOR_SYSFS" ]] || die "$CONNECTOR_SYSFS not found — is this the right GPU/connector?"
status="$(cat "$CONNECTOR_SYSFS/status" 2>/dev/null || true)"
[[ "$status" == "connected" ]] || die "DP-1 status is '$status' (need 'connected') — connect the DK2 first"
sig="$(xxd -p -l 10 "$CONNECTOR_SYSFS/edid" 2>/dev/null || true)"
if [[ "$sig" != 00ffffffffffff003ed2* ]]; then
    die "DP-1 EDID signature '$sig' is NOT an Oculus panel (expect ...3ed2 = 'OVR') — refusing to touch the config"
fi
log "DK2 detected on DP-1 ✓ (EDID sig ${sig:16}, kernel modes: $(head -1 "$CONNECTOR_SYSFS/modes" 2>/dev/null))"

# ---- 2. locate the graphical session (NOT this shell's session) ----------
# XDG_SESSION_ID is unreliable in nested/agent environments — identify this
# shell's scope via cgroups and the graphical session via Type/Class.
# NOTE: shells under user@1000.service/app.slice (Konsole, agents) SURVIVE a
# session termination on Fedora (KillUserProcesses=no) — only session-N.scope
# processes die. The guard below only refuses when this shell IS the session.
myscope="$(sed -n 's|^0::.*\(session-[0-9]*\.scope\).*|\1|p' /proc/self/cgroup 2>/dev/null || true)"
log "this shell's scope: ${myscope:-app.slice (survives session termination)}"
GS=""
while IFS= read -r sid; do
    [[ -z "$sid" ]] && continue
    t="$(loginctl show-session "$sid" -p Type --value 2>/dev/null)"
    c="$(loginctl show-session "$sid" -p Class --value 2>/dev/null)"
    [[ "$t" == "wayland" && "$c" == "user" ]] || continue
    if [[ -n "$myscope" && "session-$sid.scope" == "$myscope" ]]; then
        die "this script is running INSIDE the graphical session (session $sid) — it would die when kwin stops. Launch detached: systemd-run --user --unit=dk2-enable $0 apply"
    fi
    GS="$sid"
done < <(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}')
[[ -n "$GS" ]] || die "no graphical session found to terminate (already logged out? patch directly)"
gs_leader="$(loginctl show-session "$GS" -p Leader --value 2>/dev/null)"
log "graphical session: id=$GS leader=$gs_leader (this shell: ${myscope:-?})"

# ---- 3. show the pending patch -------------------------------------------
log "planned patch: remove stale DP-1 entry from $(basename "$CFG") so kwin regenerates it enabled"
python3 - "$CFG" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
for top in d:
    if top.get('name') == 'outputs':
        for o in top.get('data', []):
            if o.get('connectorName') == 'DP-1':
                m = o.get('mode', {})
                kind = 'cvt' if 'cvt' in m else ('basic' if 'basic' in m else '?')
                print(f"  would remove: DP-1 edidHash={o.get('edidHash','?')} mode({kind})={json.dumps(m.get(kind))[:80]}")
PYEOF

if [[ "$MODE" == "--check" ]]; then
    log "dry-run complete — run with 'apply' to terminate session $GS and patch"
    exit 0
fi

# ---- 4-6. stop → patch → start, retried (Relogin may race the window) -----
SUCCESS=0
for CYCLE in 1 2 3; do
    log "=== cycle $CYCLE: stopping plasma-kwin_wayland.service (RDP blips) ==="
    systemctl --user stop plasma-kwin_wayland.service 2>/dev/null || true
    gone=0
    for _ in $(seq 1 50); do
        if ! pgrep -x "$KWIN_BIN" > /dev/null; then gone=1; break; fi
        sleep 0.2
    done
    [[ "$gone" == 1 ]] || { log "[!] kwin still running after 10s — skipping cycle $CYCLE"; continue; }
    log "kwin stopped — patch window open"

    python3 - "$CFG" << 'PYEOF' || exit 1
import json, sys
p = sys.argv[1]
d = json.load(open(p))
removed = 0
for top in d:
    if top.get('name') == 'outputs':
        keep = [o for o in top.get('data', []) if o.get('connectorName') != 'DP-1']
        removed = len(top.get('data', [])) - len(keep)
        top['data'] = keep
open(p, 'w').write(json.dumps(d, indent=4))
print(f"  removed {removed} stale DP-1 entries ✓")
PYEOF

    log "starting plasma-kwin_wayland.service"
    systemctl --user start plasma-kwin_wayland.service 2>/dev/null || true
    newkwin=""
    for _ in $(seq 1 75); do
        if pgrep -x "$KWIN_BIN" > /dev/null; then newkwin=1; break; fi
        sleep 0.2
    done
    if [[ -z "$newkwin" ]]; then
        log "[!] kwin did not come back within 15s (cycle $CYCLE) — retrying after a pause"
        sleep 5
        continue
    fi
    sleep 3

    # verify: does the fresh kwin now enumerate DP-1?
    FOUND=""
    for wl in wayland-0 wayland-1 wayland-2; do
        if WAYLAND_DISPLAY="$wl" XDG_RUNTIME_DIR="/run/user/$(id -u)" kscreen-doctor -o 2>/dev/null | grep -q "DP-1"; then
            FOUND="$wl"; break
        fi
    done
    if [[ -n "$FOUND" ]]; then
        log "✓✓ DP-1 enumerated by kwin (socket $FOUND) — cycle $CYCLE"
        SUCCESS=1
        break
    fi
    log "[!] DP-1 still absent after cycle $CYCLE — Relogin may have raced the patch; retrying"
done

if [[ "$SUCCESS" != 1 ]]; then
    log "[x] DP-1 not enumerated after 3 cycles — check ~/.config/kwinoutputconfig.json (is the stale entry back?) and journalctl --user -u plasma-kwin_wayland"
fi

log "final output state:"
for wl in wayland-0 wayland-1 wayland-2; do
    out="$(WAYLAND_DISPLAY="$wl" XDG_RUNTIME_DIR="/run/user/$(id -u)" kscreen-doctor -o 2>/dev/null | grep -E "Output:|connected|disabled|Modes:" | head -12)"
    [[ -n "$out" ]] && { echo "$out"; break; }
done
log "if DP-1 shows enabled with 1080x1920, the DK2 panel is lit — reconnect RDP now"
