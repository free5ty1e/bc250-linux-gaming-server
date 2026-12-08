# **AMD BC-250 Optimal OS, Gaming & Local AI Setup Guide (V42)**

Reproducible guide for **Fedora Linux 45 (KDE Plasma)** on the AMD BC-250 (`bc250a`),
covering: dual Minecraft Bedrock Dedicated Servers (Survival **Embermarsh** 19132 +
Creative **SandyboxAlpha** 19134) on BDS 1.26.66.1 with **NetherNet** transport,
**Radmin VPN as a headless boot-time service** (passwordless, crash-loop-proof),
firewalld zone mapping, tiered swap for local AI, and Ollama Vulkan inference.

> **V42 changes (2026-12-07, overnight session):** Radmin crash-loop root-caused
> (auto-updater kills the GUI 59 s after every launch → tunnel torn down every
> 1 m 41 s, 255+ restarts/night). Radmin is now a **headless boot-time systemd user
> service** with the GUI on demand. The 2.1.4951.1 → 2.1.4952.2 auto-update reset the
> device registration (RID) and VPN IP; **recovered without re-login by restoring the
> RID** (procedure in §7.7, scripted via the repo's identity file). All commands below
> were executed and verified on this machine. Configuration is now managed as code in
> the repo this document lives in (`backup-bc250.sh` / `restore-bc250.sh`, see `docs/PLAN.md`).

---

## **1. Prerequisites & Service User Setup**

```sh
sudo dnf install -y git tmux unzip tar gzip curl zip p7zip p7zip-plugins python3 \
    fuse fuse-libs policycoreutils-python-utils
# 'script' (util-linux) may be split out on F45 — install whatever provides it:
sudo dnf install -y /usr/bin/script || sudo dnf install -y util-linux || true

sudo id -u minecraft >/dev/null 2>&1 || sudo useradd -r -m -d /opt/minecraft -s /bin/bash minecraft
sudo mkdir -p /opt/bedrock-survival /opt/bedrock-creative /usr/local/bin /usr/local/libexec/radmin-vpn
sudo mkdir -p /mnt/primedatapool/FileSrvData/Games2026/MinecraftBedrockServer/minecraft-bedrock-server-backups/backups
sudo mkdir -p /mnt/primedatapool/FileSrvData/Games2026/MinecraftBedrockServer/minecraft-bedrock-server-backups/backups-creative
sudo chown -R minecraft:minecraft /opt/bedrock-survival /opt/bedrock-creative /opt/minecraft
sudo chown -R minecraft:minecraft /mnt/primedatapool/FileSrvData/Games2026/MinecraftBedrockServer
```

## **2. Install Bedrock Dedicated Server Binaries (1.26.66.1)**

```sh
cd /tmp
wget -O /tmp/bedrock-server-linux.zip "https://minecraft.azureedge.net/bin-linux/bedrock-server-1.26.66.1.zip"
sudo unzip -qo /tmp/bedrock-server-linux.zip -d /opt/bedrock-survival
sudo unzip -qo /tmp/bedrock-server-linux.zip -d /opt/bedrock-creative
sudo chmod +x /opt/bedrock-survival/bedrock_server /opt/bedrock-creative/bedrock_server
sudo chown -R minecraft:minecraft /opt/bedrock-survival /opt/bedrock-creative
```

## **3. Pre-Launch Backup Script (/usr/local/bin/bedrock-backup.sh)**

Archives worlds + configs to the NAS before each server start. Content is versioned
in the repo at `filesystem/usr/local/bin/bedrock-backup.sh` (identical to V41 §3 —
survival → `backups/`, creative → `backups-creative/`, tar.gz timestamped).

```sh
sudo cp filesystem/usr/local/bin/bedrock-backup.sh /usr/local/bin/bedrock-backup.sh
sudo chown root:root /usr/local/bin/bedrock-backup.sh && sudo chmod 0755 /usr/local/bin/bedrock-backup.sh
```

## **4. server.properties — Verified Live Values**

Two instances, **NetherNet transport** (BDS 1.26.66.1 default): a single dual-stack
**TCP** socket on `server-port` carries an HTTP signaling handshake; gameplay then
flows over a negotiated **UDP** connection (WebRTC). Key consequences:

- Clients connect by **TCP** to `server-port` (19132 / 19134) — not the old RakNet UDP.
- `server-udp-ports` constrains the UDP ports used for gameplay negotiation.
- `enable-lan-visibility=true` only on **one** instance (Embermarsh) so two servers
  don't fight over LAN discovery; SandyboxAlpha is added manually.

| Property | Embermarsh (survival) | SandyboxAlpha (creative) |
|---|---|---|
| `server-port` / `server-portv6` | 19132 / 19133 | 19134 / 19135 |
| `transport` | nethernet | nethernet |
| `enable-lan-visibility` | **true** | **false** |
| `server-udp-ports` | 19132 | 19134 |
| `level-name` | Embermarsh | SandyboxAlpha |
| `gamemode` / `online-mode` / `allow-list` | survival / true / false | creative / true / false |

Restore from repo (files are canonical):

```sh
sudo cp filesystem/opt/bedrock-survival/server.properties  /opt/bedrock-survival/server.properties
sudo cp filesystem/opt/bedrock-creative/server.properties /opt/bedrock-creative/server.properties
sudo chown minecraft:minecraft /opt/bedrock-{survival,creative}/server.properties
```

To read a server console (servers run as `minecraft`, tmux socket is per-user):

```sh
sudo -u minecraft tmux -L bedrock-survival  capture-pane -p -t survival -S -400 | tail -60
sudo -u minecraft tmux -L bedrock-creative capture-pane -p -t creative -S -400 | tail -60
```

## **5. Systemd Units (verified live versions)**

Both units: `Type=forking` + tmux, `UMask=0027`, pre-launch backup via
`ExecStartPre=+` (root escape so it can write the NAS), `TimeoutStopSec=90`, creative
ordered after survival. Repo copies are canonical:

```sh
sudo cp filesystem/etc/systemd/system/bedrock-survival.service  /etc/systemd/system/
sudo cp filesystem/etc/systemd/system/bedrock-creative.service /etc/systemd/system/
sudo chown root:root /etc/systemd/system/bedrock-*.service && sudo chmod 0644 /etc/systemd/system/bedrock-*.service
sudo systemctl daemon-reload
sudo systemctl enable --now bedrock-survival.service bedrock-creative.service
```

Verified at boot 2026-12-06 20:22: both units started automatically with successful
pre-launch backups (105 MB / 21 MB archives on the NAS).

## **6. Firewall (firewalld) — Verified Live Mapping**

| Interface | Zone | Notes |
|---|---|---|
| `enp4s0` (LAN, DHCP <LAN_IP>) | `FedoraWorkstation` (default) | allows 1025-65535 tcp/udp → Minecraft LAN clients OK |
| `radminvpn0` (Radmin TAP, <VPN_IP>/8) | `trusted` | accepts all — **re-applied at every Radmin start by run.sh** (runtime, self-healing) |
| `docker0` | `docker` | docker-desktop |

No permanent zone XML exists for `radminvpn0` (interface only exists while Radmin
runs). The headless service re-assigns the zone on every start. To make it permanent
once the interface is up:

```sh
sudo firewall-cmd --zone=trusted --add-interface=radminvpn0 --permanent 2>/dev/null || true
sudo firewall-cmd --reload && firewall-cmd --get-active-zones
```

## **7. Radmin VPN — Headless Boot-Time Architecture (the important one)**

### **7.1 Why this architecture (failure history, verified 2026-12-06/07)**

1. **The auto-updater kills the GUI.** `RvRvpnGui.exe` checks for updates ~59 s after
   start; with a pending update it runs the installer and **exits cleanly (code 0)**.
   run.sh treats rc=0 as "user closed the window" and tears the whole tunnel down.
   Result observed: a **1 m 41 s crash loop, 255+ restarts overnight**, with the
   installer launched (and killed) on every cycle — hundreds of
   `RadminVPN_msi_*.txt` logs in `ProgramData/Famatech/Radmin VPN/`.
2. **A completed update resets the Wine registration.** When the 2.1.4952.2 installer
   finally ran to completion inside the live prefix, the device **RID changed**
   (<RID> → <NEW_RID>), the VPN IP changed (<VPN_IP> → <TEMP_VPN_IP>) and the
   service logged **"Authorization Failed"**.
3. **Headless fixes 1; identity restore fixes 2.** The tunnel is owned by
   `RvControlSvc.exe` (started via `rvpn_launcher.exe`); the GUI is only UI. Running
   `run.sh --no-ui` blocks on the service process and never tears down on GUI events
   (verified: >6 h stable headless vs. 106 s with GUI).

### **7.2 Passwordless sudo — strict allowlist (never `NOPASSWD: ALL`)**

`/etc/sudoers.d/99-radminvpn` (0440 root:root — versioned seed at
`filesystem/home/c/bc250-setup/99-radminvpn`) allows exactly the commands the
AppImage's `run.sh`/`lib.sh` need, and **nothing else**:

```sh
sudo cp filesystem/home/c/bc250-setup/99-radminvpn /etc/sudoers.d/99-radminvpn
sudo chown root:root /etc/sudoers.d/99-radminvpn && sudo chmod 0440 /etc/sudoers.d/99-radminvpn
sudo chmod 0755 /etc/sudoers.d   # must be 0755 or include silently fails
sudo visudo -c
```

Cmnd_Alias covers: `true`, `modprobe tun`, the fixed `ip link/addr/route/maddr` set
for `radminvpn0`, the two `sysctl` rp_filter/accept_local knobs,
`nmcli device set radminvpn0 managed no`, `firewall-cmd --state`,
`--get-zone-of-interface=radminvpn0`, `--zone=trusted --change-interface=radminvpn0`,
`--zone=trusted --remove-interface=radminvpn0`, `nft list chains`,
`nft -a list chain inet firewalld *`, `nft delete rule … handle *`,
the two `iptables -D INPUT -i radminvpn0 … radmin-vpn-linux` deletes, and `dmesg`.
Every sudo call Radmin makes (verified via journal over 90 min) is covered; anything
else stays password-protected.

### **7.3 The sudo shim — why it exists**

`AppRun` primes credentials with `sudo -v` and runs a keep-alive `sudo -nv` loop.
With command-list NOPASSWD (vs `NOPASSWD: ALL`) those **validation probes still fail**
(the allowlist permits `/usr/bin/true`, not "validate my timestamp"). The shim at
`/usr/local/libexec/radmin-vpn/sudo` (0755) sits first on PATH and:

- translates `sudo -v` / `sudo -nv` / combined-flag variants into
  `sudo -n /usr/bin/true` (a real, allowed no-op), and
- forwards every real command byte-for-byte (it strips only `-A`/`-p`/`-n`).
  It never pattern-matches arguments — Radmin's own firewall comment is
  `radmin-vpn-linux`, which contains `-v`.

```sh
sudo cp filesystem/usr/local/libexec/radmin-vpn/sudo /usr/local/libexec/radmin-vpn/sudo
sudo chown root:root /usr/local/libexec/radmin-vpn/sudo && sudo chmod 0755 /usr/local/libexec/radmin-vpn/sudo
```

(`RVPN_SHIM_DEBUG=1` appends each call to `/tmp/radmin-sudo-shim.log`.)

### **7.4 Headless boot-time user service**

Files (all in the repo): `~/bc250-setup/radmin-vpn-headless.sh` (launcher:
`--no-ui`, sets `PATH` with the shim first + `SUDO_ASKPASS=/bin/true` +
`RADMIN_IN_TERM=1`), and `~/.config/systemd/user/radmin-vpn.service`
(`WantedBy=default.target`, `After=network-online.target`, `Restart=always`,
`StartLimitIntervalSec=0`, `ExecStop=AppImage --quit`).

```sh
cp filesystem/home/c/bc250-setup/radmin-vpn-headless.sh ~/bc250-setup/radmin-vpn-headless.sh && chmod 0755 ~/bc250-setup/radmin-vpn-headless.sh
cp filesystem/home/c/.config/systemd/user/radmin-vpn.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now radmin-vpn.service
sudo loginctl enable-linger c          # user manager (and the VPN) starts at boot, no login needed
loginctl show-user c | grep Linger     # expect Linger=yes
```

Wait ~45 s, then verify: `ip -4 addr show radminvpn0` shows `<VPN_IP>/8`,
`ip route` shows `26.0.0.0/8 dev radminvpn0`, service.log shows
`Connected to server (16)` (see §7.7 for reading it).

### **7.5 GUI on demand (desktop icon)**

`~/.local/bin/radmin-vpn-gui.sh` (0755) runs the AppImage with `RADMIN_IN_TERM=1`:
if the headless service holds the session lock, AppRun just launches a second
`RvRvpnGui.exe` attached to the running wineserver ("bring window to front") and
exits 75 in ~0.2 s. Closing that window does **not** affect the tunnel.

> **Do not use `/usr/local/bin/radmin-vpn-launch.sh` (or the plain AppImage) for the
> icon on this machine:** without util-linux `script` (missing on this F45 install),
> AppRun falls back to opening a **konsole window with a "press enter to close"
> prompt** and the launcher hangs. Either install the `script` provider
> (`sudo dnf install -y /usr/bin/script`) or keep the wrapper. Both desktop entries
> (`~/Desktop/Radmin-VPN.desktop`, `~/.local/share/applications/radmin-vpn.desktop`)
> already point at the wrapper.

### **7.6 Auto-update mitigation (layered)**

The updater is what caused the crash loop and the registration reset. Layers:

1. **GUI toggle (user action, 10 seconds):** open the Radmin window →
   Options/Settings → uncheck **automatic updates**. (A `on_AutoUpdateSave` Qt slot
   exists in the GUI; the checkbox is the supported way.)
2. **Registry toggles already written** (harmless if redundant):
   `HKCU\Software\Famatech\Radmin VPN\ui\AutoUpdate=dword:0` and
   `AutoUpdateChecked=dword:0` via the bundled wine's `reg add`.
3. **Staged updater quarantined:** the 55 MB
   `AppData\Local\Famatech\Radmin VPN\Radmin_VPN_2.1.4952.2.exe` was moved to
   `~/bc250-setup/radmin-updater-quarantine/` — an auto-update attempt must
   re-download first.
4. **Optional host-level block (needs sudo, morning checklist):** drop
   `download.radmin-vpn.com` in `/etc/hosts` (127.0.0.1) — the app's manual
   `./run.sh --update` uses the same host, so un-comment it around intentional
   updates.
5. **Manual update procedure when wanted:** stop the user service, then
   `RADMIN_IN_TERM=1 ~/Apps/RadminVPN-Linux-x86_64.AppImage --update` (run.sh
   upgrades in place, keeps prefix), then re-check the RID (§7.7) and restart the
   service.

### **7.7 Identity: RID / MAC / IP — and the recovery procedure**

The Radmin cloud knows this device by **RID** (registry
`HKLM\SOFTWARE\Wow6432Node\Famatech\RadminVPN\1.0\RID`) and maps it to the VPN IP
(**<VPN_IP>**). The TAP MAC is pinned by
`~/.local/share/radmin-vpn-linux/wineprefix/radmin_mac` (`02:63:e9:de:2e:a6`).
The repo stores all three in
`filesystem/home/c/.local/share/radmin-vpn-linux/radmin-identity.txt`
(regenerated on every backup).

**Diagnose:** the live service log (UTF-16LE) tells you everything:

```sh
iconv -f UTF-16LE -t UTF-8 "$HOME/.local/share/radmin-vpn-linux/wineprefix/drive_c/ProgramData/Famatech/Radmin VPN/service.log" | tail -20
```

Healthy looks like: `RID: <RID>` … `Virtual network adapter ready` …
`Connected to server (16)` … `Assigned new IP address: <VPN_IP>` …
`Connected to <PEER_ID_1>/'<FRIENDS-DESKTOP>' via TcpRelay/outgoing`.

Broken looks like a **different `RID:`** and/or `Authorization Failed`.

**Recovery (verified working, no re-login needed):** stop the user service, wait for
wine processes to exit, flip the RID back to the identity file's value in the prefix
registry, then start the service and watch the log:

```sh
systemctl --user stop radmin-vpn.service; sleep 12
REG="$HOME/.local/share/radmin-vpn-linux/wineprefix/system.reg"
OLD_HEX=$(python3 -c "import struct;print(','.join(f'{b:02x}' for b in struct.pack('<Q',$(grep -oP '(?<=^RID=)\d+' filesystem/home/c/.local/share/radmin-vpn-linux/radmin-identity.txt))))")
sed -i "s/^\"RID\"=hex(b):[0-9a-f,]*/\"RID\"=hex(b):${OLD_HEX}/" "$REG"
grep -n '"RID"' "$REG"
systemctl --user start radmin-vpn.service
```

The next service start logs `RID: <RID>` → `Connected to server (16)` →
`Assigned new IP address: <VPN_IP>`. If the server ever refuses (server-side
device revocation), log in once via the GUI (§7.6 toggle first!) and re-join
**<RADMIN_NETWORK>**; peer IDs then rebind server-side.

### **7.8 Troubleshooting table (all findings verified on this host)**

| Symptom | Cause | Fix |
|---|---|---|
| VPN up then dies every ~106 s | GUI auto-update exit (rc 0) → run.sh teardown | headless service (§7.4) + §7.6 |
| `sudo: a password is required` from AppRun | NOPASSWD is command-list; `sudo -v/-nv` probes fail | shim on PATH (§7.3) |
| sudoers file "parsed OK" but ignored | `/etc/sudoers.d` mode was 0700 | `chmod 0755 /etc/sudoers.d` |
| Launcher opens a konsole and hangs | util-linux `script` missing → AppRun terminal fallback | GUI wrapper (§7.5) or install `script` |
| `Error: sudo NOPASSWD is not active` in launcher | allowlist file absent/overwritten | §7.2 |
| `[!] Radmin is switched off` | persists power state in prefix (`PowerOn` reg) | click power button once in GUI; then stays on |
| Different VPN IP / `Authorization Failed` | registration reset (installer ran in live prefix) | §7.7 RID restore |
| `VPN IP:` stale `<TEMP_VPN_IP>` secondary | old IP cached in registry after restore | self-heals next full restart; or `ip addr del` as root |
| ~200 stale `/tmp/.mount_Radmin*` | FUSE mounts leaked by killed AppImages | `sudo bash -c 'for m in /tmp/.mount_Radmin*; do umount -l "$m"; done; rm -rf /tmp/.mount_Radmin*'` |
| `Error running `/tmp/tmux-1000/…` permission | tmux sockets are per-user; servers run as `minecraft` | read via `sudo -u minecraft tmux …` (§4) |
| plasmashell/kwin SIGSEGV at ~01:00 | unrelated desktop crash (Dec 6/7); kwin restarted | cosmetic; restart Plasma if widgets misbehave |

## **8. Minecraft client connectivity (NetherNet, verified probes)**

- Signaling is **HTTP on TCP**: both `<VPN_IP>:19132/19134` **and**
  `<LAN_IP>:19132` answer `HTTP/1.1 404` to `GET /` (verified) — i.e. the
  full VPN path and LAN path to both servers work while the VPN is up.
- Gameplay UDP is negotiated per-connection (WebRTC/ICE); the host firewall must not
  filter the tunnel — zone `trusted` on `radminvpn0` handles that (§6).
- **Client recipes:**
  - Same LAN: Friends tab → Embermarsh appears (lan-visibility). SandyboxAlpha:
    Play → Servers → Add Server `<LAN_IP>` port `19134`.
  - Remote via Radmin VPN: Add Server `<VPN_IP>` port `19132` (survival) /
    `19134` (creative). The client device must be inside **<RADMIN_NETWORK>**
    and its own Radmin VPN connected.
- If a client errors ("Unable to connect to world"): check the VPN is up **on both
  ends** (the Dec 6/7 failure was bc250a's crash loop), then read the server console
  (§4) for the handshake attempt.

## **9. Tiered Swap & Large LLM Memory (Btrfs NOCOW swapfile)**

Unchanged from V41 — 64 GiB `/swapfile.ai` with `chattr +C`, priority 10
(`swapon --show`, fstab entry present and verified on this host).

## **10. Local AI Inference: Ollama (Vulkan) / LM Studio / llama.cpp**

Unchanged from V41 — `/etc/systemd/system/ollama.service.d/override.conf`
(`OLLAMA_HOST=0.0.0.0:11434`, `OLLAMA_VULKAN=1`, `OLLAMA_IGPU_ENABLE=1`,
`OLLAMA_KEEP_ALIVE=-1`, `OLLAMA_FLASH_ATTENTION=1`).

## **12. Desktop gaming on the BC-250 (installed 2026-12-07)**

All three apps verified installed and working on this box. Restore script phase 1
installs all of them (Steam via RPM Fusion; the other two as **user flatpaks**, no
root needed).

| App | Install | Verified |
|---|---|---|
| **Steam** | native RPM, RPM Fusion `nonfree-steam` repo: `sudo dnf install -y steam steam-devices gamemode` (repo already enabled here; `gamemode` 1.8.2 present) | `/usr/bin/steam`, RPM Fusion vendor; first launch bootstraps itself |
| **RetroArch** | `flatpak install --user flathub org.libretro.RetroArch` | 1.22.2 runs (`flatpak run --command=retroarch org.libretro.RetroArch -v`) |
| **Minecraft Bedrock client** | `flatpak install --user flathub io.mrarm.mcpelauncher` | v1.8.5 installed and launches; **first run needs a Google sign-in** (account owning Bedrock on Google Play) — the launcher then downloads the game APK automatically |

Launch: `steam`, `flatpak run org.libretro.RetroArch`, `flatpak run
io.mrarm.mcpelauncher` (or app-menu icons). Playing on **this machine**: in the
Bedrock client, Embermarsh appears via LAN (or add `127.0.0.1:19132` /
`<LAN_IP>:19134` manually — the loopback and LAN signaling paths are
verified, §13).

### **12.1 Bedrock licensing on Linux — what works with which purchase**

Verified against the launcher project (Flathub appstream + GitHub source,
2026-12-07). There is **no official Mojang Bedrock client for Linux**, and the
Windows/Microsoft Store purchase is a **separate SKU** that cannot authorize the
Linux launcher (mcpelauncher downloads the game via the **Google Play** edition;
a Windows license gives a license error there). Wine/Proton with the Store's UWP
package does not work either (Store licensing). Options, ranked:

| Option | Cost | Notes |
|---|---|---|
| **Stream from your licensed Windows PC** — **Sunshine** on Windows + **Moonlight** on this box (Moonlight 6.2.0 already installed as user flatpak) | $0 — uses the existing Windows purchase | Plays the **real Windows Bedrock** (and any Windows game) on this computer; stream over LAN or the Radmin VPN. A peer on the Radmin network (<PEER_VPN_IP>) already advertises NVStream via mDNS — if that's your Windows machine, install Sunshine there and pair. |
| **APK import from an Android device you own** — launcher's built-in **"Minecraft .apk import"** | $0 — requires someone owning the Android edition | Extract `com.mojang.minecraftpe` APK from the licensed device, import in the launcher, sign in with that Google account for downloads/updates and your Microsoft account for online play. |
| **Buy the Android edition once** (Google Play) | ~$7 one-time | The launcher's intended path; native performance. Online play on `online-mode=true` servers still uses your Microsoft (Xbox Live) account — server connections are by IP, so friend-joining quirks don't matter. |
| **Xbox Cloud Gaming** in a browser | only with Game Pass Ultimate | If already subscribed, Bedrock plays in Chrome/Edge today; otherwise not worth it for this. |

mcpelauncher online-play caveats (from the project): Xbox friend-joining is flaky,
but connecting to your own servers **by IP** (this setup) is the supported and
reliable path; some devices hit Xbox login error "drowned" — IP-joined servers are
unaffected.

### **12.2 The free path: official trial APK + `online-mode=false`**

Decided 2026-12-07: the servers now run **`online-mode=false`** (both instances),
so clients do **not** need an Xbox/Microsoft login to join — a private-LAN/VPN
tradeoff (anyone on the LAN or the Radmin network can join; acceptable for this
household, and the Windows SKU licensing question becomes irrelevant for joining).

With that, the launcher's **"use trial apk"** option (Mojang's official free trial
from Google Play, downloaded by the launcher without a purchase) becomes a
legitimate free client for playing on **your own servers**:

| When | What happens online |
|---|---|
| First setup | Launcher downloads the trial APK from Google Play (free; no purchase, no Play license check beyond the trial). |
| Each game launch | No online license check — local play and IP-joined servers work offline of Google. |
| Joining your servers | No Microsoft/Xbox auth needed (`online-mode=false`). |
| Game updates | Re-download via the launcher (free trial channel). |

Trial limitations are enforced client-side by Mojang (session/world time limits —
commonly ~90 min); whether the current trial build allows joining third-party
servers is verified by simply trying it. If the trial turns out to block server
join or the limits annoy you, the **$6.99 Google Play purchase** (one-time) is the
full unlock — the Windows Store SKU cannot substitute on Linux.

Pirated/repacked APKs are explicitly out of scope for this setup (legal, plus
practically unreliable: version mismatches and tampered licensing components).

**Apply to a live server** (server.properties is owned by `minecraft`):

```sh
sudo sed -i 's/^online-mode=true/online-mode=false/' \
    /opt/bedrock-survival/server.properties /opt/bedrock-creative/server.properties
sudo systemctl restart bedrock-survival bedrock-creative
```

To re-enable Xbox-authenticated joins later: set both back to `online-mode=true`
and restart. Repo canonical copies already reflect `online-mode=false`.

## **13. Automated no-client Bedrock validation (`validate-bc250.sh`)**

Run from the repo: `./validate-bc250.sh --save` (reports land in
`docs/validation/<timestamp>_<host>.txt`). Verified result 2026-12-07 18:04:
**PASS=14 FAIL=0 → OVERALL: HEALTHY** —

- services: both Bedrock units + headless Radmin active, linger on;
- VPN: `<VPN_IP>/8` on `radminvpn0`, `26.0.0.0/8` route, `trusted` zone;
- **NetherNet signaling (TCP, HTTP)**: both instances answer `HTTP/1.1 404` on
  loopback, LAN (`<LAN_IP>`) **and VPN** (`<VPN_IP>`) — the exact
  endpoint a Bedrock client's "Add Server" path needs, on every interface;
- NetherNet UDP socket bound (`:7551`, ICE/DTLS — drops non-ICE packets by design);
- **mDNS multicast crosses the tunnel**: a DNS-SD `_services._dns-sd._udp.local`
  query returned answers from our own VPN IP **and a remote peer** (`<PEER_VPN_IP>`,
  NVStream/GameStream) — run.sh's `224.0.0.0/4` route + allmulticast TAP config work.

### **13.1 LAN-discovery investigation (nethernet transport)**

Experiments performed to find how `enable-lan-visibility` behaves with
`transport=nethernet` (no client needed):

1. RakNet unconnected-ping (0x01 + magic) to UDP 19132/19134 on loopback, LAN,
   VPN, and broadcast `255.255.255.255:19132` → **no pong** anywhere; servers hold
   no UDP listener on those ports (TCP only, per nethernet design).
2. HTTP path probe of 21 candidate discovery endpoints on the signaling ports
   (`/discovery`, `/lan`, `/servers`, `/api`, …) → all 404; no HTTP listing API.
3. 60 s passive UDP listen on 19132/19133/19134/19135/4445/1900/1901 + mDNS
   browse → **no announcement from either instance** on any port; no
   `_minecraft`/`_bedrock` mDNS service advertised.
4. RakNet ping to UDP 7551 (the only server UDP socket) → timeout (ICE stack only).

**Conclusion:** with `transport=nethernet` on BDS 1.26.66.1, `enable-lan-visibility`
did not produce any externally observable announcement on this host. The reliable
connect paths are **manual Add Server** (`<LAN_IP>` or `<VPN_IP>` with
the right port — signaling verified) or the real client's own discovery behaviour
(untested until a client runs — mcpelauncher is installed for exactly this).

**Fallback if LAN discovery matters more than the new transport:** switch both
instances to the classic transport — in `server.properties` set
`transport=raknet` (and drop `server-udp-ports`), restart the units; the servers
then bind UDP 19132/19134, answer RakNet pings and appear in the LAN tab
(guide §4 documents both modes). Keep the two `enable-lan-visibility` values as-is
to avoid discovery conflicts.

## **14. Incident log & hardware guardrails**

**2026-12-07 ~22:45 — GPU/SoC wedge during Vulkan MoE experiment.** Running
`llama-cli` (GLM-4.5-Air, 69 GB mmap, `--override-tensor exps=CPU`, attention layers
on the RADV GFX1013 GPU) wedged the SoC — the next boot logged *"Previous system
reset reason: a parity error occurred"*. The user's RDP session died and a hard
reboot followed.

**Compounding failure:** the reboot selected kernel **7.3.8-300** — an install from
Dec 5 that never completed (rpmdb does not know the package; module tree has 2,280
of 4,889 `.ko` files; **amdgpu entirely absent**). Result: firmware framebuffer
(simpledrm) + llvmpipe software rendering → low resolution, no GPU telemetry.

**Recovery sequence (verified steps, run in order):**

```sh
# 1. Boot the known-good kernel:
sudo grubby --set-default /boot/vmlinuz-7.3.6-300.fc45.x86_64

# 2. FULL power cycle — the parity-error wedge persists through warm reboots:
sudo systemctl poweroff
#    unplug AC ~30 s, plug back in, power on

# 3. Verify the driver came back:
lsmod | grep amdgpu
vulkaninfo --summary | head -12   # expect RADV GFX1013

# 4. Remove the broken half-installed kernel (only after 1-3 verified):
sudo grubby --remove-kernel=/boot/vmlinuz-7.3.8-300.fc45.x86_64
sudo rm -rf /lib/modules/7.3.8-300.fc45.x86_64
sudo rm -f /boot/vmlinuz-7.3.8-300.fc45.x86_64 /boot/initramfs-7.3.8-300.fc45.x86_64.img
sudo dnf install kernel   # reinstalls the newest kernel properly when wanted
```

**Guardrails adopted after the incident:**

- Heavy/long Vulkan compute on this silicon runs **supervised only** (a human at
  the console, `dmesg -w` in a second terminal), never unattended overnight.
- The MoE streaming experiments default to **CPU-only mode** (`--device none` in
  llama.cpp): the experts run on CPU anyway; GPU attention is an opt-in,
  supervised variant. Wedging the GPU for a ~1 tok/s experiment is not worth it.
- After any GPU hang: full power cycle before diagnosing further (warm reboots
  often keep the wedge).

## **15. Power management — the ~80 W idle problem**

The BC-250 idles at **~80 W** (heat!). A laptop-class Minecraft server idles at
**~24 W**. Keep the CAPABILITY on the BC-250, serve from a low-power laptop most
of the time, and switch the stack here on/off as needed:

```sh
./minecraft-stack.sh on              # both Bedrock servers + Radmin VPN + boot autostart + linger
./minecraft-stack.sh off             # everything off, incl. VPN and boot autostart
./minecraft-stack.sh off --keep-vpn  # servers off, VPN stays up
./minecraft-stack.sh status          # one-page state
```

Notes:

- `off` removes boot-time autostart **and** linger — a reboot stays quiet until
  you run `on`.
- Remote friends connect through **whatever machine is serving** — if you serve
  from the laptop, that machine needs its own Radmin client running.
- The BC-250 remains the AI-inference box: `./minecraft-stack.sh off` does not
  affect ollama/llama.cpp (start/stop those separately if you want the watts).

## **16. Repo workflow (replaces V41 §7 reference bundle)**

The one-liner 7z bundle is replaced by this repo:

```sh
cd ~/Documents/code/bc250ChrisDevServer
./backup-bc250.sh        # refresh filesystem/ + identity + state snapshot
git add -A && git commit -m "backup: <what changed>"
```

Fresh machine: see `README.md` at the repo root (BIOS → Fedora → VRAM →
`./restore-bc250.sh` → GUI steps). Details and open items: `docs/PLAN.md`.
