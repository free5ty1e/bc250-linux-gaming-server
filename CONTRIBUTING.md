# Development cycle (bc250-linux-gaming-server)

## Branching & PRs
- `master` is protected by convention: **no direct commits**.
- Branch names: `feature/<topic>`, `bugfix/<topic>`, `docs/<topic>`. Open PRs at
  https://github.com/free5ty1e/bc250-linux-gaming-server/compare and follow CI.
- CI runs: bash -n on all scripts, shellcheck (error severity), manifest lint,
  site-hygiene (no config.env/snapshots tracked), wiki lint.

## The maintenance loop (every change)
1. Make the change on the box.
2. Update the guide (`docs/AMD BC-250 ... Guide (V##).md`) — what/why + exact commands.
3. `./backup-bc250.sh` — refresh `filesystem/` + identity + state snapshot.
4. Update `manifest.txt` if new files were touched.
5. **Wiki ingest** if durable knowledge was gained (`.llm-wiki/SCHEMA.md`), and
   consider a new skill for validated capabilities (`.agents/skills/`).
6. `git add -A && git commit` — granular, descriptive, validated.

## Rules
- If a fresh install wouldn't get it, the repo doesn't have it — one-off fixes
  must land in `restore-bc250.sh` in the same commit.
- Never commit site-specific values (config.env is gitignored; keep it that way).
- Destructive operations (per AGENTS.md) require explicit user approval — the
  agent proposes, the human executes or approves.
- GPU compute experiments: supervised only (see .llm-wiki/pages/gpu-compute.md).
- Scripts must pass `bash -n`; prefer idempotent, resumable behavior.
