#!/usr/bin/env bash
# display-watch.sh — capture everything during a DK2 display hot-swap attempt.
# Run in a SECOND terminal (no sudo needed): ./vr/display-watch.sh
# Then swap the cables. Ctrl+C to stop. Output: /tmp/display-watch.log
OUT=/tmp/display-watch.log
: > "$OUT"
echo "watching DRM/kwin/USB state every 0.5s — swap the cables now" | tee -a "$OUT"
while true; do
    ts=$(date +%H:%M:%S.%N | cut -c1-12)
    for c in /sys/class/drm/card*-*/; do
        st=$(cat "$c/status" 2>/dev/null)
        [ "$st" = "connected" ] || [ "$st" = "disconnected" ] && \
            echo "$ts $(basename $c)=$st modes=$(head -1 $c/modes 2>/dev/null)" >> "$OUT"
    done
    sleep 0.5
done
