#!/usr/bin/env bash
# restore-agent-session.sh — restore a Pi chat session from a
# backup-agent-session.sh archive into a target Pi agent dir. Validates every
# JSONL line before placing anything. Never overwrites unless --force.
#
# Usage:
#   ./restore-agent-session.sh <archive.7z> [target-agent-dir] [--force]
#   target default: ~/.pi/agent  (pass a SANDBOX agent dir to test safely)
set -uo pipefail

ARC="${1:?usage: $0 <archive.7z> [target-agent-dir] [--force]}"
TARGET="${2:-$HOME/.pi/agent}"
FORCE=0
[[ "${3:-}" == "--force" ]] && FORCE=1

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

[[ -f "$ARC" ]] || die "archive not found: $ARC"
command -v 7z >/dev/null || die "7z missing"

STAGE="$(mktemp -d)"
7z x -y -o"$STAGE" "$ARC" >/dev/null || die "extraction failed"

JSONLS=()
while IFS= read -r f; do JSONLS+=("$f"); done < <(find "$STAGE" -name "*.jsonl" -type f)
((${#JSONLS[@]})) || die "no *.jsonl session files in the archive"

restored=0
for src in "${JSONLS[@]}"; do
    # validate + identify: header line must be a Pi session record with id + cwd
    read -r ID CWD < <(python3 - "$src" << 'PY'
import json, sys
sid = cwd = ""
ok = True
with open(sys.argv[1]) as f:
    for line in f:
        try:
            d = json.loads(line)
        except json.JSONDecodeError:
            print("INVALID-LINE"); sys.exit()
        if d.get("type") == "session" and not sid:
            sid, cwd = d.get("id", ""), d.get("cwd", "")
print(sid, cwd)
PY
)
    [[ "$ID" == "INVALID-LINE" || -z "$ID" ]] && { log "  SKIP $src (not a valid Pi session JSONL)"; continue; }

    # Pi's session-dir slug scheme: cwd /home/c → --home-c--
    SLUG="--$(echo "$CWD" | sed 's|^/||; s|/|-|g')--"
    DEST_DIR="$TARGET/sessions/$SLUG"
    DEST_FILE="$DEST_DIR/$(basename "$src")"
    mkdir -p "$DEST_DIR"

    if [[ -e "$DEST_FILE" && $FORCE -eq 0 ]]; then
        log "  EXISTS $DEST_FILE (--force to overwrite)"
        restored=$((restored+1)); continue
    fi
    cp "$src" "$DEST_FILE"

    # verify: every line parses as JSON after placement
    python3 - "$DEST_FILE" << 'PY'
import json, sys
n = 0
with open(sys.argv[1]) as f:
    for line in f:
        json.loads(line); n += 1
print(f"  VERIFIED {n} JSONL lines parse cleanly")
PY
    log "  RESTORED session $ID -> $DEST_FILE"
    log "         open:  pi --session $ID   (from cwd $CWD, or use --session <path>)"
    log "         html:  pi --export $DEST_FILE out.html"
    restored=$((restored+1))
done

log "restore complete: $restored session file(s) into $TARGET/sessions/"
rm -rf "$STAGE"
