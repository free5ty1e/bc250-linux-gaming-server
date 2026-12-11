# BC-250 Server Kit — gaming, Minecraft Bedrock & local AI on Fedora (config-as-code)

Everything needed to rebuild **`bc250a`** — an AMD **BC-250** (Cyan Skillfish APU,
6C/12T @ 800 MHz–3.2 GHz, 16 GB RAM, 512 MB VRAM + 15 GiB GTT) running
**Fedora Linux 45 (KDE Plasma)** as a gaming + local-AI + Minecraft server box:

- **Dual Minecraft Bedrock servers** (Survival *Embermarsh* :19132, Creative
  *SandyboxAlpha* :19134) — BDS 1.26.66.1, NetherNet transport, reachable on LAN
  **and** over Radmin VPN.
- **Radmin VPN as a headless boot-time service** (IP `<VPN_IP>`, passwordless,
  survives GUI exits and boots before login) with the GUI available on demand.
- **VRAM/GTT unlock**, ACPI CPU fixes, tiered AI swap, Ollama/Vulkan.

**Site-specific values** (IPs, network names, usernames) live in `config.env`
(gitignored) — copy `config.env.example` to `config.env` and edit for your box.
Scripts fall back to auto-detection without it.

| File | Purpose |
|---|---|
| `restore-bc250.sh` | Automates a fresh Fedora 45+ install: packages, users, Bedrock servers, config files, Radmin, services, verification. `--dry-run` supported. |
| `backup-bc250.sh` | Snapshots the live machine's config files into `filesystem/` (manifest-driven) + captures the Radmin device identity. |
| `manifest.txt` | Canonical list of managed files (path / mode / owner). |
| `filesystem/` | The actual backed-up files, in real filesystem layout. |
| `docs/AMD BC-250 Optimal OS, Gaming & Local AI Setup Guide (V42).md` | The detailed living guide — every command verified on the real box. |
| `minecraft-stack.sh` | One command to enable/disable the whole serving stack (both Bedrock servers + Radmin VPN + boot autostart). The BC-250 idles ~80 W — switch the stack off when a low-power laptop is serving instead. |
| `backup-hf-model.sh` | Preserve any Hugging Face model repo in full: resumable download, SHA-256 vs HF LFS oids, MANIFEST.json, 7z store-mode volumes. NAS-direct by default, or `--stage-dir` on a USB drive as intermediate (`--clean-stage` reclaims it). |
| `setup-usb-staging.sh` | Mount + prepare a removable drive as a model staging area (sudo). |
| `restore-hf-model.sh` | Restore + verify those model archives on any machine, fully offline. |
| `backup-repo-config.sh` | 7z of the gitignored site-config files (self-validating) → NAS, alongside model backups. |
| `backup-disk-image.sh` / `restore-disk-image.sh` | Live system-disk imaging (btrfs send + dd) and bare-metal restore incl. automatic partition expansion for larger drives. See `docs/disaster-recovery.md`. |
| `backup-glm-models.sh` | One command to preserve GLM-5.3 + GLM-5.3-Flash (+ unsloth GGUFs) to the NAS. |
| `docs/plans/oculus-dk2-vr-on-bc250.md` | Plan: Oculus DK2 + SteamVR on the BC-250 (Elite Dangerous, Vivecraft, DK2-era demos + Nintendo/Sega VR remakes, with archived demo links). |
| `vr/` | DK2 VR experiment automation (phase scripts + wizard) — supervised sessions only. |
| `.llm-wiki/` | Durable operational knowledge base (Karpathy-pattern) for future sessions/agents. |
| `.agents/skills/` | Agent skills (first-responder, radmin, minecraft-ops, gpu-safety, backups) — auto-load when working in this repo. |
| `config.env.example` | Template for site-specific values. |
| `docs/PLAN.md` | How this repo is run, and open items. |

---

## Part 0 — BC-250 hardware prep (before Fedora)

1. **BIOS**: stock BIOS 1.00–5.00 all work. A community modded BIOS is optional
   (core unlock, extra UMA options); if you use one, prefer its ACPI fixes and do
   **not** also inject the tables below.
2. **CPU ACPI fix (required on stock BIOS)** — idle states + frequency scaling
   (800 MHz–3.2 GHz). Use [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix)
   (upstream: bc250-collective). `make` builds `acpi_override.cpio`; on Fedora:

   ```sh
   sudo cp acpi_override.cpio /boot/
   echo 'GRUB_EARLY_INITRD_LINUX_CUSTOM="../../acpi_override.cpio"' | sudo tee -a /etc/default/grub
   sudo grub2-mkconfig -o /boot/grub2/grub.cfg
   ```

   This repo carries the exact working cpio in `filesystem/boot/acpi_override.cpio`,
   and `restore-bc250.sh` phase 4/5 re-installs it and the grub line.
3. **8-core unlock (optional)** — [rw-r-r-0644/bc250-core-unlock](https://github.com/rw-r-r-0644/bc250-core-unlock).
   This unit runs stock 6C/12T and works fine.

## Part 1 — Fedora install

- Fedora **45+ KDE Plasma** (any recent Fedora works; guide assumes 45).
- Default Btrfs layout is fine. Hostname `bc250a`. Create user `c` (admin).
- First boot: confirm `lscpu` shows 6C/12T and scaling up to 3200 MHz (ACPI fix OK).

## Part 2 — VRAM / GTT unlock

The iGPU has 512 MB dedicated VRAM; the usable graphics memory is raised to ~16 GiB
through the GTT. Applied by `restore-bc250.sh` phase 5, or manually:

```sh
sudo grubby --update-kernel=ALL --args="ttm.pages_limit=4194304 ttm.page_pool_size=4194304 amdgpu.gttsize=15360"
sudo reboot
```

(4,194,304 4 KiB pages = 16 GiB; `amdgpu.gttsize=15360` = 15 GiB GTT.)

## Part 3 — Automated configuration

```sh
sudo dnf install -y git
git clone <this-repo> ~/bc250-server-kit
cd ~/bc250-server-kit
./restore-bc250.sh            # add --dry-run to preview
```

This installs packages, creates the `minecraft` service user, downloads and
configures both Bedrock servers, restores every managed config file, installs
Radmin VPN + the passwordless-sudo shim + the headless boot service (with linger,
so the VPN comes up **before** desktop login), enables both Minecraft services, and
runs a verification page.

## Part 4 — Desktop gaming apps (automated in restore phase 1)

| App | Install | First run |
|---|---|---|
| **Steam** | native RPM from **RPM Fusion nonfree-steam** (`dnf install steam steam-devices gamemode`) — restore script enables the repos automatically | launch once; Steam bootstraps/self-updates on first start |
| **RetroArch** | user flatpak: `flatpak install --user flathub org.libretro.RetroArch` | works immediately; cores via in-app updater |
| **Minecraft Bedrock client** | user flatpak: `flatpak install --user flathub io.mrarm.mcpelauncher` | **needs the Google Play edition** (Windows/Microsoft Store license does NOT authorize it — separate SKU). Alternatives that avoid a rebuy: stream the licensed Windows client via Sunshine+Moonlight (Moonlight is preinstalled), or import an APK from an Android device that owns it (launcher has "Minecraft .apk import"). See guide §12.1. |
| **Moonlight (game streaming)** | user flatpak: `flatpak install --user flathub com.moonlight_stream.Moonlight` | pairs with Sunshine on a Windows host — plays your licensed Windows Bedrock/any Windows game on this box |

Launch commands: `steam`, `flatpak run org.libretro.RetroArch`,
`flatpak run io.mrarm.mcpelauncher` (or the app-menu icons).

## Part 5 — Manual steps (genuinely GUI-only)

1. **Radmin VPN**: open the desktop icon → Options → **uncheck automatic updates**
   (this caused a 255-restart/night crash loop on the old setup — see guide §7).
2. If the Radmin log ever says `Authorization Failed`: log in with the Radmin
   account and re-join network **<RADMIN_NETWORK>** (recovery without
   re-login is scripted — guide §7.7).
3. **Minecraft Bedrock Launcher**: sign in with the Google account that owns
   Bedrock; it downloads the game automatically.
4. **KDE wallet**: set a blank password (matches SDDM auto-login) or match the
   login password.
5. **SDDM auto-login**: your choice for a server box (System Settings → Users).
6. **Reboot once**, then check Part 6.

## Part 6 — Verification (including automated Bedrock validation)

```sh
systemctl --user status radmin-vpn.service     # active, since boot
ip -4 addr show radminvpn0                     # <VPN_IP>/8
systemctl status bedrock-survival bedrock-creative
./validate-bc250.sh                            # full no-client validation (see below)
timeout 4 bash -c 'exec 3<>/dev/tcp/<VPN_IP>/19132' && echo survival-OK
timeout 4 bash -c 'exec 3<>/dev/tcp/<VPN_IP>/19134' && echo creative-OK
```

`./validate-bc250.sh --save` runs the automated, client-less Bedrock/VPN validation
(services, VPN state, NetherNet HTTP signaling on loopback/LAN/VPN for both ports,
RakNet discovery simulation, NetherNet UDP port, mDNS-across-tunnel check) and
stores a timestamped report under `docs/validation/`. Expected output on a healthy
box: `PASS=14 FAIL=0 … OVERALL: HEALTHY`.

Minecraft clients: LAN → Embermarsh appears in Friends (SandyboxAlpha must be added
manually, port 19134). Remote → Add Server `<VPN_IP>` port `19132` / `19134`.
If LAN discovery does not show the server, add it manually — the NetherNet HTTP
signaling path is verified reachable on every interface (guide §7/§13).

## Ongoing workflow

Change something on the box → update the guide → `./backup-bc250.sh` → commit.
Rules and open items: `docs/PLAN.md`.
