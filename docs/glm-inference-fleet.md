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
`FileSrvData/Ai/hf-archive/7z/zai-org__GLM-5.3-Flash_*.7z` (7 volumes, 306 GB).

**Commands** (on the Mac; needs ~750 GB free during conversion — use an
external SSD if the internal disk is tight):
```sh
# 1. extract the BF16 upstream from your archive
mkdir -p ~/models/glm/bf16 && cd ~/models/glm/bf16
7z x -y "/Volumes/<NAS>/FileSrvData/Ai/hf-archive/7z/zai-org__GLM-5.3-Flash_20261210.7z.001"   # all 7 volumes
#    -> zai-org__GLM-5.3-Flash/ (62 safetensors + config + tokenizer)

# 2. convert BF16 -> GGUF F16 (llama.cpp script; needs python3 + the repo):
git clone https://github.com/ggml-org/llama.cpp ~/llama.cpp
pip3 install -r ~/llama.cpp/requirements.txt
python3 ~/llama.cpp/convert_hf_to_gguf.py \
  ~/models/glm/bf16/zai-org__GLM-5.3-Flash \
  --outfile ~/models/glm/Flash-F16.gguf --outtype f16

# 3. quantize F16 -> Q4_K_XL
~/llama.cpp/build/bin/llama-quantize \
  ~/models/glm/Flash-F16.gguf ~/models/glm/Flash-Q4_K_XL.gguf Q4_K_XL
```

**Expected:**
- 7z extraction: ~306 GB, 10-30 min (NAS → Mac at gigabit).
- `convert_hf_to_gguf.py`: reads 62 shards, writes one ~620 GB F16 GGUF —
  **1-3 h** (disk-bound), needs ~620 GB free for the output.
- `llama-quantize` F16 → Q4_K_XL: ~320 B → ~192 GB output, **30-90 min**,
  needs ~192 GB more free (or output to an external drive).

**Troubleshooting:**
- `Killed: 9` during conversion → macOS memory pressure; close apps, or run the
  conversion in chunks (convert_hf_to_gguf streams, but keep ~100 GB free).
- convert script errors on the architecture → your llama.cpp is old; pull latest
  (`git pull`, glm5next support merged 2026-08).
- Disk pressure → do the F16 conversion on an external 2 TB SSD, quantize from
  there, delete the F16 file after quantizing.
- **Shortcut:** skip steps 2-3 and just download 2a — the self-quantize path is
  for independence from Hugging Face (the whole point of the preservation copy).

### 2c. Copy from the BC-250/NAS (what you already preserved)

```sh
# on the Mac — mount the NAS and copy the Flash BF16 GGUF is NOT needed (none
# preserved); instead copy the extracted BF16 upstream is the 2b path above.
# (The NAS files/ staging holds the BF16 upstream; 7z/ holds the archives.)
```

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
