#!/usr/bin/env bash
# vr/60-install-steamvr.sh — install SteamVR (appid 250820) via steamcmd,
# anonymously (free app). No root, no GUI needed.
set -e
SC="$HOME/vr-src/steamcmd"
mkdir -p "$HOME/vr-src" "$SC"
[ -x "$SC/steamcmd.sh" ] || { curl -sfL https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz | tar xz -C "$SC"; }
"$SC/steamcmd.sh" +login anonymous +force_install_dir "$HOME/.local/share/Steam/steamapps/common/SteamVR" +app_update 250820 validate +quit
echo "SteamVR installed. NOTE: it normally wants to live under your Steam library;"
echo "if Steam (GUI) doesn't see it, install it once via the Steam GUI instead"
echo "(Library -> Tools -> SteamVR), then re-run ./vr/50-install-steamvr-driver.sh"
