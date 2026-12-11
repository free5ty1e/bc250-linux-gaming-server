#!/usr/bin/env bash
# vr/vr-wizard.sh — interactive menu for the DK2 experiment (phases of docs/plans/oculus-dk2-vr-on-bc250.md)
PS3="VR experiment> "
select opt in "phase 0: prereqs" "phase 1: install deps (sudo)" "phase 2: build OpenHMD" \
              "phase 3: udev rules (sudo)" "phase 4: tracking sanity test" \
              "phase 5: install SteamVR" "phase 6: register driver" \
              "launch: elite" "launch: vivecraft" "cleanup (90)" "status" "quit"; do
    case "$opt" in
        "phase 0"*) ./vr/00-check-prereqs.sh ;;
        "phase 1"*) ./vr/10-install-deps.sh ;;
        "phase 2"*) ./vr/20-build-openhmd.sh ;;
        "phase 3"*) ./vr/30-udev-rules.sh ;;
        "phase 4"*) ./vr/40-test-openhmd.sh ;;
        "phase 5"*) ./vr/60-install-steamvr.sh ;;
        "phase 6"*) ./vr/50-install-steamvr-driver.sh ;;
        "launch: elite") ./vr/70-launch-vr-game.sh elite ;;
        "launch: vivecraft") ./vr/70-launch-vr-game.sh vivecraft ;;
        "cleanup (90)") ./vr/90-cleanup-vr.sh "${2:-}" ;;
        status) ./vr/00-check-prereqs.sh ;;
        quit) break ;;
        *) echo "invalid" ;;
    esac
done
