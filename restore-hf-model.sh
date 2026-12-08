#!/usr/bin/env bash
# restore-hf-model.sh — restore a Hugging Face model archive created by
# backup-hf-model.sh onto any machine, and verify its integrity offline.
#
# The archive contains a complete HF repo snapshot (config, tokenizer, chat
# template, safetensors shards, MANIFEST.json). After restore, the directory is
# directly usable by transformers/vLLM, or convertible to GGUF with
# llama.cpp's convert_hf_to_gguf.py. GGUF-only archives are directly usable by
# llama.cpp / ollama.
#
# Usage:
#   ./restore-hf-model.sh <archive.7z | archive.7z.001 | dir-with-volumes> <dest-dir> [--fast]
#   --fast   skip SHA-256 verification (size check only)
set -uo pipefail

SRC=""; DEST=""; FAST=0
ARGS=()
while (($#)); do
    case "$1" in
        --fast) FAST=1; shift ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) ARGS+=("$1"); shift ;;
    esac
done
(( ${#ARGS[@]} >= 2 )) || { sed -n '2,20p' "$0"; exit 2; }
SRC="${ARGS[0]}"; DEST="${ARGS[1]}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf '[x] %s\n' "$*" >&2; exit 1; }

command -v 7z >/dev/null || command -v 7za >/dev/null || die "7z missing (dnf install p7zip p7zip-plugins)"

# Resolve the first volume / archive
if [[ -d "$SRC" ]]; then
    first="$(ls "$SRC"/*.7z.001 2>/dev/null | head -1)"
    [[ -n "$first" ]] || die "no *.7z.001 volumes found in $SRC"
    ARCHIVE="$first"
elif [[ "$SRC" == *.7z.001 ]]; then
    ARCHIVE="$SRC"
elif [[ "$SRC" == *.7z ]]; then
    ARCHIVE="$SRC"
else
    die "expected a .7z, a .7z.001, or a directory containing volumes: $SRC"
fi

mkdir -p "$DEST" || die "cannot create $DEST"
log "extracting $(basename "$ARCHIVE") (+volumes) -> $DEST"
7z x -y -o"$DEST" "$ARCHIVE" || die "extraction failed"

# Locate MANIFEST.json and verify
MANIFEST="$(find "$DEST" -maxdepth 3 -name MANIFEST.json | head -1)"
[[ -n "$MANIFEST" ]] || { log "WARNING: no MANIFEST.json found — skipping verification"; exit 0; }
ROOT="$(dirname "$MANIFEST")"
log "verifying $(python3 -c "import json;print(len(json.load(open('$MANIFEST'))['files']))") files from $MANIFEST"

python3 - "$MANIFEST" "$ROOT" "$FAST" << 'PY'
import json, sys, os, hashlib
man, root, fast = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3] == "1"
bad = missing = ok = 0
for f in man["files"]:
    p = os.path.join(root, f["path"])
    if not os.path.isfile(p):
        print(f"  MISSING {f['path']}"); missing += 1; continue
    if os.path.getsize(p) != f["size"]:
        print(f"  SIZE-BAD {f['path']}"); bad += 1; continue
    if f.get("sha256") not in (None, "-") and not fast:
        h = hashlib.sha256()
        with open(p, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 24), b""):
                h.update(chunk)
        if h.hexdigest() != f["sha256"]:
            print(f"  SHA-BAD {f['path']}"); bad += 1; continue
    ok += 1
print(f"verified: {ok} ok, {bad} bad, {missing} missing")
sys.exit(1 if (bad or missing) else 0)
PY
rc=$?
(( rc == 0 )) || die "verification FAILED — archive may be corrupt"

log "restore complete: $ROOT"
log "usage:
  - transformers/vLLM: point at $ROOT (full HF snapshot)
  - llama.cpp GGUF conversion: python3 convert_hf_to_gguf.py $ROOT --outfile model.gguf
  - if the archive contained GGUF quants: llama-cli -m $ROOT/<file>.gguf"
exit 0
