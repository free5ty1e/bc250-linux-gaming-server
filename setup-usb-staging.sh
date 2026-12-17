#!/usr/bin/env bash
# setup-usb-staging.sh — prepare an external USB drive as a model staging area
# for backup-hf-model.sh (the "intermediate location" workflow: download to the
# fast local USB disk, archive straight to the NAS, optionally clean staging).
#
# Usage (root — run with sudo):
#   ./setup-usb-staging.sh <partition>            e.g. /dev/sda1
#   ./setup-usb-staging.sh --list                 show candidate disks
#
# Behavior: mounts the partition read-write at /mnt/usb-models (NTFS/exFAT/ext4
# are all fine — existing data is untouched; we only create a hf-stage/ dir),
# checks writability + free space, and prints the exact backup command.
set -uo pipefail

MNT=/mnt/usb-models

if [[ "${1:-}" == "--list" ]]; then
    lsblk -o NAME,SIZE,FSTYPE,LABEL,FSAVAIL,MOUNTPOINTS | grep -vE "^zram|nvme" || true
    echo "unmounted partitions above are candidates, e.g. /dev/sda1"
    exit 0
fi

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
DEV="${1:?usage: $0 <partition> (see --list)}"
[[ -b "$DEV" ]] || { echo "not a block device: $DEV" >&2; exit 1; }

FSTYPE="$(lsblk -rno FSTYPE "$DEV")"
case "$FSTYPE" in
    ntfs|exfat|ext4|btrfs) ;;
    *) echo "unsupported filesystem '$FSTYPE' on $DEV (ntfs/exfat/ext4/btrfs only)" >&2; exit 1 ;;
esac

mkdir -p "$MNT"
if ! mountpoint -q "$MNT"; then
    case "$FSTYPE" in
        ntfs)  mount -t ntfs3 -o uid=1000,gid=1000 "$DEV" "$MNT" || { echo "ntfs3 mount failed — trying ntfs-3g"; mount -t ntfs-3g -o uid=1000,gid=1000 "$DEV" "$MNT"; } ;;
        ext4|btrfs) mount "$DEV" "$MNT" ;;
        exfat) mount -o uid=1000,gid=1000 "$DEV" "$MNT" ;;
    esac
fi

echo "== drive =="
lsblk -bno NAME,SIZE,FSTYPE "$DEV"
echo "free: $(df -h "$MNT" | tail -1 | awk '{print $4}')"

STAGE="$MNT/hf-stage"
mkdir -p "$STAGE"
if [[ ! -w "$STAGE" ]]; then
    echo "writability check failed (read-only mount?)" >&2
    exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cat << EOF

READY. Example commands (run as your normal user):

  # GLM-5.3-Flash: stage on USB, archive straight to the NAS, reclaim USB space:
  $REPO_DIR/backup-hf-model.sh zai-org/GLM-5.3-Flash \\
      --stage-dir $STAGE \\
      --archive-dir "\${HF_ARCHIVE_DIR:-/mnt/primedatapool/FileSrvData/Ai/hf-archive}/7z" \\
      --clean-stage

  # GLM-5.3 (0.76 TB — needs ~0.8 TB free on the drive):
  $REPO_DIR/backup-hf-model.sh zai-org/GLM-5.3 \\
      --stage-dir $STAGE \\
      --archive-dir "\${HF_ARCHIVE_DIR:-/mnt/primedatapool/FileSrvData/Ai/hf-archive}/7z" \\
      --clean-stage

Note: this mount is not persistent across reboots (intentional for removable
drives). Re-run this script after replugging.
EOF
