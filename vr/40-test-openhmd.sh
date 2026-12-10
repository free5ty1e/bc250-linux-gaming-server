#!/usr/bin/env bash
# vr/40-test-openhmd.sh — NO SteamVR. Proves HMD+camera+tracking chain.
# EXPECTED: a stream of orientation values changing as you move the headset;
# positional (x/y/z) moves as you lean within the camera's view.
set -e
EXE="$HOME/vr-src/OpenHMD/build/src/openhmd_simple_example"
[ -x "$EXE" ] || { echo "build first: ./vr/20-build-openhmd.sh" >&2; exit 1; }
timeout 30 "$EXE" | head -40 || true
echo "If values changed while you moved the headset -> hardware chain PROVEN."
echo "If no device found: check udev rules (./vr/30-udev-rules.sh) + cables + dmesg."
