---
updated: 2026-12-21
tags: [glm, models, moe, preservation, inference]
---
# The GLM model family (as it relates to this box)

## Family snapshot (Dec 2026)
| Model | Total params | Active (MoE) | Precision archived | Notes |
|---|---|---|---|---|
| GLM-5.3 | ~355-380B (0.76 TB BF16) | TBD (flagship; config not yet analyzed) | ✅ NAS (15 vols) | flagship; text; new architecture era |
| **GLM-5.3-Flash** | **320B / 18B active** | natively multimodal (vision) | ✅ NAS (7 vols) | "Glm5Next" arch: linear attention + deepseek-sparse-attention + indexer; 300K context; `reasoning_effort` param; llama.cpp `glm5next` + MTP support |
| **GLM-4.5-Air** | **106B / 12B active** | BF16 (text-only) | ✅ 69 GB Q4_K_M on local NVMe (`~/models/`) | the local-inference sweet spot of the family; hybrid thinking toggle; 128K context; MIT-licensed weights; strong agentic/coding benchmarks at release |

## GLM-4.5-Air — why it matters here
- **Not a distillation** in the classic sense: a smaller sibling MoE in the
  GLM-4.5 family (same lineage, fewer experts), trained natively. 12B active
  params make it ~3× cheaper per token than Flash's 18B while remaining a
  frontier-adjacent model.
- **Q4_K_M = 69 GB** — juuust over 64 GB unified RAM (the Macs), trivially
  mmap-able; IQ4_XS (~58 GB) fits fully resident.
- llama.cpp: `glm4_moe` architecture, mature; MTP/speculative support.

## Estimated throughput @Q4 (6-7 GB/token read rate) — see inventory-hardware.md
| Host | BW/path | Est. t/s |
|---|---|---|
| M2 Max (Metal, resident) | 400 GB/s | 20-35 |
| M1 Max (Metal, resident) | 400 GB/s | 18-30 |
| iMac (CPU+Metal hybrid; macOS or Win10 LTSC Vulkan) | ~45 GB/s | 4-10 |
| BC-250 (local NVMe mmap, CPU) | NVMe random-ish | 0.3-1 (experiment) |
| RPi 5 | — | no |

## Serving tier context (datacenter vs local)
GLM-5.3-Flash is served on NVIDIA's hosted API (integrate.api.nvidia.com) in
FP8 on H100/H200-class hardware: est. 40-80 t/s per stream (batched). Local
M-series Macs: 0.7-4 t/s depending on quant. The 20-60× gap = memory bandwidth
+ FP8 + batching. What closes it for real: Mac Studio M3 Ultra 512 GB
(819 GB/s, full 320B FP8 resident → est. 30-50 t/s realistic). Agent sessions
narrow the *perceived* gap because tool calls dominate wall-clock.

## Scope decision + Mac reality (2026-12-11)
Owner scope: **GLM-5.3 variants and later only** (4.5-Air kept as reference).
GLM-5.4 status: no official release (seed repos + a 5B community model) — watch item.

GLM-5.3-Flash on the 64 GB Macs (mmap streaming from SSD, 18B active):
- Q4_K_XL (192 GB): ~0.7-1.5 t/s (EST) — better quality
- IQ2_XXS (100 GB): ~2-4 t/s (EST) — faster, lower quality
Both ESTIMATES; the cache-hit dynamics of MoE experts on 64 GB page cache are
the variable — measure with llama.cpp on the M2 Max before drawing conclusions.

## Fleet serving pattern
`llama-server --host 0.0.0.0` on an M-series Mac → OpenAI-compatible API for the
whole LAN (BC-250, iMac, RPi consume). BC-250 remains the always-on box: agent
sessions + VR + servers; inference delegated to the Macs.

## Quantization + serving state (2026-12-20) — canonical doc: `docs/glm-inference-fleet.md`
- Full quant ladder documented with sizes/speeds (F16 620 G → Q8_0 330 G →
  Q6_K 260 G → Q5_K_XL 227 G → Q4_K_XL 194 G → IQ4_XS 170 G → Q3_K_XL 152 G →
  IQ3_XXS 124 G → Q2_K_XL 109 G → IQ2_XXS 96-102 G → IQ1 ~75-98 G).
- `quantize-glm.sh`: menu-driven model+level pipeline (glm / flash /
  flash-abliterated), calculated sizes, time + speed estimates per detected
  hardware, disk-space guards, bash-3.2-safe for the Macs.
- **Abliterated variant exists**: `huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF`
  — layers 15-35 only ablated, experts untouched, unsloth-derived UD ladder
  (UD-IQ2_XXS 102 G … UD-Q6_K_XL 292 G). Archivable with backup-hf-model.sh
  (GGUF repos supported).
- GLM-5.4: NOT released as of 2026-12-20 (5.3/5.3-Flash is the line's top);
  the download→archive→quantize pipeline is model-agnostic and ready.
- GLM-4.5-Air 68 G Q4_K_M was DELETED from local NVMe (out of the 5.3-only
  scope; BF16 archives remain on the NAS).

## Family verification (2026-12-21)
- **No GLM-5.3-Air exists** (HF probes 401-gated/absent; zero catalog entries).
  The whole 5.x flagship line — GLM-5, 5.1, 5.2 — shares ONE architecture
  (GlmMoeDsaForCausalLM, 78 layers, 256 experts, moe_intermediate 2048) at
  ~750 B total. GLM-5.3-Flash (320 B/18 B) IS the family's small model.
- Also spotted: GLM-4.7-Flash exists (between 4.5-Air and 5.3-Flash) — out of
  scope (4.x) but the middle child is real.
- **No quant of full Flash fits a 64 GB Mac resident** (IQ1_M 74 G, MLX 2-bit
  143 G). MLX cannot stream (no mmap) and mlx_lm.server tool support is
  immature → llama.cpp streaming is the Mac's agentic Flash path (PART 1C of
  the fleet doc). The exps=CPU resident idea was RETRACTED: on unified-memory Apple Silicon
  the flag cannot expand capacity (one 64 GB pool — it's a discrete-GPU-PC
  trick). Even UD-IQ1_S (93 G) exceeds the ~53 G weights budget; mmap
  streaming is already capacity-optimal.
