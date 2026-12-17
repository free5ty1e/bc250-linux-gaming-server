# Wiki index

Last updated: 2026-12-08 · 7 pages · maintained by the agent (see [[SCHEMA]])

## Platform
- [[hardware]] — BC-250 APU: Cyan Skillfish iGPU, VRAM/GTT unlock, ACPI fix, ~80 W idle
- [[kernel-and-updates]] — kernel hygiene on exotic silicon; 7.3.8 broken-install incident + recovery
- [[networking]] — firewalld zones, mDNS across the VPN, Bedrock discovery open question, no-root diagnostics

## Services
- [[radmin-vpn]] — headless boot-time VPN: architecture, failure modes, RID/identity recovery
- [[minecraft-bedrock]] — dual BDS instances, NetherNet transport, connect paths, validation, power switcher
- [[gpu-compute]] — Vulkan/llama.cpp on GFX1013: builds, MoE streaming plan, the wedge incident + guardrails

## Operations
- [[storage-and-backups]] — NAS + every backup/restore tool in the repo (repo-config, HF models, disk imaging)
- [[incidents]] — condensed incident table + standing recovery drills

## How to use
Start at [[SCHEMA]] for conventions. Current-state checks: `./minecraft-stack.sh status`,
`./validate-bc250.sh`, `systemctl --user status radmin-vpn`. Site values: `config.env`.
