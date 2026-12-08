#!/usr/bin/env bash
# Launch Radmin as the desktop user, never as root.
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
if [[ -z ${DISPLAY:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
    echo 'No graphical session found; Radmin needs DISPLAY or WAYLAND_DISPLAY.' >&2
    exit 1
fi
if ! /usr/bin/sudo -n /usr/bin/true; then
    echo 'Radmin passwordless command rules are not active; check /etc/sudoers.d/99-radminvpn.' >&2
    exit 1
fi

# AppRun's sudo -v/-nv probes are handled by the strict adapter. /bin/true
# prevents any hidden askpass prompt if an unexpected sudo invocation occurs.
export PATH="/usr/local/libexec/radmin-vpn:$PATH"
export SUDO_ASKPASS=/bin/true
export RVPN_SHIM_DEBUG="${RVPN_SHIM_DEBUG:-0}"
exec "$APPIMAGE" "$@"
