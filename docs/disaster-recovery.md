# Disaster recovery: live disk imaging & bare-metal restore (BC-250)

**Status: implemented, NOT yet drill-tested end-to-end.** Run the `--test` mode
once, and ideally a full image + restore drill on a spare disk, before trusting
it with your data.

## What we image (and why this design)

| Partition | FS | Size | Method | Why |
|---|---|---|---|---|
| `nvme0n1p1` | vfat (EFI) | 600 MiB | `dd` | tiny; keeps grub/shim binaries block-identical |
| `nvme0n1p2` | ext4 (/boot) | 2 GiB | `dd` | kernels + BLS entries; low change rate, safe to image live |
| `nvme0n1p3` | btrfs (subvols `root` + `home`) | ~236 GiB (208 used) | **btrfs snapshot -r → send** | live-consistent by design (CoW snapshot); no unmount needed |

Plus: partition table (`sgdisk --backup`), blkid/lsblk/fstab/BLS metadata.
Everything lands in `7z` **store-mode volumes** (btrfs data is compressed on
disk — re-compressing wastes hours for ~0%; `-mx=0` streams at disk speed).

Estimated output size: ~208 GiB used → ~200-210 GiB of volumes (drives are
incompressible). On the 18 TB NAS that is fine; keep 1.1x free.

## Backup (on the running system)

```sh
sudo ./backup-disk-image.sh            # full: snapshots + boot parts + metadata
sudo ./backup-disk-image.sh --test     # boot partitions only — validates the pipeline in ~1 min
sudo ./backup-disk-image.sh --dry-run  # print the plan
```

Mechanics: read-only btrfs snapshots of `root` and `home` are taken at
`/.backup-snap-*` (CoW — instant, no downtime), streamed with
`btrfs send | 7z a -t7z -mx=0 -v50g -si` into volume sets, boot partitions are
dd'd, and the read-only snapshots are deleted afterwards.

## The display-independent recovery path: SSH (verified 2026-12-15)

RDP depends on the Wayland session having a display — the exact thing that
breaks in DK2/display experiments. **SSH does not**: it works with zero
monitors, zero Wayland, zero desktop.

- sshd: active, port 22, firewall `service ssh` enabled ✓
- Auth: password (login password) + pubkey both enabled
- From any machine: `ssh c@192.168.100.112` → full shell → Pi sessions
  (`pi -r` / `pi --session <id>`), all the repo scripts, journalctl, edits.
- Recommended: key-based (`ssh-copy-id` from your Mac) so recovery works
  without consulting passwords.

**When the display chain breaks and RDP is dead:** SSH in and run the
diagnostics from the wiki (`/sys/class/drm/*/status`, kwin supportInformation,
the kwinoutputconfig reset) — or have the agent do it from its local session,
which is SSH-independent anyway (the Pi harness runs on the box).

## Restore (bare metal — from a Fedora live ISO)

```sh
# boot the target machine from a Fedora live USB (network optional)
sudo ./restore-disk-image.sh <image-dir> /dev/nvme0n1        # same-size or smaller-fit
sudo ./restore-disk-image.sh <image-dir> /dev/nvme0n1 --yes  # non-interactive
```

Steps the script performs:

1. **Confirm target disk** (shows vendor/model/size; refuses without explicit
   confirmation — every table on that disk is overwritten).
2. Restore the GPT (`sgdisk --loadback`), or recreate the recorded layout.
3. **Larger-disk detection**: if the target is bigger than the source, it asks
   (auto-answered by `--yes`) to **expand the last partition (p3)** to fill the
   disk (`sgdisk -e` + delete/recreate p3 with the original start sector), so
   the whole 1 TB gets used.
4. Re-image p1/p2 with `dd`; mkfs.btrfs on p3; `btrfs receive` both subvols
   (7z → stdout pipe); rename snapshots back to `root` / `home`.
5. **UUID fix-up** (the received btrfs has a new UUID): update `/etc/fstab`,
   the BLS kernel entries (`grubby --update-kernel=ALL --remove-args=root
   --args=root=UUID=<new>` in chroot) and regenerate grub config.
6. **Grow the filesystem**: `btrfs filesystem resize max` on the mounted root
   (covers / and /home — same fs).
7. Print a checklist (reboot, verify amdgpu, VPN, Minecraft, VRAM args).

## Caveats / honest limits

- The live-ISO restore path is written but **not yet drill-tested** — do a
  drill before you need it (a spare disk or the 1 TB upgrade itself is the
  natural first drill: image first, restore second, keep the original intact
  until verified).
- /boot is dd-imaged live; it changes only on kernel updates. Don't run a
  kernel update mid-image.
- Swap (`/swapfile.ai`) lives INSIDE the btrfs root subvol — it is preserved as
  a file (NOCOW flag included in the send stream).
- The 7z volumes are NOT encrypted. If that matters, store on an encrypted NAS
  share or add `-p` (and remember the password forever).
- Image-restore does NOT re-run `restore-bc250.sh` logic — it is a byte-level
  resurrection of THIS machine.
