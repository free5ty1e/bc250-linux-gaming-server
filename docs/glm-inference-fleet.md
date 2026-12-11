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

# PART 2 — BC-250: on-demand GLM fallback (dormant until requested)

## The honest physics

The BC-250 cannot *fast*-run GLM-5.3-Flash (18B active needs ~6-10 GB of weight
reads per token):
- **IQ2_XXS from the NAS** (100 GB, mmap over CIFS ~0.1-0.16 GB/s reads):
  **~40-60 s/token** — for a single question while the Macs sleep, not chat.
- **GLM-4.5-Air Q4_K_M from local NVMe** (69 GB, ~1.5 GB/s mmap):
  **~4-6 s/token** — the fastest GLM-family option on this box (4.5-family —
  included as the practical fallback despite the 5.3-only preference).

The good news: llama.cpp **mmaps** — an idle server costs ~100-300 MB RAM and
zero CPU. Combined with **systemd socket activation**, the service only starts
when a request arrives, so the box idles exactly as it does today.

## Step 1 — Download the on-demand quant to the NAS (one-time)

**Commands** (resumable; ~100 GB to the NAS):
```sh
cd ~/Documents/code/bc250ChrisDevServer
./backup-hf-model.sh unsloth/GLM-5.3-Flash-GGUF --include '^UD-IQ2_XXS/' --no-archive
```

**Expected:** `UD-IQ2_XXS/` (4 shards, ~100 GB) lands under
`$HF_ARCHIVE_DIR/files/unsloth__GLM-5.3-Flash-GGUF/`.

**Troubleshooting:** NAS read-only → remount command in the error message;
slow → the NAS was ~28 MB/s writing earlier — 100 GB ≈ 1 h.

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
Description=GLM-5.3-Flash IQ2_XXS from NAS (on-demand fallback)
After=network-online.target
[Service]
ExecStart=%h/llama.cpp/build-vulkan/bin/llama-server \
  -m "/mnt/primedatapool/FileSrvData/Ai/hf-archive/files/unsloth__GLM-5.3-Flash-GGUF/UD-IQ2_XXS/GLM-5.3-Flash-UD-IQ2_XXS-00001-of-00004.gguf" \
  --host 127.0.0.1 --port 8081 -c 8192 --jinja --threads 12
ExecStopPost=-/usr/bin/sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true'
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
  HTTP connection** (`pgrep llama-server` empty).
- First request: systemd starts the service; model mmaps from the NAS; first
  tokens take minutes; then ~40-60 s/token (EST).
- `RuntimeMaxSec=3600` bounds a forgotten server to 1 h (systemd stops it;
  the socket re-activates on the next request). Page cache is dropped on stop.

**Troubleshooting:**
- "Host is down" mid-session → NAS dropped (happened before); the client
  request fails — retry; the file stays mmap'd.
- 40-60 s/token feels broken → it is not: that IS the physics of 6 GB/token
  over gigabit. Use it for one-shot questions; use the Mac for conversation.
- Want Air (faster) instead → point `-m` at
  `~/models/GLM-4.5-Air-Q4_K_M/Q4_K_M/GLM-4.5-Air-Q4_K_M-00001-of-00002.gguf`
  (local NVMe, ~4-6 s/token).

## Step 3 — Client usage + failover pattern

**Commands** (from anywhere on the LAN):
```sh
# Mac server (fast) with automatic fallback to the BC-250 (slow):
KEY=<your-key>
curl -s --max-time 10 http://<m2max-ip>:8080/v1/chat/completions -H "Authorization: Bearer $KEY" ... \
  || curl -s http://<bc250-ip>:8081/v1/chat/completions ...
```

**Expected:** Mac answers in seconds when awake; when asleep, the BC-250 wakes
its socket-activated server and answers in ~1-2 min per sentence.

**Troubleshooting:** the BC-250 fallback is 40-60 s/TOKEN — set client
timeouts generously (5-10 min) or use it only for short prompts.

---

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
