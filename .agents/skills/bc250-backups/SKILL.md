---
name: bc250-backups
description: Create, verify and restore BC-250 backups — repo site-config 7z, Hugging Face model preservation (GLM models), and full-disk imaging with restore to a larger drive. Use for backup, archive, restore, migration or disaster-recovery tasks.
---

# BC-250 backup & restore operations

Read `.llm-wiki/pages/storage-and-backups.md` and `docs/disaster-recovery.md`.
Prereq: the NAS mount must be writable by the login user (remount command in
that page); scripts also auto-detect and print the exact command.

- **Repo site-config** (config.env, Radmin identity, snapshots, fstab):
  `./backup-repo-config.sh` — creates a small 7z in
  `$HF_ARCHIVE_DIR/bc250-repo-config/`, self-validates (byte-compare), and has
  `--verify <archive>`. Restore = extract into the repo root.
- **Hugging Face model preservation** (e.g. GLM-5.3 0.76 TB, GLM-5.3-Flash
  0.33 TB): `./backup-hf-model.sh zai-org/GLM-5.3 zai-org/GLM-5.3-Flash` —
  resumable, SHA-256-verified vs HF LFS oids, MANIFEST.json, 7z store-mode
  volumes (`--mx 0` is intentional: weights are incompressible). Restore:
  `./restore-hf-model.sh <archive.7z.001> <dest>`.
- **Full-disk image** (live, btrfs send + dd for boot partitions):
  `sudo ./backup-disk-image.sh` (add `--test` for boot-partitions-only pipeline
  validation). **Restore**: boot a Fedora live ISO, `sudo ./restore-disk-image.sh
  <archive-dir> /dev/nvmeXn1` — detects larger targets and prompts to expand.
- After ANY backup: validate (the repo-config script does it automatically; for
  models run `./restore-hf-model.sh --fast` against the archive).
- Site values: config.env (NAS paths, HF_ARCHIVE_DIR).

## GUARDRAIL (owner directive)
Never run destructive commands (deletions, overwrites, service stops) on your own — especially on the NAS/file server, which is OFF LIMITS for write/destructive actions without explicit per-action user approval. Propose commands for the user to run; read-only inspection is always fine.
