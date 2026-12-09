# Wiki log (append-only)

## [2026-12-08] create | Initial wiki bootstrap
Created SCHEMA.md, index.md and 7 pages capturing the durable knowledge from the
2026-12-06..08 sessions: Radmin headless architecture + RID recovery, GPU wedge
incident + guardrails, kernel 7.3.8 incident, Minecraft NetherNet findings,
backup toolchain map, power management. All content sanitized (public repo).

## [2026-12-08] ingest | minecraft-stack.sh + backup/restore tooling
Power switcher (on/off/status incl. VPN + linger) and repo-config 7z backup
(self-validating). See [[minecraft-bedrock]], [[storage-and-backups]].

## [2026-12-08] note | Staged work
- GLM-5.3 / GLM-5.3-Flash archival: scripts ready; BLOCKED on NAS write access
  (remount needed) — see [[storage-and-backups]].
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
  permission (remount needed), see [[storage-and-backups]].
- Power posture: radmin-vpn stopped + disabled, linger off (bedrock units still
  need sudo to stop — in checklist).
