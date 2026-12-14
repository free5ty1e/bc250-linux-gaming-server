# vr/ — DK2 on the BC-250: status + runbook

**Current state (2026-12-14):** everything software-side is BUILT without root.
The DK2 is USB-connected (lsusb: 2833:2021 HMD + 2833:0021 camera ✓). ONE sudo
action remains before the tracking test: udev rules.

## Built & ready (no root used — see docs/plans/oculus-dk2-vr-on-bc250.md)
- OpenHMD lib + `openhmd_simple_example`: `~/vr-src/OpenHMD/build-vr/`
  (no-root recipe: pip meson + RPM-extracted libusb/hidapi into
  `~/vr-src/local-prefix` + CPATH/LIBRARY_PATH/PKG_CONFIG_PATH — pc libdirs
  fixed to /lib64; see git history of the oculus-dk2-revive wiki for details)
- SteamVR-OpenHMD driver: `~/vr-src/SteamVR-OpenHMD/build/bin/linux64/driver_openhmd.so`
- SteamVR: NOT installed — steamcmd anonymous install is rejected
  ("Not for anonymous users"); install via the Steam GUI once logged in.
- Demo corpus: `~/vr-src/corpus/` (5 demos extracted + cataloged in the
  oculus-dk2-revive repo docs/recon/)

## ✅ STATUS 2026-12-14: Phase 4 PASSED — tracking verified
openhmd_simple_example streams LIVE rotation quaternions from the DK2 IMU
(owner-verified: values change with headset movement). Position vec = 0 is
expected — positional tracking needs the IR camera actively viewing the
headset; OpenHMD fills it in when locked, and SteamVR-OpenHMD handles the
camera automatically in the SteamVR phase.

**Next: Steam GUI → install SteamVR (needs Steam login) →
./vr/50-install-steamvr-driver.sh (driver already built) → connect DK2 HDMI
via the DP→HDMI adapter → launch SteamVR (kwin DRM-leases the panel;
desktop stays alive via krfb-virtualmonitor/RDP port 3390).**

## THE one sudo command (Phase 3 — already done ✓)
```sh
sudo cp ~/vr-src/xr-hardware/70-xrhardware.rules /etc/udev/rules.d/ && \
sudo udevadm control --reload && sudo udevadm trigger
# then unplug/replug the DK2 USB cables (rules use TAG+=uaccess — the active
# seat user gets device access without a reboot), and run:
cd ~/vr-src/OpenHMD/build-vr && ./openhmd_simple_example
# (run from the build dir so libopenhmd.so resolves; or prefix
#  LD_LIBRARY_PATH=~/vr-src/OpenHMD/build-vr)
```
(The rules file is vendored in this repo at vr/60-xrhardware.rules; the
xr-hardware repo names it 70-xrhardware.rules and covers Oculus vendor 2833
including the DK2 HMD 2021 + camera 0021 with uaccess tags.)
Expected: the Rift DK2 appears as device (vendor Oculus), orientation/position
values stream and CHANGE as you move the headset.

## After tracking works
1. Steam GUI → install SteamVR (and Elite Dangerous via Proton).
2. `./vr/50-install-steamvr-driver.sh` → register (already built).
3. Connect the DK2 HDMI (DP→HDMI adapter) — with krfb-virtualmonitor/RDP
   running, the desktop survives the single-output swap (see
   docs/plans/bc250-single-output-dk2-display.md).
4. Launch SteamVR → room view in the DK2 → Elite.

## Gotchas
- SteamVR via steamcmd anonymous = rejected ("Not for anonymous users").
- The iMac Win10 LTSC is the DK2 reference rig (real Oculus runtime) —
  validate the headset there if the BC-250 path stalls.
- 7z can't update multivolume archives — backup-hf-model.sh handles it
  (skip-if-exists + .tmp-rename); don't run 7z a on existing volume sets.
