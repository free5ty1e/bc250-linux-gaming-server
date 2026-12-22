# GLM inference on the fleet: serving GLM-5.3-Flash from an M-series Mac (+ BC-250 on-demand fallback)

**Goal:** the highest-quality GLM running locally, served to the whole network —
plus an on-demand fallback on the BC-250 for when the Macs are asleep.

**The hosts:**
- **M2 Max / M1 Max (64 GB unified)** — the only machines where an 18B-active
  MoE is genuinely usable. Serve from here.
- **BC-250 (16 GB + NAS)** — an *on-demand* fallback: systemd socket-activated
  llama-server that stays dormant until a request arrives, then streams
  GLM-5.3-Flash **IQ2_XXS** from the NAS. Honest expectations below.

> All speeds are ESTIMATES until measured. The BC-250 stays the always-on box
> (servers, VR, agent sessions); inference is delegated to the Macs over the LAN.

## New here? The 90-second primer

Everything in this document, decoded for someone who has never touched a
local LLM:

**The model itself**
- **LLM** — a large language model: a giant pile of learned numbers that
  predicts the next word. "GLM-5.3-Flash" is Z.ai's model; we run our own
  copy on our own machines.
- **Parameters / weights** — those numbers, ~one per "knob". Flash has ~320
  **billion** of them (320 B).
- **MoE (mixture of experts)** — instead of using all knobs for every word,
  a router picks a few specialist "expert" blocks per token. Flash is
  320 B total but only **18 B active** — that's why a 320 B model can
  approach the speed of an 18 B one.
- **Precision (BF16 / F16 / FP8)** — how many bytes per number in the
  original download: BF16/F16 = 2 bytes ("full" quality, ~620 GB for Flash),
  FP8 = 1 byte (datacenter format, not our path).

**Quantization (the whole point of the quant ladder)**
- **Quantization** — shrinking those numbers to fewer bits (4, 3, 2…) so the
  model fits on normal hardware. Costs a little accuracy, saves a LOT of
  space. The naming:
  - `Q` = k-quant (classic blockwise rounding); `IQ` = importance-matrix
    i-quant (fancier non-grid encoding — needs an **imatrix** to shine)
  - the number ≈ bits per weight (`Q4` ≈ 4-bit)
  - suffixes: `_S` small, `_M` medium, `_XL` extra-large (extra bits spent on
    attention/shared layers — better quality at similar size)
  - `UD-` on Hugging Face = Unsloth Dynamic (per-layer bit budgeting)
- **GGUF** — the single-file (or few-shard) container format llama.cpp runs.
  What `convert_hf_to_gguf.py` produces and what `llama-server` loads.
- **safetensors / shards** — Hugging Face's weight format (what the BF16 repos
  ship); "62 shards" = 62 numbered pieces of one model.
- **imatrix (importance matrix)** — a small statistics file recorded by
  running the full model over a few MB of representative text; the quantizer
  uses it to protect the weights that matter most. Essential at 2-bit.

**The tooling**
- **llama.cpp** — the engine that runs GGUF models locally: `llama-server`
  (OpenAI-compatible HTTP server), `llama-cli` (one-shot), `llama-quantize`
  (shrinks F16 → any level), `convert_hf_to_gguf.py` (HF → GGUF),
  `llama-imatrix` (records the imatrix).
- **Hugging Face (HF)** — the GitHub of models. `hf download org/repo` pulls
  a repo; the **HF API** gives exact file sizes (this doc's measured numbers).

**Running one**
- **t/s (tokens per second)** — generation speed. Reading speed is 5-20×
  faster; below ~1 t/s feels like slow typing, 10+ feels instant.
- **Context / `-c 16384`** — how much conversation the model can "see" at
  once, in **tokens** (~¾ of a word each). Bigger context = more RAM.
- **Resident vs streaming** — if the quant fits in RAM it runs fully resident
  (fast). If not, llama.cpp **memory-maps** the file and the OS fetches
  pieces on demand (the **page cache** keeps hot experts in RAM) — works,
  but the SSD becomes the speed limit. This is why bigger quants are slower
  even when they "run".
- **Unified memory** — Apple Silicon (M1/M2/M3) shares one memory pool
  between CPU and GPU; a "64 GB Mac" can give most of it to the model.

**The fleet**
- **NAS / FileServer** — the network storage box (`PrimeDataPool`); holds the
  full-quality archives. The **BC-250** is the always-on server beside it.
- **Abliterated / uncensored** — a model with its refusal behavior removed
  (see 2f/2g for exactly what that means).

---

# PART 1 — M2 Max / M1 Max: serve the best-quality GLM

## Choose your quant

| Choice | Size | Est. speed (M2 Max) | Quality | When |
|---|---|---|---|---|
| **A. GLM-5.3-Flash Q4_K_XL** | 192 GB | ~0.7-1.5 t/s | best | highest quality that "runs" |
| B. GLM-5.3-Flash IQ2_XXS | 100 GB | ~2-4 t/s | reduced | faster, chatty use |
| C. GLM-4.5-Air IQ4_XS (reference option) | ~58 GB, fully resident | ~15-30 t/s | older family | snappy daily driver |

(Flash = 320B total / **18B active** MoE: only ~10 GB of weights are read per
token at Q4 — the 64 GB page cache keeps hot experts resident; the SSD supplies
the rest. That is why bigger quants trade speed for quality.)

### The quantization ladder — what every level means

All sizes are for GLM-5.3-Flash (320B total). Everything below F16 is
byte-approximate (params × bits-per-weight ÷ 8, plus embedding/output layers).

| Level | Size | vs F16 quality | M2 Max est. speed* | One-line meaning |
|---|---|---|---|---|
| **BF16 / F16** | ~620 GB | reference | n/a (too big) | full precision — the archival/quantize source |
| **Q8_0** | ~330 GB | virtually lossless | ~0.3-0.5 t/s | 8-bit blocks; indistinguishable in practice |
| **Q6_K** | ~260 GB | near-lossless | ~0.4-0.7 t/s | 6-bit k-quant; safest "can't tell" drop |
| **Q5_K_XL** | ~225 GB | excellent | ~0.5-1.0 t/s | 5-bit XL (extra bits on attention/shared layers) |
| **Q4_K_XL** | ~192 GB | very good | ~0.7-1.5 t/s | 4-bit XL — the quality/speed sweet spot here |
| **IQ4_XS** | ~178 GB | very good | ~1-1.7 t/s | 4-bit i-quant; needs an imatrix for best results |
| **Q3_K_XL** | ~155 GB | noticeable loss | ~1-2 t/s | 3-bit XL; degradation begins |
| **IQ2_XXS** | ~100 GB | heavy loss | ~2-4 t/s | 2-bit i-quant; chatty-use tier — **imatrix strongly recommended** |
| **IQ1_S/M** | ~75-85 GB | severe | ~3-5 t/s | experimental; experts get damaged — not recommended |

\* ESTIMATES — streaming tier; measure before trusting. Higher accuracy = more
bytes read per token = slower. **Answer to "anything above Q4?": Q5_K_XL,
Q6_K, Q8_0, then F16 — each step up is more accurate and proportionally
slower on the streaming tier.**

**Decoding the naming:** `Q` = k-quant (classic block quantization);
`IQ` = importance-matrix i-quant (finer non-grid levels — needs an imatrix
file to reach rated quality, see 2d); `_M/_S/_XL` = medium/small/extra-large
bit mixes within a family (XL spends extra bits on attention + shared
experts); `UD-` prefixes on Hugging Face = Unsloth Dynamic (per-layer bit
allocation — often the best quality-per-GB at a given size).

## Step 1 — Install llama.cpp on the Mac

**Commands:**
```sh
brew install llama.cpp
llama-server --version
```

**Expected:** version string ≥ the release that includes `glm5next` support
(merged upstream 2026-08; MTP support 2026-10 — any current build works).

**Troubleshooting:**
- `llama-server: command not found` → `brew install` failed; rerun and read the
  output. If Homebrew's llama.cpp is too old for GLM-5.3-Flash (model fails to
  load with an unknown-architecture error), build current source instead:
  ```sh
  git clone https://github.com/ggml-org/llama.cpp ~/llama.cpp
  cmake -S ~/llama.cpp -B ~/llama.cpp/build -DGGML_METAL=ON -DLLAMA_CURL=ON
  cmake --build ~/llama.cpp/build --config Release -j
  # binaries land in ~/llama.cpp/build/bin/ — use that path below
  ```
- `brew` is slow/outdated → same source-build fix.

## Step 2 — Get the quant onto the Mac

**Two ways.** Pick one.

### 2a. Download the ready-made quant (fast, external dependency)

**Commands** (resumable — rerun to continue an interrupted download):
```sh
mkdir -p ~/models/glm && cd ~/models/glm
# exact shard list for the quant folder:
curl -sfL "https://huggingface.co/api/models/unsloth/GLM-5.3-Flash-GGUF/tree/main/UD-Q4_K_XL" \
  | python3 -c 'import json,sys;[print(f["path"]) for f in json.load(sys.stdin)]'
# download each shard (repeat with -C - to resume):
curl -fL -C - -o UD-Q4_K_XL-00001-of-000NN.gguf \
  "https://huggingface.co/unsloth/GLM-5.3-Flash-GGUF/resolve/main/UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-000NN.gguf"
# or: brew install huggingface-cli
#     huggingface-cli download unsloth/GLM-5.3-Flash-GGUF --include "UD-Q4_K_XL/*" --local-dir .
```

**Expected:** ~192 GB downloaded in 30-60 min at gigabit; 4-5 shard files.

**Troubleshooting:**
- Slow speeds → HF CDN throttles sometimes; `curl -C -` resumes cleanly.
- Disk space → need ~200 GB free; check `df -h ~`.

### 2b. Self-quantize from YOUR archival copy (fully self-sufficient)

Your NAS already holds the BF16 upstream:
`FileSrvData/Ai/hf-archive/7z/zai-org__GLM-5.3-Flash_*.7z` (7 volumes, 306 GB
compressed → ~620 GB extracted).

**Commands** (macOS Terminal = zsh: paste the WHOLE block; every comment is on
its own line — zsh breaks on inline `#` comments after commands):
```sh
# ── 0. one-time tools (7z is already installed on this Mac) ────────────────
brew install cmake

# ── 1. variables (edit to taste) ──────────────────────────────────────────
NAS="/Volumes/PrimeDataPool"
USB="/Volumes/MacScratch1"
MODEL="GLM-5.3-Flash"
ARCHIVE="$NAS/FileSrvData/Ai/hf-archive/7z/zai-org__${MODEL}_20261210.7z.001"
WORK="$USB/models/glm"
VENV="$HOME/llama.cpp-venv"

# ── 2. space check — the whole pipeline peaks at ~1.25 TB on $USB ────────
# (bf16 extract ~620 GB + F16 output ~620 GB; drops to ~292 GB after step 8)
df -h "$USB"

# ── 3. extract the BF16 upstream (~620 GB, 20-40 min) ────────────────────
mkdir -p "$WORK/bf16"
cd "$WORK/bf16"
7z x -y "$ARCHIVE"

# ── 4. python venv — REQUIRED on macOS: Homebrew python blocks bare pip ───
# (PEP 668 'externally-managed-environment'). Keep the venv in $HOME, NOT on
# the USB: exFAT/FAT drives break venv symlinks.
python3 -m venv "$VENV"
source "$VENV/bin/activate"
pip install -r ~/llama.cpp/requirements.txt

# ── 5. build llama.cpp (llama-quantize is NOT a pip package) ────────────
cmake -S ~/llama.cpp -B ~/llama.cpp/build -DGGML_METAL=ON -DLLAMA_CURL=ON
cmake --build ~/llama.cpp/build --config Release -j

# ── 6. convert BF16 → F16 GGUF (~620 GB out, 1-3 h, disk-bound) ────────
python3 ~/llama.cpp/convert_hf_to_gguf.py \
  "$WORK/bf16/zai-org__${MODEL}" \
  --outfile "$WORK/${MODEL}-F16.gguf" \
  --outtype f16

# ── 7. quantize (each level reads the F16, writes its OWN file) ────────
~/llama.cpp/build/bin/llama-quantize \
  "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-Q4_K_XL.gguf" Q4_K_XL
~/llama.cpp/build/bin/llama-quantize \
  "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-IQ2_XXS.gguf" IQ2_XXS

# ── 8. verify + cleanup ──────────────────────────────────────────────
ls -lh "$WORK"
rm -rf "$WORK/bf16"
deactivate
```

Notes:
- Step 4's venv is one-time: future sessions just `source "$VENV/bin/activate"`
  before step 6.
- If `cmake --build` complains about curl: add `-DLLAMA_CURL=OFF` (only
  llama-server's network layer uses it; quantize does not).
- Or skip ALL of this and let the script do it (it creates the venv, picks
  7z/7zz, checks disk space): `./quantize-glm.sh --model flash --type Q4_K_XL`.

# 6. cleanup (only after both quants load in llama-server):
rm -rf "$WORK/bf16"            # frees ~620 GB
# rm "$WORK/${MODEL}-F16.gguf" # optionally free another ~620 GB (re-derivable
#                              # from the NAS archive; keep if you plan more levels)
```

**Expected:**
- 7z extraction: **~620 GB on disk** (the 306 GB archive is compressed),
  20-60 min at gigabit.
- `convert_hf_to_gguf.py`: reads 62 shards, writes one ~620 GB F16 GGUF —
  **1-3 h** (disk-bound), needs ~620 GB free for the output.
- `llama-quantize` F16 → Q4_K_XL: **30-90 min**; → IQ2_XXS similar.
- IQ2_XXS without an imatrix still works but loses noticeably more quality —
  see 2d for the one-time imatrix pass if you care about the chatty tier.

**Troubleshooting:**
- `Killed: 9` during conversion → macOS memory pressure; close apps, or run the
  conversion in chunks (convert_hf_to_gguf streams, but keep ~100 GB free).
- convert script errors on the architecture → your llama.cpp is old; pull latest
  (`git pull`, glm5next support merged 2026-08).
- Disk pressure → the staged order above exists precisely for this; quantize
  IQ2_XXS *before* deleting anything.
- **Shortcut:** skip steps 2-5 and just download 2a — the self-quantize path is
  for independence from Hugging Face (the whole point of the preservation copy).

### 2c. Copy from the BC-250/NAS (what you already preserved)

```sh
# on the Mac — mount the NAS and copy the Flash BF16 GGUF is NOT needed (none
# preserved); instead copy the extracted BF16 upstream is the 2b path above.
# (The NAS files/ staging holds the BF16 upstream; 7z/ holds the archives.)
```

### 2d. Quantize ANY level (the ladder, parameterized)

One convert (2b step 3) feeds every level — each level is a single
`llama-quantize` call from the same F16 file:

```sh
WORK="$USB/models/glm"; MODEL="GLM-5.3-Flash"   # same variables as 2b
for TYPE in Q8_0 Q6_K Q5_K_XL Q4_K_XL IQ4_XS Q3_K_XL IQ2_XXS; do
  ~/llama.cpp/build/bin/llama-quantize \
    "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-${TYPE}.gguf" "$TYPE"
done
```

Notes:
- Each output ≈ the ladder sizes above; check `df -h "$USB"` between runs.
- **IQ4_XS and IQ2_XXS reach their rated quality only with an imatrix**
  (a small calibration file of activation statistics):
  ```sh
  # one-time, ~1-3 h on the Mac (it streams the F16 model like serving does).
  # calibration text: a few MB of representative prose/code (wiki dump, docs,
  # chat logs). Then:
  ~/llama.cpp/build/bin/llama-imatrix \
    -m "$WORK/${MODEL}-F16.gguf" -f "$WORK/calib.txt" -o "$WORK/imatrix-${MODEL}.gguf"
  # quantize with it:
  ~/llama.cpp/build/bin/llama-quantize --imatrix "$WORK/imatrix-${MODEL}.gguf" \
    "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-IQ2_XXS.gguf" IQ2_XXS
  ```
- Q4_K_XL and Q8_0/Q6_K/Q5_K_XL don't need an imatrix.

### 2e. When the NEXT GLM drops (5.4 and beyond): archive + quantize workflow

As of 2026-12-20 the zai-org GLM line tops out at **5.3 / 5.3-Flash** (no 5.4
yet). The pipeline is model-agnostic — when 5.4 (or 5.4-Flash) lands, the same
three stages apply:

```sh
# 1. DOWNLOAD the full-quality upstream from HF (the BF16 repo — zai-org ships
#    <model>-BF16 repos alongside the FP8 ones; grab the BF16):
pip3 install -U "huggingface_hub[cli]"
hf download zai-org/GLM-5.4-BF16 --local-dir "$WORK/zai-org__GLM-5.4"
#    (5.3 worked example: zai-org/GLM-5.3-Flash-BF16 — already archived on the NAS)

# 2. ARCHIVE it to the NAS with the preservation script (on the BC-250):
#    ./backup-hf-model.sh <hf-repo-id>   # 7z volumes → FileSrvData/Ai/hf-archive/{files,7z}/
#    (idempotent, .tmp-rename safe, outage-tolerant — see docs/disaster-recovery.md)

# 3. QUANTIZE: the 2b pipeline verbatim — just update MODEL= and the ARCHIVE=
#    name for the new family. The ladder sizes shift with the new model's
#    param count: recompute as params × bpw ÷ 8.
```

That's the whole preservation story: upstream BF16 → NAS archive → F16 GGUF →
any ladder level, forever, no HF dependency.

### 2f. Uncensored variants ("abliteration")

Three approaches, easiest first:

**(a) Download pre-abliterated community quants — recommended.** huihui-ai
(the canonical abliteration org) already published dynamic quants of both
models; download exactly like 2a and serve identically (Step 3) — see 2g for
the deep dive on the Flash variant and the one-command script path:
- `huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF` — full UD ladder:
  UD-IQ1_M, UD-IQ1_S, **UD-IQ2_XXS (~102 GB)**, UD-IQ3_XXS, … up through Q4+
- `huihui-ai/Huihui-GLM-5.3-abliterated-GGUF` — the 5.3 full model
- also: `mrfakename/GLM-5.3-Flash-abliterated`

```sh
# worked example (M3 Pro tier — see PART 1B):
mkdir -p ~/models/glm && cd ~/models/glm
hf download huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF \
  --include "UD-IQ2_XXS/*" --local-dir .
```

**(b) DIY abliteration — how it works.** Fine-tune-free "de-refusal":
1. Run the model on matched prompt pairs (harmful vs harmless, same shape)
   and record per-layer mean activations; the mean difference isolates a
   **refusal direction** in activation space.
2. Ablate it: during a short calibration pass, project that direction out of
   every downstream weight/activation (`w ← w − (d·w/|d|²)d`). Refusals stop
   triggering; general capability mostly survives (a few % quality loss is
   normal, verify with a small eval set).
3. Tooling: transformers-based scripts (e.g. `Sumandora/remove-refusals-with-transformers`)
   do this on HF weights. **You must then re-convert to GGUF** (2b step 3) and
   quantize — there is no reliable GGUF-level edit.
4. **Hardware reality:** GLM-5.3-Flash BF16 is ~620 GB — the ablation pass
   streams the whole model repeatedly; impractical on 64-128 GB Macs. DIY is
   feasible for GLM-4.5-Air-scale models (~120 GB BF16). For Flash, use the
   community weights from (a) — they already did the surgery.

**(c) The soft path — no weights touched.** llama-server takes a system
prompt; a strong persona/`--system-prompt-file` changes refusal behavior
substantially (model-dependent, reversible, zero risk). Try this first before
any weight surgery.

> Use on your own hardware for lawful purposes; you own the outcomes.

### 2g. The huihui-ai abliterated GLM-5.3-Flash — deep dive

**What it is.** `huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF` — an
uncensored build of GLM-5.3-Flash made with the
[`remove-refusals-with-transformers`](https://github.com/Sumandora/remove-refusals-with-transformers)
abliteration technique (the same one explained in 2f-b). Per huihui's model
card:

- **Only layers 15–35 (0-based) were ablated** — every other layer and **all
  expert modules are untouched**. That is the MoE-aware, conservative version
  of the surgery: the refusal circuit lives in those mid layers; the 320 B of
  expert knowledge is left alone, which is why capability survives so well.
- The GGUFs are built from `unsloth/GLM-5.3-Flash-GGUF` (so the quantization
  is Unsloth's dynamic ladder — top-tier quality-per-bit).
- MIT-licensed; the repo also ships `mmproj-model-bf16.gguf` (the vision
  projector — Flash is multimodal; load it with `--mmproj` for image input).
- Requires a recent llama.cpp with `glm5next` support (our Step 1 source
  build satisfies this; the model card's "use the unsloth PR" note predates
  the 2026-08 mainline merge).

**What changes in practice:** refusal-style denials on sensitive prompts
mostly disappear; general capability is close to the base model (a small
degradation is normal — sanity-check a few workloads you care about); the
tone can be noticeably more compliant. Huihui's own warnings apply: expect
sensitive/controversial output, review what it produces, and treat it as a
research/controlled-use artifact. Lawful use on your own hardware only.

**Measured ladder (from the HF API, 2026-12-20):**

| Level | Size | vs our DIY estimate |
|---|---|---|
| UD-IQ1_M | 97.6 GB | — |
| UD-IQ1_S | 93.1 GB | — |
| UD-IQ2_XXS | 101.8 GB | ≈ our 96-100 GB ✓ |
| UD-Q2_K_XL | 108.7 GB | ≈ our 108.8 ✓ |
| UD-IQ3_XXS | 120.4 GB | ≈ our 124 ✓ |
| UD-Q3_K_XL | 147.5 GB | ≈ our 152 ✓ |
| UD-IQ4_XS | 156.8 GB | ≈ our 170 ✓ |
| UD-Q4_K_XL | 199.7 GB | ≈ our 194 ✓ |
| UD-Q5_K_XL | 240.3 GB | ≈ our 227 ✓ |
| UD-Q6_K_XL | 291.8 GB | ≈ our 262+ ✓ |

**Install + use (one command with the new script):**
```sh
./quantize-glm.sh --model flash-abliterated --level UD-IQ2_XXS
# or interactively: ./quantize-glm.sh   → pick 3, pick a level
# then serve exactly as PART 1 / PART 1B (point -m at the …-00001-of-…gguf shard)
```
Manual equivalent:
```sh
hf download huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF \
  --include "UD-IQ2_XXS/*" --local-dir ~/models/glm/abliterated
llama-server -m ~/models/glm/abliterated/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00001-of-00004.gguf \
  --host 127.0.0.1 --port 8080 -c 8192 --jinja
# LAN-visible variant: --host 0.0.0.0  (optionally + --api-key <your-own-string> — see 2j)
```

**Archive it (on the BC-250, to the NAS):**
```sh
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF
# GGUF repos are supported (see the script header); --stage-dir moves the
# download intermediate to a USB disk; --vol 50 is the default volume size
# SLIM VARIANT — archive one level only (~102 GB instead of 1.56 TB):
#   ./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF \
#     --include '^UD-IQ2_XXS/'
```

#### The full abliterated/uncensored catalog (verified on HF, 2026-12-21)

Every currently-known GLM-5.3-family uncensored variant, with measured sizes.
All are archivable with `backup-hf-model.sh <repo>` (GGUF and safetensors
repos alike). Serving speed per level = the base model's ladder table (2f)
— abliteration costs a few % quality, ~zero speed.

| Repo | Base | Format | Total | Levels inside | For us |
|---|---|---|---|---|---|
| `huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF` | Flash | GGUF (UD ladder) | 1.56 TB | IQ1_M→Q6_K_XL, 10 levels (table above) | **ready-to-serve**, best per-bit |
| `mrfakename/GLM-5.3-Flash-abliterated` | Flash | **safetensors BF16** (62 shards) | ~330 GB | full F16 weights + `abliteration-edit.npz` | **DIY re-quant ANY level** (2b→2d) |
| `orcarouter/GLM-5.3-Flash-Uncensored-GGUF` | Flash | GGUF | 1.07 TB | Q2_K 117 G, Q3_K_M 153 G, Q4_K_M 193 G, Q6_K 263 G, Q8_0 341 G | standard-ladder alternative |
| `alesha-pro/GLM-5.3-Flash-abliterated-Maya-M-GGUF` | Flash | GGUF | 117 GB | single Maya-M dynamic (~116 G) | smallest practical one-file tier |
| `huihui-ai/Huihui-GLM-5.3-abliterated-GGUF` | **5.3 full (~700 B)** | GGUF | 325 GB | UD-IQ1_S 217 G, patch-unsloth-Q2 109 G | flagship, uncensored, tiny levels |
| `audnai/penclaw-GLM-5.3-abliterated` | **5.3 full** | safetensors (3 ablation iterations) | 3.77 TB | iter4/iter11/iter12, ~756 G each | 5.3 DIY source weights |
| `orcarouter/GLM-5.3-Flash-Uncensored-FP8` | Flash | FP8 | 328 GB | single | ✗ vLLM only — not llama.cpp |
| `dealignai/GLM-5.3-UNCENSORED-FP8` | 5.3 full | FP8 | 756 GB | single | ✗ vLLM only |
| `MoonMath-ai/GLM-5.3-Uncensored-NVFP4` | 5.3 full | NVFP4 | 464 GB | single | ✗ NVIDIA stack only |
| `dealignai/GLM-5.3-UNCENSORED-NVFP4` | 5.3 full | NVFP4 | 465 GB | single | ✗ NVIDIA stack only |

**Archival commands — ONE PER VARIANT (run on the BC-250; NAS has 16 T free).**
By default `backup-hf-model.sh` downloads a WHOLE repo — use `--include` to
slim a multi-level repo to one quant:

```sh
# ═══ FULL-QUALITY SOURCES — the ones you derive everything else from ═══
# Flash abliterated, safetensors (~330 GB, 62 shards + the abliteration
# edit artifacts). THE DIY source for Flash: convert (2b) then quantize ANY
# level (2d) forever:
./backup-hf-model.sh mrfakename/GLM-5.3-Flash-abliterated
#   NOTE: these are FP8 (e4m3 dynamic) safetensors — zai-org's standard release
#   format, which is what mrfakename abliterated (no public BF16 abliterated
#   Flash exists). convert_hf_to_gguf.py upcasts FP8 → F16 (≈620 GB out);
#   derived quants inherit FP8-precision lineage — near-lossless in practice.

# 5.3-full abliterated, BF16 safetensors (3 ablation iterations, ~756 GB each).
# Slim option: archive ONE iteration (~756 GB) with --include, e.g.:
#   ./backup-hf-model.sh audnai/penclaw-GLM-5.3-abliterated --include '^iter12/'
# or all three (~3.77 TB):
./backup-hf-model.sh audnai/penclaw-GLM-5.3-abliterated

# ═══ READY-MADE QUANTS — serve as-is, no conversion ═══
# huihui Flash, full UD ladder, ALL 10 levels (~1.56 TB):
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF
# …or ONE level only (e.g. the M3 Pro tier, ~102 GB):
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF --include '^UD-IQ2_XXS/'
# …or several: --include '^(UD-IQ2_XXS|UD-Q4_K_XL)/'

# orcarouter Flash, standard ladder (~1.07 TB: Q2_K 117, Q3_K_M 153, Q4_K_M 193,
# Q6_K 263, Q8_0 341):
./backup-hf-model.sh orcarouter/GLM-5.3-Flash-Uncensored-GGUF

# alesha-pro Flash, single Maya-M dynamic file (~117 GB):
./backup-hf-model.sh alesha-pro/GLM-5.3-Flash-abliterated-Maya-M-GGUF

# huihui 5.3-FULL (the ~700 B flagship, uncensored; IQ1_S 217 G + Q2-patch 109 G):
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-abliterated-GGUF

# ═══ vLLM/DATACENTER FORMATS — not llama.cpp; archive only if a GPU host appears ═══
./backup-hf-model.sh orcarouter/GLM-5.3-Flash-Uncensored-FP8                     # 328 GB
./backup-hf-model.sh dealignai/GLM-5.3-UNCENSORED-FP8                            # 756 GB (5.3 full)
./backup-hf-model.sh MoonMath-ai/GLM-5.3-Uncensored-NVFP4                        # 464 GB (5.3 full)
./backup-hf-model.sh dealignai/GLM-5.3-UNCENSORED-NVFP4                          # 465 GB (5.3 full)
```

**Recommendation for this fleet:** archive `mrfakename/GLM-5.3-Flash-abliterated`
(~330 GB — the DIY source: convert once with 2b, then quantize ANY level with
2d, forever) **plus** the huihui `UD-IQ2_XXS` slim slice (102 GB — instant
ready-to-serve tier for the M3 Pro). Skip the FP8/NVFP4 repos unless a vLLM
datacenter host appears. NOTE: a cancelled `backup-hf-model.sh` run leaves
partial files in `hf-archive/files/<repo-slug>/` — rerun the same command to
resume, or delete that staging dir to reclaim the space.

#### The curated archive kit (every USEFUL variant, one command each)

```sh
# ═══ tier 1 — DIY sources (full quality; derive any quant yourself) ═════
./backup-hf-model.sh mrfakename/GLM-5.3-Flash-abliterated                 # ~330 GB — Flash DIY source (FP8→F16 convert)
./backup-hf-model.sh audnai/penclaw-GLM-5.3-abliterated --include '^iter12/'   # ~756 GB — 5.3-full DIY source (one iteration)

# ═══ tier 2 — ready-made Flash GGUF ladders (extract → serve) ════════
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF --include '^UD-IQ2_XXS/'   # ~102 GB — M3 Pro tier
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF      # ~1.56 TB — full 10-level ladder
./backup-hf-model.sh orcarouter/GLM-5.3-Flash-Uncensored-GGUF              # ~1.07 TB — standard ladder Q2_K→Q8_0
./backup-hf-model.sh alesha-pro/GLM-5.3-Flash-abliterated-Maya-M-GGUF      # ~117 GB — single-file tier
./backup-hf-model.sh mrfakename/GLM-5.3-Flash-abliterated-GGUF             # ~652 GB — Q8_0 341 + UD-Q4_K_XL 200 + UD-Q2_K_XL 109

# ═══ tier 3 — the flagship 5.3-full, uncensored ═══════════════════════
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-abliterated-GGUF             # ~325 GB — IQ1_S 217 + Q2-patch 109

# ═══ skipped (not llama.cpp — FP8/NVFP4 need vLLM/TensorRT hosts) ═════
# orcarouter/…-FP8, dealignai/…-FP8, MoonMath-ai/…-NVFP4, dealignai/…-NVFP4,
# dealignai/GLM-5.3-Flash-ABLITERATED-NVFP4 — see the catalog table above
```

Kit sizes: **minimal** (tier 1 + huihui slim) ≈ 1.2 TB; **complete** (everything
above) ≈ 5.2 TB. NAS has 16 T — no pressure. Serving speeds per level are the
base model's (abliteration ≈ zero speed cost).

**Quantize it further?** No — it's already a full quant ladder; re-quantizing
a quantized GGUF is pointless. If you want YOUR OWN abliteration levels: do
the DIY ablation on the BF16 upstream (2f-b), convert (2b), quantize (2d).
huihui publishes GGUF only, so the DIY path starts from `zai-org/GLM-5.3-Flash-BF16`.

### 2h. The one-script pipeline (quantize-glm.sh)

Everything above, menu-driven — picks the model (glm / flash /
flash-abliterated), shows the ladder with calculated sizes, processing times,
and serving-speed estimates for the detected hardware, checks disk space
before each heavy step, builds llama.cpp if needed, and offers cleanup:

```sh
./quantize-glm.sh                                  # interactive
./quantize-glm.sh --check                          # environment + ladder summary
./quantize-glm.sh --model flash --type Q4_K_XL --yes
./quantize-glm.sh --model flash --type IQ2_XXS --imatrix --yes
./quantize-glm.sh --model flash-abliterated --level UD-Q4_K_XL
# flags: --work DIR  --nas DIR  --list  --help
```

Works on the Macs (bash 3.2-safe — no Homebrew bash needed) and on the
BC-250. Sizes are calculated from the model's parameter count; processing
times from the measured 40-90 MB/s (k-quant) / 25-60 MB/s (i-quant)
throughput anchors; serving speeds from the ladder table per chip.

### 2i. Install (serve) a variant straight from the archives

The NAS archives are self-sufficient: extract on any machine, run. Two paths:

**A. Ready-made GGUF quant archives → serve (no python, no build):**
```sh
# find the archive's exact name (they carry a date stamp):
ls /Volumes/PrimeDataPool/FileSrvData/Ai/hf-archive/7z/ | grep -i huihui

WORK="$HOME/models/glm"          # local disk — NOT the NAS, NOT exFAT USB
mkdir -p "$WORK/abliterated" && cd "$WORK/abliterated"
7z x -y "/Volumes/PrimeDataPool/FileSrvData/Ai/hf-archive/7z/huihui-ai__Huihui-GLM-5.3-Flash-abliterated-GGUF_<DATE>.7z.001"

# locate the first shard (robust against staging-layout differences):
find . -name "*-00001-of-*.gguf"

llama-server \
  -m "$(find . -name '*-00001-of-*.gguf' | head -1)" \
  --host 0.0.0.0 --port 8080 -c 8192 --jinja --api-key "<key>"
```
llama.cpp finds the remaining shards automatically. Same flow works for the
orcarouter / alesha-pro / huihui-5.3 archives.

**B. DIY-source (safetensors) archives → convert → quantize → serve:**
```sh
WORK="$USB/models/glm"
mkdir -p "$WORK/bf16/mrfakename" && cd "$WORK/bf16/mrfakename"
7z x -y "/Volumes/PrimeDataPool/FileSrvData/Ai/hf-archive/7z/mrfakename__GLM-5.3-Flash-abliterated_<DATE>.7z.001"

source "$HOME/llama.cpp-venv/bin/activate"   # venv from 2b (one-time creation there)
python3 ~/llama.cpp/convert_hf_to_gguf.py \
  "$WORK/bf16/mrfakename" \
  --outfile "$WORK/GLM-5.3-Flash-abliterated-F16.gguf" --outtype f16

~/llama.cpp/build/bin/llama-quantize \
  "$WORK/GLM-5.3-Flash-abliterated-F16.gguf" \
  "$WORK/GLM-5.3-Flash-abliterated-IQ2_XXS.gguf" IQ2_XXS
# …then serve as in PART 1 / PART 1B / path A above
```
Note: mrfakename's upstream is FP8 — the converter upcasts to F16 (≈620 GB
out). On the BC-250 the same flow works with `/mnt/primedatapool` (the
1 TB-SSD tier in PART 2 serves IQ2_XXS from local NVMe).

### 2j. Install from the internet (no archive) + the two-agent test

Every variant can skip the NAS entirely: download straight from HF onto the
Mac, serve, and test from a local AND a network agent.

**Install the HF CLI (once, in the 2b venv):**
```sh
source "$HOME/llama.cpp-venv/bin/activate"
pip install -U "huggingface_hub[cli]"
```

**Per-variant install (internet → Mac):**

| Variant | Install command (from `~/models/glm`) | Size | M3 Pro est. |
|---|---|---|---|
| huihui UD-IQ2_XXS | `hf download huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF --include "UD-IQ2_XXS/*" --local-dir huihui` | 102 GB | 1.5-4 t/s |
| huihui full ladder | same, no `--include` | 1.56 TB | per level |
| orcarouter Q4_K_M | `hf download orcarouter/GLM-5.3-Flash-Uncensored-GGUF --include "Q4_K_M/*" --local-dir orcarouter` | 193 GB | ~0.4-0.9 t/s |
| alesha-pro Maya-M | `hf download alesha-pro/GLM-5.3-Flash-abliterated-Maya-M-GGUF --local-dir maya-m` | 117 GB | ~1.5-4 t/s |
| mrfakename UD-Q4_K_XL | `hf download mrfakename/GLM-5.3-Flash-abliterated-GGUF --include "UD-Q4_K_XL/*" --local-dir mrfakename-gguf` | 200 GB | ~0.4-0.9 t/s |
| mrfakename DIY source | `hf download mrfakename/GLM-5.3-Flash-abliterated --local-dir mrfakename-src` | 330 GB | convert first (2b) |
| huihui 5.3-full Q2 | `hf download huihui-ai/Huihui-GLM-5.3-abliterated-GGUF --include "patch-unsloth-Q2/*" --local-dir glm53-abl` | 109 GB | flagship, slow streaming |

**Serve (universal — keyless by default; add `--alias` so agents get a clean id):**
```sh
llama-server \
  -m ~/models/glm/huihui/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00001-of-00004.gguf \
  --alias glm-5.3-flash-abliterated \
  --host 0.0.0.0 --port 8080 -c 8192 --jinja
```
(Adjust `-m` per the table; `--alias` to match. macOS will prompt to allow
incoming connections — accept.)

> **About `--api-key` — optional, and YOURS.** llama-server needs NO key:
> without `--api-key` it serves everything, unauthenticated, forever. When an
> example shows a key, it is a string YOU invented, checked only by YOUR
> server — it never leaves your machine and gates nothing external. It exists
> solely because `--host 0.0.0.0` makes the server reachable from the LAN
> (and any VPN networks the Mac joins). Three postures:
>
> | Posture | Flag | Who can use it |
> |---|---|---|
> | **fully local** | `--host 127.0.0.1` (no key) | only processes on the Mac |
> | **LAN open** | `--host 0.0.0.0` (no key) | anything on the home LAN / VPN networks |
> | **LAN gated** | `--host 0.0.0.0 --api-key <your-own-string>` | LAN clients that present YOUR key |
>
> For a keyless server, agents' `apiKey` field is just a dummy (any string —
> the server ignores it). Nothing here ever contacts a vendor: the model, the
> server, and the lock are all yours.

### 2k. Worked end-to-end example — one model, two Pi agents

Scenario: huihui UD-IQ2_XXS on the M3 Pro Mac (installed per 2j), served
keyless on the LAN, used from Pi on the Mac itself AND from Pi on the BC-250.

**1. Serve (on the Mac):**
```sh
llama-server \
  -m ~/models/glm/huihui/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00001-of-00004.gguf \
  --alias glm-5.3-flash-abliterated \
  --host 0.0.0.0 --port 8080 -c 8192 --jinja
```

**2. Find the Mac's LAN IP (the network agent needs it):**
```sh
ipconfig getifaddr en0
# example result: 192.168.100.50 — use YOUR result below
```

**3. Local Pi agent (on the Mac) — create ~/.pi/agent/models.json:**
```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "glm-local": {
      "baseUrl": "http://localhost:8080/v1",
      "api": "openai-completions",
      "apiKey": "dummy",
      "models": [ { "id": "glm-5.3-flash-abliterated" } ]
    }
  }
}
```
(`apiKey` is a dummy unless you set `--api-key` on the server — then it must
match.) Launch and use:
```sh
pi --model glm-local/glm-5.3-flash-abliterated
# prompt: "What are you, in one sentence, then list three things you're good at."
# PASS: a coherent reply streams in; the llama-server terminal ticks per request.
```

**4. Network Pi agent (on the BC-250) — same file, one field different.**
~/.pi/agent/models.json on the BC-250:
```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "glm-mac": {
      "baseUrl": "http://192.168.100.50:8080/v1",
      "api": "openai-completions",
      "apiKey": "dummy",
      "models": [ { "id": "glm-5.3-flash-abliterated" } ]
    }
  }
}
```
Launch and use:
```sh
pi --model glm-mac/glm-5.3-flash-abliterated
# same prompt — PASS = same behavior over the LAN.
```

**5. Watch both land on the server:** the llama-server terminal prints every
`/v1/chat/completions` as it arrives (local + network). From the BC-250,
`curl http://192.168.100.50:8080/v1/models` lists the alias too.

Notes: both agents work simultaneously (llama-server handles concurrent
requests). Swap `-m`/`--alias` per variant (2j table) — the agents' config
stays identical except the alias id. Radmin-VPN bonus: if the Mac joins the
VPN network, remote agents reach it at `http://<radmin-ip>:8080` the same way.

**The two-agent test procedure (run it once per variant):**

```sh
# ── T1. server alive (on the Mac) ────────────────────────────────────────
curl -s http://localhost:8080/health
# expect: {"status":"ok"}

# ── T2. local chat, non-streaming + timing ──────────────────────────────
time curl -s http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" -H "Authorization: Bearer <key>" \
  -d '{"model":"glm-5.3-flash-abliterated","messages":[{"role":"user","content":"Two sentences about the moon."}]}'
# expect: JSON with a completion; the server log prints eval-time/t/s —
# compare against the ladder estimate for the level you chose

# ── T3. local streaming (what agents actually use) ──────────────────────
curl -sN http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" -H "Authorization: Bearer <key>" \
  -d '{"model":"glm-5.3-flash-abliterated","stream":true,"messages":[{"role":"user","content":"Count to five."}]}'
# expect: a burst of `data: {…}` chunks ending with `data: [DONE]`

# ── T4. network client (from the BC-250 or any LAN machine) ─────────────
curl -s http://<mac-ip>:8080/v1/models -H "Authorization: Bearer <key>"
curl -s http://<mac-ip>:8080/v1/chat/completions \
  -H "Content-Type: application/json" -H "Authorization: Bearer <key>" \
  -d '{"model":"glm-5.3-flash-abliterated","messages":[{"role":"user","content":"Say hi from the network."}]}'

# ── T5a. LOCAL AGENT (Pi on the same Mac) ─────────────────────────────
# ~/.pi/agent/models.json — create or merge:
# {
#   "$schema": "https://pi.dev/schemas/models.schema.json",
#   "providers": {
#     "glm-local": {
#       "baseUrl": "http://localhost:8080/v1",
#       "api": "openai-completions",
#       "apiKey": "dummy — must match the server only if you set --api-key",
#       "models": [ { "id": "glm-5.3-flash-abliterated" } ]
#     }
#   }
# }
# then:
pi --model glm-local/glm-5.3-flash-abliterated
# prompt it: 'What are you, in one sentence, then list three uses for yourself.'
# PASS = coherent reply + tokens streaming (watch llama-server's log tick)

# ── T5b. NETWORK AGENT (Pi on another machine — e.g. the BC-250) ────────
# same models.json, but baseUrl points at the Mac:
#   "baseUrl": "http://<mac-ip>:8080/v1"
# then: pi --model glm-local/glm-5.3-flash-abliterated — same prompt.
# PASS = same as T5a over the LAN. Non-Pi agents: any OpenAI-compatible
# client with OPENAI_BASE_URL=http://<mac-ip>:8080/v1 + OPENAI_API_KEY=<key>.
```

**Pass criteria (record per variant in a test log):** T1-T4 return clean
JSON; T5a/T5b complete a multi-sentence reply without truncation; measured
t/s within ~2× of the ladder estimate (outside that → the model is on the
wrong disk, or macOS paged it out — check Activity Manager's memory table).

## Step 3 — Launch the server (LAN-visible)
**Commands:**
```sh
llama-server \
  -m ~/models/glm/Flash-Q4_K_XL.gguf \
  --host 0.0.0.0 --port 8080 \
  -c 16384 \
  --jinja
```
(`--api-key` is optional — see the 2j box for the three postures; add
`-ctk q8_0 -ctv q8_0 -fa on` per PART 1C to free KV memory.)

**Expected:**
- Startup prints the model metadata (320B params, glm5next arch), then
  `main: server is listening on http://0.0.0.0:8080`.
- First request: **multi-minute** warmup while macOS pages ~10 GB of experts
  from the SSD into the page cache; subsequent tokens ~0.7-1.5 t/s (EST).
- Memory: resident llama-server ≈ 1-2 GB + page cache (macOS manages it).

**Troubleshooting:**
- `error loading model: unknown architecture` → llama.cpp too old (Step 1b).
- Chat responses look malformed → missing `--jinja` (GLM-5.3 uses a jinja chat
  template with reasoning blocks).
- Very slow EVERYTHING → check `sudo fs_usage | grep -i gguf` style activity is
  on the SSD not the NAS; model must live on local storage.
- macOS firewall prompts → allow incoming for llama-server (or use port 8080
  already permitted).
- Want it gone from memory → `pkill llama-server` (mmap means idle cost is just
  the binary + page cache, which the system evicts under pressure).

## Step 4 — Verify from another machine (e.g. the BC-250)

**Commands:**
```sh
curl -s http://<mac-ip>:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <key>" \
  -d '{"messages":[{"role":"user","content":"Say hello in one sentence."}]}'
```

**Expected:** a JSON completion, streaming-capable (`"stream": true` works).
First token may take minutes on a cold cache.

**Troubleshooting:** connection refused → llama-server not running or macOS
firewall; 401 → api-key mismatch; empty reply → template issue (add `--jinja`).

## Step 5 — Keep it running (launchd, optional)

**Commands:**
```sh
cat > ~/Library/LaunchAgents/com.glm.llamaserver.plist << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.glm.llamaserver</string>
  <key>ProgramArguments</key><array>
    <string>/opt/homebrew/bin/llama-server</string>
    <string>-m</string><string>YOUR_HOME/models/glm/Flash-Q4_K_XL.gguf</string>
    <string>--host</string><string>0.0.0.0</string>
    <string>--port</string><string>8080</string>
    <string>-c</string><string>16384</string>
    <string>--jinja</string>
    <string>--api-key</string><string>YOUR_KEY <!-- optional: omit both lines for a keyless server --></string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict></plist>
PLIST
launchctl load ~/Library/LaunchAgents/com.glm.llamaserver.plist
```

**Expected:** server starts at login, restarts on crash. Stop:
`launchctl unload ~/Library/LaunchAgents/com.glm.llamaserver.plist`.

**Troubleshooting:** path errors → edit the plist paths (YOUR_HOME/YOUR_KEY);
`brew` vs source binary paths differ (`/opt/homebrew/bin/` vs
`~/llama.cpp/build/bin/`).

---

# PART 1B — M3 Pro (48 GB): the IQ2_XXS streaming tier

**Can a 48 GB M3 Pro run GLM-5.3-Flash IQ2_XXS (~100 GB)?** Yes — via the same
SSD-streaming trick as PART 1. The model never fits in RAM; the active 18B
experts read ~5 GB/token at ~2.2 bpw, macOS pages hot experts, the SSD feeds
the rest.

**Honest expectations:** cold cache ~1-2 t/s, warm ~2-4 t/s (EST) — somewhat
below the M2 Max tier (less RAM = less expert cache). Fine for chatty use,
not for batch work.

**Install:** identical to PART 1 Step 1 (`brew install llama.cpp`, or the
source build for the newest arch support).

**Run:**
```sh
# the model MUST be on local storage (internal SSD or a fast USB SSD ≥1 GB/s
# — streaming from a network mount collapses to unusable):
llama-server \
  -m /Volumes/MacScratch1/models/glm/GLM-5.3-Flash-IQ2_XXS.gguf \
  --host 0.0.0.0 --port 8080 \
  -c 8192 \
  --jinja
```
(`-c 8192` context keeps RAM headroom on 48 GB; raise if it fits.
`--api-key` optional — see the 2j box; add `-ctk q8_0 -ctv q8_0 -fa on` per
PART 1C to free more.)

**Expected:** same startup shape as PART 1 — multi-minute cold warmup, then
the streaming tier speed above. Verify from another machine exactly as in
PART 1 Step 4.

**The better daily driver on 48 GB:** a model that fits ENTIRELY in RAM beats
any streaming tier. GLM-4.5-Air at IQ3_XXS/IQ2_XXS (~35-45 GB) is fully
resident → ~10-20 t/s. Keep Flash-IQ2_XXS for the "same model on every
machine" consistency; use resident Air for interactive work.

**Abliterated variant:** identical — point `-m` at the huihui-ai
`UD-IQ2_XXS` download from 2f(a).

# PART 1C — Optimizing for the M2 Max (64 GB): the honest math

**The resident-operation budget.** macOS + system want ~8-12 GB of the 64 GB
unified pool; Metal's wired limit defaults to ~75%. A model must fit in
roughly 45-52 GB to be fully resident. Now the ladder's reality for
GLM-5.3-Flash: the SMALLEST existing quant is IQ1_M at **74 GB**. Every MLX
variant is bigger still (orcarouter's 2-bit = **143 GB**). **No quant of the
full Flash can ever be resident on a 64 GB Mac** — and no smaller sibling
distraction exists (verified 2026-12-21: no GLM-5.3-Air on HF; the whole
5.x flagship line — 5, 5.1, 5.2 — is the same ~750 B architecture. Flash IS
the small one).

**Why not MLX? Three reasons, measured not vibes:**
1. **MLX cannot stream.** llama.cpp memory-maps weights and fetches pages on
   demand — mmap IS the streaming technology. MLX materializes the entire
   model in unified memory; a 143 GB model on a 64 GB Mac = swap thrash,
   which is *worse* than llama.cpp streaming, not better.
2. **Tools.** Agentic workflows need OpenAI tool-calls: llama-server +
   `--jinja` implements them properly; `mlx_lm.server` is chat-first with
   immature tool support.
3. MLX's real advantage (native unified-memory compute) only materializes
   when the model fits — for a 5.x model that means waiting for a future
   Air-class release, at which point the 2e pipeline converts it.

## The tuned Flash-streaming setup (M2 Max)

What you had vs what each knob does — this is the least-bad resident-free
setup, and the flags matter more than the quant here:

```sh
llama-server \
  -m ~/models/glm/GLM-5.3-Flash-abliterated-UD-Q2_K_XL.gguf \
  --alias glm-5.3-flash-abliterated \
  -c 8192 \
  -ctk q8_0 -ctv q8_0 \
  -fa on \
  -t 8 \
  -ub 512 -b 2048 \
  --host 0.0.0.0 --port 8080 --jinja
```

| Flag | Effect | Trade-off |
|---|---|---|
| `-c 8192` (was 16384) | halves the KV cache (GBs on a 320 B model) | shorter conversations/docs per request |
| `-ctk q8_0 -ctv q8_0` | 8-bit KV cache quantization | ~50% KV memory again; negligible quality cost |
| `-fa on` | flash attention | less KV memory, faster prompt processing |
| `-t 8` | threads to the M2 Max's 8 performance cores | more threads = contention with E-cores |
| `-ub 512 -b 2048` | smaller micro-batches | smoother paging during long prompts |
| (removed) `--api-key` | keyless LAN open — see the 2j box | fine on a trusted home LAN |

Together these typically free **8-16 GB** vs the 16 k default — that IS the
"memory for the system" you were missing. Expected speed: still streaming-tier
(~1-2 t/s gen, faster reads) — the SSD is the ceiling, no flags change that.

### The memory equation — levers and permutations (M2 Max, UD-Q2_K_XL)

The working baseline (this exact command was verified serving on the M2 Max):
```sh
llama-server -m ~/models/glm/abliterated/UD-Q2_K_XL/GLM-5.3-Flash-UD-Q2_K_XL-00001-of-00004.gguf \
  --alias glm-5.3-flash-abliterated-UD-Q2_K_XL \\
  --host 0.0.0.0 --port 8080 -c 16384 --jinja
```
That R0 config starves the system because TWO things compete for the 64 GB
pool: the KV cache (a Metal allocation — wired, cannot be evicted) and the
mmap page cache holding hot expert pages (evictable, but a 320 B model's
routing touches everything over time). The levers below attack both.

**The levers:**

| Lever | What it frees | Cost |
|---|---|---|
| `-c 8192` (from 16384) | ~50% of the KV cache | shorter conversations per request |
| `-c 4096` | ~75% of the KV cache | one moderate document at a time |
| `-ctk q8_0 -ctv q8_0` | another ~50% of the KV cache | negligible quality cost |
| `-fa on` | flash attention — less peak activation memory, faster prompt processing | none at these levels |
| `-t 8` | CPU work on the 8 performance cores only | E-cores idle |
| `-ub 512 -b 2048` | smoother paging during long prompts | slower prompt ingest |
| `--override-tensor "exps=CPU"` | expert tensors become ordinary evictable page cache; experts compute on CPU | per-token CPU cost; **does NOT add capacity** (unified pool — see above), but MAY relieve the wired-vs-pageable pressure pattern — measure it |
| `-ngl N` | finer placement: layers beyond N compute on CPU | more CPU layers = slower once pages are hot |
| ~~`--no-mmap`~~ | — | NEVER: loads all 109 GB → instant OOM |
| ~~`--mlock`~~ | — | NEVER: wires everything → system starvation |

**Read the real numbers from the startup log** — llama-server prints the KV
buffer size and compute buffer size on launch (lines like `KV self size` /
`compute buffer size`). Those two + Activity Monitor's memory-pressure graph
are the ground truth; everything else is estimate.

**Permutations to try, in order** (each is safe and instantly reversible):

| # | Flags (added to the baseline) | Expected memory freed vs R0 | Expected speed | Try when |
|---|---|---|---|---|
| R1 | `-c 16384 -fa on -ctk q8_0 -ctv q8_0` | ~75% of the KV cache | same or slightly faster | first thing — keeps your 16 k context |
| R2 | R1 + `-c 8192 -t 8 -ub 512 -b 2048` | R1 + another ~50% KV | same | system still squeezed |
| R3 | R2 + `-c 4096` | ~87% of the KV cache total | same | you mostly chat, rarely feed big docs |
| R4 | R2 + `--override-tensor "exps=CPU"` | expert pages → evictable cache; experts on CPU cores | measure both directions | wired-memory pressure persists |
| R5 | R4 + `-ngl 40` | even more pages → ordinary cache | likely slower | only if R4 clearly helped capacity |

Measurement loop per recipe: launch → copy the `KV self size` and
`compute buffer size` log lines → run the 2j T2 timing curl on a fixed
prompt → note the t/s from the server log → check Activity Monitor memory
pressure with the agent running. Keep the winner in the Pi configs (2k) —
the agents never change, only `-m`/`--alias`/flags do.

## The resident-Flash question: answered — it is NOT possible on a 64 GB Mac

An earlier draft suggested `--override-tensor "exps=CPU"` with IQ1_M as a
resident experiment. **That was wrong, and the math is worth keeping:**
`exps=CPU` is a trick for DISCRETE-GPU PCs — moving experts to CPU RAM
expands total capacity because VRAM (24 GB) and CPU RAM (128 GB) are
separate pools there. On Apple Silicon, CPU RAM and GPU VRAM are **one
unified 64 GB pool**: the flag changes which compute unit touches the
tensors, not how much memory exists. The pool must hold the whole model:

| Quant | Total | vs ~53 GB weights budget (64 minus system + KV) |
|---|---|---|
| UD-Q2_K_XL | 109 GB | over by 2x |
| UD-IQ1_M | 98 GB | over |
| UD-IQ1_S | 93 GB | still over — **every quant fails** |

No existing (or constructible — the llama.cpp quant floor is ~1.5 bpw ≈
62 GB) quant of the full 320 B Flash fits a 64 GB Mac resident. The
current mmap-streaming setup is already capacity-optimal: the OS page
cache acts as an LRU over the hot experts, and only the active 18 B
working set is touched per token.

**What actually moves the needle on the M2 Max:**
1. The tuned flags above (context/KV quant — frees real GBs for the system).
2. Disk bandwidth: mmap-streaming speed scales with the SSD. The internal
   SSD is already ~5-8 GB/s; a Thunderbolt SSD will NOT beat it.
3. The BC-250's 1 TB NVMe era (PART 2): Gen4 NVMe streaming of the same
   quant lands in the same t/s class — a second Flash node, not a faster one.
4. A future smaller 5.x model (2e) — the only true resident path.

## The bottom line for the M2 Max

1. **Agentic workhorse (fast, resident, tools):** nothing in the 5.3 family
   fits — that tier needs a future Air-class 5.x release (pipeline ready,
   2e) or the 12 B-active GLM-4.5-Air option C (explicitly out of scope for
   you).
2. **Flash on the M2 Max = streaming.** Use the tuned setup above for the
   abliterated Flash; accept ~1-2 t/s; keep contexts ≤ 8 k.
3. **Try the IQ1/CPU-experts experiment** — it is the only resident-Flash
   path, and it might surprise you (or confirm 1-bit experts are cooked).
4. When Z.ai ships a smaller 5.x sibling (a 5.4-Air), 2e converts it the day
   it drops.

# PART 2 — BC-250: on-demand GLM fallback (1 TB SSD era, dormant until requested)

**Assumes the 1 TB NVMe is installed** (post restore-and-expand, ~700 GB free) —
the GLM quant lives on **local NVMe**, not the NAS. Local NVMe mmap at
~2-4 GB/s changes the physics vs the old NAS-streaming plan:

| Quant on local NVMe | Read/token | Est. speed | Quality |
|---|---|---|---|
| **GLM-5.3-Flash IQ2_XXS** (100 GB) | ~5.9 GB | **~0.3-0.7 t/s** | reduced |
| GLM-5.3-Flash Q4_K_XL (192 GB) | ~10.8 GB | **~0.15-0.3 t/s** | best |
| GLM-4.5-Air Q4_K_M (69 GB, reference) | ~6.4 GB | ~0.2-0.3 t/s | older family |

Not chat-speed — but a genuine 320B-class answer in ~2-5 minutes while the
Macs sleep. The good news: llama.cpp **mmaps** — an idle server costs
~100-300 MB RAM and zero CPU, and **systemd socket activation** starts it only
when a request arrives.

## Step 1 — Put the quant on the local NVMe (one-time)

**Commands** (choose ONE quant; download straight to local disk):
```sh
mkdir -p ~/models/glm && cd ~/models/glm
# IQ2_XXS (100 GB — recommended for the BC-250: fastest of the usable pair):
curl -sfL "https://huggingface.co/api/models/unsloth/GLM-5.3-Flash-GGUF/tree/main/UD-IQ2_XXS" \
  | python3 -c 'import json,sys;[print(f["path"]) for f in json.load(sys.stdin)]'
curl -fL -C - -o UD-IQ2_XXS-00002-of-00004.gguf \
  "https://huggingface.co/unsloth/GLM-5.3-Flash-GGUF/resolve/main/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00002-of-00004.gguf"
# (repeat per shard; or huggingface-cli download --include "UD-IQ2_XXS/*")
```

**Expected:** ~100 GB on the local NVMe in 15-45 min (direct from HF is faster
than via the NAS).

**Troubleshooting:** disk space → `df -h ~` (the 1 TB drive should have
~700 GB free post-expansion); resume with `-C -`.

## Step 2 — Socket-activated llama-server (dormant until a request)

**Commands:**
```sh
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/glm-fallback.socket << 'EOF'
[Unit]
Description=GLM on-demand llama-server (activated on first connection)
[Socket]
ListenStream=127.0.0.1:8081
[Install]
WantedBy=default.target
EOF
cat > ~/.config/systemd/user/glm-fallback.service << 'EOF'
[Unit]
Description=GLM-5.3-Flash IQ2_XXS on local NVMe (on-demand fallback)
After=network-online.target
[Service]
ExecStart=%h/llama.cpp/build-vulkan/bin/llama-server \
  -m "%h/models/glm/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00002-of-00004.gguf" \
  --host 127.0.0.1 --port 8081 -c 8192 --jinja --threads 12
RuntimeMaxSec=3600
[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now glm-fallback.socket
systemctl --user status glm-fallback.socket   # "listening"
```

**Expected:**
- Socket listening on 127.0.0.1:8081; **no llama-server process until the first
  HTTP connection** (`pgrep llama-server` empty) — zero idle cost.
- First request: systemd starts the service; model mmaps from local NVMe;
  first tokens take ~1-2 min (page-cache warmup); then **~1.5-3 s/token**
  (EST for IQ2_XXS local).
- `RuntimeMaxSec=3600` bounds a forgotten server to 1 h; the socket
  re-activates on the next request.

**Troubleshooting:**
- Model load error → shard path wrong; the `-m` must point at the FIRST shard.
- Slower than expected → check the model is on the NVMe (`df`/`ls` the path),
  not the NAS mount.
- Want better quality and more patience → point `-m` at a Q4_K_XL local copy
  (~0.15-0.3 t/s).

## Step 3 — Client usage + failover pattern

**Commands** (from anywhere on the LAN):
```sh
# Mac server (fast) with automatic fallback to the BC-250 (slow):
KEY=<your-key>
curl -s --max-time 10 http://<m2max-ip>:8080/v1/chat/completions -H "Authorization: Bearer $KEY" ... \
  || curl -s --max-time 600 http://<bc250-ip>:8081/v1/chat/completions ...
```

**Expected:** Mac answers in seconds when awake; when asleep, the BC-250 wakes
its socket-activated server and produces a sentence in ~2-5 minutes.

**Troubleshooting:** generous client timeouts (5-10 min) are REQUIRED for the
BC-250 fallback; treat it as "one good paragraph per coffee break".

## Plan-B (no 1 TB SSD yet): NAS-resident variant
Point `-m` at the NAS copy of the quant instead (download it to
`$HF_ARCHIVE_DIR/files/` first): physics over gigabit = ~40-60 s/token. It
works, but the local-NVMe variant above is ~50-100× faster.

# PART 3 — Quick reference: which path when

| Situation | Use |
|---|---|
| Quality writing / hard reasoning, patience ok | Mac, Flash Q4_K_XL (Part 1) |
| Chat with reasonable latency | Mac, Flash IQ2_XXS (Option B) or Air IQ4_XS (Option C) |
| Macs asleep, one question needed | BC-250 socket-activated fallback (Part 2) |
| BC-250 standalone for days | Air Q4_K_M local NVMe variant of Part 2 Step 2 |

## Preservation cross-reference
The NAS archive (`FileSrvData/Ai/hf-archive/`) holds both GLM-5.3 and
GLM-5.3-Flash BF16 upstream + MANIFESTs — every quant above can be re-derived
forever without Hugging Face (`convert_hf_to_gguf.py` + `llama-quantize`).


---

# APPENDIX — Headless desktop alternative: EPYC/Threadripper build vs Mac Studio

*(No monitor/keyboard/mouse needed for any of these — all run headless
`llama-server` on the LAN. Prices are Dec-2026 estimates without peripherals;
community-typical performance numbers, verify before buying.)*

The Mac Studio's superpower is **unified memory bandwidth** (819 GB/s) with the
GPU on the same die. The x86 equivalent that plays the same game is a
**server-class EPYC board with 8-12 DDR5 channels** — you buy bandwidth by
populating memory channels, and you get far more capacity headroom, at the cost
of power, noise, and (small) speed.

## The builds (all headless `llama-server`, target = GLM-5.3-Flash)

| Build | RAM / bandwidth | Model fit | Est. Flash Q4_K_XL | Est. cost | Power | Noise dB(A), idle→full (est) |
|---|---|---|---|---|---|---|
| **Mac Studio M3 Ultra 512 GB** | 512 GB / 819 GB/s | Q4 (192 GB) resident; even Q8 (~340 GB) fits | **~20-35 t/s** | ~$9.5-11 k | ~200 W | **10 → 30** (near-silent even at full tilt) |
| **EPYC Turin 12-channel** (12×64 GB DDR5-6400 RDIMM = 768 GB) | 768 GB / ~500-550 GB/s effective | Q4 resident; **Q8 (340 GB) and even full FP8 (~340 GB) resident → true datacenter parity** | **~15-25 t/s** | ~$8-10 k | 400-500 W | **30 → 52** (tower + Noctua) / 45 → 65 (2U server chassis) |
| **Threadripper PRO 8-channel** (8×48 GB = 384 GB) | 384 GB / ~270-290 GB/s | Q4 resident | ~8-14 t/s | ~$5.5-7 k | 350-450 W | **30 → 50** |
| **Used EPYC Milan + DDR4** (8×64 GB DDR4-3200 = 512 GB) | 512 GB / ~180-205 GB/s | Q4 resident | ~8-12 t/s | **~$3.5-5 k** (used server pull) | 300-400 W | **30 → 52** |
| **4× used RTX 3090** (96 GB VRAM) | ~936 GB/s VRAM aggregate | IQ2_XXS resident-ish; Q4 partial offload | IQ2: ~10-20; Q4: ~5-8 | ~$4.5-6 k used | ~1.2-1.5 kW | **36 → 58-62** (blower coolers stacked) |
| *(reference)* Mac Studio M3 Ultra 96 GB | 96 GB / 819 GB/s | **IQ2_XXS ~96% resident** | IQ2: ~20-40; Q4 mmap: ~1-2 | ~$4.7-5.5 k | ~200 W | **10 → 30** |
| *(reference)* M2 Max (owned) | 64 GB / 400 GB/s | mmap | 0.7-1.5 | $0 | 15-60 W | **10 → 45** (fans only under sustained load) |
| *(reference)* BC-250 (owned, for scale) | 16 GB + NAS | — | — | $0 | ~80 W idle | **~30 → 50** (devkit cooling) |

dB(A) anchors: ~30 = whisper · ~40 = quiet library · ~50 = loud conversation ·
~60 = server room / busy café · 130 = actual jet at 30 m (the 4×3090 build tops
out at "server room", not literally a jet — the joke is recalibrated 🛩️). All
noise values are estimates from typical measured ranges for comparable cooling
(Noctua spec sheets, Mac Studio reviews, blower-GPU reviews); exact figures
depend on case, fan curve, and your ears.

## How they compare on the actual goal

**"Match the NVIDIA-hosted API" (~40-80 t/s at FP8 quality):**
- Only the **EPYC Turin 768 GB** build genuinely gets there: it holds the **full
  FP8 (≈ Q8, 340 GB) model resident at once** — same weights precision as the
  datacenter serving stack, at 15-25 t/s. That is datacenter-*quality* at
  roughly half datacenter-*speed* — and zero per-token cost, fully offline.
- The **M3 Ultra 512 GB** reaches the same quality (Q4 resident) at similar or
  better speed, silent, but maxes out at 512 GB (no FP8-resident option).

**Ecosystem fit (this matters more than the spec sheet):**
- The **EPYC build is headless Linux** — same pattern as the BC-250: a
  `llama-server` systemd service on the LAN, upgradable RAM/CPU, standard
  parts, and it can ALSO be the network file server / VM host. It is the
  natural "fleet inference appliance."
- The **Mac Studio** wins on silence, power (~200 W vs 450 W), size, resale
  value, and doubles as the best daily workstation — but macOS-side tooling for
  exotic models sometimes lags Linux.

**Noise/power reality for the living room:** none of the x86 builds belong in
a living room (the BC-250 at ~80 W idle is already the loud one); they belong
in a closet with a dedicated circuit. The Mac Studio is the only one that can
sit under the TV.

## Budget tiers for GLM-5.3-Flash specifically

| Budget | Best pick | Expected experience |
|---|---|---|
| $0 | M2 Max (owned) | 0.7-1.5 t/s Q4 — patient quality, or IQ2 for chat |
| ~$4-5 k | used EPYC Milan 512 GB DDR4 | Q4 resident, 8-12 t/s — actually usable daily |
| ~$5-6 k | 4× used RTX 3090 | IQ2 at 10-20 t/s (quality cliff, heat cliff) |
| ~$5-8 k | M3 Ultra 96 GB | IQ2 resident at ~20-40 t/s (quality cliff) |
| ~$8-10 k | EPYC Turin 768 GB | **Q8/FP8 resident, 15-25 t/s — datacenter parity** |
| ~$9.5-11 k | M3 Ultra 512 GB | Q4 resident, 20-35 t/s — silent datacenter-adjacent |

*(The used-Milan build is the community's favorite "poor man's frontier model
server" — DDR4 RDIMM prices collapsed after the datacenter refresh cycles.)*
