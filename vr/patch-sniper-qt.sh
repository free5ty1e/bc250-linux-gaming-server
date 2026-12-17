#!/usr/bin/env bash
# vr/patch-sniper-qt.sh — neutralize the QSslCertificate segfault in Steam's
# Sniper-runtime Qt 5.15.2 that crashes SteamVR's vrmonitor UI when it parses
# certificates against OpenSSL 4.x (Fedora 45+ ships OpenSSL 4.0).
#
# Crash signature: vrmonitor SIGSEGV in QSslCertificate::fromPath/fromData
# (libQt5Network.so.5.15.2, internal frame +0x1003c1) — Qt 5.15.2's
# incomplete OpenSSL 3/4 certificate support. Full backtrace archived in the
# dk2-revive repo: docs/recon/vrmonitor-segv-backtrace.txt
#
# Fix: stub the exported certificate-parsing entry points (fromPath x2,
# fromData) to return an empty certificate list — a 23-byte sret-compatible
# patch. Symbol addresses are resolved via readelf AT RUNTIME, so Sniper
# platform version bumps do not break this script. A pristine .orig-backup is
# kept beside the library; fully reversible. No sudo (the runtime lives in
# the user's home).
#
# NOTE: this suppresses client-certificate parsing for the vrmonitor's web
# calls only; normal HTTPS still works (server certs are handled elsewhere).
#
# Usage:
#   vr/patch-sniper-qt.sh              # status (default)
#   vr/patch-sniper-qt.sh apply        # apply the patch (idempotent)
#   vr/patch-sniper-qt.sh revert       # restore the pristine library
set -uo pipefail

STEAM_DIR="${STEAM_DIR:-$HOME/.local/share/Steam}"
GLOB="$STEAM_DIR/steamapps/common/SteamLinuxRuntime_sniper/sniper_platform_*/files/lib/x86_64-linux-gnu/libQt5Network.so.5.15.2"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf '[x] %s\n' "$*" >&2; exit 1; }

MODE="${1:-status}"
case "$MODE" in apply|revert|status) ;; *) die "usage: $0 [apply|revert|status]" ;; esac

[[ -d "$STEAM_DIR" ]] || die "Steam dir not found: $STEAM_DIR"
# newest Sniper platform wins if several are unpacked
# shellcheck disable=SC2086  # $GLOB expands intentionally (glob + word-split safe here)
LIB="$(ls -t $GLOB 2>/dev/null | head -1)"
[[ -n "${LIB:-}" ]] || die "no Sniper libQt5Network.so.5.15.2 found (is SteamVR installed?)"
log "target: $LIB"

# symbol-driven targets: every exported QSslCertificate fromPath/fromData
mapfile -t TARGETS < <(readelf -sW "$LIB" 2>/dev/null \
    | awk '$4=="FUNC" && $8 ~ /^_ZN15QSslCertificate8from(Path|Data)/ {print $2}')
((${#TARGETS[@]})) || die "no QSslCertificate fromPath/fromData symbols found — unexpected library layout, refusing to guess"

case "$MODE" in
    revert)
        [[ -f "$LIB.orig-backup" ]] || die "no .orig-backup beside $LIB"
        cp -a "$LIB.orig-backup" "$LIB" || die "revert copy failed"
        log "reverted to pristine library ✓"
        ;;
    apply)
        # first-ever pristine copy; never overwrite it with patched bytes
        if [[ ! -f "$LIB.orig-backup" ]]; then
            cp -a "$LIB" "$LIB.orig-backup" || die "backup copy failed"
            log "pristine backup created: $LIB.orig-backup"
        fi
        python3 - "$LIB" "${TARGETS[@]}" << 'PYEOF' || die "patch write failed"
import os, sys
lib, rvas = sys.argv[1], [int(x, 16) for x in sys.argv[2:]]
patch = bytes.fromhex("48c70700000000" "48c7470800000000" "4889f8" "c3")
data = bytearray(open(lib, 'rb').read())
for rva in rvas:
    if bytes(data[rva:rva + len(patch)]) == patch:
        print(f"  0x{rva:x}: already patched")
        continue
    data[rva:rva + len(patch)] = patch
    print(f"  0x{rva:x}: patched")
tmp = lib + ".tmp-patch"
open(tmp, 'wb').write(data)   # atomic-ish: write temp, then rename over
os.replace(tmp, lib)
print("apply complete — launch SteamVR normally")
PYEOF
        ;;
    status)
        python3 - "$LIB" "${TARGETS[@]}" << 'PYEOF'
import os, sys
lib, rvas = sys.argv[1], [int(x, 16) for x in sys.argv[2:]]
patch = bytes.fromhex("48c70700000000" "48c7470800000000" "4889f8" "c3")
data = open(lib, 'rb').read()
n = 0
for rva in rvas:
    ok = bytes(data[rva:rva + len(patch)]) == patch
    n += ok
    print(f"  0x{rva:x}: {'PATCHED' if ok else 'original'}")
backup = "present" if os.path.exists(lib + ".orig-backup") else "MISSING"
print(f"patched {n}/{len(rvas)} targets; .orig-backup: {backup}")
PYEOF
        ;;
esac
log "done"
