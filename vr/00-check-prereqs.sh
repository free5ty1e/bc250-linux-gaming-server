#!/usr/bin/env bash
# vr/00-check-prereqs.sh — no root needed. Audits everything the DK2 chain needs.
pass=0; fail=0
chk() { if eval "$2" >/dev/null 2>&1; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1  -> $3"; fail=$((fail+1)); fi; }
echo "== DK2 VR prerequisites =="
chk "DisplayPort adapter present (display connected)" "[ -d /sys/class/drm/card*-DP-1 ]"
echo "  (DP->HDMI adapter modes matter: check 1920x1080@75 appears once the DK2 is plugged in:"
echo "   cat /sys/class/drm/*/modes 2>/dev/null | sort -u | grep 1080)"
chk "meson" "command -v meson" "sudo ./vr/10-install-deps.sh"
chk "ninja" "command -v ninja" "sudo ./vr/10-install-deps.sh"
chk "cmake" "command -v cmake" "sudo ./vr/10-install-deps.sh"
chk "gcc" "command -v gcc"
chk "libusb-1.0 dev" "pkg-config --exists libusb-1.0" "sudo ./vr/10-install-deps.sh"
chk "hidapi (optional)" "pkg-config --exists hidapi-libusb" "optional"
chk "7z" "command -v 7z" "sudo dnf install p7zip p7zip-plugins"
chk "steam client installed" "[ -x $HOME/.steam/steam/steam.sh ] || [ -x /usr/bin/steam ]" "install Steam, log in once"
chk "Elite Dangerous installed (Steam)" "[ -d $HOME/.local/share/Steam/steamapps/common/Elite Dangerous ]" "install via Steam (Proton gold)"
chk "Java (for Vivecraft)" "command -v java" "sudo dnf install java-21-openjdk"
chk "Vivecraft downloaded" "[ -d $HOME/vivecraft ]" "see vr/80-vivecraft.sh"
chk "xr-hardware udev rules" "[ -f /usr/lib/udev/rules.d/70-xr-hardware.rules ]" "sudo ./vr/30-udev-rules.sh"
echo "== $pass pass, $fail fail =="
(( fail == 0 )) && echo "READY for the next phase." || echo "resolve the FAILs above, then continue."
