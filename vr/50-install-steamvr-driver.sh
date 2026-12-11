#!/usr/bin/env bash
# vr/50-install-steamvr-driver.sh — build SteamVR-OpenHMD (bundles OpenHMD as a
# submodule) and register it with SteamVR via the project's register.sh.
# EXPECTED: SteamVR (after install, vr/60) shows an HMD instead of "headset not detected".
set -e
SRC="$HOME/vr-src/SteamVR-OpenHMD"
mkdir -p "$HOME/vr-src"
[ -d "$SRC" ] || git clone --recursive https://github.com/ChristophHaag/SteamVR-OpenHMD.git "$SRC"
git -C "$SRC" pull --ff-only || true
mkdir -p "$SRC/build" && cd "$SRC/build"
cmake .. >/dev/null && make -j"$(nproc)" >/dev/null
echo "built: $SRC/build"
# find SteamVR drivers dir (SteamVR appid 250820)
SV="$(ls -d "$HOME"/.local/share/Steam/steamapps/common/SteamVR "$HOME"/.steam/steam/steamapps/common/SteamVR 2>/dev/null | head -1)"
[ -d "$SV" ] || { echo "SteamVR not installed yet — run ./vr/60-install-steamvr.sh first" >&2; exit 1; }
echo "SteamVR at: $SV"
cd "$SRC" && ./register.sh
echo "driver registered. Launch SteamVR and check the headset is detected."
echo "(revert anytime with ./unregister.sh or vr/90-cleanup-vr.sh)"
