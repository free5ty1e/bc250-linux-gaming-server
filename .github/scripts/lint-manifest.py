#!/usr/bin/env python3
"""Lint manifest.txt: format, mode/owner sanity, .example coverage for gitignored files."""
import sys, os, re
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
errors, warnings = [], []
seen = set()
gitignored = {"/etc/fstab", "/home/c/.local/share/radmin-vpn-linux/radmin-identity.txt"}
# note: radmin_mac is intentionally TRACKED (stable hardware anchor, not personal)
for ln, line in enumerate(open(os.path.join(root, "manifest.txt")), 1):
    line = line.rstrip("\n")
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    parts = line.split("|")
    if len(parts) != 4:
        errors.append(f"line {ln}: expected 4 |-separated fields, got {len(parts)}")
        continue
    path, mode, owner, note = (p.strip() for p in parts)
    if not path.startswith("/"):
        errors.append(f"line {ln}: path must be absolute: {path}")
    if path in seen:
        errors.append(f"line {ln}: duplicate path {path}")
    seen.add(path)
    if not re.fullmatch(r"[0-7]{3,4}", mode):
        errors.append(f"line {ln}: bad mode {mode!r}")
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*:[a-z_][a-z0-9_-]*", owner):
        errors.append(f"line {ln}: bad owner {owner!r}")
    # files that are gitignored must ship an .example twin
    base = os.path.join(root, "filesystem", path.lstrip("/"))
    if os.path.isfile(base + ".example"):
        continue  # example covers it
    if path in gitignored:
        errors.append(f"line {ln}: gitignored site file has no .example twin: {path}")
for e in errors:
    print("ERROR:", e)
for w in warnings:
    print("WARN:", w)
sys.exit(1 if errors else 0)
