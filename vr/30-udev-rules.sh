#!/usr/bin/env bash
# vr/30-udev-rules.sh — sudo. Install xr-hardware udev rules (covers Oculus DK2 HMD + camera).
set -e
SRC="$HOME/vr-src/xr-hardware"
mkdir -p "$HOME/vr-src"
[ -d "$SRC" ] || git clone https://gitlab.freedesktop.org/monado/utilities/xr-hardware.git "$SRC"
git -C "$SRC" pull --ff-only || true
cp -f "$SRC"/60-xr-hardware.rules /etc/udev/rules.d/
udevadm control --reload && udevadm trigger
echo "udev rules installed. Unplug/replug the DK2 USB cables, then ./vr/40-test-openhmd.sh"
