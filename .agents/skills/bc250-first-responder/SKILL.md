---
name: bc250-first-responder
description: Triage and health-check the BC-250 Fedora server (Radmin VPN, Minecraft servers, GPU). Use when something is down, degraded, wedged, or when asked for a status/health check on bc250a.
---

# BC-250 first responder

1. Read the wiki index at `.llm-wiki/index.md` (repo root) — it routes to the
   durable knowledge. Site-specific values (IPs, network name) live in
   `config.env` (gitignored; auto-detected fallbacks exist in scripts).
2. One-page health check, in order:
   - `./minecraft-stack.sh status`
   - `systemctl --user status radmin-vpn.service --no-pager | head -8`
   - `ip -4 addr show radminvpn0` (expect a 26.x IP when VPN is on)
   - `./validate-bc250.sh` (full Minecraft/VPN probe suite)
   - `lsmod | grep amdgpu` (present = GPU driver OK; absent → see below)
3. Route by symptom:
   - VPN down / wrong IP / crash loop → read `.llm-wiki/pages/radmin-vpn.md`
     (service log first: iconv UTF-16; then RID recovery).
   - Low resolution / no GPU telemetry / display weird → read
     `.llm-wiki/pages/kernel-and-updates.md` (check kernel vs rpm, amdgpu load).
   - Client can't join Minecraft → `.llm-wiki/pages/minecraft-bedrock.md`
     (manual Add Server is the reliable path; check validation script).
   - Box wedged / parity error in dmesg → `.llm-wiki/pages/gpu-compute.md`
     (full power cycle, unplug 30 s).
4. Sudo is a strict allowlist here (Radmin commands, dmesg, cpupower). Arbitrary
   root needs the user — plan diagnostics around it or ask.
5. File anything durable you learn back into the wiki (see `.llm-wiki/SCHEMA.md`).

## GUARDRAIL (owner directive)
Never run destructive commands (deletions, overwrites, service stops) on your own — especially on the NAS/file server, which is OFF LIMITS for write/destructive actions without explicit per-action user approval. Propose commands for the user to run; read-only inspection is always fine.
