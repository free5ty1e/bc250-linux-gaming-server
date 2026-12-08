#!/usr/bin/env bash
# restore-bc250.sh — configure a fresh Fedora 45+ BC-250 install from this repo.
#
# Phases (all idempotent — safe to re-run; use --dry-run to preview):
#   0 preflight        1 packages        2 users & dirs
#   3 bedrock servers  4 system config   5 kernel VRAM args
#   6 radmin vpn       7 minecraft svc   8 verify        9 manual steps
#
# Run as user 'c' (sudo is invoked for privileged steps). Secrets/GUI-only steps
# are listed at the end — they cannot be automated (Radmin login, update toggle,
# KDE wallet, SDDM autologin choice).
#
# Usage: ./restore-bc250.sh [--dry-run] [--phase N]
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$REPO/config.env" ]] && source "$REPO/config.env"
FS="${REPO}/filesystem"
LOGIN_USER="${LOGIN_USER:-c}"
MANIFEST="${REPO}/manifest.txt"
DRY=0
PHASE=""
[[ "${1:-}" == "--dry-run" ]] && DRY=1
[[ "${1:-}" == "--phase" ]] && PHASE="${2:-}"
[[ "${1:-}" == "" && "${2:-}" != "" ]] && PHASE="${2:-}"

log()  { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*" >&2; exit 1; }

run() {  # run <cmd...> — honors dry-run
    if (( DRY )); then printf '  [dry-run] '; printf '%q ' "$@"; printf '\n'; return 0; fi
    "$@"
}

run_sudo() {  # run_sudo <cmd...> — sudo + dry-run
    if (( DRY )); then printf '  [dry-run] sudo '; printf '%q ' "$@"; printf '\n'; return 0; fi
    sudo "$@"
}

should() { [[ -z "$PHASE" || "$PHASE" == "$1" ]]; }

# ── 0. Preflight ─────────────────────────────────────────────────────────────
if should 0; then
    log "Phase 0: preflight"
    grep -qi 'fedora' /etc/os-release || warn "This system is not Fedora — continuing anyway"
    [[ -d "$FS" ]] || die "filesystem/ tree missing — run ./backup-bc250.sh on the source machine first"
    (( DRY )) || { sudo -v 2>/dev/null || die "sudo unavailable — run from a terminal session"; }
    ping -c1 -W3 download.radmin-vpn.com >/dev/null 2>&1 \
        || warn "No DNS/internet? Downloads in phases 1/3/6 may fail."
    command -v dnf >/dev/null || die "dnf not found"
fi

# ── 1. Packages ──────────────────────────────────────────────────────────────
if should 1; then
    log "Phase 1: packages"
    run_sudo dnf install -y git tmux unzip tar gzip curl zip p7zip p7zip-plugins \
        python3 firewalld fuse fuse-libs policycoreutils-python-utils \
        network-manager-plugin-openconnect 2>/dev/null || true
    run_sudo dnf install -y util-linux || true
    run_sudo dnf install -y /usr/bin/script || warn "no provider for /usr/bin/script — GUI launcher wrapper still avoids the need"
    # Desktop gaming apps
    #   Steam: native RPM (matches the source machine; needs RPM Fusion nonfree)
    #   RetroArch + Minecraft Bedrock Launcher: user flatpaks (no root needed)
    if ! rpm -q steam >/dev/null 2>&1; then
        FREL="$(rpm -E %fedora 2>/dev/null || echo 45)"
        run_sudo dnf install -y \
            "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FREL}.noarch.rpm" \
            "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FREL}.noarch.rpm" || true
        run_sudo dnf install -y steam steam-devices gamemode || true
    fi
    run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || true
    run flatpak install --user -y --noninteractive flathub io.mrarm.mcpelauncher org.libretro.RetroArch \
        || warn "flatpak gaming apps failed — install manually: flatpak install --user flathub io.mrarm.mcpelauncher org.libretro.RetroArch"
fi

# ── 2. Users & dirs ──────────────────────────────────────────────────────────
if should 2; then
    log "Phase 2: users & directories"
    run id -u minecraft >/dev/null 2>&1 || run_sudo useradd -r -m -d /opt/minecraft -s /bin/bash minecraft
    run_sudo mkdir -p /opt/bedrock-survival /opt/bedrock-creative /usr/local/bin /usr/local/libexec/radmin-vpn
    run_sudo mkdir -p "${NAS_MOUNT:-/mnt/primedatapool}/FileSrvData/Games2026/MinecraftBedrockServer/minecraft-bedrock-server-backups/backups"
    run_sudo mkdir -p "${NAS_MOUNT:-/mnt/primedatapool}/FileSrvData/Games2026/MinecraftBedrockServer/minecraft-bedrock-server-backups/backups"-creative
    run_sudo chown -R minecraft:minecraft /opt/bedrock-survival /opt/bedrock-creative /opt/minecraft
fi

# ── 3. Bedrock server binaries ───────────────────────────────────────────────
if should 3; then
    log "Phase 3: bedrock dedicated server 1.26.66.1"
    BDS_VER="${BDS_VERSION:-1.26.66.1}"
    BDS_URL="https://minecraft.azureedge.net/bin-linux/bedrock-server-${BDS_VER}.zip"
    for inst in survival creative; do
        if [[ -x "/opt/bedrock-${inst}/bedrock_server" ]]; then
            echo "  bedrock_server already present in /opt/bedrock-${inst}"
        else
            [[ -f "/tmp/bedrock-server-${BDS_VER}.zip" ]] || run curl -fL -o "/tmp/bedrock-server-${BDS_VER}.zip" "$BDS_URL"
            run_sudo unzip -qo "/tmp/bedrock-server-${BDS_VER}.zip" -d "/opt/bedrock-${inst}"
            run_sudo chmod +x "/opt/bedrock-${inst}/bedrock_server"
        fi
        run_sudo chown -R minecraft:minecraft "/opt/bedrock-${inst}"
    done
fi

# ── 4. System config files from filesystem/ ─────────────────────────────────
if should 4; then
    log "Phase 4: restore config files (manifest-driven)"
    while IFS='|' read -r path mode owner note; do
        [[ -z "${path// }" || "$path" == \#* ]] && continue
        src="${FS}/${path#/}"
        [[ -f "$src" ]] || { warn "repo copy missing for $path (ROOT-NEEDED at backup time?) — skipping"; continue; }
        case "$path" in
            /etc/fstab)
                # MERGE-ONLY: append lines not already present; never overwrite
                [[ -f "$src" ]] || src="${FS}/${path#/}.example"
                if (( ! DRY )); then
                    sudo cp -a /etc/fstab /etc/fstab.pre-bc250-restore.$(date +%s) 2>/dev/null || true
                    while IFS= read -r line; do
                        [[ -z "$line" || "$line" == \#* ]] && continue
                        sudo grep -qF "$line" /etc/fstab || echo "$line" | sudo tee -a /etc/fstab >/dev/null
                    done < "$src"
                else
                    echo "  [dry-run] merge $src -> /etc/fstab"
                fi
                ;;
            /etc/default/grub)
                # MERGE-ONLY: ensure VRAM args + EARLY_INITRD line exist
                if (( ! DRY )); then
                    sudo cp -a /etc/default/grub /etc/default/grub.pre-bc250-restore 2>/dev/null || true
                    sudo grep -q 'ttm.pages_limit' /etc/default/grub || \
                        sudo sed -i 's/^GRUB_CMDLINE_LINUX="\(.*\)"/GRUB_CMDLINE_LINUX="\1 ttm.pages_limit=4194304 ttm.page_pool_size=4194304 amdgpu.gttsize=15360"/' /etc/default/grub
                    sudo grep -q 'GRUB_EARLY_INITRD_LINUX_CUSTOM' /etc/default/grub || \
                        echo 'GRUB_EARLY_INITRD_LINUX_CUSTOM="../../acpi_override.cpio"' | sudo tee -a /etc/default/grub >/dev/null
                else
                    echo "  [dry-run] merge VRAM args + EARLY_INITRD into /etc/default/grub"
                fi
                ;;
            *)
                run_sudo install -D -m "${mode:-0644}" "$src" "$path"
                if [[ "$owner" == *:* && "$owner" != "root:root" ]]; then
                    run_sudo chown "$owner" "$path"
                else
                    run_sudo chown root:root "$path"
                fi
                ;;
        esac
    done < "$MANIFEST"
    # sudoers: replace the snapshot's username with this machine's login user
    if (( ! DRY )); then
        sudo sed -i "s/^${LOGIN_USER} ALL=/${USER} ALL=/; s/^c ALL=/${USER} ALL=/" /etc/sudoers.d/99-radminvpn /etc/sudoers.d/cpupower 2>/dev/null || true
    fi
    # user service files: /home/<snapshot-user> -> $HOME
    if (( ! DRY )); then
        sudo sed -i "s|/home/${LOGIN_USER}/|$HOME/|g" \
            "$HOME/.config/systemd/user/radmin-vpn.service" \
            "$HOME/.local/bin/radmin-vpn-gui.sh" 2>/dev/null || true
        systemctl --user daemon-reload
    fi
    # sudoers dir mode is load-bearing
    run_sudo chmod 0755 /etc/sudoers.d
    run_sudo visudo -c
    run_sudo systemctl daemon-reload
fi

# ── 5. Kernel VRAM/GTT unlock (BC-250) ───────────────────────────────────────
if should 5; then
    log "Phase 5: kernel cmdline VRAM unlock (16 GiB GTT)"
    run_sudo grubby --update-kernel=ALL \
        --args="ttm.pages_limit=4194304 ttm.page_pool_size=4194304 amdgpu.gttsize=15360"
    if (( ! DRY )); then
        grep -q acpi_override.cpio /proc/cmdline || warn "acpi_override.cpio not on current cmdline — reboot applies it (GRUB_EARLY_INITRD_LINUX_CUSTOM + /boot/acpi_override.cpio)"
    fi
fi

# ── 6. Radmin VPN ────────────────────────────────────────────────────────────
if should 6; then
    log "Phase 6: Radmin VPN (headless boot-time)"
    APPIMG="$HOME/Apps/RadminVPN-Linux-x86_64.AppImage"
    if [[ ! -x "$APPIMG" ]]; then
        mkdir -p "$HOME/Apps"
        # pinned upstream release (AppImage bundles Wine 11.x)
        run curl -fL -o "$APPIMG" \
            "https://github.com/baptisterajaut/radmin-vpn-linux/releases/latest/download/RadminVPN-Linux-x86_64.AppImage" \
            || warn "AppImage download failed — copy it manually to $APPIMG"
        run chmod +x "$APPIMG"
    fi
    # user files
    run install -Dm0755 "$FS/home/${LOGIN_USER}/bc250-setup/radmin-vpn-headless.sh" "$HOME/bc250-setup/radmin-vpn-headless.sh" 2>/dev/null \
        || run install -m0755 "$FS/home/${LOGIN_USER}/bc250-setup/radmin-vpn-headless.sh" "$HOME/bc250-setup/radmin-vpn-headless.sh"
    run install -Dm0755 "$FS/home/${LOGIN_USER}/.local/bin/radmin-vpn-gui.sh" "$HOME/.local/bin/radmin-vpn-gui.sh"
    run install -Dm0644 "$FS/home/${LOGIN_USER}/.config/systemd/user/radmin-vpn.service" "$HOME/.config/systemd/user/radmin-vpn.service"
    run install -Dm0644 "$FS/home/${LOGIN_USER}/.local/share/applications/radmin-vpn.desktop" "$HOME/.local/share/applications/radmin-vpn.desktop"
    run install -Dm0755 "$FS/home/${LOGIN_USER}/Desktop/Radmin-VPN.desktop" "$HOME/Desktop/Radmin-VPN.desktop"
    run systemctl --user daemon-reload
    run systemctl --user enable radmin-vpn.service
    run_sudo loginctl enable-linger "${USER:-c}"
    # identity restore for a fresh prefix
    IDENT="$FS/home/${LOGIN_USER}/.local/share/radmin-vpn-linux/radmin-identity.txt"
    SYSREG="$HOME/.local/share/radmin-vpn-linux/wineprefix/system.reg"
    MACSRC="$FS/home/${LOGIN_USER}/.local/share/radmin-vpn-linux/wineprefix/radmin_mac"
    if [[ -f "$IDENT" && ! -f "$SYSREG" ]]; then
        RID=$(grep -oP '(?<=^RID=)\d+' "$IDENT" || true)
        MAC=$(grep -oP '(?<=^MAC=).*' "$IDENT" || true)
        if [[ -n "$RID" ]]; then
            log "  seeding fresh wine prefix identity (RID=$RID MAC=${MAC:-default})"
            run mkdir -p "$HOME/.local/share/radmin-vpn-linux/wineprefix"
            if [[ -n "${MAC:-}" && -f "$MACSRC" ]]; then run cp "$MACSRC" "$HOME/.local/share/radmin-vpn-linux/wineprefix/radmin_mac"; fi
            # run.sh's first launch creates the prefix; the RID reg add runs after first start — see phase 8 note
        fi
    fi
    run systemctl --user restart radmin-vpn.service
    if (( ! DRY )); then
        echo "  waiting up to 90 s for the tunnel…"
        ok=""
        for i in $(seq 1 45); do
            sleep 2
            ip=$(ip -4 addr show radminvpn0 2>/dev/null | grep -o 'inet 26[^/]*' || true)
            [[ -n "$ip" ]] && { ok="$ip"; break; }
        done
        [[ -n "$ok" ]] && echo "  tunnel up: $ok" || warn "tunnel not up after 90 s — check: journalctl --user -u radmin-vpn -n 50"
        # if this was a fresh prefix, re-apply the RID now that system.reg exists
        if [[ -f "$IDENT" && -f "$SYSREG" && -n "${RID:-}" ]] && ! grep -q "\"RID\"=hex(b):" "$SYSREG" 2>/dev/null; then
            RID="$RID" python3 - "$SYSREG" << 'PY'
import os, struct, sys
p = sys.argv[1]
hexes = ','.join(f'{b:02x}' for b in struct.pack('<Q', int(os.environ['RID'])))
txt = open(p, encoding="utf-8").read()
anchor = '[Software\\\\Wow6432Node\\\\Famatech\\\\RadminVPN\\\\1.0]'
assert anchor in txt, 'anchor key not found in system.reg'
txt = txt.replace(anchor, anchor + f'\n"RID"=hex(b):{hexes}', 1)
open(p, "w", encoding="utf-8").write(txt)
print('RID seeded into fresh prefix registry')
PY
            run systemctl --user restart radmin-vpn.service
        fi
    fi
fi

# ── 7. Minecraft services ────────────────────────────────────────────────────
if should 7; then
    log "Phase 7: minecraft systemd units"
    run_sudo systemctl enable --now bedrock-survival.service bedrock-creative.service
fi

# ── 8. Verification ──────────────────────────────────────────────────────────
if should 8; then
    log "Phase 8: verification"
    if (( DRY )); then echo "  [dry-run] skipped"; else
        pass=0; fail=0
        chk() { if eval "$2"; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; fail=$((fail+1)); fi; }
        chk "bedrock-survival active" "systemctl -q is-active bedrock-survival.service"
        chk "bedrock-creative active" "systemctl -q is-active bedrock-creative.service"
        chk "radmin-vpn (user) active" "systemctl --user -q is-active radmin-vpn.service"
        chk "linger enabled" "[[ \$(loginctl show-user \$USER | awk -F= '/^Linger=/{print \$2}') == yes ]]"
        chk "VPN IP on radminvpn0" "ip -4 addr show radminvpn0 | grep -q 'inet 26\.'"
        chk "26.0.0.0/8 route via tunnel" "ip route | grep -q '26.0.0.0/8 dev radminvpn0'"
        chk "radminvpn0 in trusted zone" "firewall-cmd --get-active-zones | grep -A1 trusted | grep -q radminvpn0"
        chk "survival signaling :19132 (LAN)" "timeout 4 bash -c 'exec 3<>/dev/tcp/127.0.0.1/19132' 2>/dev/null"
        chk "creative signaling :19134 (LAN)" "timeout 4 bash -c 'exec 3<>/dev/tcp/127.0.0.1/19134' 2>/dev/null"
        chk "VRAM args in /proc/cmdline" "grep -q 'amdgpu.gttsize' /proc/cmdline"
        chk "sudoers parses" "sudo visudo -c >/dev/null"
        echo "  ---- ${pass} passed, ${fail} failed ----"
        (( fail == 0 )) || warn "some checks failed — review above"
    fi
fi

# ── 9. Manual steps ──────────────────────────────────────────────────────────
if should 9; then
    log "Phase 9: steps that need a human"
    cat << 'EOF'
  1. Radmin GUI (desktop icon) -> Options -> UNCHECK automatic updates.   (prevents the crash loop + RID reset)
  2. If service.log says "Authorization Failed": log in with the Radmin account,
     re-join your Radmin network (config.env RADMIN_NETWORK), then verify RID/IP per guide §7.7.
  3. KDE wallet: blank password (SDDM autologin) or matching login password.
  4. SDDM auto-login choice (server box: on; gaming box: your call).
  5. Reboot once and re-verify (boot-time VPN + both Minecraft servers before login).
  6. Run ./backup-bc250.sh from the repo on the NEW machine and commit.
EOF
fi

log "restore complete${DRY:+ (dry-run)}"
