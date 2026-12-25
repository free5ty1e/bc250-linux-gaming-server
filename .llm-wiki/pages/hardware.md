---
updated: 2026-12-20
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
- [radmin-vpn](radmin-vpn.md)-independent: stock ACPI tables are broken (idle + frequency
  scaling). Fixed by initrd ACPI override from the bc250-acpi-fix project
  ([storage-and-backups](storage-and-backups.md) carries the cpio in the repo):
  `/boot/acpi_override.cpio` + `GRUB_EARLY_INITRD_LINUX_CUSTOM="../../acpi_override.cpio"`
  in /etc/default/grub, then `grub2-mkconfig -o /boot/grub2/grub.cfg`.
- Result: scaling 800 MHz–3.2 GHz works (verify `lscpu` max MHz).

## Measured performance (2026-12-09)
- **GPU**: 24 active CUs, RDNA1 (gfx_v10_0, GFX1013) — dmesg: "SE 2, SH per SE 2,
  CU per SH 10, active_cu_number 24". sclk states 1000/1500/2000 MHz ->
  **~6.1 TFLOPS FP32 at 2 GHz** (24x64x2x2e9). Compare GTX 580 = 1.58 TFLOPS.
- **CPU**: 7-Zip bench mt1 = 3,256 MIPS / mt12 = 31,389 MIPS (after the user
  raised the boost ceiling from a 1.9 GHz cap to full 3.2 GHz — single-thread
  improved 2,218 -> 3,256, +47%). Reference: i7-4790K ≈ 5,000-5,300 mt1 MIPS.
- CPU freq notes: `lscpu` reports max 3.2 GHz (acpi-fix SSDT-PST governs the
  table); cpupower is NOPASSWD-allowed. If benchmarks look low, CHECK THE CLOCK
  first — a 1.9 GHz cap makes the chip look 40% slower.

## Power
- **Idle ~80 W** — hot for an office. Serving Minecraft can move to a ~24 W
  laptop; see [minecraft-bedrock](minecraft-bedrock.md) and the `minecraft-stack.sh` switcher.
- After any GPU hang: **full power cycle** (unplug AC ~30 s) — see [gpu-compute](gpu-compute.md).

## Gotchas
- Reset reasons surface in `dmesg` ("Previous system reset reason"): a
  *parity error* means the SoC wedged (see [gpu-compute](gpu-compute.md) incident 2026-12-07).
- GFX1013/Cyan Skillfish is barely-supported silicon: treat heavy Vulkan compute
  as experimental (supervised only).

## Video outputs (verified 2026-12-11)
- ONE physical video output (DP). The GPU exposes two logical DP connectors
  (card1-DP-1/DP-2) but only DP-1 is wired.
- Single-output implications: monitor XOR DK2; workarounds documented in
  docs/plans/bc250-single-output-dk2-display.md — krfb-virtualmonitor (Plasma
  6.8, installed) gives a RDP-served virtual desktop so the session survives
  with zero physical outputs; kwin 6.8 supports DRM leasing (SteamVR HMD
  path); DP 1.4 MST hubs can split monitor+DK2 (needs HBR3 for 4K60+1080p75);
  NOTE: the DK2 control box has NO HDMI pass-through (corrected 2026-12-14 — earlier claim was wrong).
- USB 3 ports cannot output video natively (DisplayLink adapters only).

## The kwin-restart session-death lesson (2026-12-16)
Restarting `plasma-kwin_wayland` on Wayland **ends the graphical session** —
it is not a compositor-only bounce. RDP dies, apps' Wayland connections drop,
SDDM takes the display. Prevention/fix: configure SDDM **auto-login**
(`/etc/sddm.conf.d/autologin.conf`: User + Session=plasma + Relogin=true) so
any session restart self-recovers. Also: kwin rewrites
`kwinoutputconfig.json` from its IN-MEMORY state on every output change and at
session end — hand-edits to that file must be timed for when kwin is NOT
running (e.g., right after a logout), or they get clobbered. The DK2 output
enable procedure: patch the file → logout (kwin stops) → autologin restarts
kwin → it reads the patched config → the DK2 output enables.

## DK2 on DP-1 (2026-12-20)
- DP → HDMI adapter → DK2 control box. EDID manufacturer `3ed2` = "OVR" ✓;
  kernel modes 1080x1920 (×3) + 1080x948.
- **The control box needs its AC adapter for the panel to light** — USB alone
  sustains the LED + EDID controller. A whole day of "dark panel" debugging
  collapsed once the adapter was plugged in; EDID/modesets had been succeeding
  all along.
- The Dec-20 kwin/DRM surgery left DP-1 hotplug (HPD) dead at the driver
  level — a full power cycle is required to clear it ([gpu-compute](gpu-compute.md)).
- Deep details live in the dk2-revive repo's wiki (stack page).
