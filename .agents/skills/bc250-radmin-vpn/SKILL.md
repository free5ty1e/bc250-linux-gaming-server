---
name: bc250-radmin-vpn
description: Operate and repair the headless Radmin VPN on the BC-250 (service, sudo shim, RID/IP identity recovery, updater failure modes). Use when the VPN is down, loops, changed IP, asks for a password, or when managing Radmin updates.
---

# Radmin VPN operations (BC-250)

Read `.llm-wiki/pages/radmin-vpn.md` FIRST — it carries the full architecture,
verified failure modes and the RID recovery procedure. Essentials:

- Service: `systemctl --user status radmin-vpn` (headless `--no-ui`, boots via
  linger). Desktop GUI on demand: `~/.local/bin/radmin-vpn-gui.sh` (0.2 s,
  bring-to-front; closing it never drops the tunnel).
- Service log is UTF-16LE and truncated each start:
  `iconv -f UTF-16LE -t UTF-8 "$HOME/.local/share/radmin-vpn-linux/wineprefix/drive_c/ProgramData/Famatech/Radmin VPN/service.log"`
- Never run the AppImage as root (separate Wine prefix/identity). Never let the
  in-app updater run in a live session (caused the crash loop + RID reset).
- Identity (RID→IP) recovery: stop service → rewrite `"RID"=hex(b):` in
  `~/.local/share/radmin-vpn-linux/wineprefix/system.reg` from
  `filesystem/home/<user>/.local/share/radmin-vpn-linux/radmin-identity.txt`
  (little-endian) → start → expect old IP + peers in the log.
- Sudo shim: `/usr/local/libexec/radmin-vpn/sudo` rewrites `sudo -v/-nv` probes;
  allowlist `/etc/sudoers.d/99-radminvpn` must be 0440 root:root, and
  `/etc/sudoers.d` must be 0755.
- In-app updates: manual only — stop service, `AppImage --update`, re-check RID.
