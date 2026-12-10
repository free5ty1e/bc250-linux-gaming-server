#!/usr/bin/env bash
# vr/20-build-openhmd.sh — clone + build OpenHMD with the DK2 driver (no root).
set -e
SRC="$HOME/vr-src/OpenHMD"
mkdir -p "$HOME/vr-src"
[ -d "$SRC" ] || git clone https://github.com/OpenHMD/OpenHMD "$SRC"
git -C "$SRC" pull --ff-only || true
meson setup "$SRC/build" "$SRC" -Dbuild_examples=true >/dev/null 2>&1 || meson compile -C "$SRC/build" >/dev/null 2>&1 || true
meson compile -C "$SRC/build"
echo "built: $SRC/build/src/openhmd_simple_example (DK2 driver is compiled in)"
echo "next: sudo ./vr/30-udev-rules.sh, plug in the DK2 + camera, then ./vr/40-test-openhmd.sh"
