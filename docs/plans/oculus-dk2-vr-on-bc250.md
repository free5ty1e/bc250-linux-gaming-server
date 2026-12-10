# Plan: Oculus Rift DK2 + SteamVR on the BC-250

**Status:** research complete; implementation phased below · **Created:** 2026-12-09
**Goal:** unpack the Oculus **DK2** and play **Elite Dangerous** (SteamVR-era) and
DK2-era community VR (Aaaaculus!, Zelda/Mega Man-style remakes) on this machine.

> Guardrail up front: sustained VR = sustained Vulkan load on experimental
> silicon. Sessions are inherently supervised (you are wearing the headset),
> which satisfies the [[gpu-compute]] rules. See also the 2026-12-07 wedge incident.

---

## 1. Hardware chain analysis

| Link | Detail | Risk |
|---|---|---|
| Headset | Oculus Rift DK2: Samsung 5.84" 1080p OLED, **75 Hz**, low persistence | panel is physically **portrait**; rotation is handled by the driver's distortion mesh — as a plain display it looks rotated |
| Video | DK2 accepts **HDMI** (DVI-D compatible), 1920×1080@75 | BC-250 has **DP only** (card1-DP-1/DP-2, no HDMI — verified). Your **DP→HDMI adapter** is the bridge. Risk: some passive adapters skip 75 Hz or mangle EDID; if 75 Hz is absent, try 60 Hz first, other adapter second |
| Tracking | External **tracking camera** (custom sensor, IR) + passive LEDs on the headset | not UVC — accessed via **libusb**; needs udev rules (`xr-hardware` package or OpenHMD's rules). Positional tracking works on Linux via OpenHMD's DK2 driver (mature — it was OpenHMD's flagship device) |
| USB | HMD control interface (HID) + camera | both need the udev rules for non-root access |
| GPU | BC-250 iGPU ≈ GTX 580-class+ (your DK2 rig) but via **RADV Vulkan** | SteamVR's Linux compositor is Vulkan; RADV+SteamVR is the least-tested link |

## 2. Software stack options (A = primary)

| | Stack | Verdict |
|---|---|---|
| **A** | **SteamVR (Linux) + [SteamVR-OpenHMD](https://github.com/ChristophHaag/SteamVR-OpenHMD) driver + OpenHMD DK2** | **PRIMARY.** Active project (updated 2026-10). OpenHMD itself is unmaintained (README says so) but its DK2 driver is the proven classic; the submodule build pins it. `register.sh`/`unregister.sh` wire the driver into SteamVR cleanly (backs up your vrsettings) |
| B | OpenHMD standalone sanity check (`openhmd_simple_example`) | step 1 — proves headset + camera + tracking WITHOUT SteamVR |
| C | Monado (OpenXR) | no DK2 driver found in Monado's driver set (evidence of absence); revisit only if A fails |
| D | Direct-to-Rift apps (Oculus LibOVR 0.4–0.8 runtime) | **dead end on Linux** — Proton's vrclient only translates OpenVR, there is no Linux LibOVR, and a Windows VM has no GPU passthrough on this board. Affects most DK2-era Unity demos (see table) |
| E | Proton + SteamVR for Windows OpenVR games | **Elite Dangerous path** — ProtonDB **gold** (1028 reports); VR adds the SteamVR-Linux link (phase 4 test) |

## 3. Title compatibility

### 3.1 Confirmed wants
| Title | Stack | Notes |
|---|---|---|
| **Elite Dangerous** (Steam) | E | [ProtonDB gold](https://www.protondb.com/app/359320) · VR toggled in-game (Graphics → HMD). Was flawless on your GTX 580 — the iGPU is comparable-class; expect low-medium settings at 1080p75 |
| **Minecraft Java VR ([Vivecraft](https://www.vivecraft.org/))** | A (+Java) | needs a **Java edition** license (Bedrock ≠ Java). Trivial GPU load; the friendliest first VR session. Standalone installer; works with any SteamVR HMD |

### 3.2 DK2-era "dumb fun" demos (archived — preservation table)
All Windows builds. **API** column decides Linux viability: `LibOVR` = dead end
(archive/preserve only); `OpenVR` = viable via stack A+E.

| Title | What it is | API | Archive / link | BC-250 verdict |
|---|---|---|---|---|
| **Aaaaculus!** (AaaaaAAaaaAAAaaAAAAaCULUS!!!) | falling-scream ribbon-ride demo; your DK2-era favorite | LibOVR (Unity) | [archive.org](https://archive.org/details/aaaaa-aaaaa-aaaaa-aaaaa-culus) | preserve; not playable on Linux (D) |
| **SightLine: The Chair** v1.3/1.5 + VR Jam proto | the iconic seated-teleport experience | LibOVR | [v1.5](https://archive.org/details/SightLineChair15) · [v1.3](https://archive.org/details/SightLineChair13) · [jam](https://archive.org/details/SightLineVRJamProto111) | preserve; (D) |
| **Don't Let Go!** | "don't press the button" jump-scare classic | LibOVR (RT 7/8) | [archive.org](https://archive.org/details/dont-let-go-rt-7-or-8) | preserve; (D) |
| **Dreadhalls** v1.5 (RT 8) | procedural dungeon horror | LibOVR | [archive.org](https://archive.org/details/dreadhalls-rt-8-v-1-5) | preserve; **Steam release has SteamVR support → try stack E** ([store search](https://store.steampowered.com/search/?term=dreadhalls)) |
| **Tuscany Demo** (ovr_unity_0.4.3.1) | Unity villa demo — DK1+DK2 | LibOVR 0.4.3 (extended mode era!) | [archive.org](https://archive.org/details/ovr_unity_0.4.3.1_demo_win) | the best **pipeline test case** for extended-mode experiments; (D) |
| **Sword Art Online VR Demo** | fan SAO demo | LibOVR (DK2) | [archive.org](https://archive.org/details/sword-art-online-vr-demo) | preserve; (D) |
| **Proton Pulse** (KickStarter build) | neon brick-breaker | LibOVR | [archive.org](https://archive.org/details/proton-pulse-kick-starter-win-v-1-1-build) | preserve; later Steam release is OpenVR → (E) |
| **Ocean Rift** v1.01 | underwater safari (DK1) | LibOVR | [archive.org](https://archive.org/details/ocean-rift-v-1-01) | preserve; (D) |
| **Classroom Aquatic** | splashed-in-classroom comedy (DK1) | LibOVR | [archive.org](https://archive.org/details/2-11-win-oculus) | preserve; (D) |
| **Mental Torment EP2** | haunted demo | LibOVR | [archive.org](https://archive.org/details/mt-2-demo) | preserve; (D) |

### 3.3 Nintendo / Sega 8–16-bit VR remakes & demakes
Rights note: these are unofficial fan works; Nintendo/Sega own the IP and have a
DMCA history — **archive locally** (that is exactly the preservation mindset of
this repo) and treat links as ephemeral.

| Title | What it is | Link | API / stack | BC-250 verdict |
|---|---|---|---|---|
| **Super Mario 64 VR** (chrisjz/sm64vr) | partial SM64 remake in VR — Oculus Rift + Razer Hydra | [github](https://github.com/chrisjz/sm64vr) | LibOVR 0.x, **source available** | port to OpenHMD/OpenVR is a real (fun) possibility; not turnkey |
| **Mega Man 64 VR** (randygil/MegaMan64RecompiledVR) | Mega Man Legends 64 **recompiled** with first-person VR mode | [github](https://github.com/randygil/MegaMan64RecompiledVR) | recomp → Meta Quest target | active (2026-11); a PC/Vulkan target would be ideal — watch the repo |
| **Duck Hunt VR** (MakeSchool Unity template) | lightgun-ish Duck Hunt in Unity | [github](https://github.com/MakeSchool-Tutorials/Duck-Hunt-Unity-VR) | Unity + OpenVR-capable | buildable with SteamVR; needs scene work |
| **Punch-Out VR** (iAmErmac/virtual-punch-out) | VR edition of the Punch-Out **Doom mod** | [github](https://github.com/iAmErmac/virtual-punch-out) | Doom 3 BFG VR mod (OpenVR) | plausible via Proton + stack A |
| **Rockman VR** | official Capcom PSVR title (Japan) | footage: [archive.org](https://archive.org/details/rockman-vr-footage-impressions-so-much-potential-make-this-a-full-game-den-densetsu-1080p-h-264) | PSVR hardware | PS4-only; listed for completeness |
| **Zelda: Ocarina of Time VR** (UE4 fan remake) | the famous UE4 OoT-in-VR project (DMCA'd) | searches empty on GitHub/itch today — mirrors float around; also see DK2-era "Zelda VR" Unity demos | UE4 + LibOVR-era | treat as (D); the hunt is part of the fun — add findings to this table |
| **Sonic VR** | no credible fan VR remake found | — | — | open hunting ground |
| **Vivecraft** (Minecraft Java) | not a remake but the best "blocky Nintendo-esque" VR playground | [vivecraft.org](https://www.vivecraft.org/) | OpenVR | **works** (stack A); needs Java license |

### 3.4 SteamVR-native candidates worth a look (OpenVR ⇒ stack A+E)
[Dreadhalls](https://store.steampowered.com/search/?term=dreadhalls) ·
[Windlands](https://store.steampowered.com/search/?term=windlands) ·
[Crystal Rift](https://store.steampowered.com/search/?term=crystal+rift) ·
[Titans of Space 2.0](https://store.steampowered.com/search/?term=titans+of+space) ·
[Radial-G](https://store.steampowered.com/search/?term=radial-g) — all early-OpenVR
titles; Proton + SteamVR-Linux + DK2 is the experiment. Check each title's Steam
page for "SteamVR" support before buying.

## 4. Phased implementation (go/no-go gates)

| Phase | What | Script | Gate to proceed |
|---|---|---|---|
| 0 | Prereqs audit (DP→HDMI adapter, libusb, meson, udev) | `vr/00-check-prereqs.sh` | all green |
| 1 | Install deps (meson, libusb1-devel, cmake — sudo) | `vr/10-install-deps.sh` | installed |
| 2 | Build OpenHMD (+DK2 driver) | `vr/20-build-openhmd.sh` | build OK |
| 3 | udev rules (xr-hardware) + plug in headset | `vr/30-udev-rules.sh` | device visible |
| 4 | **Tracking sanity** — `openhmd_simple_example` prints orientation/position while you move the headset+camera | `vr/40-test-openhmd.sh` | numbers move → hardware chain proven |
| 5 | Install SteamVR (steamcmd, anonymous) + build & register SteamVR-OpenHMD | `vr/60-install-steamvr.sh` + `vr/50-install-steamvr-driver.sh` | SteamVR shows the DK2 (room view) |
| 6 | SteamVR-native or Proton VR title smoke test | `vr/70-launch-vr-game.sh` | you are IN VR |
| 7 | Elite Dangerous + Vivecraft | launchers below | the dream |
| 8 | Legacy Unity/LibOVR hunt (extended-mode experiments with Tuscany 0.4.3.1) | manual, documented | optional |

Cleanup / rollback between options: `vr/90-cleanup-vr.sh` (unregisters the
SteamVR driver, removes builds; SteamVR install kept unless `--purge`).

## 5. Risks register
1. **DP→HDMI + 75 Hz** — if the adapter negotiates 60 Hz, DK2 still works (judder worse); test modes via `cvt`/kscreen.
2. **SteamVR Linux + RADV** — least-tested link; if the compositor fails, fall back to `--test`-style isolation (run SteamVR with `--no-compositor`? not supported; instead capture logs, report upstream).
3. **Proton + VR + Elite** — gold tier flat-panel; VR-under-Proton is the added variable (phase 6 gate).
4. **GPU wedge** — supervised sessions only; full power cycle drill known ([[gpu-compute]]).
5. **DK2 camera exposure/lighting** — IR LEDs need a dim room; same as 2014.

## 6. References
[OpenHMD](https://github.com/OpenHMD/OpenHMD) (unmaintained; DK2 driver) ·
[SteamVR-OpenHMD](https://github.com/ChristophHaag/SteamVR-OpenHMD) ·
[xr-hardware udev rules](https://gitlab.freedesktop.org/monado/utilities/xr-hardware) ·
[Monado](https://monado.freedesktop.org/) ·
[ProtonDB Elite](https://www.protondb.com/app/359320) ·
[Vivecraft](https://www.vivecraft.org/) ·
SteamVR appid 250820 · archive.org identifiers listed per title above.
