#!/usr/bin/env bash
# vr/70-launch-vr-game.sh — launch helpers once SteamVR + driver work.
# Usage: ./vr/70-launch-vr-game.sh elite | vivecraft | steamvr
set -e
case "${1:-}" in
  steamvr)
    "$HOME/.local/share/Steam/steamapps/common/SteamVR/bin/vrmonitor.sh" || \
    steam steam://run/250820
    echo "SteamVR launching — the DK2 should light up and show room view."
    ;;
  elite)
    # Elite: launch Steam normally, set Elite to Proton if not default, enable VR in-game.
    steam steam://rungameid/359320
    echo "Elite launching. In-game: Options -> Graphics -> 'Head Tracking'/'HMD' = enabled."
    echo "If SteamVR isn't picked up: Steam Settings -> ensure SteamVR is installed; relaunch SteamVR first."
    ;;
  vivecraft)
    [ -d "$HOME/vivecraft" ] || { echo "run vr/80-vivecraft.sh first" >&2; exit 1; }
    cd "$HOME/vivecraft" && java -jar Vivecraft-*.jar --kiosk
    echo "Vivecraft launcher opened (install to your Java instance, select SteamVR runtime)."
    ;;
  *) echo "usage: $0 elite|vivecraft|steamvr" >&2; exit 2 ;;
esac
