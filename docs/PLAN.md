# BC-250 Chris Dev Server — Configuration-as-Code Plan

**Repo:** `/home/c/Documents/code/bc250ChrisDevServer`
**Host:** `bc250a` — AMD BC-250, Fedora Linux 45 (KDE Plasma), kernel 7.3.6-300.fc45.x86_64
**Status:** v1 — created 2026-12-07 by Pi (overnight Radmin/Minecraft stabilization session)

---

## 1. Goal

Turn this repo into the single source of truth for the BC-250 "gaming + local AI +
Minecraft server" box, so that:

1. **Any change we make to the server together** gets captured as files in this repo
   (checked in via git), not just described in prose.
2. A **fresh Fedora 45+ install on a fresh BC-250 drive** can be reproduced with
   minimal effort: community BIOS → Fedora install → VRAM unlock →
   `restore-bc250.sh` → a handful of unavoidable GUI steps.
3. The detailed human-readable guide (the "V-numbered" markdown document) stays in
   sync with reality — every command in it is one we actually ran and verified.

## 2. Repo layout

```
bc250ChrisDevServer/
├── README.md                  ← START HERE: fresh BC-250 walkthrough (BIOS, VRAM,
│                                Fedora install, restore, manual GUI steps, verify)
├── backup-bc250.sh            ← copies live server config files INTO filesystem/
│                                (manifest-driven; sudo optional, degrades cleanly)
├── restore-bc250.sh           ← configures a fresh install FROM filesystem/: package
│                                installs, users, systemd units, Radmin, Minecraft,
│                                firewall, VRAM cmdline, verification
├── manifest.txt               ← canonical file list: path|mode|owner|description
├── filesystem/                ← the backed-up files, in real filesystem-relative
│   │                             layout (etc/…, usr/…, home/c/…, boot/…)
│   └── …
└── docs/
    ├── PLAN.md                ← this file
    └── AMD BC-250 Optimal OS, Gaming & Local AI Setup Guide (V42).md
                               ← the detailed living guide (moved from
                                 ~/Downloads; repo copy is canonical from now on)
```

## 3. The maintenance loop (every time we change the server)

```
make change on bc250a
   → update docs/…Guide (V##).md          (what/why + exact commands)
   → run ./backup-bc250.sh                (refresh filesystem/ + captured-manifest)
   → update manifest.txt if new files were touched
   → git add -A && git commit -m "what changed and why"
```

If a change touched packages (`dnf install …`) or one-off commands, those must be
added to `restore-bc250.sh` in the same commit. The rule: **if a fresh install
wouldn't get it, the repo doesn't have it.**

## 4. Backup script — design

`backup-bc250.sh` (run as user `c` from the repo root):

1. Reads `manifest.txt` — one file per line: `path|mode|owner|note`.
2. For each path:
   - readable as `c` → copy bytes into `filesystem/<abs-path-minus-leading-/>'`,
     record actual `stat` mode+owner in `filesystem/captured-manifest.txt`.
   - not readable, but `sudo -n` works → fetch via `sudo cat`.
   - not readable and no passwordless sudo → record
     `ROOT-NEEDED` in a `backup-warnings.txt` (these files are few: sudoers,
     some firewalld zone details; the owner runs the script from a terminal to
     complete them).
3. Always (re)generates the Radmin identity file
   `filesystem/home/c/.local/share/radmin-vpn-linux/radmin-identity.txt`
   (RID, MAC, expected IP) — this is what makes the RID-loss recovery scripted.
4. Snapshots live service state (`systemctl is-enabled/is-active` for the units,
   user units, linger, firewalld zone assignments) into
   `filesystem/captured-system-state.txt` for restore-time verification.
5. Prints a summary; exits non-zero if any manifest file was skipped.

**Deliberately NOT versioned (secrets / huge / machine-local):**

| Excluded | Why |
|---|---|
| `~/.local/share/radmin-vpn-linux/wineprefix/` | 600 MB+ Wine prefix; contains account session data. Only the tiny `radmin-identity.txt` is kept. |
| Minecraft `worlds/`, backups on `primedatapool` | World data lives on the NAS with its own backups. |
| `~/Apps/RadminVPN-Linux-x86_64.AppImage` | 186 MB; restore script re-downloads the pinned release. |
| Bedrock `bedrock_server` binaries (~100 MB zip) | Restore script re-downloads the pinned Mojang zip (URL in script). |
| SSH keys, `.Xauthority`, browser profiles, wallets | Secrets — never in git. |

## 5. Restore script — design

`restore-bc250.sh` (run as user `c`; uses `sudo` for privileged steps; idempotent —
safe to re-run; `--dry-run` supported):

| Phase | What it does |
|---|---|
| 0 Preflight | Fedora 45+ check, repo layout check, sudo availability, network check. |
| 1 Packages | `dnf install` the full package set (tmux, unzip, p7zip, python3, firewalld, fuse, `/usr/bin/script` provider, git, curl, …). |
| 2 Users & dirs | `minecraft` system user, `/opt/bedrock-*`, `/opt/minecraft`, NAS mount dirs, ownership. |
| 3 Bedrock servers | Download pinned BDS zip → unzip to both instances → `chmod +x` → copy repo `server.properties` (ports/transport/lan-visibility already correct). |
| 4 System config | Restore every `filesystem/` file to its real path with recorded mode/owner. Special cases: `/etc/fstab` = merge-not-overwrite; `/etc/default/grub` = merge-not-overwrite; `acpi_override.cpio` → `/boot/`. |
| 5 Kernel (VRAM unlock) | `grubby --update-kernel=ALL --args="ttm.pages_limit=4194304 ttm.page_pool_size=4194304 amdgpu.gttsize=15360"` (idempotent). |
| 6 Radmin VPN | Install AppImage (copy or download), strict sudoers + shim, launchers, headless `radmin-vpn.service` (user unit), `loginctl enable-linger c`, restore Radmin identity (RID/MAC) if the wine prefix is fresh, then start + wait for `26.x` IP. |
| 7 Minecraft services | Install + enable `bedrock-survival.service` / `bedrock-creative.service`, start, verify both console ports answer. |
| 8 Verify | One page of green/red checks: services active, tmux sessions alive, TCP 19132/19134 answering HTTP on LAN **and** VPN IP, `radminvpn0` has `26.x/8` + route, firewalld zone of `radminvpn0` = trusted, kernel cmdline has VRAM args. |
| 9 Manual steps | Prints the short list that genuinely needs a human: Radmin GUI login (only if "Authorization Failed"), auto-update toggle OFF, KDE wallet choice, SDDM autologin choice. |

## 6. Known gaps / open items (as of this plan's creation)

- [x] Radmin crash-loop root-caused (auto-updater) and fixed via headless service — see guide §7.
- [x] RID/registration loss recovery scripted (`radmin-identity.txt` + restore phase 6);
      executed successfully on 2026-12-07 (identity recovered without re-login).
- [x] Auto-update mitigations layered (registry toggles written+flushed, staged updater
      quarantined, **user disabled auto-updates in the GUI 2026-12-07**).
- [x] Desktop gaming installed & verified (2026-12-07): Steam (native RPM, RPM Fusion),
      RetroArch 1.22.2 (user flatpak), Minecraft Bedrock client mcpelauncher 1.8.5
      (user flatpak, awaiting user's Google sign-in). Automated in restore phase 1.
- [x] Automated no-client validation (`validate-bc250.sh`, guide §13): 14 PASS / 0 FAIL;
      NetherNet signaling verified on loopback/LAN/VPN for both instances; mDNS
      multicast verified across the VPN tunnel.
- [x] LAN-discovery investigation (guide §13.1): no observable announcement under
      transport=nethernet; documented manual-Add-Server paths + raknet fallback.
- [ ] **Minecraft Bedrock on this machine** — licensing resolved in guide §12.1:
      mcpelauncher needs the Google Play edition (user owns the Windows/Microsoft
      Store SKU instead). Chosen path pending user decision: (a) stream licensed
      Windows client via Sunshine+Moonlight (Moonlight 6.2.0 installed; peer
      <PEER_VPN_IP> already advertises NVStream — confirm it's the Windows box),
      (b) APK import from an Android device owning the game, or (c) ~$7 Google Play
      purchase. Real-client LAN/VPN join test follows whichever path is chosen.
- [ ] Exact Minecraft client error text from the user's earlier attempt — needs
      `sudo -u minecraft tmux capture-pane` (morning checklist) or user recollection.
- [ ] `util-linux script` binary missing on this box → AppRun konsole fallback bug
      documented; GUI wrapper avoids it; restore phase 1 installs the provider.
- [ ] ~200 stale `/tmp/.mount_Radmin*` FUSE mounts need sudo to clean (morning checklist).
- [ ] Decision: keep `transport=nethernet` (new default) vs switch to `transport=raknet`
      if real-client LAN discovery proves important (guide §13.1 fallback).
- [x] Power management: `minecraft-stack.sh on|off|status` (BC-250 idles ~80 W;
      serving can move to a ~24 W laptop; VPN included in the switch).
- [x] Model preservation: `backup-hf-model.sh` (resumable full-repo download,
      SHA-256 vs HF LFS oids, MANIFEST.json, 7z store-mode volumes) +
      `restore-hf-model.sh` (offline restore + verify). GLM-5.3 (0.76 TB) and
      GLM-5.3-Flash (0.33 TB) are the first targets; dest from config.env.
- [x] Site-specific values extracted to `config.env` (gitignored) +
      `config.env.example`; docs/snapshots sanitized for public sharing.
- [ ] Publish to GitHub as a public repo (fresh sanitized single-commit history;
      full local history kept on `private-history` branch, never pushed).
- [ ] Full restore test on a clean disk/VM (user has VirtualBox selftest logs from
      2026-12-07 — extend those into a repeatable restore test).
- [ ] SDDM auto-login + KDE wallet blank-password decision (README Part 5) — user choice.

## 7. Conventions

- Guide versions: bump the V-number only when restructured; otherwise update in place.
- Commits: imperative mood, one logical change, e.g. `radmin: switch to headless boot service after updater root-cause`.
- Every script must run with `bash -n` clean and `shellcheck` clean when shellcheck is installed.
- No secrets in the repo, ever (that includes Radmin account email in identity file — RID only).
