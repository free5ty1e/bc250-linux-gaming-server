# Wiki index

Last updated: 2026-12-20 · 9 pages · maintained by the agent (see [SCHEMA](SCHEMA.md))

## Platform
- [hardware](pages/hardware.md) — BC-250 APU: Cyan Skillfish iGPU, VRAM/GTT unlock, ACPI fix, ~80 W idle; DK2 on DP-1 (OVR EDID, AC-adapter panel power)
- [kernel-and-updates](pages/kernel-and-updates.md) — kernel hygiene on exotic silicon; 7.3.8 broken-install incident + recovery
- [networking](pages/networking.md) — firewalld zones, mDNS across the VPN, Bedrock discovery open question, no-root diagnostics

## Services
- [radmin-vpn](pages/radmin-vpn.md) — headless boot-time VPN: architecture, failure modes, RID/identity recovery
- [minecraft-bedrock](pages/minecraft-bedrock.md) — dual BDS instances, NetherNet transport, connect paths, validation, power switcher
- [gpu-compute](pages/gpu-compute.md) — Vulkan/llama.cpp on GFX1013: builds, MoE streaming, the compute wedge AND the 2026-12-20 display-surgery wedges (×2) + the kwin/DRM ban

## Models & inference
- [glm-models](pages/glm-models.md) — the GLM family on this box: archives, quant ladder, huihui-ai abliterated, quantize-glm.sh; canonical doc: docs/glm-inference-fleet.md

## Operations
- [storage-and-backups](pages/storage-and-backups.md) — NAS + every backup/restore tool (repo-config now captures DK2/VR state, HF models, disk imaging — 20261220 image verified at 42 GB)
- [incidents](pages/incidents.md) — condensed incident table + standing recovery drills

## Cross-repo
DK2/VR hardware + software knowledge lives in the **oculus-dk2-revive** repo's
`.llm-wiki/` (dk2-hardware, stack-on-bc250, …). This wiki deliberately does not
duplicate it.

## How to use
Start at [SCHEMA](SCHEMA.md) for conventions. Current-state checks: `./minecraft-stack.sh status`,
`./validate-bc250.sh`, `systemctl --user status radmin-vpn`. Site values: `config.env`.
