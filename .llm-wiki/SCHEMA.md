# BC-250 Server Wiki — Schema (for LLM agents)

This is a Karpathy-pattern LLM wiki (see https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f).
It captures **durable, verified knowledge** about operating this AMD BC-250
server so future agents/humans don't re-derive it.

## Layers
1. **Raw sources** (immutable, live elsewhere): `docs/` (setup guide V42+, plan,
   validation reports), `git log` (every change is described), journald, the
   scripts themselves. The wiki links to them; it does not duplicate them.
2. **This wiki** (`pages/*.md`): agent-written, cross-linked with `standard markdown links`.
   The agent owns this layer entirely.
3. **Schema** (this file): conventions + workflows.

## Guardrails (owner directive, 2026-12-10 — see also /AGENTS.md)
- **NEVER run destructive commands** (deletions, overwrites, service stops,
  shutdowns) without explicit user approval in the current conversation.
- **The file server/NAS is off limits for destructive/write actions** unless
  the user explicitly asks in the moment. Read-only inspection is fine.
- Never sudo without explicit per-action approval.
- Record proposed-but-not-run destructive commands for the user to execute.

## Conventions
- **Sanitized**: this repo is PUBLIC. Never write real IPs, Radmin network names,
  RIDs, machine names of third parties, or passwords into any page. Site-specific
  runtime values live in `config.env` (gitignored) — reference them as
  "config.env: VPN_IP" etc. Use placeholders like `<VPN_IP>` in examples.
- **Verified-or-marked**: facts here were verified on the real box unless a
  sentence says "unverified" / "expected". Cite the source (guide §, script name,
  incident date) so claims stay traceable.
- **Durable over current state**: write procedures and invariants ("the VPN
  tunnel is owned by RvControlSvc, the GUI is only UI"), not today's status.
  Current state belongs in `minecraft-stack.sh status` outputs and log.md entries.
- **Frontmatter** on every page: `updated: YYYY-MM-DD`, `tags: [...]`.
- **One topic per page**, cross-link instead of repeating.

## Workflows
### Ingest (something new was learned/fixed)
1. Update or create the relevant page(s) in `pages/`.
2. Update `index.md` (one line per page).
3. Append `## [YYYY-MM-DD] ingest | <what>` to `log.md`.
4. Commit with a message starting `wiki:`.

### Query (answering an ops question)
1. Read `index.md`, then relevant pages.
2. Answer with citations to pages/scripts/sections.
3. If the answer produced a NEW durable insight → file it back as a page edit
   (per Ingest). Chat answers evaporate; wiki answers compound.

### Lint (health check, run occasionally)
- contradictions between pages; stale claims superseded by newer incidents
- orphan pages (no inbound links); missing cross-references
- procedures whose scripts were renamed/changed
- propose new pages for recurring questions
