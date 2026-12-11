---
updated: 2026-12-08
tags: [incidents, timeline]
---
# Incident log (condensed — full stories in guide §14 + git log)

| Date | Incident | Root cause | Resolution |
|---|---|---|---|
| 2026-12-06/07 night | Radmin VPN crash loop, ~106 s cycle, 255+ restarts | GUI auto-updater exits the GUI (rc 0) 59 s after launch → run.sh teardown → repeat; installer launched+killed every cycle | Headless `--no-ui` user service + auto-updates OFF |
| 2026-12-07 ~14:17 | VPN IP changed (new RID) + "Authorization Failed" | 2.1.4952.2 auto-update completed inside live prefix → registration reset | RID restored from logs → original IP re-issued, no re-login |
| 2026-12-07 | Desktop icon opens hanging konsole | util-linux `script` missing → AppRun terminal fallback | user-owned GUI wrapper (`RADMIN_IN_TERM=1`); script installable via dnf |
| 2026-12-07 ~22:45 | GPU/SoC wedge; RDP died; parity-error reset | Vulkan MoE run (attention on GPU) on experimental silicon | Full power cycle + guardrails ([[gpu-compute]]) |
| 2026-12-07 (after reboot) | Low resolution, no GPU telemetry | Reboot activated half-installed kernel 7.3.8 (amdgpu missing) | Boot 7.3.6 + power cycle; remove broken kernel ([[kernel-and-updates]]) |
| 2026-12-08 | Minecraft LAN join fails (`initialconnection-145`) on discovered entry; manual Add Server works | Discovered entry advertises an unreachable endpoint (unconfirmed) | Manual Add Server; discovery investigation open ([[minecraft-bedrock]]) |

| 2026-12-10 | `btrfs snapshot -r /` failed "Text file busy" | **active swapfile in the root subvol** (/swapfile.ai) — known btrfs limitation | backup script now swapoff/swapon around snapshots |
| 2026-12-09/10 | NAS vanished mid-download ("Host is down", ~40 min) | fileserver outage (unrelated to this box) | toolchain resumed cleanly; script now waits up to 30 min for storage to return |
| 2026-12-10 | `dnf install gptfdisk` — no such package | Fedora names it **gdisk** | corrected in scripts/docs |

## Standing recovery drills
- GPU wedged / display degraded → [[kernel-and-updates]] + [[gpu-compute]].
- VPN down or wrong IP → [[radmin-vpn]] (service log first, then RID recovery).
- Box feels wedged → `minecraft-stack.sh status`, `systemctl --user status
  radmin-vpn`, `dmesg | tail` (sudo), then the drills above.
