#!/usr/bin/env bash
# backup-hf-model.sh — preserve a Hugging Face model repo in full: download every
# file, verify SHA-256 against HF's LFS oids, write a MANIFEST.json, then pack a
# max-compression 7z (split into volumes) for long-term archival.
#
# Designed for "just in case the online source disappears": the extracted archive
# IS a complete HF repo snapshot (config + tokenizer + safetensors), directly
# usable by transformers/vLLM and convertible to GGUF with llama.cpp's
# convert_hf_to_gguf.py. GGUF repos (e.g. unsloth/GLM-5.3-Flash-GGUF) can be
# archived the same way by passing their repo id.
#
# Usage:
#   ./backup-hf-model.sh <org/repo> [more repos...] [options]
# Options:
#   --dest DIR       base dir (default $HF_ARCHIVE_DIR; files/ and 7z/ live under it)
#   --stage-dir DIR  where downloads land (default $DEST/files). Use a fast local
#                    disk (USB SSD/HDD) as an intermediate when the NAS is the
#                    archive target: --stage-dir /mnt/usb/hf-stage --archive-dir ...
#   --archive-dir DIR  where 7z volumes are written (default $DEST/7z)
#   --clean-stage    delete staged files after a successful, verified archive
#                    (reclaims the intermediate disk; the 7z remains)
#   --mx N           7z compression level. DEFAULT 0 (store) — model weights are
#                    near-incompressible (expect ~0-3% from max compression for
#                    many hours of CPU). Raise it only for text-heavy repos.
#   --vol GB         7z volume size in GB (default 50)
#   --include RE     only download paths matching regex RE (e.g. '^(config|tokenizer)')
#   --fast           skip SHA-256 verification (size check only)
#   --no-archive     download + verify + manifest only, skip 7z
#   --dry-run        list what would be downloaded, total size
# Examples:
#   ./backup-hf-model.sh zai-org/GLM-5.3-Flash
#   ./backup-hf-model.sh zai-org/GLM-5.3 zai-org/GLM-5.3-Flash
#   ./backup-hf-model.sh unsloth/GLM-5.3-Flash-GGUF --mx 0
set -uo pipefail

REPOS=()
_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$_SCRIPT_DIR/config.env" ]] && source "$_SCRIPT_DIR/config.env"
DEST="${HF_ARCHIVE_DIR:-$HOME/hf-archive}"
STAGE_DIR=""
ARCHIVE_DIR=""
CLEAN_STAGE=0
MX=0
VOL=50
INCLUDE=""
FAST=0
NO_ARCHIVE=0
DRY=0

while (($#)); do
    case "$1" in
        --dest) DEST="$2"; shift 2 ;;
        --stage-dir) STAGE_DIR="$2"; shift 2 ;;
        --archive-dir) ARCHIVE_DIR="$2"; shift 2 ;;
        --clean-stage) CLEAN_STAGE=1; shift ;;
        --mx) MX="$2"; shift 2 ;;
        --vol) VOL="$2"; shift 2 ;;
        --include) INCLUDE="$2"; shift 2 ;;
        --fast) FAST=1; shift ;;
        --no-archive) NO_ARCHIVE=1; shift ;;
        --dry-run) DRY=1; shift ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) REPOS+=("$1"); shift ;;
    esac
done
((${#REPOS[@]})) || { sed -n '2,30p' "$0"; exit 2; }

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null || die "curl missing"
command -v 7z >/dev/null || command -v 7za >/dev/null || die "7z missing (dnf install p7zip p7zip-plugins)"
if (( ! DRY )); then
    STAGE="${STAGE_DIR:-$DEST/files}"
    ARCH="${ARCHIVE_DIR:-$DEST/7z}"
    mkdir -p "$STAGE" "$ARCH" "$DEST/logs" 2>/dev/null || \
        die "cannot create $STAGE / $ARCH — if this is the NAS mount, make it writable once:
  sudo mount -o remount,uid=$(id -u),gid=$(id -g) ${NAS_MOUNT:-/mnt/primedatapool}"
    [[ -w "$STAGE" ]] || die "$STAGE not writable by $(id -un)"
    [[ -w "$ARCH" ]] || die "$ARCH not writable by $(id -un)"
else
    STAGE="${STAGE_DIR:-$DEST/files}"
    ARCH="${ARCHIVE_DIR:-$DEST/7z}"
fi

fetch_tree() {  # fetch_tree <repo> -> newline list "path<TAB>size<TAB>sha256-or-"
    local repo="$1" url next
    url="https://huggingface.co/api/models/${repo}/tree/main?recursive=true"
    while [[ -n "$url" ]]; do
        local hdr body
        hdr="$(mktemp)"; body="$(mktemp)"
        curl -sfL --retry 5 -D "$hdr" -o "$body" "$url" || { rm -f "$hdr" "$body"; return 1; }
        python3 - "$body" << 'PY'
import json, sys
for e in json.load(open(sys.argv[1])):
    if e.get("type") != "file":
        continue
    lfs = e.get("lfs") or {}
    print(f'{e["path"]}\t{e.get("size", lfs.get("size", 0))}\t{lfs.get("oid", "-")}')
PY
        next="$(grep -oiP '(?<=<)^.*(?=>; rel="next")' "$hdr" | tail -1)"
        url="$next"
        rm -f "$hdr" "$body"
    done
}

for repo in "${REPOS[@]}"; do
    slug="${repo//\//__}"
    stage="$STAGE/$slug"
    logf="$(dirname "$STAGE")/logs/${slug}_$(date +%Y%m%d_%H%M%S).log"
    exec > >(tee -a "$logf") 2>&1
    log "=== repo $repo ==="

    log "enumerating HF tree..."
    fetch_tree "$repo" > "/tmp/hf-tree-${slug//\//_}.txt" || die "tree enumeration failed for $repo"
    [[ -s "/tmp/hf-tree-${slug//\//_}.txt" ]] || die "empty tree for $repo"
    total_bytes=$(awk -F'\t' '{s+=$2} END{print s+0}' "/tmp/hf-tree-${slug//\//_}.txt")
    n_files=$(wc -l < "/tmp/hf-tree-${slug//\//_}.txt")
    log "$n_files files, $(python3 -c "print(f'{$total_bytes/1e12:.2f} TB' if $total_bytes>=1e12 else f'{$total_bytes/1e9:.1f} GB')")"

    if (( DRY )); then
        awk -F'\t' '{printf "  %10.1f MB  %s\n", $2/1e6, $1}' "/tmp/hf-tree-${slug//\//_}.txt" | head -40
        continue
    fi

    mkdir -p "$stage"
    done_n=0; skip_n=0; fail=0
    while IFS=$'\t' read -r path size sha; do
        [[ -n "$INCLUDE" && ! "$path" =~ $INCLUDE ]] && continue
        out="$stage/$path"
        if [[ -f "$out" && "$(stat -c %s "$out" 2>/dev/null || echo 0)" == "$size" ]]; then
            skip_n=$((skip_n+1))
        else
            # outage-tolerant wait: if the storage target vanished (NAS down),
            # pause up to 30 min before marking the file failed
            waited=0
            while [[ ! -w "$STAGE" && $waited -lt 1800 ]]; do
                (( waited == 0 )) && log "  [!] storage not writable (NAS down?) — waiting..."
                sleep 60; waited=$((waited+1))
            done
            mkdir -p "$(dirname "$out")"
            log "GET $path ($(python3 -c "print(f'{$size/1e9:.2f} GB')"))"
            curl -sfL --retry 8 --retry-delay 10 --retry-all-errors -C - \
                 -o "$out" "https://huggingface.co/$repo/resolve/main/$path" \
                || { log "  DOWNLOAD FAILED: $path"; fail=$((fail+1)); continue; }
        fi
        actual="$(stat -c %s "$out" 2>/dev/null || echo 0)"
        if [[ "$actual" != "$size" ]]; then
            log "  SIZE MISMATCH: $path got=$actual want=$size"; fail=$((fail+1)); continue
        fi
        if [[ "$sha" != "-" && $FAST -eq 0 ]]; then
            got="$(sha256sum "$out" | awk '{print $1}')"
            if [[ "$got" != "$sha" ]]; then
                log "  SHA256 MISMATCH: $path — deleting, will re-fetch next run"
                rm -f "$out"; fail=$((fail+1)); continue
            fi
        fi
        done_n=$((done_n+1))
    done < "/tmp/hf-tree-${slug//\//_}.txt"
    log "downloaded/verified: $done_n, already present: $skip_n, failed: $fail"
    (( fail )) && { log "NOT archiving — fix failures and re-run (it resumes)"; continue; }

    # MANIFEST.json (goes inside the archive) — covers files actually staged;
    # tree entries filtered out (e.g. --include) are recorded as not-downloaded
    # so a partial archive is self-describing and completable later.
    python3 - "$repo" "$stage" "/tmp/hf-tree-${slug//\//_}.txt" "$FAST" "$INCLUDE" << 'PY'
import json, sys, hashlib, os, re, datetime
repo, stage, tree, fast, include = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] == "1", (sys.argv[5] if len(sys.argv) > 5 else "")
pat = re.compile(include) if include else None
files = []
for line in open(tree):
    path, size, sha = line.rstrip("\n").split("\t")
    rec = {"path": path, "size": int(size), "sha256": sha}
    local = os.path.join(stage, path)
    if not os.path.isfile(local):
        rec["status"] = "not-downloaded"
    else:
        if sha == "-" and not fast:
            h = hashlib.sha256()
            with open(local, "rb") as f:
                for chunk in iter(lambda: f.read(1 << 24), b""):
                    h.update(chunk)
            rec["sha256"] = h.hexdigest()
        rec["status"] = "ok"
    files.append(rec)
staged = [f for f in files if f["status"] == "ok"]
json.dump({"repo": repo, "revision": "main", "created": datetime.datetime.now().isoformat(),
           "tool": "backup-hf-model.sh (bc250ChrisDevServer)", "partial": len(staged) != len(files),
           "files": files}, open(f"{stage}/MANIFEST.json", "w"), indent=1)
print(f"manifest written: {len(staged)} staged, {len(files)-len(staged)} filtered/not-downloaded")
PY

    if (( NO_ARCHIVE )); then
        log "--no-archive: staging complete at $stage"
        continue
    fi

    # skip if a complete archive for this slug already exists (idempotent re-runs)
    if ls "$ARCH/${slug}_"*.7z.001 >/dev/null 2>&1; then
        log "archive already exists: $ARCH/${slug}_*.7z.001 — skipping (delete it to force a re-archive)"
        continue
    fi
    log "packing 7z (-mx=$MX store-mode, volumes ${VOL}G) — reading $STAGE, writing $ARCH"
    # write to a .tmp name, rename only on success (interrupted runs leave no
    # half-named archive, so skip-if-exists stays trustworthy)
    ( cd "$STAGE" && 7z a -t7z -mx="$MX" -v"${VOL}g" -y "$ARCH/${slug}_$(date +%Y%m%d).tmp.7z" "$slug" )
    rc=$?
    if (( rc == 0 )); then
        for v in "$ARCH/${slug}_"*.tmp.7z*; do mv "$v" "${v/.tmp.7z/.7z}"; done
        log "archive done: $ARCH/${slug}_$(date +%Y%m%d).7z.001 (+volumes)"
        ls -lh "$ARCH/${slug}_"* | tail -3
        if (( CLEAN_STAGE )); then
            log "--clean-stage: removing $stage"
            rm -rf "$stage"
        fi
    else
        log "7z exited rc=$rc — check volume space (staging kept for re-run)"
    fi
done
log "all requested repos processed"
