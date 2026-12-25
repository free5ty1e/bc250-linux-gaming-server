---
updated: 2026-12-20
tags: [nas, backup, restore, 7z, models, disk-image]
---
# Storage, NAS, and the backup toolchain

## NAS
- CIFS guest share mounted at `/mnt/primedatapool` (fstab:
  `//<NAS_IP>/<SHARE>`, uid=minecraft gid=minecraft, automount, 18 TB free).
- **Write access requires a remount as the login user** (the mount force-owns
  everything as uid 971):
  `sudo mount -o remount,uid=$(id -u),gid=$(id -g) /mnt/primedatapool`
- **GOTCHA (bit us 2026-12-09):** the share has `x-systemd.idle-timeout=60` —
  after 60 s idle it unmounts and the next access AUTO-REMOUNTS with the
  original fstab options, silently wiping a manual remount. Persist by editing
  `/etc/fstab`: change `uid=minecraft,gid=minecraft` to `uid=1000,gid=1000`
  (login user), then `sudo systemctl daemon-reload && sudo mount -o remount /mnt/primedatapool`.
- **Two workflows** (backup-hf-model.sh):
  1. *NAS-direct* (default): stage + archive both under
     `$HF_ARCHIVE_DIR` — no intermediate disk needed for pure archival.
  2. *USB-intermediate*: `--stage-dir /mnt/usb-models/hf-stage
     --archive-dir "$HF_ARCHIVE_DIR/7z" --clean-stage` — downloads land on a
     fast local USB disk, 7z streams USB→NAS, staging reclaimed after success.
     Used when the drive will later HOST models for local inference, or when
     the 4 TB HDD is the working disk. `./setup-usb-staging.sh <partition>`
     mounts + prepares a removable drive (sudo).
- Site values in config.env: NAS_HOST, NAS_SHARE, NAS_MOUNT, HF_ARCHIVE_DIR.

## Tool map (all in the repo)
| Script | What | Dest |
|---|---|---|
| `backup-repo-config.sh` | gitignored site files (config.env, identity, snapshots, fstab) → small 7z, **self-validating** + `--verify` | `$HF_ARCHIVE_DIR/bc250-repo-config/` |
| `backup-hf-model.sh` | full HF repo preservation: resumable download, SHA-256 vs HF LFS oids, MANIFEST.json, 7z store-mode volumes | `$HF_ARCHIVE_DIR/files/` + `7z/` |
| `restore-hf-model.sh` | offline restore + integrity verify of those archives | any machine |
| `backup-disk-image.sh` | live system-disk imaging (btrfs send + dd for boot parts) | `$NAS_MOUNT/FileSrvData/Ai/bc250-disk-images/` |
| `restore-disk-image.sh` | restore to same/larger disk, prompts to auto-expand partitions | target disk |
| `backup-bc250.sh` | refreshes `filesystem/` snapshots + Radmin identity | in-repo (gitignored site files) |

## GLM archival decision (2026-12-10)
Owner decision: archive **only the two BF16 upstream repos** (GLM-5.3 0.76 TB +
GLM-5.3-Flash 0.33 TB). Clarifications: Flash is a *sibling* model (320B/18B MoE),
not a distill of GLM-5.3; the unsloth GGUF repos are *quantizations* (bit-reduced
copies, 12 permutations, 2.55 + 5.95 TB), not additional models. `backup-glm-models.sh`
defaults to the two BF16 repos; `--with-ggufs` adds practical Q4 quants;
`--everything` adds all permutations (~9.6 TB).

## HF model preservation notes
- Default 7z = **store mode (-mx=0)**: model weights are incompressible; max
  compression burns hours for ~0-3%.
- Targets: GLM-5.3 (0.76 TB, 141 shards), GLM-5.3-Flash (0.33 TB, 62 shards).
  GGUF quant repos (unsloth/*) are preserved the same way by passing their ids.
- Downloads are RESUMABLE — re-running skips verified files.
- The extracted archive is a complete HF snapshot usable by transformers/vLLM
  and convertible to GGUF (`convert_hf_to_gguf.py`).

## Disk imaging (plan + scripts, see `docs/disaster-recovery.md`)
- Live, consistent for the root fs: **btrfs snapshot -r → btrfs send → 7z
  store-mode volumes** (root and home are subvols on nvme0n1p3).
- /boot (ext4) + /boot/efi (vfat) via dd (small; low change rate).
- Restore targets same-size or LARGER disks (1 TB upgrade planned): script
  recreates the GPT layout, receives subvols, re-images boot parts, fixes
  UUIDs in fstab/grub, chroot-grub, and PROMPTS to auto-expand when the target
  is bigger (growpart + btrfs resize max).
- Run from a Fedora live ISO for restores. TEST the imaging pipeline with
  `--test` (boot partitions only) before trusting it.

## Disk image #2 (2026-12-20) — VERIFIED, and the cleanup paid off
- `bc250-disk-images/20261220_132115/`: efi 14 MB + boot 724 MB + root 23 GB +
  home 18 GB = **~42 GB total** (7z store-mode), every volume `7z t` OK.
- The Dec-10 checkpoint was 148 GB; the ~150 GB cleanup (GLM-4.5-Air 68 G,
  swapfile 64 G, Radmin wineprefix 33 G, LM Studio models 8.4 G) shrank the
  image 3.5×. Old checkpoint + test artifacts deleted after verification.
- `sgdisk` warning: install **gdisk** (`dnf install gdisk`) before the next
  image run — the script falls back to an sfdisk table without it.
- Next: restore drill on the 1 TB upgrade target, then this image becomes the
  pre-Elite-Dangerous restore point.

## Repo-config backup now captures the DK2/VR state (2026-12-17)
`backup-repo-config.sh` stages kwinoutputconfig.json, krfb-virtual.service,
steamvr.vrsettings, plasmalogin.conf, the vr-src build artifacts (OpenHMD
example, SteamVR-OpenHMD driver), cert-shim, and the Sniper-runtime patched
libQt5Network + pristine backup (see vr/patch-sniper-qt.sh) before archiving.
