#!/usr/bin/env python3
"""Lint .llm-wiki: markdown links must resolve inside the wiki, and the old
[[wikilink]] syntax must not regress (it renders as broken text on GitHub)."""
import sys, os, re

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
wiki = os.path.join(root, ".llm-wiki")

md_files = []
for dirpath, _dirnames, filenames in os.walk(wiki):
    for fn in filenames:
        if fn.endswith(".md"):
            md_files.append(os.path.join(dirpath, fn))

errors = []
link_re = re.compile(r"\[[^\]]*\]\(([^)]+\.md)\)")
wikilink_re = re.compile(r"\[\[[A-Za-z0-9_-]+\]\]")

for path in md_files:
    rel = os.path.relpath(path, root)
    body = open(path).read()
    for m in wikilink_re.finditer(body):
        errors.append(f"{rel}: legacy wikilink {m.group(0)} — use [text](target.md)")
    for m in link_re.finditer(body):
        target = m.group(1).split("#")[0]
        if target.startswith("http"):
            continue
        resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
        if not os.path.isfile(resolved):
            errors.append(f"{rel}: broken link -> {target}")

# every page must be reachable from the index (orphan check)
index = open(os.path.join(wiki, "index.md")).read()
pages_dir = os.path.join(wiki, "pages")
for fn in os.listdir(pages_dir):
    if fn.endswith(".md") and fn not in index:
        errors.append(f".llm-wiki/index.md: page '{fn}' is not linked from the index (orphan)")

if errors:
    print("wiki lint FAILED:")
    for e in errors:
        print(" ", e)
    sys.exit(1)
print(f"wiki links OK ({len(md_files)} md files)")
