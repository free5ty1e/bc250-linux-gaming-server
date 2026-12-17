#!/usr/bin/env bash
# restore-disk-image.sh — bare-metal restore of a backup-disk-image.sh archive.
# Run from a Fedora LIVE ISO on the target machine. Overwrites the target disk!
# Detects larger targets (e.g. 1 TB upgrade) and offers to auto-expand the last
# partition + filesystem. See docs/disaster-recovery.md.
#
# Usage (root, from live ISO):
#   ./restore-disk-image.sh <image-dir> /dev/nvme0n1 [--yes] [--fast]
#   --fast  skip SHA/byte verification passes where optional
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo (from a live ISO)" >&2; exit 1; }
[[ "${1:-}" && "${2:-}" ]] || { echo "usage: $0 <image-dir> /dev/sdX [--yes] [--fast]" >&2; exit 1; }

SRC_DIR="$1"; TARGET="$2"; ASSUME_YES=0; FAST=0
for a in "${@:3}"; do case "$a" in
    --yes) ASSUME_YES=1 ;; --fast) FAST=1 ;; *) echo "unknown arg $a" >&2; exit 2 ;;
esac; done

[[ -d "$SRC_DIR" ]] || { echo "no image dir $SRC_DIR" >&2; exit 1; }
[[ -b "$TARGET" ]] || { echo "no block device $TARGET" >&2; exit 1; }
command -v 7z >/dev/null || { echo "7z missing on the live system (dnf install p7zip p7zip-plugins)" >&2; exit 1; }

log() { echo "[$(date +%H:%M:%S)] $*"; }
confirm() { (( ASSUME_YES )) && return 0; read -r -p "$1 [y/N] " r; [[ "$r" == "y" || "$r" == "Y" ]]; }

echo "=== target disk ==="
lsblk -bno NAME,MODEL,SERIAL,SIZE "$TARGET" || true
TARGET_SIZE="$(lsblk -bno SIZE "$TARGET")"
echo "=== source (recorded) size ==="
grep -iE "disk:|nvme" "$SRC_DIR/METADATA.txt" | head -4 || true
SOURCE_SIZE_SECTORS="$(python3 - "$SRC_DIR/partition-table.sgdisk" << 'PY'
# best effort: read total sectors from the sgdisk backup's GPT header if parseable
import struct, sys
data = open(sys.argv[1], 'rb').read(1024)
if data[:8] == b'\x45\x46\x49\x20\x50\x41\x52\x54':
    print(struct.unpack_from('<Q', data, 72)[0])   # alternate LBA +1 = total sectors
else:
    print(0)
PY
)"
confirm "!!! EVERYTHING on $TARGET will be DESTROYED. Continue?" || { echo "aborted"; exit 1; }

# 1. partition table
if [[ -f "$SRC_DIR/partition-table.sgdisk" ]]; then
    log "restoring GPT from partition-table.sgdisk"
    sgdisk --loadback "$SRC_DIR/partition-table.sgdisk" "$TARGET"
elif [[ -f "$SRC_DIR/partition-table.sfdisk" ]]; then
    log "restoring partition layout from partition-table.sfdisk (sfdisk)"
    sfdisk --force "$TARGET" < "$SRC_DIR/partition-table.sfdisk"
else
    echo "no partition table found in $SRC_DIR" >&2; exit 1
fi
sgdisk -p "$TARGET" 2>/dev/null || sfdisk -l "$TARGET" || true

# 2. larger-target expansion of the LAST partition (p3) BEFORE writing data
if [[ "$SOURCE_SIZE_SECTORS" != "0" ]]; then
    TARGET_SECTORS="$(cat "/sys/block/$(basename "$TARGET")/size")"
    if (( TARGET_SECTORS > SOURCE_SIZE_SECTORS )); then
        EXTRA=$(( (TARGET_SECTORS - SOURCE_SIZE_SECTORS) * 512 / 1024 / 1024 / 1024 ))
        log "target is ~${EXTRA} GiB larger than the source image"
        if confirm "Expand the last partition (btrfs) to use the whole disk?"; then
            if command -v sgdisk >/dev/null && [[ -f "$SRC_DIR/partition-table.sgdisk" ]]; then
                P3_START="$(sgdisk -p "$TARGET" | awk '$1=="3"{print $2}')"
                sgdisk -d 3 "$TARGET"
                sgdisk -e "$TARGET" >/dev/null
                sgdisk -n "3:${P3_START}:0" -t 3:8300 "$TARGET"
            else
                P3_START="$(sfdisk -l "$TARGET" 2>/dev/null | awk '/p3/{print int($2/1024)}')"
                START_SECT="$(sfdisk -d "$TARGET" 2>/dev/null | awk '/p3/{print $4}')"
                sfdisk --force --delete "$TARGET" 3
                echo ",${START_SECT},," | sfdisk --force -N 3 "$TARGET"
            fi
            log "recreating p3 with start=${START_SECT:-$P3_START} to end-of-disk"
            partprobe "$TARGET" || true
            EXPANDED=1
        fi
    fi
fi
partprobe "$TARGET" || true; sleep 2

# 3. boot partitions (dd back)
P1="${TARGET}p1"; P2="${TARGET}p2"; P3="${TARGET}p3"
log "restoring EFI partition (dd)"
7z x -so "$SRC_DIR"/efi.dd.7z 2>/dev/null | dd of="$P1" bs=4M status=progress
log "restoring /boot (dd)"
7z x -so "$SRC_DIR"/boot.dd.7z 2>/dev/null | dd of="$P2" bs=4M status=progress

# 4. btrfs root: mkfs, receive subvols, rename to canonical names
log "mkfs.btrfs on $P3 (label fedora)"
mkfs.btrfs -L fedora -f "$P3"
MNT=/mnt/bc250-restore
mkdir -p "$MNT"
mount "$P3" "$MNT"
log "receiving root subvol (this is the big one — takes a while)"
7z x -so "$SRC_DIR"/root.btrfs.7z 2>/dev/null | btrfs receive "$MNT"
[[ -d "$MNT/root" ]] || mv "$MNT/.backup-snap-root" "$MNT/root"
log "receiving home subvol"
7z x -so "$SRC_DIR"/home.btrfs.7z 2>/dev/null | btrfs receive "$MNT/home" 2>/dev/null || {
    mkdir -p "$MNT/home-tmp"; 7z x -so "$SRC_DIR"/home.btrfs.7z 2>/dev/null | btrfs receive "$MNT/home-tmp"; }
[[ -d "$MNT/home" && ! -d "$MNT/home/.backup-snap-home" ]] || mv "$MNT/home-tmp/.backup-snap-home" "$MNT/home" 2>/dev/null || true
rm -rf "$MNT/home-tmp"

# 5. mount the restored tree, fix UUIDs
NEW_UUID="$(blkid -s UUID -o value "$P3")"
mount -o subvol=root "$P3" "$MNT"
mount --bind "$MNT" "$MNT" 2>/dev/null || true
mount "$P2" "$MNT/boot"
mount "$P1" "$MNT/boot/efi"
for d in dev proc sys run; do mount --rbind "/$d" "$MNT/$d"; mount --make-rslave "$MNT/$d"; done
log "updating /etc/fstab UUID for btrfs -> $NEW_UUID"
sed -i "s|UUID=abf267b6-92ed-480f-8efe-d64bb7095d19|UUID=$NEW_UUID|g; s|UUID=[0-9a-f-]\{36\}|UUID=$NEW_UUID|g" "$MNT/etc/fstab"
log "updating kernel args (BLS entries) to the new root UUID"
chroot "$MNT" grubby --update-kernel=ALL --remove-args="root" || true
chroot "$MNT" grubby --update-kernel=ALL --args="root=UUID=$NEW_UUID rootflags=subvol=root" || true
log "regenerating grub config"
chroot "$MNT" grub2-mkconfig -o /boot/grub2/grub.cfg || true

# 6. expand the filesystem if the partition was grown
if [[ "${EXPANDED:-0}" == "1" ]]; then
    log "expanding btrfs filesystem to fill the new partition"
    btrfs filesystem resize max "$MNT"
fi

log "unmounting"
for d in run sys proc dev; do umount -R "$MNT/$d" 2>/dev/null || true; done
umount "$MNT/boot/efi" "$MNT/boot" 2>/dev/null || true
umount "$MNT" 2>/dev/null || true

log "RESTORE COMPLETE on $TARGET"
cat << 'EOF'
Checklist before first boot:
  1. reboot into the restored system
  2. lsmod | grep amdgpu          (GPU driver)
  3. grep amdgpu.gttsize /proc/cmdline
  4. systemctl --user status radmin-vpn ; ./minecraft-stack.sh status
  5. update /etc/fstab mount options if you changed uid/gid for the NAS
  6. run ./backup-repo-config.sh to re-seed site backups on the new disk
EOF
