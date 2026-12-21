#!/usr/bin/env bash
# quantize-glm.sh — menu-driven GLM archive→GGUF→quant pipeline for the fleet.
#
# Three sources, one interface:
#   glm                zai-org__GLM-5.3 BF16 archive (NAS, 15 volumes, ~704 GB)
#   flash              zai-org__GLM-5.3-Flash BF16 archive (NAS, 7 volumes, ~306 GB)
#   flash-abliterated  huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF (HF, GGUF —
#                      already quantized by huihui; the script downloads the level
#                      you pick with measured sizes from the HF API)
#
# For the BF16 models it runs the full pipeline: extract → build llama.cpp (if
# needed) → convert to F16 → [imatrix for IQ levels] → quantize any ladder
# level → verify → optional cleanup. Every size, processing-time, and serving-
# speed number shown is an ESTIMATE with the formula printed alongside.
#
# macOS-safe: written for the bash 3.2 that ships with macOS (no associative
# arrays, no mapfile, no ${var,,}).
#
# Usage:
#   ./quantize-glm.sh                          # interactive menus
#   ./quantize-glm.sh --model flash --type Q4_K_XL [--yes]
#   ./quantize-glm.sh --check                  # environment + ladder summary, no work
#   ./quantize-glm.sh --list                   # ladder table only
# Flags:
#   --model glm|flash|flash-abliterated
#   --type LEVEL       (BF16 models: Q8_0 Q6_K Q5_K_XL Q4_K_XL IQ4_XS Q3_K_XL
#                       IQ3_XXS Q2_K_XL IQ2_XXS)
#   --level UD-LEVEL   (flash-abliterated: UD-IQ1_M … UD-Q6_K_XL)
#   --work DIR         scratch/output dir (default ~/models/glm)
#   --imatrix          build the importance matrix first (recommended for IQ*)
#   --yes              skip confirmation prompts
set -uo pipefail

# ── defaults ────────────────────────────────────────────────────────────────
WORK="${HOME}/models/glm"
NAS_DEFAULT_MAC="/Volumes/PrimeDataPool"
NAS_DEFAULT_LINUX="/mnt/primedatapool"
NAS=""
MODEL_KEY=""
TYPE=""
UD_LEVEL=""
WANT_IMATRIX=0
ASSUME_YES=0
CHECK_ONLY=0
LIST_ONLY=0
BUILD_DIR="${HOME}/llama.cpp"
VENV="${HOME}/llama.cpp-venv"
SEVENZAP="7z"
PYRUN="python3"

# ── little helpers (bash 3.2-safe) ─────────────────────────────────────────
log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }
ask()  { # ask "question" -> echoes 1 for yes
    [ "$ASSUME_YES" = 1 ] && { echo 1; return; }
    printf '%s [y/N] ' "$1"; read -r _ans
    case "$_ans" in y|Y|yes|YES) echo 1 ;; *) echo 0 ;; esac
}
human() { # human <bytes> -> "192.3 GB"
    awk -v b="$1" 'BEGIN{printf "%.1f GB", b/1e9}'
}

# ── hardware + environment detection ───────────────────────────────────────
OS="unknown"; CHIP="unknown"; RAM_GB=0
detect_hw() {
    case "$(uname -s)" in
        Darwin)
            OS="macOS"
            CHIP="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
            RAM_GB=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 ))
            ;;
        Linux)
            OS="Linux"
            CHIP="$(lscpu 2>/dev/null | awk -F': *' '/Model name/{print $2; exit}')"
            CHIP="${CHIP:-unknown}"
            RAM_GB=$(( $(awk '/MemTotal/{print int($2/1024/1024)}' /proc/meminfo 2>/dev/null || echo 0) ))
            ;;
    esac
}
detect_nas() {
    if [ -d "$NAS_DEFAULT_MAC" ]; then NAS="$NAS_DEFAULT_MAC"
    elif [ -d "$NAS_DEFAULT_LINUX" ]; then NAS="$NAS_DEFAULT_LINUX"
    else NAS=""; fi
}
# macOS: 7z may come from brew sevenzip (binary 7zz) or p7zip (7z)
detect_7z() {
    if command -v 7z > /dev/null 2>&1; then SEVENZAP="7z"
    elif command -v 7zz > /dev/null 2>&1; then SEVENZAP="7zz"
    else SEVENZAP=""; fi
}
# macOS PEP 668: Homebrew python refuses system pip installs — use a venv
# (in $HOME, NOT on the USB: exFAT/FAT USB drives break venv symlinks)
setup_python() {
    if [ "$(uname -s)" = Darwin ]; then
        if [ ! -x "$VENV/bin/python" ]; then
            log "creating python venv at $VENV (macOS Homebrew python needs one)"
            python3 -m venv "$VENV" || die "python3 -m venv failed"
        fi
        PYRUN="$VENV/bin/python"
    fi
}

# serving-speed estimates (tokens/sec) per level tier and chip — HONEST ESTIMATES
speed_est() { # $1 = level name
    local tier
    case "$1" in
        Q8_0)                              tier="q8" ;;
        Q6_K|Q6_K_XL)                      tier="q6" ;;
        Q5_K_XL)                           tier="q5" ;;
        Q4_K_XL)                           tier="q4" ;;
        IQ4_XS)                            tier="iq4" ;;
        Q3_K_XL|IQ3_XXS)                   tier="q3" ;;
        Q2_K_XL|IQ2_XXS)                   tier="q2" ;;
        IQ1_S|IQ1_M)                       tier="q1" ;;
        *)                                 tier="q4" ;;
    esac
    case "$CHIP" in
        *"M2 Max"*)  case "$tier" in q8) echo "0.3-0.5";; q6) echo "0.4-0.7";; q5) echo "0.5-1.0";; q4) echo "0.7-1.5";; iq4) echo "1.0-1.7";; q3) echo "1.0-2.0";; q2) echo "2.0-4.0";; q1) echo "3.0-5.0";; esac ;;
        *"M1 Max"*)  case "$tier" in q8) echo "0.2-0.4";; q6) echo "0.3-0.6";; q5) echo "0.4-0.8";; q4) echo "0.6-1.2";; iq4) echo "0.8-1.4";; q3) echo "0.8-1.6";; q2) echo "1.6-3.2";; q1) echo "2.5-4.0";; esac ;;
        *"M3 Pro"*)  case "$tier" in q8) echo "0.2-0.3";; q6) echo "0.2-0.4";; q5) echo "0.3-0.5";; q4) echo "0.4-0.9";; iq4) echo "0.5-1.0";; q3) echo "0.5-1.2";; q2) echo "1.5-4.0";; q1) echo "2.0-4.0";; esac ;;
        *)           echo "unknown — measure it" ;;
    esac
}

# quantize processing-time estimate (minutes) — anchors: k-quants measured
# ~30-90 min for a 192 GB output on fast SSD (~40-90 MB/s); i-quants slower.
quant_time_est() { # $1 = level name, $2 = output bytes
    local mbps lo hi out_gb mins
    out_gb=$(awk -v b="$2" 'BEGIN{printf "%.0f", b/1e9}')
    case "$1" in
        IQ*|*IQ*) mbps="25 60" ;;
        *)        mbps="40 90" ;;
    esac
    lo=$(awk -v g="$out_gb" -v m="$(echo $mbps | cut -d' ' -f2)" 'BEGIN{printf "%.0f", g*1000/m/60}')
    hi=$(awk -v g="$out_gb" -v m="$(echo $mbps | cut -d' ' -f1)" 'BEGIN{printf "%.0f", g*1000/m/60}')
    echo "${lo}-${hi} min"
}

# bits-per-weight per level → estimated output size from param count
LEVEL_BPW() {
    case "$1" in
        Q8_0)     echo 8.50 ;;
        Q6_K)     echo 6.56 ;;
        Q6_K_XL)  echo 6.63 ;;
        Q5_K_XL)  echo 5.67 ;;
        Q4_K_XL)  echo 4.85 ;;
        IQ4_XS)   echo 4.25 ;;
        Q3_K_XL)  echo 3.80 ;;
        IQ3_XXS)  echo 3.10 ;;
        Q2_K_XL)  echo 2.72 ;;
        IQ2_XXS)  echo 2.40 ;;
        IQ1_S)    echo 1.75 ;;
        IQ1_M)    echo 1.85 ;;
        *)        echo 0 ;;
    esac
}
size_est() { # $1 = level, $2 = params in billions -> bytes
    awk -v p="$2" -v bpw="$(LEVEL_BPW "$1")" 'BEGIN{printf "%.0f", p*1e9*bpw/8}'
}

ALL_LEVELS="Q8_0 Q6_K Q5_K_XL Q4_K_XL IQ4_XS Q3_K_XL IQ3_XXS Q2_K_XL IQ2_XXS"

# ── requirement checks ─────────────────────────────────────────────────────
need() { command -v "$1" > /dev/null 2>&1 || die "missing dependency: $1 (install it, then rerun)"; }

# ── the BF16 pipeline ───────────────────────────────────────────────────────
archive_for() { # $1 = model family -> echoes the .7z.001 path (or empty)
    local pat="$1"
    [ -n "$NAS" ] || { echo ""; return; }
    ls "$NAS"/FileSrvData/Ai/hf-archive/7z/"$pat" 2>/dev/null | sort | head -1
}

space_check() { # $1 = needed bytes, $2 = path to check
    local free_kb need_kb
    free_kb=$(df -Pk "$2" 2>/dev/null | awk 'NR==2{print $4}')
    need_kb=$(awk -v b="$1" 'BEGIN{printf "%.0f", b/1024}')
    [ "${free_kb:-0}" -gt "$need_kb" ] || die "not enough free space on $2: need ~$(human "$1"), have ~$(human "${free_kb:-0}e3")"
}

step_extract() { # $1 = archive .001, $2 = dest dir
    [ -f "$1" ] || die "archive not found: $1"
    detect_7z
    [ -n "$SEVENZAP" ] || die "7z/7zz not found — macOS: brew install sevenzip; Linux: dnf install p7zip-plugins"
    mkdir -p "$2"
    log "extracting $(basename "$1") (whole multi-volume set) -> $2"
    (cd "$2" && "$SEVENZAP" x -y "$1") || die "7z extraction failed"
}

step_build() {
    if [ -x "$BUILD_DIR/build/bin/llama-quantize" ]; then
        log "llama.cpp already built at $BUILD_DIR/build/bin ✓"
        return
    fi
    need git; need python3
    command -v cmake > /dev/null 2>&1 || die "cmake missing — macOS: brew install cmake; Linux: dnf install cmake"
    if [ ! -d "$BUILD_DIR" ]; then
        log "cloning llama.cpp"
        git clone --depth 1 https://github.com/ggml-org/llama.cpp "$BUILD_DIR" || die "clone failed"
    fi
    setup_python
    log "installing python requirements (convert_hf_to_gguf needs them)"
    if [ "$PYRUN" != "python3" ]; then
        "$VENV/bin/pip" install -r "$BUILD_DIR/requirements.txt" || log "[!] pip install failed — conversion may still work if deps exist"
    else
        pip3 install -r "$BUILD_DIR/requirements.txt" || log "[!] pip install failed — conversion may still work if deps exist"
    fi
    log "building llama.cpp (Metal $([ "$(uname -s)" = Darwin ] && echo ON || echo off))"
    cmake -S "$BUILD_DIR" -B "$BUILD_DIR/build" -DGGML_METAL=$([ "$(uname -s)" = Darwin ] && echo ON || echo OFF) -DLLAMA_CURL=ON > /dev/null || die "cmake configure failed"
    cmake --build "$BUILD_DIR/build" --config Release -j > /dev/null || die "build failed"
    [ -x "$BUILD_DIR/build/bin/llama-quantize" ] || die "llama-quantize not found after build"
    log "llama.cpp built ✓"
}

step_convert() { # $1 = extracted model dir, $2 = output F16 gguf
    [ -f "$2" ] && { log "F16 already exists: $2 ✓ (delete it to re-convert)"; return; }
    need python3
    setup_python
    local src; src="$(ls -d "$1"/*/ 2>/dev/null | head -1)"
    src="${src%/}"
    [ -d "$src" ] || src="$1"
    [ -f "$src/config.json" ] || die "no config.json under $1 — extraction layout unexpected"
    log "converting $src -> $2 (1-3 h for Flash-class models, disk-bound)"
    "$PYRUN" "$BUILD_DIR/convert_hf_to_gguf.py" "$src" --outfile "$2" --outtype f16 || die "conversion failed"
}

step_imatrix() { # $1 = F16 gguf, $2 = calib text, $3 = out imatrix
    [ -f "$3" ] && { log "imatrix already exists: $3 ✓"; return; }
    [ -f "$2" ] || die "calibration text not found: $2 (put a few MB of representative prose/code there)"
    log "building importance matrix (1-3 h — it streams the F16 model)"
    "$BUILD_DIR/build/bin/llama-imatrix" -m "$1" -f "$2" -o "$3" || die "imatrix failed"
}

step_quantize() { # $1 = F16, $2 = output, $3 = type, $4 = imatrix (or empty)
    local args=""
    [ -n "$4" ] && args="--imatrix $4"
    log "quantizing -> $(basename "$2") [$3]"
    # shellcheck disable=SC2086
    "$BUILD_DIR/build/bin/llama-quantize" $args "$1" "$2" "$3" || die "quantize failed"
    [ -f "$2" ] || die "quantize produced no output"
    log "output: $(basename "$2") = $(human "$(stat -f%z "$2" 2>/dev/null || stat -c%s "$2")") ✓"
}

# ── the abliterated (GGUF) download path ───────────────────────────────────
ABL_REPO="huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF"

abl_list_levels() { # echoes "LEVEL size_bytes" lines, from the HF API
    need curl; need python3
    curl -sfL "https://huggingface.co/api/models/$ABL_REPO/tree/main?recursive=true" | python3 -c '
import json, sys, collections
try:
    files = json.load(sys.stdin)
except Exception:
    sys.exit(1)
dirs = collections.OrderedDict()
for f in files:
    sz = f.get("size", 0) or (f.get("lfs") or {}).get("size", 0)
    p = f.get("path", "")
    if p.endswith(".gguf") and "/" in p and "mmproj" not in p:
        d = p.split("/")[0]
        dirs[d] = dirs.get(d, 0) + sz
for d, sz in dirs.items():
    print(d, sz)
' || die "could not query the HF API for $ABL_REPO"
}

abl_download() { # $1 = level, $2 = dest dir
    need curl; need python3
    mkdir -p "$2"
    log "downloading $ABL_REPO / $1 -> $2"
    if command -v hf > /dev/null 2>&1; then
        hf download "$ABL_REPO" --include "$1/*" --local-dir "$2" || die "hf download failed"
    else
        log "hf CLI not found — falling back to curl per shard"
        curl -sfL "https://huggingface.co/api/models/$ABL_REPO/tree/main/$1" | python3 -c '
import json, sys
for f in json.load(sys.stdin):
    print(f["path"])' | while IFS= read -r rel; do
            mkdir -p "$2/$(dirname "$rel")"
            curl -fL -C - -o "$2/$rel" "https://huggingface.co/$ABL_REPO/resolve/main/$rel" || die "download failed: $rel"
        done
    fi
    log "downloaded ✓"
}

# ── menus ───────────────────────────────────────────────────────────────────
menu_model() {
    echo "=============================================================="
    echo " quantize-glm — hardware: $CHIP, ${RAM_GB} GB RAM, $OS"
    echo " work dir:  $WORK"
    echo " NAS:       ${NAS:-NOT FOUND (mount the FileServer share first)}"
    echo "=============================================================="
    echo
    echo " 1) glm                 GLM-5.3 BF16 archive (NAS, 15 vols ~704 GB) → quantize any level"
    echo " 2) flash               GLM-5.3-Flash BF16 archive (NAS, 7 vols ~306 GB) → quantize any level"
    echo " 3) flash-abliterated   huihui-ai abliterated GGUF (HF) → download a level (already quantized)"
    echo " 0) exit"
    printf 'Choose [1-3,0]: '
    read -r _m
    case "$_m" in
        1) echo glm ;;
        2) echo flash ;;
        3) echo flash-abliterated ;;
        *) echo "" ;;
    esac
}

menu_level_bf16() { # $1 = params in billions, $2 = model label; echoes chosen level
    echo
    echo "Quantization ladder for $2 (params ≈ $1 B) — all ESTIMATES:"
    echo "  level      est size     quantize time   serve speed (this host)"
    local lvl size t sp
    for lvl in $ALL_LEVELS; do
        size=$(size_est "$lvl" "$1")
        t=$(quant_time_est "$lvl" "$size")
        sp=$(speed_est "$lvl")
        printf '  %-9s  %8s   %12s   %s t/s\n' "$lvl" "$(human "$size")" "$t" "$sp"
    done
    echo
    printf 'Level (or 0 to abort): '
    read -r _l
    local ok=0
    for lvl in $ALL_LEVELS; do [ "$_l" = "$lvl" ] && ok=1; done
    [ "$ok" = 1 ] && { echo "$_l"; return; }
    echo ""
}

menu_level_abl() {
    echo
    echo "huihui-ai abliterated ladder (MEASURED sizes from the HF API):"
    echo "  level        size        shards"
    local lvl="" sz="" pick="" i=1
    abl_list_levels | sort | while IFS=' ' read -r _lvl _sz; do
        printf '  %-12s %7s GB\n' "$_lvl" "$(awk -v b="$_sz" 'BEGIN{printf "%.0f", b/1e9}')"
    done
    echo
    printf 'Level (e.g. UD-IQ2_XXS, or 0 to abort): '
    read -r pick
    case "$pick" in UD-*) echo "$pick" ;; *) echo "" ;; esac
}

# ── main flows ──────────────────────────────────────────────────────────────
run_bf16_flow() { # $1 = model key (glm|flash)
    local family label archive
    case "$1" in
        glm)   family="GLM-5.3";        label="GLM-5.3" ;;
        flash) family="GLM-5.3-Flash"; label="GLM-5.3-Flash" ;;
    esac
    archive=$(archive_for "zai-org__${family}_2*.7z.001")
    [ -n "$archive" ] || die "no NAS archive found for $family (looked in $NAS/FileSrvData/Ai/hf-archive/7z/)"

    # parameter count: from the F16 file if it exists, else from the archive size
    local f16="$WORK/${family}-F16.gguf"
    local params
    if [ -f "$f16" ]; then
        params=$(awk -v b="$(stat -f%z "$f16" 2>/dev/null || stat -c%s "$f16")" 'BEGIN{printf "%.1f", b/2/1e9}')
    else
        # archive ≈ 2:1 compression of BF16 (measured on Flash): raw ≈ 2×archive
        params=$(awk -v b="$(stat -f%z "$archive" 2>/dev/null || stat -c%s "$archive")" 'BEGIN{printf "%.1f", b*2/2/1e9}')
        log "[!] params estimated from the compressed archive (≈2:1, measured on Flash) — refine after conversion"
    fi
    log "$label: params ≈ ${params} B; archive = $(human "$(stat -f%z "$archive" 2>/dev/null || stat -c%s "$archive")")"

    local type="$TYPE"
    if [ -z "$type" ]; then
        type=$(menu_level_bf16 "$params" "$label")
        [ -n "$type" ] || die "no level selected"
    fi

    # imatrix decision for IQ levels
    local imx=""
    case "$type" in
        IQ*)
            if [ "$WANT_IMATRIX" = 1 ]; then imx=1
            else
                printf 'IQ level selected — build an importance matrix first? (recommended) '
                imx=$(ask "")
            fi
            ;;
    esac

    local confirm="Run the $label → $type pipeline? (extract $(human "$(stat -f%z "$archive" 2>/dev/null || stat -c%s "$archive")") + convert ~620 GB/1.4 TB + quantize)"
    [ "$ASSUME_YES" = 1 ] || { printf '%s [y/N] ' "$confirm"; read -r _c; case "$_c" in y|Y|yes|YES) ;; *) die "aborted" ;; esac; }

    # extract
    local exdir="$WORK/bf16/${family}"
    step_extract "$archive" "$exdir"

    # build + convert
    step_build
    step_convert "$exdir" "$f16"

    # params refine after conversion
    if [ -f "$f16" ]; then
        params=$(awk -v b="$(stat -f%z "$f16" 2>/dev/null || stat -c%s "$f16")" 'BEGIN{printf "%.1f", b/2/1e9}')
        log "params refined from the F16 file: ${params} B"
    fi

    # imatrix
    local imx_file="$WORK/imatrix-${family}.gguf"
    if [ "$imx" = 1 ]; then
        local calib="$WORK/calib.txt"
        [ -f "$calib" ] || die "no calibration text at $calib — drop a few MB of representative prose/code there and rerun"
        step_imatrix "$f16" "$calib" "$imx_file"
    fi

    # quantize
    local out="$WORK/${family}-${type}.gguf"
    space_check "$(size_est "$type" "$params")" "$WORK"
    step_quantize "$f16" "$out" "$type" "$([ "$imx" = 1 ] && echo "$imx_file" || echo "")"

    # cleanup offer
    if [ "$(ask "Delete the extracted BF16 tree ($exdir, ~$( [ "$family" = "GLM-5.3" ] && echo 1400 || echo 620) GB) now that the GGUF exists?")" = 1 ]; then
        rm -rf "$exdir" && log "extracted tree removed ✓"
    fi
    log "DONE: $out"
}

run_abl_flow() {
    local level="$UD_LEVEL"
    if [ -z "$level" ]; then
        level=$(menu_level_abl)
        [ -n "$level" ] || die "no level selected"
    fi
    local dest="$WORK/abliterated/${level}"
    abl_download "$level" "$dest"
    log "model files: $dest/${level}/"
    log "serve it (PART 1 / PART 1B of docs/glm-inference-fleet.md):"
    log "  llama-server -m $dest/${level}/*.gguf --host 0.0.0.0 --port 8080 -c 8192 --jinja --api-key <key>"
    log "NOTE: multi-shard GGUF — llama-server takes the .00001-of-0000N file; the other shards are found automatically."
    log "archive to the NAS (on the BC-250): ./backup-hf-model.sh $ABL_REPO"
}

# ── flag parsing ────────────────────────────────────────────────────────────
while [ $# -gt 0 ]; do
    case "$1" in
        --model)  MODEL_KEY="$2"; shift 2 ;;
        --type)   TYPE="$2"; shift 2 ;;
        --level)  UD_LEVEL="$2"; shift 2 ;;
        --work)   WORK="$2"; shift 2 ;;
        --nas)    NAS="$2"; shift 2 ;;
        --imatrix) WANT_IMATRIX=1; shift ;;
        --yes|-y) ASSUME_YES=1; shift ;;
        --check)  CHECK_ONLY=1; shift ;;
        --list)   LIST_ONLY=1; shift ;;
        --help|-h) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown flag: $1 (see --help)" ;;
    esac
done

detect_hw
[ -n "$NAS" ] || detect_nas
mkdir -p "$WORK" 2>/dev/null

if [ "$CHECK_ONLY" = 1 ] || [ "$LIST_ONLY" = 1 ]; then
    echo "hardware : $CHIP, ${RAM_GB} GB RAM, $OS"
    echo "work dir : $WORK ($(df -Pk "$WORK" 2>/dev/null | awk 'NR==2{printf "%.0f GB free", $4/1024/1024}'))"
    echo "NAS      : ${NAS:-not mounted}"
    echo "llama.cpp: $([ -x "$BUILD_DIR/build/bin/llama-quantize" ] && echo "built ✓ ($BUILD_DIR/build/bin)" || echo "NOT built (the script will build it)")"
    detect_7z
    echo "deps     : 7z=${SEVENZAP:-MISSING} python3=$(command -v python3 > /dev/null 2>&1 && echo ok || echo MISSING) hf=$(command -v hf > /dev/null 2>&1 && echo ok || echo "missing (curl fallback ok)")"
    echo "python   : $PYRUN$([ "$PYRUN" != python3 ] && echo " (venv — macOS PEP 668)")"
    echo
    echo "Ladder (per 320 B params — sizes shift with the model's true param count):"
    printf '  %-9s %8s   %12s   %s\n' "level" "est size" "quant time" "serve speed"
    for lvl in $ALL_LEVELS; do
        printf '  %-9s %8s   %12s   %s t/s\n' "$lvl" \
            "$(human "$(size_est "$lvl" 320)")" "$(quant_time_est "$lvl" "$(size_est "$lvl" 320)")" "$(speed_est "$lvl")"
    done
    exit 0
fi

# pick the model
if [ -z "$MODEL_KEY" ]; then MODEL_KEY=$(menu_model); fi
[ -n "$MODEL_KEY" ] || die "no model selected"
case "$MODEL_KEY" in
    glm|flash)        run_bf16_flow "$MODEL_KEY" ;;
    flash-abliterated) run_abl_flow ;;
    *) die "unknown model key: $MODEL_KEY (use glm | flash | flash-abliterated)" ;;
esac
