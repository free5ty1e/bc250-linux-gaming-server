# Wiki log (append-only)

## [2026-12-08] create | Initial wiki bootstrap
Created SCHEMA.md, index.md and 7 pages capturing the durable knowledge from the
2026-12-06..08 sessions: Radmin headless architecture + RID recovery, GPU wedge
incident + guardrails, kernel 7.3.8 incident, Minecraft NetherNet findings,
backup toolchain map, power management. All content sanitized (public repo).

## [2026-12-08] ingest | minecraft-stack.sh + backup/restore tooling
Power switcher (on/off/status incl. VPN + linger) and repo-config 7z backup
(self-validating). See [minecraft-bedrock](pages/minecraft-bedrock.md), [storage-and-backups](pages/storage-and-backups.md).

## [2026-12-08] note | Staged work
- GLM-5.3 / GLM-5.3-Flash archival: scripts ready; BLOCKED on NAS write access
  (remount needed) — see [storage-and-backups](pages/storage-and-backups.md).
- GLM-4.5-Air CPU-only streaming experiment: staged, not run (heat + guardrails).
- Disk imaging: scripts + docs written; full-disk run awaits user (root).
- Bedrock system units still enabled (stopping needs sudo) — power note in checklist.
## [2026-12-08] ingest | disaster recovery + skills + repo-config backup
- backup-repo-config.sh (site-config 7z, self-validating) — tested 6/6 roundtrip.
- Disk imaging implemented (backup/restore + docs/disaster-recovery.md): btrfs
  send pipeline + larger-disk expansion for the planned 1 TB SSD upgrade.
  Not yet drill-tested — run --test first (needs sudo).
- 5 agent skills (.agents/skills/ + user-level install).
- GLM model archival staged (backup-glm-models.sh) — BLOCKED on NAS write
  permission (remount needed), see [storage-and-backups](pages/storage-and-backups.md).
- Power posture: radmin-vpn stopped + disabled, linger off (bedrock units still
  need sudo to stop — in checklist).
## [2026-12-09] ingest | Oculus DK2 VR plan (docs/plans/)
Feasibility researched: primary stack = SteamVR Linux + SteamVR-OpenHMD driver
(ChristophHaag, active) + OpenHMD DK2 driver (classic, proven); Elite Dangerous
via Proton (ProtonDB gold) + Vivecraft for Minecraft Java VR; LibOVR/Direct-to-
Rift demos = Linux dead end (preserved via archive.org links). Games tables:
DK2-era demos + Nintendo/Sega remakes (sm64vr, MegaMan64RecompiledVR, Duck Hunt
Unity, Punch-Out Doom mod). Automation: vr/ phase scripts + wizard. Hardware
notes: NO HDMI on this board — DP→HDMI adapter is the display chain; DK2 camera
needs xr-hardware udev rules. New page candidate when implemented.
## [2026-12-10] ingest | DK2 Revive plan (docs/plans/dk2-revive-libovr-compat.md)
New project plan: clean-room LibOVR 0.4-0.8 shim (drop-in DLL in Proton) that
translates DK2-era Oculus API calls to OpenVR -> our SteamVR-OpenHMD stack.
Prior art: Revive (1.x->OpenVR, Windows), XRizer (OpenVR->OpenXR). Toolchain:
REA (morluto/rea, 495k stars) for binary analysis — setup needs owner approval
( modifies agent config; manual MCP registration possible for Pi). Recon started
(Aaaaculus zip downloading); corpus = archived demos. Phases 0-8 defined.
## [2026-12-11] milestone | GLM preservation complete + fleet inventory
GLM-5.3 (15 vols, 704 GB) and GLM-5.3-Flash (7 vols, 306 GB) BF16 archived on
the NAS; repo-config snapshots current. Fleet inventory (owner's 5 AI-capable
machines) captured in inventory-hardware.md (LOCAL ONLY, gitignored, included
in backup-repo-config.sh). Recommendation: GLM-5.3-Flash Q4 / GLM-4.5-Air on the
M1/M2 Max Macs (400 GB/s unified memory = the only fast path for 18B-active
MoE), llama-server on the M2 Max serving the fleet; BC-250 = always-on server +
experiments. A new page (fleet.md candidate) should be promoted into the wiki
once the first Mac inference run is measured — estimates so far.
## [2026-12-11] ingest | living-room deployment design + iMac reference rig
Endgame defined: BC-250 as the couch VR/console box (dual DP: TV mirror + DK2,
active USB extensions, camera IR environment notes, 80 W + smart plug). Order
decided: DK2 validated on the iMac Windows reference rig first (native Oculus
runtime), then the living-room Linux stack. iMac dual-boot gains two roles:
Vulkan inference path + DK2 reference rig (recorded in inventory + DK2 plan).
## [2026-12-14] milestone | VR stack built without root; one sudo command remains
OpenHMD (meson) and SteamVR-OpenHMD driver (cmake) both built no-root using the
RPM-extraction + CPATH/LIBRARY_PATH + pkg-config libdir technique. DK2 verified
on USB (lsusb 2833:2021 + 2833:0021). Blockers: udev rules (one sudo command,
vr/README.md has the finish line) and SteamVR install (needs Steam GUI login —
anonymous steamcmd rejected). Single-output display plan documented
(bc250-single-output-dk2-display.md) + krfb-virtualmonitor armed (port 3390).
Box rebooted 2026-12-13 19:38 (cause unknown — recovered cleanly).
