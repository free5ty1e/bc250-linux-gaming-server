#!/usr/bin/env bash
# On-demand Radmin VPN GUI opener (user-owned; used by the desktop icon).
#
# Why not /usr/local/bin/radmin-vpn-launch.sh for the icon: that script relies
# on AppRun's hidden-relaunch path, which needs util-linux `script`. Without
# `script` installed, AppRun falls back to opening a konsole window with a
# "press enter to close" prompt that hangs the launcher.
#
# RADMIN_IN_TERM=1 makes AppRun skip that whole block: if the headless
# radmin-vpn.service already holds the session lock, AppRun just launches a
# second RvRvpnGui attached to the running wineserver ("bring window to
# front") and exits 75 — no terminal, no second tunnel, no hang. If the
# service is NOT running, this starts a full session (service + GUI).
set -euo pipefail

APPIMAGE="${RADMIN_APPIMAGE:-$HOME/Apps/RadminVPN-Linux-x86_64.AppImage}"

if ((EUID == 0)); then
    echo 'Do not run Radmin as root; that creates a different Wine prefix/VPN identity.' >&2
    exit 1
fi
if [[ ! -x "$APPIMAGE" ]]; then
    echo "Radmin AppImage is missing or not executable: $APPIMAGE" >&2
    exit 1
fi
if ! /usr/bin/sudo -n /usr/bin/true; then
    echo 'Radmin passwordless command rules are not active; check /etc/sudoers.d/99-radminvpn.' >&2
    exit 1
fi

export PATH="/usr/local/libexec/radmin-vpn:$PATH"
export SUDO_ASKPASS=/bin/true
export RADMIN_IN_TERM=1
export RVPN_SHIM_DEBUG="${RVPN_SHIM_DEBUG:-0}"
exec "$APPIMAGE" "$@"
