---
updated: 2026-12-08
tags: [hardware, bc250, vram, acpi, power]
---
# BC-250 hardware platform

The AMD **BC-250** is a PlayStation-5-derived developer APU ("Cyan Skillfish"
iGPU, RDNA2-class, PCI `01:00.0`). This unit: 6C/12T @ 800 MHz–3.2 GHz, 16 GB
RAM, 512 MB dedicated VRAM, 256 GB NVMe ("MicroFrom" — budget brand), fedora 45
KDE. Hostname `bc250a` (config.env: BC_HOSTNAME).

## VRAM / GTT unlock
- Stock VRAM = 512 MB. Usable graphics memory is raised through the GTT with
  kernel cmdline: `ttm.pages_limit=4194304 ttm.page_pool_size=4194304
  amdgpu.gttsize=15360` (16 GiB in 4 KiB pages; 15 GiB GTT).
- Applied via `grubby --update-kernel=ALL --args="..."` (restore script phase 5).
- Verify: `grep amdgpu.gttsize /proc/cmdline`; `vulkaninfo --summary` shows
  "AMD BC-250 (RADV GFX1013)" with ~15706 MiB.

## ACPI fix (required on stock BIOS)
- [[radmin-vpn]]-independent: stock ACPI tables are broken (idle + frequency
  scaling). Fixed by initrd ACPI override from the bc250-acpi-fix project
  ([[storage-and-backups]] carries the cpio in the repo):
  `/boot/acpi_override.cpio` + `GRUB_EARLY_INITRD_LINUX_CUSTOM="../../acpi_override.cpio"`
  in /etc/default/grub, then `grub2-mkconfig -o /boot/grub2/grub.cfg`.
- Result: scaling 800 MHz–3.2 GHz works (verify `lscpu` max MHz).

## Power
- **Idle ~80 W** — hot for an office. Serving Minecraft can move to a ~24 W
  laptop; see [[minecraft-bedrock]] and the `minecraft-stack.sh` switcher.
- After any GPU hang: **full power cycle** (unplug AC ~30 s) — see [[gpu-compute]].

## Gotchas
- Reset reasons surface in `dmesg` ("Previous system reset reason"): a
  *parity error* means the SoC wedged (see [[gpu-compute]] incident 2026-12-07).
- GFX1013/Cyan Skillfish is barely-supported silicon: treat heavy Vulkan compute
  as experimental (supervised only).
