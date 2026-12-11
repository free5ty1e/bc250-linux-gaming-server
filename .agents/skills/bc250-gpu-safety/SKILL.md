---
name: bc250-gpu-safety
description: Safety rules and recovery for GPU/Vulkan compute on the BC-250 (Cyan Skillfish, GFX1013) — llama.cpp/ollama experiments, MoE streaming, wedge recovery. Use before or while running any GPU compute, and after any hang/freeze.
---

# GPU compute safety (BC-250)

Read `.llm-wiki/pages/gpu-compute.md` before proposing GPU workloads. Rules:

1. Heavy/long Vulkan compute runs **supervised only** (human present,
   `dmesg -w` running). NEVER unattended overnight.
2. MoE streaming experiments default to **CPU-only** (omit `-ngl`); GPU
   attention is opt-in and supervised. CPU cannot wedge the GPU.
3. After any hang: **full power cycle** (power off, unplug AC ~30 s) — warm
   reboots keep the wedge. Then check `lsmod | grep amdgpu` +
   `vulkaninfo --summary` (RADV GFX1013 expected).
4. Wedge signature for later forensics: `dmesg` "Previous system reset reason:
   a parity error occurred".
5. Display degraded (low res, llvmpipe)? → `lsmod | grep amdgpu`; if absent,
   check kernel integrity first (`.llm-wiki/pages/kernel-and-updates.md`) —
   a half-installed kernel left amdgpu missing once (7.3.8 incident).
6. llama.cpp: source at `~/llama.cpp`, Vulkan build at `~/llama.cpp/build-vulkan`
   (glm5next + MTP capable). GLM-4.5-Air Q4_K_M sits at `~/models/`.
   GLM-5.3-Flash (320B/18B MoE) experiments stream from the NAS (see
   `.llm-wiki/pages/storage-and-backups.md`) — nothing fits on local NVMe.
