---
updated: 2026-12-08
tags: [radmin, vpn, wine, recovery, rid]
---
# Radmin VPN on Linux (headless boot-time service)

Uses the baptisterajaut/radmin-vpn-linux AppImage (bundles Wine 11.x) with
project patches. **Site values in config.env:** VPN_IP, RADMIN_NETWORK.

## Architecture (why it is built this way)
- The tunnel is owned by `RvControlSvc.exe` (started via `rvpn_launcher.exe`).
  The GUI (`RvRvpnGui.exe`) is **only UI** — its exit must never tear the
  tunnel down. That is why the service runs `run.sh --no-ui` (headless):
  [gpu-compute](gpu-compute.md)-style crashes and Radmin's own auto-updater cannot kill it.
- The AppImage probes sudo with `sudo -v/-nv`, which FAILS with a command-list
  NOPASSWD policy → `/usr/local/libexec/radmin-vpn/sudo` shim (on PATH first)
  rewrites those probes into `sudo -n /usr/bin/true` and forwards real commands
  byte-for-byte. Never pattern-match args: Radmin's own firewall comment is
  "radmin-vpn-linux" (contains "-v").
- Passwordless sudo = **strict allowlist** `/etc/sudoers.d/99-radminvpn`
  (repo: filesystem/home/<user>/bc250-setup/99-radminvpn). Verified complete:
  journal shows every Radmin sudo call is covered.
- `radmin-vpn.service` = **systemd --user unit**, `WantedBy=default.target`,
  `Restart=always`, plus `loginctl enable-linger` → starts at boot WITHOUT
  desktop login. `--no-ui` mode. Desktop icon (`.local/bin/radmin-vpn-gui.sh`)
  opens the GUI on demand in ~0.2 s against the running service (flock
  bring-to-front path); closing the GUI never drops the tunnel.
- Firewall: run.sh re-assigns radminvpn0 to the `trusted` zone at every start
  (runtime, self-healing). No permanent zone XML exists.

## Reading the state
- Service log (UTF-16LE, one file per cycle — it is truncated each start):
  `iconv -f UTF-16LE -t UTF-8 "$HOME/.local/share/radmin-vpn-linux/wineprefix/drive_c/ProgramData/Famatech/Radmin VPN/service.log"`
- Healthy = `RID: <RID>` → `Virtual network adapter ready` → `Connected to
  server (16)` → `Assigned new IP address: <VPN_IP>` → `Connected to <PEER_ID>/'<PEER_NAME>'`.
- `systemctl --user status radmin-vpn` + `ip -4 addr show radminvpn0`.

## Known failure modes (all verified)
1. **GUI exits ~59 s after start** → run.sh treats rc=0 as "user closed window"
   → tears the tunnel down. Cause: Radmin's in-app updater finds a pending
   update, runs its installer, and exits the GUI. Result: ~106 s crash loop
   (255+ restarts/night, hundreds of `RadminVPN_msi_*.txt` logs).
   Fix: headless service (§architecture) + auto-updates OFF (guide §7.6).
2. **Installer completes inside the live prefix** → registration RESET: new RID,
   new VPN IP, `Authorization Failed`. Recovery below (no re-login needed).
3. **`/etc/sudoers.d` mode was 0700** → include silently ignored → "a password is
   required". Fix: `chmod 0755 /etc/sudoers.d`.
4. **util-linux `script` missing** → AppRun falls back to opening a konsole
   ("press enter to close") and the launcher hangs. Fix: user-owned GUI wrapper
   with `RADMIN_IN_TERM=1`, or install `script`.
5. **Radmin "switched off" persists** in the Wine registry (`PowerOn` value) —
   with `--no-ui` the launch dies ("no power button"). Toggle once in the GUI.

## RID / identity recovery (verified 2026-12-07 — recovered without re-login)
The Famatech server maps **RID → VPN IP**. The RID lives in the prefix registry
`HKLM\SOFTWARE\Wow6432Node\Famatech\RadminVPN\1.0\RID` (little-endian hex(b)).
Scripted via `backup-bc250.sh` (identity file) + restore-bc250.sh phase 6 +
guide §7.7. Manual procedure:
1. `systemctl --user stop radmin-vpn.service; sleep 12` (wine exits)
2. Rewrite `"RID"=hex(b):` in `.../wineprefix/system.reg` to the value from
   `filesystem/home/<user>/.local/share/radmin-vpn-linux/radmin-identity.txt`
   (little-endian byte order; python struct.pack('<Q', rid))
3. Start the service; the log must show the old RID, `Connected to server`,
   `Assigned new IP address: <VPN_IP>`, peers reconnecting.
- If the server refuses (device revoked): log in via GUI once, re-join the
  network (config.env RADMIN_NETWORK), verify per guide §7.7.
- The TAP MAC is pinned by `wineprefix/radmin_mac` — keep it stable.

## Updates
- Manual only: stop service → `AppImage --update` → re-check RID → restart.
- NEVER let the in-app updater run inside a live session (caused incidents 1+2).

## Related
[minecraft-bedrock](minecraft-bedrock.md) (the VPN carries remote clients) · [gpu-compute](gpu-compute.md) (don't
wedge the box while the tunnel matters) · [storage-and-backups](storage-and-backups.md) (identity is in
repo-config backups).
