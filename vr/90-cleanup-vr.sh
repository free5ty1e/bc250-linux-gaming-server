#!/usr/bin/env bash
# vr/90-cleanup-vr.sh — undo the VR experiment. Default: unregister driver + remove builds.
# --purge also removes the SteamVR install.
set -e
SRC="$HOME/vr-src/SteamVR-OpenHMD"
if [ -f "$SRC/unregister.sh" ]; then (cd "$SRC" && ./unregister.sh) || true; fi
rm -rf "$HOME/vr-src/OpenHMD" "$HOME/vr-src/SteamVR-OpenHMD" "$HOME/vr-src/xr-hardware"
rm -f /etc/udev/rules.d/60-xr-hardware.rules 2>/dev/null && udevadm control --reload || true
if [ "${1:-}" = "--purge" ]; then
    rm -rf "$HOME/.local/share/Steam/steamapps/common/SteamVR"
    echo "SteamVR removed"
fi
echo "VR experiment cleaned. (Steam client + games untouched.)"
