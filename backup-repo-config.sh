#!/usr/bin/env bash
# backup-repo-config.sh — archive the GITIGNORED site-specific files that
# configure this repo (config.env, Radmin identity, captured snapshots, fstab)
# into a small 7z with repo-relative paths, stored alongside the model backups.
# Restoring = extract into the repo root.
#
# Before archiving, it CAPTURES the live DK2/VR configuration into the
# filesystem/ staging tree: kwin output state, krfb-virtual service, SteamVR
# driver settings, plasmalogin, the no-root vr-src build artifacts, and the
# Sniper-runtime Qt certificate-crash patch state (see vr/patch-sniper-qt.sh).
#
# The archive contains real IPs/RID — it is for YOUR NAS, never the public repo.
#
# Usage:
#   ./backup-repo-config.sh [--dest DIR]      # create + self-validate
#   ./backup-repo-config.sh --verify FILE.7z  # validate an existing archive
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$REPO/config.env" ]] && source "$REPO/config.env"
DEST="${HF_ARCHIVE_DIR:-$HOME/hf-archive}/bc250-repo-config"
LOGIN_USER="${LOGIN_USER:-c}"

# Site-specific (gitignored) files, in repo-relative paths
FILES=(
    "config.env"
    "localdocs"
    "backup-warnings.txt"
    "filesystem/captured-manifest.txt"
    "filesystem/captured-system-state.txt"
    "filesystem/etc/fstab"
    "filesystem/etc/plasmalogin.conf"
    "filesystem/home/${LOGIN_USER}/.local/share/radmin-vpn-linux/radmin-identity.txt"
    "filesystem/home/${LOGIN_USER}/.config/kwinoutputconfig.json"
    "filesystem/home/${LOGIN_USER}/.config/systemd/user/krfb-virtual.service"
    "filesystem/home/${LOGIN_USER}/.local/share/Steam/config/steamvr.vrsettings"
    "filesystem/home/${LOGIN_USER}/vr-src"
)
ARCHIVE_NAME="bc250-repo-config_$(date +%Y%m%d_%H%M%S).7z"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

if [[ "${1:-}" == "--dest" ]]; then
    DEST="$2"; shift 2
fi

if [[ "${1:-}" == "--verify" ]]; then
    ARC="${2:?usage: $0 --verify FILE.7z}"
    TMP="$(mktemp -d)"
    7z x -y -o"$TMP" "$ARC" >/dev/null || die "extraction failed"
    fail=0
    for f in $(cd "$TMP" && find . -type f | sed 's|^\./||'); do
        if [[ -f "$REPO/$f" ]] && cmp -s "$TMP/$f" "$REPO/$f"; then
            log "  OK   $f"
        else
            log "  DIFF/MISSING $f"; fail=1
        fi
    done
    # directory entries (e.g. localdocs/) — compare recursively
    for f in "${FILES[@]}"; do
        [[ -f "$f" || -d "$REPO/$f" ]] || continue
        [[ -d "$REPO/$f" ]] || continue
        if diff -r -q "$REPO/$f" "$TMP/$f" >/dev/null 2>&1; then
            log "  OK   $f/ (dir)"
        else
            log "  DIFF $f/"; fail=1
        fi
    done
    rm -rf "$TMP"
    (( fail )) && die "verification FAILED"
    log "archive verified clean: $ARC"
    exit 0
fi

mkdir -p "$DEST" 2>/dev/null || die "cannot create $DEST (check NAS mount / HF_ARCHIVE_DIR in config.env)"
[[ -w "$DEST" ]] || die "$DEST not writable by $(id -un) — remount the NAS writable:
  sudo mount -o remount,uid=$(id -u),gid=$(id -g) ${NAS_MOUNT:-/mnt/primedatapool}"

# ---- DK2/VR live-config capture -------------------------------------------
# Stage the live VR/DK2 configuration into filesystem/ so it rides in this
# archive. cp -aT overwrites in place (stale files may linger if a source
# disappears — acceptable for a config snapshot).
FS_HOME="filesystem/home/$LOGIN_USER"
capture() { # capture <live-path> <repo-relative-dest>
    local src="$1" dst="$REPO/$2"
    if [[ -e "$src" ]]; then
        mkdir -p "$(dirname "$dst")"
        if [[ -d "$src" ]]; then
            cp -aT "$src" "$dst" && log "  captured $2/" || log "[!] capture FAILED: $src"
        else
            cp -a "$src" "$dst" && log "  captured $2" || log "[!] capture FAILED: $src"
        fi
    else
        log "[!] capture skip (missing): $src"
    fi
}

capture "$HOME/.config/kwinoutputconfig.json" "$FS_HOME/.config/kwinoutputconfig.json"
capture "$HOME/.config/systemd/user/krfb-virtual.service" "$FS_HOME/.config/systemd/user/krfb-virtual.service"
capture "$HOME/.local/share/Steam/config/steamvr.vrsettings" "$FS_HOME/.local/share/Steam/config/steamvr.vrsettings"
capture "/etc/plasmalogin.conf" "filesystem/etc/plasmalogin.conf"

# vr-src working trees: cert shim + no-root build prefix + built artifacts
capture "$HOME/vr-src/cert-shim" "$FS_HOME/vr-src/cert-shim"
capture "$HOME/vr-src/local-prefix" "$FS_HOME/vr-src/local-prefix"
capture "$HOME/vr-src/OpenHMD/build-vr" "$FS_HOME/vr-src/OpenHMD-build-vr"
capture "$HOME/vr-src/SteamVR-OpenHMD/build" "$FS_HOME/vr-src/SteamVR-OpenHMD-build"

# Sniper-runtime Qt patch state (patched lib + pristine backup + status)
SNIPER_LIB="$(ls -t "$HOME"/.local/share/Steam/steamapps/common/SteamLinuxRuntime_sniper/sniper_platform_*/files/lib/x86_64-linux-gnu/libQt5Network.so.5.15.2 2>/dev/null | head -1)"  # shellcheck disable=SC2086
if [[ -n "${SNIPER_LIB:-}" ]]; then
    mkdir -p "$REPO/$FS_HOME/vr-src/sniper-qt"
    cp -a "$SNIPER_LIB" "$REPO/$FS_HOME/vr-src/sniper-qt/" || log "[!] sniper lib capture failed"
    [[ -f "$SNIPER_LIB.orig-backup" ]] && cp -a "$SNIPER_LIB.orig-backup" "$REPO/$FS_HOME/vr-src/sniper-qt/"
    "$REPO/vr/patch-sniper-qt.sh" status > "$REPO/$FS_HOME/vr-src/sniper-qt/patch-status.txt" 2>&1 || true
    log "  captured $FS_HOME/vr-src/sniper-qt/ (Sniper Qt patch state)"
else
    log "[!] capture skip (missing): Sniper runtime libQt5Network"
fi

# collect what exists (AFTER capture — captured files must be included)
PRESENT=()
for f in "${FILES[@]}"; do
    [[ -e "$REPO/$f" ]] && PRESENT+=("$f")
done
((${#PRESENT[@]})) || die "no site files found to back up (nothing in the list exists)"

# nested localdocs git repo: auto-commit uncommitted changes (owner policy:
# every localdocs change is committed with a message; history rides in archives)
if [[ -d "$REPO/localdocs/.git" ]]; then
    if [ -n "$(git -C "$REPO/localdocs" status --porcelain 2>/dev/null)" ]; then
        log "[!] localdocs has UNCOMMITTED changes — committing with a checkpoint message"
        git -C "$REPO/localdocs" add -A
        git -C "$REPO/localdocs" commit -q -m "backup checkpoint: auto-commit before NAS archive $(date +%Y%m%d_%H%M%S)" || true
    fi
fi

ARC="$DEST/$ARCHIVE_NAME"
log "archiving ${#PRESENT[@]} files -> $ARC"
( cd "$REPO" && 7z a -t7z -mx=0 -y "$ARC" "${PRESENT[@]}" ) || die "7z failed"

# built-in validation roundtrip
TMP="$(mktemp -d)"
7z x -y -o"$TMP" "$ARC" >/dev/null || die "validation extraction failed"
fail=0
for f in "${PRESENT[@]}"; do
    if [[ -d "$REPO/$f" ]]; then
        if diff -r -q "$REPO/$f" "$TMP/$f" >/dev/null 2>&1; then
            log "  OK   $f (dir)"
        else
            log "  FAIL $f (dir)"; fail=1
        fi
    elif cmp -s "$REPO/$f" "$TMP/$f"; then
        log "  OK   $f"
    else
        log "  FAIL $f"; fail=1
    fi
done
(( fail )) && die "VALIDATION FAILED — archive does not match sources"
log "VALIDATED: $ARC ($(du -h "$ARC" | cut -f1))"
log "restore: extract into the repo root on the target machine, e.g."
log "  7z x -y -o/path/to/bc250-server-kit $ARC"
