#!/usr/bin/env bash
# backup-disk-image.sh — LIVE image of the BC-250 system disk, compressed into
# 7z store-mode volumes on the NAS. btrfs subvols via snapshot+send (consistent,
# no downtime); boot partitions via dd; partition table + metadata saved.
# Designed for THIS machine's layout: nvme0n1 p1=EFI(vfat) p2=/boot(ext4)
# p3=btrfs(subvols root,home). See docs/disaster-recovery.md.
#
# Usage (root required — run with sudo):
#   ./backup-disk-image.sh            # full image
#   ./backup-disk-image.sh --test     # boot partitions + metadata only (fast pipeline test)
#   ./backup-disk-image.sh --dry-run  # print the plan
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }

TEST=0; DRY=0
for a in "$@"; do case "$a" in
    --test) TEST=1 ;; --dry-run) DRY=1 ;; *) echo "unknown arg $a" >&2; exit 2 ;;
esac; done

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$REPO_DIR/config.env" ]] && source "$REPO_DIR/config.env"
NAS_MOUNT="${NAS_MOUNT:-/mnt/primedatapool}"
DEST="$NAS_MOUNT/FileSrvData/Ai/bc250-disk-images/$(date +%Y%m%d_%H%M%S)"

log() { echo "[$(date +%H:%M:%S)] $*"; }

# ── resolve system disk from the root mount ─────────────────────────────────
# btrfs mounts show SOURCE as /dev/nvme0n1p3[/root] — strip the bracket suffix,
# find the parent disk via lsblk PKNAME, then enumerate its partitions.
ROOT_SRC="$(findmnt -no SOURCE /)"
ROOT_PART="${ROOT_SRC%%\[*}"
DISK="$(lsblk -rno PKNAME "$ROOT_PART")"
DISK="/dev/$DISK"
[[ -b "$DISK" ]] || { echo "cannot resolve system disk from $ROOT_SRC" >&2; exit 1; }
mapfile -t PARTS < <(lsblk -rno PATH,NAME "$DISK" | awk -v b="$(basename "$DISK")" '$2 != b {print $1}' | sort -V)
if (( ${#PARTS[@]} != 3 )); then
    echo "expected 3 partitions (EFI, /boot, btrfs) on $DISK, found ${#PARTS[@]}" >&2
    echo "layout changed — edit this script before imaging" >&2
    exit 1
fi
P1="${PARTS[0]}"; P2="${PARTS[1]}"; P3="${PARTS[2]}"
for P in "$P1" "$P2" "$P3"; do [[ -b "$P" ]] || { echo "missing $P" >&2; exit 1; }; done

# ── btrfs snapshot paths (created on the live fs, deleted after send) ───────
ROOT_SNAP="/.backup-snap-root"
HOME_SNAP_SRC="/home"
HOME_SNAP="/home/.backup-snap-home"

cleanup() {
    btrfs subvolume delete "$ROOT_SNAP" 2>/dev/null || true
    btrfs subvolume delete "$HOME_SNAP" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

plan() {
    echo "== disk image plan =="
    echo "  disk:      $DISK ($(lsblk -b -d -n -o SIZE -- "$DISK" | head -1 | numfmt --to=iec 2>/dev/null || echo '?'))"
    echo "  p1 EFI:    $P1 (dd)"
    echo "  p2 /boot:  $P2 (dd)"
    echo "  p3 btrfs:  $P3 -> snapshots $ROOT_SNAP + $HOME_SNAP -> btrfs send | 7z store-mode 50G volumes"
    echo "  metadata:  sgdisk table, blkid, lsblk -f, fstab, BLS entries"
    echo "  dest:      $DEST"
    (( TEST )) && echo "  MODE: --test (boot partitions + metadata only)"
    return 0
}

plan
if (( DRY )); then exit 0; fi

mkdir -p "$DEST"
command -v 7z >/dev/null || { echo "7z missing" >&2; exit 1; }
command -v sgdisk >/dev/null || echo "[!] sgdisk missing (dnf install gdisk) — falling back to sfdisk table dump only"
command -v sfdisk >/dev/null || { echo "sfdisk missing (util-linux) — cannot save partition table" >&2; exit 1; }

# ── metadata ────────────────────────────────────────────────────────────────
{
    echo "# $(date -Is)"
    echo "== lsblk -f =="; lsblk -f
    echo "== sgdisk print =="; sgdisk -p "$DISK" 2>/dev/null || true
    echo "== blkid =="; blkid
    echo "== fstab =="; cat /etc/fstab
    echo "== BLS entries =="; ls /boot/loader/entries/ 2>/dev/null; cat /boot/loader/entries/*.conf 2>/dev/null || true
    echo "== grubby default =="; grubby --info=DEFAULT 2>/dev/null || true
    echo "== subvols =="; btrfs subvolume list / 2>/dev/null || true
} > "$DEST/METADATA.txt"
if command -v sgdisk >/dev/null; then
    sgdisk --backup "$DEST/partition-table.sgdisk" "$DISK"
else
    sfdisk -d "$DISK" > "$DEST/partition-table.sfdisk" || true
fi

# ── boot partitions (dd | 7z store-mode) ────────────────────────────────────
for spec in "efi:$P1" "boot:$P2"; do
    name="${spec%%:*}"; part="${spec##*:}"
    log "dd $part -> $name.dd.7z"
    dd if="$part" bs=4M status=progress | 7z a -t7z -mx=0 -si "$DEST/$name.dd.7z" >/dev/null
done

if (( ! TEST )); then
    # ── btrfs snapshots (CoW, instant) then send | 7z ───────────────────────
    # ETXTBSY workaround: an ACTIVE SWAPFILE inside the subvol being snapshotted
    # makes snapshot creation fail with "Text file busy" (/swapfile.ai lives in
    # the root subvol). Swap off for the send, back on afterwards.
    SWAP_DEV="$(swapon --show=NAME --noheadings 2>/dev/null | grep '^/swap' || true)"
    if [[ -n "$SWAP_DEV" ]]; then
        log "temporarily disabling swap ($SWAP_DEV) — snapshot ETXTBSY workaround"
        swapoff "$SWAP_DEV"
    fi
    btrfs subvolume delete "$ROOT_SNAP" 2>/dev/null || true
    btrfs subvolume snapshot -r / "$ROOT_SNAP"
    log "sending root subvol (this is the big one — ~208 GB at network speed)..."
    btrfs send "$ROOT_SNAP" | 7z a -t7z -mx=0 -v50g -si "$DEST/root.btrfs.7z" >/dev/null
    log "root subvol archived."
    btrfs subvolume delete "$HOME_SNAP" 2>/dev/null || true
    btrfs subvolume snapshot -r "$HOME_SNAP_SRC" "$HOME_SNAP"
    log "sending home subvol..."
    btrfs send "$HOME_SNAP" | 7z a -t7z -mx=0 -v50g -si "$DEST/home.btrfs.7z" >/dev/null
    log "home subvol archived."
    # delete snapshots BEFORE re-enabling swap: the swapfile's extents are
    # shared with the snapshots while they exist, and swapon() refuses
    # extent-shared files (EINVAL) — the trap-only cleanup was too late.
    btrfs subvolume delete "$ROOT_SNAP" 2>/dev/null || true
    btrfs subvolume delete "$HOME_SNAP" 2>/dev/null || true
    if [[ -n "${SWAP_DEV:-}" ]]; then
        swapon "$SWAP_DEV"
        log "swap re-enabled ($SWAP_DEV)"
    fi
fi

sync
log "COMPLETE: $DEST"
du -sh "$DEST"/* 2>/dev/null | sort -h | tail -5
log "Next: keep this disk intact until a restore drill has verified the image."
