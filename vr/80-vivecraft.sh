#!/usr/bin/env bash
# vr/80-vivecraft.sh — fetch the Vivecraft installer (needs a Minecraft JAVA license).
set -e
mkdir -p "$HOME/vivecraft" && cd "$HOME/vivecraft"
URL="$(curl -sfL https://api.github.com/repos/jrbudda/VivecraftInstaller/releases/latest | python3 -c 'import json,sys;print(json.load(sys.stdin)["assets"][0]["browser_download_url"])')"
curl -fL -o "$(basename "$URL")" "$URL"
echo "downloaded: $(basename "$URL")"
echo "Run it (needs Minecraft Java license): java -jar $(basename "$URL")"
