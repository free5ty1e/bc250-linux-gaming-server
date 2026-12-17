#!/usr/bin/env bash
# backup-agent-session.sh — back up the current/most-recent Pi chat session.
#
# Archive contents (max-compression 7z, FIXED filename, rolling 4-set on NAS):
#   sessions/<slug>/<session>.jsonl   raw transcript (the resumable artifact)
#   session-transcript.md             human-readable rendering
#   session-transcript.html           Pi's native HTML export
#
# NAS rotation (oldest first, then copy fresh):
#   <name>.7z → <name>-previous.7z → <name>-previous-1.7z → <name>-previous-2.7z
#
# Usage:
#   ./backup-agent-session.sh [--session-dir DIR] [--agent-dir DIR] [--name NAME]
#     Overrides exist for sandbox testing (never touch the real session dir).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$REPO/config.env" ]] && source "$REPO/config.env"
SESSION_DIR="${PI_CODING_AGENT_SESSION_DIR:-$HOME/.pi/agent/sessions}"
AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
NAME="bc250-server-setup-and-documentation-agent-session-pi"
LOCAL_OUT="$HOME/vr-src/agent-backups"
NAS_DIR="${NAS_MOUNT:-/mnt/primedatapool}/FileSrvData/Ai/bc250-agent-backups"
PI_BIN="$(command -v pi || echo "$HOME/.pi/agent/bin/pi")"

while (($#)); do
    case "$1" in
        --session-dir) SESSION_DIR="$2"; shift 2 ;;
        --agent-dir) AGENT_DIR="$2"; shift 2 ;;
        --name) NAME="$2"; shift 2 ;;
        *) echo "unknown arg $1" >&2; exit 2 ;;
    esac
done

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '[x] %s\n' "$*" >&2; exit 1; }

# ── locate the active session (most recently modified JSONL) ────────────────
# handles both layouts: cwd-slug subdirs (default) and flat (session-dir override)
NEWEST="$(find "$SESSION_DIR" -name '*.jsonl' -type f -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)"
[[ -n "$NEWEST" ]] || die "no *.jsonl sessions found under $SESSION_DIR"
SLUG_DIR="$(basename "$(dirname "$NEWEST")")"
log "session: $NEWEST ($(du -h "$NEWEST" | cut -f1), slug $SLUG_DIR)"

SESSION_ID="$(python3 -c "
import json
with open('$NEWEST') as f:
    for line in f:
        d = json.loads(line)
        if d.get('type') == 'session':
            print(d.get('id', 'unknown')); break
")"

# ── stage: raw JSONL + markdown transcript + HTML export ────────────────────
STAGE="$(mktemp -d)"
mkdir -p "$STAGE/$SLUG_DIR"
cp "$NEWEST" "$STAGE/$SLUG_DIR/"

MD="$STAGE/$SLUG_DIR/session-transcript.md"
python3 - "$NEWEST" "$MD" << 'PY'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
out = ["# Pi session transcript", ""]
with open(src) as f:
    for line in f:
        try:
            d = json.loads(line)
        except json.JSONDecodeError:
            continue
        typ = d.get("type")
        ts = d.get("timestamp", "")[:19].replace("T", " ")
        if typ == "session":
            out += [f"_session {d.get('id','')} — cwd {d.get('cwd','?')} — started {ts}_", ""]
        elif typ == "model_change":
            out += [f"*[{ts}] model → {d.get('provider','')}/{d.get('modelId','')}*", ""]
        elif typ == "message":
            m = d.get("message", {})
            out += [f"## [{ts}] {m.get('role','?').upper()}", ""]
            for part in m.get("content", []):
                pt = part.get("type")
                if pt == "text":
                    out += [part.get("text", ""), ""]
                elif pt == "thinking":
                    out += ["<details><summary>thinking</summary>\n\n"
                            + part.get("thinking", "") + "\n\n</details>", ""]
                elif pt == "toolCall":
                    out += [f"> 🔧 tool `{part.get('name','?')}` — "
                            + json.dumps(part.get("arguments", {}))[:300], ""]
            out += ["---", ""]
open(dst, "w").write("\n".join(out))
print(f"markdown transcript: {dst}")
PY

HTML="$STAGE/$SLUG_DIR/session-transcript.html"
if [[ -x "$PI_BIN" ]]; then
    "$PI_BIN" --export "$NEWEST" "$HTML" >/dev/null 2>&1 \
        && log "HTML export: $HTML" \
        || log "[!] pi --export failed — archive will contain JSONL + markdown only"
else
    log "[!] pi binary not found — skipping HTML export"
fi

# ── max-compression 7z, fixed name ──────────────────────────────────────────
ARC="$LOCAL_OUT/$NAME.7z"
mkdir -p "$LOCAL_OUT"
7z a -t7z -mx=9 -y "$ARC" "$STAGE/$SLUG_DIR" >/dev/null || die "7z failed"
log "archive: $ARC ($(du -h "$ARC" | cut -f1))"

# ── NAS: rolling 4-set rotation, then copy fresh ────────────────────────────
mkdir -p "$NAS_DIR" 2>/dev/null || die "cannot create $NAS_DIR (NAS writable?)"
[[ -w "$NAS_DIR" ]] || die "$NAS_DIR not writable — remount the NAS writable first"
BASE="$NAS_DIR/$NAME"
[ -f "$BASE-previous-1.7z" ] && mv -f "$BASE-previous-1.7z" "$BASE-previous-2.7z" || true
[ -f "$BASE-previous.7z" ]   && mv -f "$BASE-previous.7z"   "$BASE-previous-1.7z" || true
[ -f "$BASE.7z" ]            && mv -f "$BASE.7z"            "$BASE-previous.7z" || true
cp -f "$ARC" "$BASE.7z" || die "NAS copy failed"
log "NAS set: $BASE.7z (fresh) + previous + previous-1 + previous-2"

log "DONE — session $SESSION_ID backed up (slug $SLUG_DIR)"
log "restore: ./restore-agent-session.sh $BASE.7z [target-agent-dir]"
rm -rf "$STAGE"
