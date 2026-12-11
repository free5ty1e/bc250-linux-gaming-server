# GLM inference on the fleet: serving GLM-5.3-Flash from an M-series Mac

**Goal:** the highest-quality GLM running locally, served to the whole network.
**The host:** an M-series Mac with 64 GB unified memory (M2 Max or M1 Max — the
only machines where 18B-active MoE is genuinely usable; see
`inventory-hardware.md` (local) for the fleet math).

> All speeds are ESTIMATES until measured — the first real run replaces this
> doc's numbers. The BC-250 stays the always-on box (servers, VR, agent
> sessions); inference is delegated to the Macs over the LAN.

## Which model & quant

| Choice | Size | Est. speed (M2 Max) | Quality | When |
|---|---|---|---|---|
| **GLM-5.3-Flash Q4_K_XL** | 192 GB | ~0.7-1.5 t/s | best | highest quality that "runs" |
| GLM-5.3-Flash IQ2_XXS | 100 GB | ~2-4 t/s | reduced | faster, chatty use |
| GLM-4.5-Air IQ4_XS (reference option) | ~58 GB, **fully resident** | ~15-30 t/s | older family | the snappy daily driver |

(Flash = 320B total / 18B active MoE. Only the active parameters are read per
token; the 64 GB page cache keeps hot experts resident — the SSD supplies the
rest, which is why bigger quants trade speed for quality.)

## Step-by-step (Option A — highest quality)

All commands on the **Mac** (M2 Max or M1 Max), in Terminal.

### 1. Install llama.cpp

```sh
brew install llama.cpp          # provides llama-server + llama-cli
llama-server --version
```

If Homebrew's build lags behind the `glm5next` architecture (merged upstream
2026-08, MTP in 2026-10), build from source instead:

```sh
git clone https://github.com/ggml-org/llama.cpp ~/llama.cpp
cmake -S ~/llama.cpp -B ~/llama.cpp/build -DGGML_METAL=ON -DLLAMA_CURL=ON
cmake --build ~/llama.cpp/build --config Release -j
# binaries: ~/llama.cpp/build/bin/
```

### 2. Download the GGUF (Q4_K_XL, 192 GB — resumable)

```sh
mkdir -p ~/models/glm && cd ~/models/glm
# metadata-driven: get the exact shard list for the quant folder
curl -sfL "https://huggingface.co/api/models/unsloth/GLM-5.3-Flash-GGUF/tree/main/UD-Q4_K_XL" \
  | python3 -c 'import json,sys;[print(f["path"]) for f in json.load(sys.stdin)]'
# then fetch each shard (resume-safe, rerun to continue):
curl -fL -C - -o UD-Q4_K_XL-part1.gguf \
  "https://huggingface.co/unsloth/GLM-5.3-Flash-GGUF/resolve/main/UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-000NN.gguf"
```

(Or `brew install huggingface-cli` and use `huggingface-cli download
unsloth/GLM-5.3-Flash-GGUF --include "UD-Q4_K_XL/*" --local-dir .`.)

**Self-sufficient alternative:** the BF16 upstream (306 GB) is already archived
on your NAS (`FileSrvData/Ai/hf-archive/7z/zai-org__GLM-5.3-Flash_*.7z`) — copy
it to the Mac, extract, and quantize yourself:
`python3 convert_hf_to_gguf.py <extracted-dir> --outfile flash-f16.gguf` then
`llama-quantize flash-f16.gguf flash-Q4_K_XL.gguf Q4_K_XL`. Slower, but your
preserved archive becomes the model — no external dependency.

### 3. Launch the server (LAN-visible)

```sh
llama-server \
  -m ~/models/glm/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-000NN.gguf \
  --host 0.0.0.0 --port 8080 \
  -c 16384 \
  --jinja \
  --api-key "<choose-a-key>"
```

- `-c 16384` context; raise if memory allows (Flash uses a compressed KV —
  cheaper than dense models).
- `--jinja` enables the model's chat template (required for correct GLM-5.3
  reasoning formatting).
- mmap is the default — first tokens are slow while macOS pages experts in;
  subsequent tokens on warm experts are much faster.
- Set an `--api-key` unless your LAN is fully trusted.

**Expected results (EST):** ~0.7-1.5 t/s generation; multi-minute first
response while the page cache warms; 320B-class quality. For snappy chat, run
Option B/C below instead — or keep Flash for hard questions.

### 4. Verify from another machine (e.g. the BC-250)

```sh
curl -s http://<mac-ip>:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <key>" \
  -d '{"messages":[{"role":"user","content":"Say hello in one sentence."}]}'
```

### 5. Optional: auto-start (launchd)

```sh
cat > ~/Library/LaunchAgents/com.glm.llamaserver.plist   # see llama-server docs
launchctl load ~/Library/LaunchAgents/com.glm.llamaserver.plist
```

## Option B — faster (IQ2_XXS, 100 GB)

Same as above with the `UD-IQ2_XXS` folder (~2-4 t/s, lower fidelity).

## Option C — snappy daily driver (GLM-4.5-Air IQ4_XS, ~58 GB, fully resident)

```sh
llama-server -m ~/models/glm/GLM-4.5-Air-IQ4_XS.gguf \
  --host 0.0.0.0 --port 8080 -c 32768 --jinja --api-key "<key>"
```

Fits entirely in the 64 GB unified memory (no streaming): EST ~15-30 t/s.
Reference family (4.5) — kept for speed; 5.3-Flash remains the quality path.

## Security notes
- `--host 0.0.0.0` exposes the API to your LAN — always set `--api-key` on a
  home network, and never port-forward without a tunnel.
- The BC-250 (and any client) stores the key in `config.env`-style local files —
  never commit it.

## Preservation cross-reference
The NAS archive (`FileSrvData/Ai/hf-archive/`) holds both GLM-5.3 and
GLM-5.3-Flash BF16 upstream + MANIFESTs — you can re-derive ANY quant forever
without Hugging Face. See `backup-hf-model.sh` / `restore-hf-model.sh`.
