#!/usr/bin/env bash
# minecraft-stack.sh — enable/disable the complete Minecraft-serving stack on
# this machine: both Bedrock servers + Radmin VPN + boot-time auto-start.
#
# Why: the BC-250 idles around 80 W (a lot of heat for an office); a low-power
# laptop can serve Minecraft at ~24 W. Keep the CAPABILITY here and switch the
# stack off when you are not using this box as the server.
#
# Usage:
#   ./minecraft-stack.sh on            # servers + VPN + boot-time autostart + linger
#   ./minecraft-stack.sh off           # everything off (VPN too)
#   ./minecraft-stack.sh off --keep-vpn# servers off, VPN stays up (e.g. friend online)
#   ./minecraft-stack.sh status        # one-page state + power notes
#
# Notes:
# - 'off' also disables boot-time autostart and linger, so nothing comes back
#   until you run 'on' (or log in, which starts the user manager).
# - If a DIFFERENT machine (e.g. a low-power laptop) serves Minecraft instead,
#   that machine needs its own Radmin client + Bedrock servers for remote friends.
set -uo pipefail

CMD="${1:-status}"
KEEP_VPN=0
[[ "${2:-}" == "--keep-vpn" ]] && KEEP_VPN=1

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '[!] %s\n' "$*" >&2; }

srv_on() {
    log "enabling Minecraft servers (system units)..."
    sudo systemctl enable --now bedrock-survival.service bedrock-creative.service
    log "enabling Radmin VPN (user unit) + linger..."
    systemctl --user enable --now radmin-vpn.service
    sudo loginctl enable-linger "$USER"
    log "stack ON — wait ~45 s, then check: ./minecraft-stack.sh status"
}

srv_off() {
    log "disabling Minecraft servers (stop + remove from boot)..."
    sudo systemctl disable --now bedrock-survival.service bedrock-creative.service
    if (( KEEP_VPN )); then
        log "--keep-vpn: leaving Radmin VPN running"
    else
        log "disabling Radmin VPN (stop + remove from boot) + linger..."
        systemctl --user disable --now radmin-vpn.service
        sudo loginctl disable-linger "$USER"
    fi
    log "stack OFF. This box will still idle at ~80 W — power it off entirely if"
    log "the office heat matters and nothing else needs it."
}

status() {
    echo "== Minecraft stack status =="
    for u in bedrock-survival bedrock-creative; do
        printf '  %-22s enabled=%s active=%s\n' "$u" \
            "$(systemctl is-enabled $u.service 2>/dev/null)" \
            "$(systemctl is-active $u.service 2>/dev/null)"
    done
    printf '  %-22s enabled=%s active=%s\n' "radmin-vpn (user)" \
        "$(systemctl --user is-enabled radmin-vpn.service 2>/dev/null)" \
        "$(systemctl --user is-active radmin-vpn.service 2>/dev/null)"
    echo "  linger=$(loginctl show-user "$USER" 2>/dev/null | awk -F= '/^Linger=/{print $2}')"
    ip -4 addr show radminvpn0 2>/dev/null | grep -o 'inet 26[^/]*' | sed 's/^/  VPN: /'
    ss -tln 2>/dev/null | grep -qE ':19132 ' && echo "  survival signaling :19132 LISTENING" || echo "  survival signaling :19132 down"
    ss -tln 2>/dev/null | grep -qE ':19134 ' && echo "  creative signaling :19134 LISTENING" || echo "  creative signaling :19134 down"
    echo ""
    echo "  power note: BC-250 idles ~80 W; a laptop-class server idles ~24 W."
    echo "  './minecraft-stack.sh off' removes boot-time autostart so a reboot stays quiet."
}

case "$CMD" in
    on) srv_on ;;
    off) srv_off ;;
    status) status ;;
    *) sed -n '2,17p' "$0"; exit 2 ;;
esac
