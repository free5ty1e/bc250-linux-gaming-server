---
updated: 2026-12-08
tags: [gpu, vulkan, llama, moe, incident, guardrails]
---
# GPU compute on Cyan Skillfish (Vulkan / llama.cpp)

## Environment (verified)
- RADV Vulkan works: `AMD BC-250 (RADV GFX1013)`, ~15706 MiB (the GTT unlock).
- llama.cpp builds cleanly from source (no root needed): deps cmake/g++/ninja,
  vulkan headers, glslc all present on Fedora 45 KDE. Build at
  `~/llama.cpp/build-vulkan` (checkout 2026-12-07 master, includes `glm5next`
  architecture + MTP support — PRs #27752, #29928).
- GLM-4.5-Air Q4_K_M (69 GB, 106B/12B-active MoE) already on local NVMe at
  `~/models/GLM-4.5-Air-Q4_K_M/Q4_K_M/`.
- GLM-5.3-Flash = 320B total / 18B active MoE, natively multimodal, NEW arch
  ("Glm5Next": linear attention + deepseek sparse attention + indexer).
  llama.cpp supports it; unsloth GGUFs exist (IQ1_S 93 GB → IQ2_XXS 102 GB →
  Q4 ~150+ GB). NO quant fits the 27 GB free NVMe → NAS-resident streaming is
  the planned experiment ([[storage-and-backups]]).

## THE INCIDENT (2026-12-07 ~22:45) — read before running GPU compute
`llama-cli` (GLM-4.5-Air, mmap, `--override-tensor exps=CPU`, attention layers on
GPU) **wedged the SoC**. RDP died; hard reboot followed. Next boot logged
*"Previous system reset reason: a parity error occurred"*. Recovery required a
FULL power cycle. Compounding: the reboot activated a half-installed kernel
([[kernel-and-updates]]) → amdgpu missing → llvmpipe fallback.

## Guardrails (adopted after the incident)
1. Heavy/long Vulkan compute = **supervised only** (human present, `dmesg -w` in
   a second terminal). Never unattended overnight.
2. MoE streaming experiments default to **CPU-only** (omit `-ngl` / `--device
   none`): experts run on CPU anyway; GPU attention is opt-in and supervised.
3. After any GPU hang: **full power cycle before further diagnosis** (warm
   reboots often keep the wedge).
4. Know the fallback display state: no amdgpu → simpledrm + llvmpipe → low
   resolution + no GPU telemetry. `lsmod | grep amdgpu` is the quick check.

## Expected performance (honest numbers)
- GLM-4.5-Air local NVMe mmap, CPU-only: untested (staged) — estimate 0.2-1 tok/s
  (12B active × ~0.6 B/param ≈ 7 GB reads/token, 14 GB page cache, budget NVMe).
- GLM-5.3-Flash from NAS over gigabit: ~5 GB/token IO → minutes/token; local
  NVMe would be ~10-30x faster but nothing fits. The experiment proves the
  concept, not a daily driver.
