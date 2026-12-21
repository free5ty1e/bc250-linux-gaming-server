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

**Commands** (worked example: Mac + external USB scratch drive — edit the
three variables at the top for any other setup):
```sh
# ── edit these for your setup ─────────────────────────────────────────────
NAS="/Volumes/PrimeDataPool"          # FileServer SMB mount on the Mac
USB="/Volumes/MacScratch1"             # external USB scratch drive
MODEL="GLM-5.3-Flash"                  # model family to process
ARCHIVE="$NAS/FileSrvData/Ai/hf-archive/7z/zai-org__${MODEL}_20261210.7z.001"
WORK="$USB/models/glm"                 # the .001 name pulls the whole 7-volume set
# ──────────────────────────────────────────────────────────────────────────
# Space plan for $USB (staged, cleanup built in):
#   peak during conversion ~1.25 TB (bf16 extract 620 + F16 620)
#   after step 6 cleanup  ~292 GB (both quants kept: 192 + 100)

# 1. extract the BF16 upstream from your archive
mkdir -p "$WORK/bf16" && cd "$WORK/bf16"
7z x -y "$ARCHIVE"   # extracts zai-org__GLM-5.3-Flash/ (62 safetensors + config + tokenizer)

# 2. build llama.cpp (llama-quantize is NOT in the pip package — you must build):
git clone https://github.com/ggml-org/llama.cpp ~/llama.cpp || (cd ~/llama.cpp && git pull)
pip3 install -r ~/llama.cpp/requirements.txt
cmake -S ~/llama.cpp -B ~/llama.cpp/build -DGGML_METAL=ON -DLLAMA_CURL=ON
cmake --build ~/llama.cpp/build --config Release -j   # binaries in ~/llama.cpp/build/bin/

# 3. convert BF16 -> GGUF F16:
python3 ~/llama.cpp/convert_hf_to_gguf.py \
  "$WORK/bf16/zai-org__${MODEL}" \
  --outfile "$WORK/${MODEL}-F16.gguf" --outtype f16

# 4. quantize F16 -> Q4_K_XL:
~/llama.cpp/build/bin/llama-quantize \
  "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-Q4_K_XL.gguf" Q4_K_XL

# 5. quantize F16 -> IQ2_XXS (NOTE: distinct output name — an earlier draft of
#    this command accidentally targeted the Q4_K_XL file and would clobber it):
~/llama.cpp/build/bin/llama-quantize \
  "$WORK/${MODEL}-F16.gguf" "$WORK/${MODEL}-IQ2_XXS.gguf" IQ2_XXS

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
  --host 0.0.0.0 --port 8080 -c 8192 --jinja --api-key "<key>"
```

**Archive it (on the BC-250, to the NAS):**
```sh
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF
# GGUF repos are supported (see the script header); --stage-dir moves the
# download intermediate to a USB disk; --vol 50 is the default volume size
```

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
  --host 0.0.0.0 --port 8080 -c 8192 --jinja --api-key "<key>"
```

**Archive it (on the BC-250, to the NAS):**
```sh
./backup-hf-model.sh huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF
# GGUF repos are supported (see the script header); --stage-dir moves the
# download intermediate to a USB disk; --vol 50 is the default volume size
```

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

## Step 3 — Launch the server (LAN-visible)

**Commands:**
```sh
llama-server \
  -m ~/models/glm/Flash-Q4_K_XL.gguf \
  --host 0.0.0.0 --port 8080 \
  -c 16384 \
  --jinja \
  --api-key "<choose-a-key>"
```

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
    <string>--api-key</string><string>YOUR_KEY</string>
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
  --jinja \
  --api-key "<choose-a-key>"
```
(`-c 8192` context keeps RAM headroom on 48 GB; raise if it fits.)

**Expected:** same startup shape as PART 1 — multi-minute cold warmup, then
the streaming tier speed above. Verify from another machine exactly as in
PART 1 Step 4.

**The better daily driver on 48 GB:** a model that fits ENTIRELY in RAM beats
any streaming tier. GLM-4.5-Air at IQ3_XXS/IQ2_XXS (~35-45 GB) is fully
resident → ~10-20 t/s. Keep Flash-IQ2_XXS for the "same model on every
machine" consistency; use resident Air for interactive work.

**Abliterated variant:** identical — point `-m` at the huihui-ai
`UD-IQ2_XXS` download from 2f(a).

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
