#!/usr/bin/env python3
"""Lint .llm-wiki: every [[wikilink]] in index.md and pages/ resolves to a page."""
import sys, os, re
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
wiki = os.path.join(root, ".llm-wiki")
pages = os.path.join(wiki, "pages")
targets = set()
for f in os.listdir(pages):
    targets.add(os.path.splitext(f)[0].lower())
for f in os.listdir(wiki):  # root-level files (SCHEMA.md, index.md, log.md)
    if f.endswith(".md"):
        targets.add(os.path.splitext(f)[0].lower())
missing = []
for f in [os.path.join(wiki, "index.md")] + [os.path.join(pages, f) for f in os.listdir(pages)]:
    for m in re.findall(r"\[\[([A-Za-z0-9_-]+)\]\]", open(f).read()):
        if m.lower() not in targets:
            missing.append(f"{os.path.relpath(f, root)}: [[{m}]]")
if missing:
    print("MISSING wiki pages:")
    for m in missing:
        print(" ", m)
    sys.exit(1)
print("wiki links OK")
