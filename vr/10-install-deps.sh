#!/usr/bin/env bash
# vr/10-install-deps.sh — sudo. Build + runtime deps for the OpenHMD/SteamVR chain.
set -e
sudo dnf install -y meson ninja-build cmake gcc gcc-c++ pkgconf-pkg-config \
    libusb1-devel hidapi-devel p7zip p7zip-plugins java-21-openjdk java-21-openjdk-jre
echo "deps installed"
