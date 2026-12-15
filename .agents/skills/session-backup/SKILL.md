---
name: session-backup
description: Back up / restore Pi chat sessions (JSONL + markdown + HTML, rolling 4-set on NAS). Use at the end of any development cycle, when the owner asks to back up or export a session, or to restore a session into any Pi install.
---

# Session backup & restore (Pi)

1. Backup: `./backup-agent-session.sh` (add `--session-dir`/`--agent-dir`/
   `--name` overrides for sandbox testing). Produces a fixed-name 7z
   (JSONL + markdown transcript + Pi HTML export) with a rolling 4-set on the
   NAS at `FileSrvData/Ai/bc250-agent-backups/`.
2. Restore: `./restore-agent-session.sh <archive.7z> [target-agent-dir]` —
   validates every JSONL line, never overwrites without `--force`.
3. Verification pattern: restore into a SANDBOX agent dir
   (`~/vr-src/pi-sandbox/agent`), then `pi --export <restored.jsonl>` — Pi
   parsing it natively is the acceptance test.
4. NEVER modify the live session file. Sandbox tests only.
