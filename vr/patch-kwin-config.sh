#!/usr/bin/env bash
# vr/patch-kwin-config.sh — unlock → patch the DP-1 entry (DK2 hash + native
# mode) → re-lock → restart plasmalogin. The all-in-one sequence with the
# clobber window closed to <1 s. Run with sudo:
#   sudo ~/Documents/code/bc250ChrisDevServer/vr/patch-kwin-config.sh
set -uo pipefail

CFG="/home/c/.config/kwinoutputconfig.json"
HASH="97aa45948a5c096c33a1fb14683d0387"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

log "unlocking config"
chattr -i "$CFG" 2>/dev/null || true

python3 - "$CFG" "$HASH" << 'PYEOF'
import json, os, sys
p, h = sys.argv[1], sys.argv[2]
d = json.load(open(p))
found = False
for top in d:
    if top.get("name") == "outputs":
        for o in top.get("data", []):
            if o.get("connectorName") == "DP-1":
                o["edidHash"] = h
                o["edidIdentifier"] = "OVR 3 0 10 2024 0"
                o["mode"] = {"basic": {"height": 1920, "refreshRate": 75000, "width": 1080}, "flags": 1}
                found = True
if not found:
    print("[x] no DP-1 entry in the config — aborting (file left unlocked)")
    sys.exit(1)
tmp = p + ".tmp"
open(tmp, "w").write(json.dumps(d, indent=4))
os.replace(tmp, p)
print("patched: DP-1 -> DK2 hash + basic 1080x1920@75000")
PYEOF
[ $? = 0 ] || exit 1

log "re-locking config (immutable)"
chattr +i "$CFG" || die_ignore() { log "[!] chattr +i failed — the restart may clobber the patch"; }

log "restarting plasmalogin — RDP will blip"
systemctl restart plasmalogin

log "waiting 12 s for the fresh session…"
sleep 12
XDG_RUNTIME_DIR=/run/user/1000 kscreen-doctor -o 2>/dev/null | grep -aE "Output:|connected" | head -6
log "if 'DP-1' appears above: kwin enumerated it — launch SteamVR next."
log "if not: the edidHash hypothesis needs the monitor-swap verification (see agent)."
