# Agent guardrails & orientation (READ FIRST)

## HARD GUARDRAILS — non-negotiable, established by the owner 2026-12-10
1. **NEVER run destructive commands on your own.** No `rm -rf`, no `dd of=`, no
   `mkfs`, no shutdown/reboot, no `systemctl stop/disable` of services, no
   package removal, no `chown/chmod` on shared storage, nothing that deletes,
   overwrites or interrupts — **without explicit user approval in the current
   conversation.** When in doubt: propose the command, wait for a yes.
2. **The file server / NAS is OFF LIMITS for destructive or write operations**
   unless the user explicitly asks in the moment. Read-only inspection (ls, du,
   df, reading files) is fine.
3. Never invoke `sudo`/root unless the user has explicitly approved that exact
   action. Sudo on this box is a strict allowlist (Radmin commands, dmesg,
   cpupower) — treat that as the boundary.
4. Heavy/long GPU compute runs **supervised only** (see .llm-wiki/pages/gpu-compute.md).
   Never launch sustained Vulkan/GPU load unattended.
5. This repo is PUBLIC: never commit real IPs, Radmin network names, RIDs,
   third-party machine names or credentials. Site values live in `config.env`
   (gitignored).

## BRANCH POLICY (owner directive, 2026-12-10)
- **Never commit directly to `master`/`main`.** Work on a feature/bugfix branch
  (`feature/<topic>`, `bugfix/<topic>`, `docs/<topic>`) — one the owner created
  or one you create with an appropriate name — push it, and open a PR
  (https://github.com/free5ty1e/bc250-linux-gaming-server/compare). CI must be
  green before merge.
- If a commit accidentally lands on the main branch: do NOT force-push on your
  own — branch from it and propose the reset to the owner.

## SESSION BACKUP POLICY (owner directive, 2026-12-15)
At the end of every development cycle — any final message + summary awaiting
owner response — run `./backup-agent-session.sh` (backups the live Pi session:
JSONL + markdown + HTML, rolling 4-set on the NAS). Never modify the live
session file; backup is read-only. Restore testing happens ONLY in sandbox
agent dirs (`~/vr-src/pi-sandbox/`). The owner may request this in any session.

## Knowledge & capability policy (owner directive)
- After completing any unit of work that produced durable knowledge: **update
  `.llm-wiki/`** (ingest per its SCHEMA.md — pages, index, log).
- If a new capability was learned/gained/validated: **consider capturing it as a
  repo skill** in `.agents/skills/` (installed to `~/.agents/skills/`).
- Same policy applies to the oculus-dk2-revive repo.

## Orientation (30 seconds)
- Durable knowledge: `.llm-wiki/index.md` (Karpathy-pattern wiki; see its SCHEMA.md).
- Site-specific values: `config.env` (gitignored; template: config.env.example).
- Ops: `minecraft-stack.sh on|off|status`, `validate-bc250.sh`, `backup-*.sh`,
  `restore-*.sh`, `vr/` (DK2 VR experiment), `setup-usb-staging.sh`.
- The detailed human guide: `docs/AMD BC-250 ... Guide (V42).md`.
- When you learn something durable: update the wiki per its SCHEMA and commit.
