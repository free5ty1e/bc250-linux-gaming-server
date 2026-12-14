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

## 1.1 Old DK2 rig vs BC-250 (measured 2026-12-09)

| Metric | i7-4790K + GTX 580 (old rig) | BC-250 (this box) | Delta |
|---|---|---|---|
| CPU cores/threads | 4C/8T @ 4.0-4.4 GHz (Haswell) | 6C/12T @ 3.2 GHz boost (Zen-class APU) | +50% threads |
| CPU single-thread (7-Zip MIPS, mt1) | ~5,000-5,300 (typical published) | **3,256 measured** | old rig ~+55% |
| CPU multi (7-Zip MIPS, mt12) | ~40,000 (typical published, 8T) | **31,389 measured** (12T) | ≈ comparable |
| GPU raw compute | GTX 580: 1.58 TFLOPS (480 CUDA, 2010) | **24 active CUs, RDNA1 (GFX1013)**; sclk states 1000/1500/**2000 MHz** → **~6.1 TFLOPS** max (3.1 at 1 GHz) | **~2-4× GPU** |
| GPU memory bandwidth | 192 GB/s (192-bit GDDR5) | unverified (no pp_dpm readback of bus) | unknown |
| VRAM | 3 GB GDDR5 | 512 MB dedicated + 15 GiB GTT (shared) | modern driver model |
| Notes | native Oculus runtime, native SteamVR | Proton + SteamVR-Linux + RADV (software overhead ~10-20%) | software is the wildcard |

**Reading:** the GPU is the BC-250's big win (~4× at full clock — and it holds
75 Hz VR-class workloads easily on paper); the CPU is roughly equal in
multi-thread but ~40% behind in single-thread, and Elite is a single-thread-heavy
older engine + Proton overhead. Net expectation: GPU-bound titles should MATCH or
BEAT the old rig; CPU-bound ones may need low settings. All framerate numbers
below are estimates until Phase 6/7 measures real ones.

*(The CPU bench was first run while the chip was capped at 1.9 GHz — user raised
the boost ceiling 2026-12-09; single-thread improved 2,218 → 3,256 MIPS. `lscpu`
still reports max 3.2 GHz — the acpi-fix frequency table governs. cpupower is
NOPASSWD-allowed for tuning.)*

## 2. Software stack options (A = primary)

| | Stack | Verdict |
|---|---|---|
| **A** | **SteamVR (Linux) + [SteamVR-OpenHMD](https://github.com/ChristophHaag/SteamVR-OpenHMD) driver + OpenHMD DK2** | **PRIMARY.** Active project (updated 2026-10). OpenHMD itself is unmaintained (README says so) but its DK2 driver is the proven classic; the submodule build pins it. `register.sh`/`unregister.sh` wire the driver into SteamVR cleanly (backs up your vrsettings) |
| B | OpenHMD standalone sanity check (`openhmd_simple_example`) | step 1 — proves headset + camera + tracking WITHOUT SteamVR |
| C | Monado (OpenXR) | no DK2 driver found in Monado's driver set (evidence of absence); revisit only if A fails |
| D | Direct-to-Rift apps (Oculus LibOVR 0.4–0.8 runtime) | **dead end on Linux today** — BUT see the follow-up plan: [dk2-revive (own repo)](https://github.com/free5ty1e/oculus-dk2-revive) proposes building exactly this missing piece (LibOVR shim → OpenVR inside Proton) |
| E | Proton + SteamVR for Windows OpenVR games | **Elite Dangerous path** — ProtonDB **gold** (1028 reports); VR adds the SteamVR-Linux link (phase 4 test) |

## 3. Title compatibility

### 3.1 Confirmed wants
| Title | Stack | Est. FPS @1080p75 (EST): old 580 rig / BC-250 / iMac-Win / Macs | Notes |
|---|---|---|---|
| **Elite Dangerous** (Steam) | E | 45-75 / **60-75 low · 45-60 med** / 45-75 / **n-a** (no macOS Elite) | [ProtonDB gold](https://www.protondb.com/app/359320); VR toggled in-game (Graphics → HMD). BC-250 limiter = single-thread + Proton; iMac-Win limiter = SteamVR-OpenHMD Windows build |
| **Minecraft Java VR ([Vivecraft](https://www.vivecraft.org/))** | A (+Java) | n/a → **75+** / 75 / **60-75 (experimental macOS SteamVR)** | needs a **Java edition** license (Bedrock ≠ Java). Trivial GPU load; the friendliest first VR session. Works with any SteamVR HMD |

### 3.2 DK2-era "dumb fun" demos (archived — preservation table)
All Windows builds. **API** column decides Linux viability: `LibOVR` = dead end
(archive/preserve only); `OpenVR` = viable via stack A+E.

| Title | What it is | API | Archive / link | Est. FPS (old → BC-250) | BC-250 verdict |
|---|---|---|---|---|
| **Aaaaculus!** (AaaaaAAaaaAAAaaAAAAaCULUS!!!) | falling-scream ribbon-ride demo; your DK2-era favorite | LibOVR (Unity) | [archive.org](https://archive.org/details/aaaaa-aaaaa-aaaaa-aaaaa-culus) | 75 → — | preserve; not playable on Linux (D) |
| **SightLine: The Chair** v1.3/1.5 + VR Jam proto | the iconic seated-teleport experience | LibOVR | [v1.5](https://archive.org/details/SightLineChair15) · [v1.3](https://archive.org/details/SightLineChair13) · [jam](https://archive.org/details/SightLineVRJamProto111) | 75 → — | preserve; (D) |
| **Don't Let Go!** | "don't press the button" jump-scare classic | LibOVR (RT 7/8) | [archive.org](https://archive.org/details/dont-let-go-rt-7-or-8) | 75 → — | preserve; (D) |
| **Dreadhalls** v1.5 (RT 8) | procedural dungeon horror | LibOVR | [archive.org](https://archive.org/details/dreadhalls-rt-8-v-1-5) | 60-75 → 60-75 (EST, Steam version) | preserve; **Steam release has SteamVR support → try stack E** ([store search](https://store.steampowered.com/search/?term=dreadhalls)) |
| **Tuscany Demo** (ovr_unity_0.4.3.1) | Unity villa demo — DK1+DK2 | LibOVR 0.4.3 (extended mode era!) | [archive.org](https://archive.org/details/ovr_unity_0.4.3.1_demo_win) | 75 → — | the best **pipeline test case** for extended-mode experiments; (D) |
| **Sword Art Online VR Demo** | fan SAO demo | LibOVR (DK2) | [archive.org](https://archive.org/details/sword-art-online-vr-demo) | 75 → — | preserve; (D) |
| **Proton Pulse** (KickStarter build) | neon brick-breaker | LibOVR | [archive.org](https://archive.org/details/proton-pulse-kick-starter-win-v-1-1-build) | 75 → — | preserve; later Steam release is OpenVR → (E) |
| **Ocean Rift** v1.01 | underwater safari (DK1) | LibOVR | [archive.org](https://archive.org/details/ocean-rift-v-1-01) | 75 → — | preserve; (D) |
| **Classroom Aquatic** | splashed-in-classroom comedy (DK1) | LibOVR | [archive.org](https://archive.org/details/2-11-win-oculus) | 75 → — | preserve; (D) |
| **Mental Torment EP2** | haunted demo | LibOVR | [archive.org](https://archive.org/details/mt-2-demo) | 75 → — | preserve; (D) |

### 3.3 Nintendo / Sega 8–16-bit VR remakes & demakes
Rights note: these are unofficial fan works; Nintendo/Sega own the IP and have a
DMCA history — **archive locally** (that is exactly the preservation mindset of
this repo) and treat links as ephemeral.

| Title | What it is | Link | API / stack | Est. FPS (old → BC-250) | BC-250 verdict |
|---|---|---|---|---|---|
| **Super Mario 64 VR** (chrisjz/sm64vr) | partial SM64 remake in VR — Oculus Rift + Razer Hydra | [github](https://github.com/chrisjz/sm64vr) | LibOVR 0.x, **source available** | 75 → 75 (if ported) | port to OpenHMD/OpenVR is a real (fun) possibility; not turnkey |
| **Mega Man 64 VR** (randygil/MegaMan64RecompiledVR) | Mega Man Legends 64 **recompiled** with first-person VR mode | [github](https://github.com/randygil/MegaMan64RecompiledVR) | recomp → Meta Quest target | n/a | active (2026-11); a PC/Vulkan target would be ideal — watch the repo |
| **Duck Hunt VR** (MakeSchool Unity template) | lightgun-ish Duck Hunt in Unity | [github](https://github.com/MakeSchool-Tutorials/Duck-Hunt-Unity-VR) | Unity + OpenVR-capable | 75 → 75 | buildable with SteamVR; needs scene work |
| **Punch-Out VR** (iAmErmac/virtual-punch-out) | VR edition of the Punch-Out **Doom mod** | [github](https://github.com/iAmErmac/virtual-punch-out) | Doom 3 BFG VR mod (OpenVR) | 60-75 → 45-75 (EST) | plausible via Proton + stack A |
| **Rockman VR** | official Capcom PSVR title (Japan) | footage: [archive.org](https://archive.org/details/rockman-vr-footage-impressions-so-much-potential-make-this-a-full-game-den-densetsu-1080p-h-264) | PSVR hardware | PS4-only; listed for completeness |
| **Zelda: Ocarina of Time VR** (UE4 fan remake) | the famous UE4 OoT-in-VR project (DMCA'd) | searches empty on GitHub/itch today — mirrors float around; also see DK2-era "Zelda VR" Unity demos | UE4 + LibOVR-era | treat as (D); the hunt is part of the fun — add findings to this table |
| **Sonic VR** | no credible fan VR remake found | — | — | open hunting ground |
| **Vivecraft** (Minecraft Java) | not a remake but the best "blocky Nintendo-esque" VR playground | [vivecraft.org](https://www.vivecraft.org/) | OpenVR | **works** (stack A); needs Java license |

### 3.4 SteamVR-native candidates worth a look (OpenVR ⇒ stack A+E)

| Title | Est. FPS @1080p75 (EST): old 580 / BC-250 / iMac-Win / Macs | Note |
|---|---|---|
| Dreadhalls (Steam) | 45-60 / 60-75 / 45-75 / 60-75 | horror; light scenes |
| Windlands | 45-60 / 60-75 / 45-75 / 60-75 | swinging traversal; lighter than it looks |
| Crystal Rift | 45-75 / 75 / 45-75 / 60-75 | grid dungeon crawler; light |
| Titans of Space 2.0 | 30-45 / 45-75 / 30-60 / 45-75 | solar system tour; medium |
| Radial-G | 30-45 / 45-60 / 30-60 / 45-60 | fast racer; heaviest of the five |

(Macs column assumes the experimental macOS SteamVR + OpenHMD driver path —
viable for these lighter OpenVR titles, and Vivecraft is the flagship use.)

All early-OpenVR titles; Proton + SteamVR-Linux + DK2 is the experiment. Check
each title's Steam page for "SteamVR" support before buying.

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

## 5. Thermal baseline (measured 2026-12-09/10)

| Condition | Tctl (package) | GPU | Notes |
|---|---|---|---|
| Idle, boost capped 1.6-1.8 GHz | ~49-52 °C (120-125 °F) | ~44 °C | quiet-office baseline |
| Idle, boost uncapped overnight | ~54-57 °C (130-135 °F) | ~46 °C | schedutil parks cores higher |
| During GLM downloads / light runs | 46-48 °C | 46 °C | network-bound, cool |

Silicon Tjmax class ≈ 95 °C — idle has **huge margin**; the uncapped-idle
delta is schedutil holding higher clocks. VR guidance: run `watch -n5 sensors`
in a second terminal during sessions; **abort if Tctl sustains >85 °C**; the
DK2-era titles are light, Elite medium. Drop `sudo cpupower frequency-set -g
powersave` if office heat matters more than boost.

## 6. Risks register
1. **DP→HDMI + 75 Hz** — if the adapter negotiates 60 Hz, DK2 still works (judder worse); test modes via `cvt`/kscreen.
2. **SteamVR Linux + RADV** — least-tested link; if the compositor fails, fall back to `--test`-style isolation (run SteamVR with `--no-compositor`? not supported; instead capture logs, report upstream).
3. **Proton + VR + Elite** — gold tier flat-panel; VR-under-Proton is the added variable (phase 6 gate).
4. **GPU wedge** — supervised sessions only; full power cycle drill known ([[gpu-compute]]).
5. **DK2 camera exposure/lighting** — IR LEDs need a dim room; same as 2014.

## 7. Reference platform: the iMac20,1 Windows 10 LTSC dual boot

The iMac20,1 (i9-10910, Radeon Pro 4 GB, 64 GB RAM) dual-boots **Windows 10
LTSC with full Boot Camp drivers**. That Windows install runs the **real Oculus
PC SDK 0.4-0.8 runtime natively** — so the archived DK2 demos (Aaaaculus!,
Tuscany, Dreadhalls RT8, …) can be exercised **as originally intended** on
supported hardware. For the dk2-revive project this becomes the **reference
rig**: capture per-demo reference behavior (launch logs, frame pacing, error
dialogs, tracking quirks) that the BC-250 Linux shim must match. The DK2 can
live connected to whichever machine is under test (camera + control box are
USB; the panel is HDMI).

## 7a. DK2 hostability across the fleet (per-machine, EST)

Which machines can host the DK2 at all, and how well:

| Host | DK2 display | DK2 tracking | VR runtime | Elite VR | DK2-era demos | Est. FPS (Elite, low) |
|---|---|---|---|---|---|---|
| **OLD RIG — i7-4790K + GTX 580 (Win7-era)** 📐 **REFERENCE** | HDMI native ✓ | native (original habitat) ✓ | **real LibOVR 0.4-0.8 runtime** — the demos' original home | historical baseline (user: "ran perfectly well"); **modern Elite = Win10+ only** (Steam dropped Win7 in 2024) | **native — the demos' original habitat** | historical: 60-75 low (user-reported "perfectly well") |
| **BC-250** (Linux) | DP-2 → DP-HDMI adapter ✓ | OpenHMD (native Linux) ✓ | SteamVR-Linux + SteamVR-OpenHMD | Proton (OpenVR) — phase 4+ | via **dk2-revive** shim (the project) | **45-75** (EST) |
| **iMac20,1 Windows 10 LTSC** | Radeon Pro → DP-HDMI ✓ | OpenHMD (Windows build needed) or archived Oculus runtime | SteamVR-Windows + SteamVR-OpenHMD (Windows build = research) OR archived LibOVR runtime for demos | SteamVR path: **45-75** (5300 ≈ 2.6× GTX 580); archived-runtime path: reference behavior | **native** (real LibOVR runtime) — the reference rig | **45-75 low-med** (EST) |
| **iMac20,1 macOS** | HDMI-out ✓ 1080p75 | OpenHMD is native macOS ✓ | SteamVR-macOS (legacy) + macOS OpenHMD driver build = experimental | **impossible** (no macOS Elite) | no (no macOS LibOVR) | n/a (Elite); Vivecraft 60-75 (EST, experimental) |
| **M1/M2 Max macOS** | HDMI 2.0 ✓ 1080p75 | OpenHMD native macOS ✓ | SteamVR-macOS (legacy) + driver build = experimental | **impossible** (no macOS Elite, no Proton on macOS) | no | n/a (Elite); Vivecraft 60-75 (EST, experimental) |
| RPi 5 | — | no OpenHMD ARM DK2 support | — | — | — | no |

**Takeaways:** (1) Elite VR has exactly two viable homes: the **BC-250** (the
project) and the **iMac Windows rig** (2.6× the 580 — genuinely playable, not
just reference). (2) The **Macs can host the DK2 for light titles** (Vivecraft!)
— OpenHMD is native macOS and the HDMI path is native — but SteamVR-macOS is
legacy and the driver needs a macOS build; Elite stays Windows/Proton-only.
(3) The PS3/PS4 controllers both work for Elite via Steam Input (USB or BT).

## 8. Living-room deployment (the couch goal)

> **Single-output reality (2026-12-11):** the board wires only ONE video
> output (DP) — see
> [bc250-single-output-dk2-display.md](bc250-single-output-dk2-display.md)
> for the full workaround matrix (krdp virtual monitor, MST hub, control-box
> pass-through, DisplayLink). The dual-DP assumption below is retired.

Endgame: the BC-250 moves to the TV as the living-room VR/console box. Design
notes, in dependency order:

**Recommended order**: validate the DK2 on the iMac reference rig FIRST
(§7 — proves headset health, cables, and tracking on supported hardware),
then move it to the living room for the Linux stack.

1. **Displays**: the iGPU has TWO DP outputs (card1-DP-1/DP-2, verified) —
   TV on DP-1 (spectator mirror) and the DK2 on DP-2 via the DP→HDMI adapter.
   SteamVR mirrors to the desktop automatically.
2. **Cable budget**:
   - DK2 chain: DP → DP-HDMI adapter → DK2 control box → headset. The control
     box needs its own power + a USB 3 cable to the PC.
   - USB 3 passive runs die past ~3-5 m — use **active USB 3 extensions** for
     the control box and camera (or a USB 3 active cable per device).
   - HDMI at 1080p75 over long runs: use a certified cable or an active HDMI
     extender; test with `cat /sys/class/drm/*/modes` for the 75 Hz mode.
3. **Camera environment**: the DK2 camera tracks IR LEDs — the living room is
   the hostile zone (sunlight, lamps, TV backlight, remote IR bursts). Dim
   ambient light, camera on a stand/TV-top facing the seat, and expect to
   re-run the tracking-camera view check per placement.
4. **Thermal/noise**: the box idles ~80 W and its fans spin up under VR load — est. **~30-38 dB(A) idle → 45-55 dB(A) under sustained VR load** (devkit cooling; audible near a quiet TV, masked by game audio) —
   ventilation space around it, away from the couch fabric. Tctl should stay
   <85 °C sustained ([[gpu-compute]] guardrails apply — VR is supervised by
   definition).
5. **Couch extras**: Moonlight (already installed) streams flat games from the
   M-series Macs to the living-room display too — the BC-250 becomes the couch
   hub for both local VR (DK2) and streamed games.
6. **Power**: 80 W idle + display — a smart plug makes the whole stack
   switchable from the couch ("VR mode").

## 9. References
[OpenHMD](https://github.com/OpenHMD/OpenHMD) (unmaintained; DK2 driver) ·
[SteamVR-OpenHMD](https://github.com/ChristophHaag/SteamVR-OpenHMD) ·
[xr-hardware udev rules](https://gitlab.freedesktop.org/monado/utilities/xr-hardware) ·
[Monado](https://monado.freedesktop.org/) ·
[ProtonDB Elite](https://www.protondb.com/app/359320) ·
[Vivecraft](https://www.vivecraft.org/) ·
SteamVR appid 250820 · archive.org identifiers listed per title above.


---

## Appendix A — iMac reference-rig setup (Windows 10 LTSC, step-by-step)

Purpose: run the archived demos natively on real LibOVR hardware — validating
the DK2 itself, capturing reference behavior, and (via a future SteamVR-OpenHMD
Windows build) referencing OpenVR behavior too.

### A1. Windows prep
- Context: Win10 LTSC + Boot Camp drivers are installed and functional.
- Commands: none — verify state:
  - Device Manager → Display adapters → shows the Radeon Pro (not a basic
    display adapter). If not: reinstall Boot Camp GPU drivers.
  - `winver` → Windows 10 LTSC.
- Expected: desktop on the internal display at native resolution.

### A2. Get the DK2-era software (archived)
- The **Oculus PC SDK runtime** (0.4.4 / 0.5 / 0.8 era) and the demo zips are
  archived (archive.org items referenced in §5/§3.2). Exact runtime installer
  links need a Phase-0-style hunt (search "Oculus Runtime" on archive.org) —
  the demos are already linked.
- Also useful: the old **Oculus Configuration Utility** (camera view, user
  profile, IPD) ships inside the runtime installers.

### A3. Connect the DK2
1. Control box: power brick in, PC HDMI → box HDMI-in (via the DP→HDMI adapter
   on the iMac side), PC USB 3 → box USB-in.
2. Headset cable → control box. Camera → its own USB (point it at the seat).
- **Expected:** Windows plays the USB connect chime; Display Settings shows a
  SECOND display (the DK2, likely orientation-odd — normal); the camera's
  status LED lights when the runtime service runs.
- **Troubleshooting:** no second display → try the adapter on the other DP
  port / check 1080p75 in Advanced display settings; USB dropouts → rear ports
  (direct chipset), avoid hubs.

### A4. Install the runtime + demos
- Run the archived runtime installer (0.4.x/0.5/0.8 per the demo's needs — the
  Tuscany 0.4.3.1 package pairs with runtime 0.4.3+; Dreadhalls RT8 pairs with
  runtime 0.8).
- **Expected:** `C:\Program Files (x86)\Oculus\` + a running "Oculus VR
  Service"; the Configuration Utility opens and shows the camera view with the
  headset's IR LEDs as bright dots.
- **Troubleshooting:** installer refuses on LTSC → runtime installers are
  known to work on LTSC; if a service fails, check `services.msc` for
  "Oculus VR Service".

### A5. Launch a demo (Tuscany first)
- Run `Win_OculusUnityDemoScene_DirectToRift.exe` (direct mode) —
  **Expected:** the villa renders in the headset, head-look works, 75 Hz.
- Then the extended-mode exe (`Win_OculusUnityDemoScene.exe`) —
  **Expected:** distorted twin-view on the DK2 display; drag it to the DK2 and
  fullscreen.
- **Troubleshooting:** "Oculus service not running" → start the service;
  display not detected → Direct mode requires the runtime to see the DK2 —
  try extended first; orientation sideways → normal for DK2 panel, the app
  handles rotation.

### A6. Capture reference data (for dk2-revive)
- Screen-record the DK2 mirror output per demo + note framerates (Task Manager
  GPU tab or CapFrameX), and the exact runtime version used.
- This is the fidelity baseline the BC-250 shim must match (dk2-revive repo).

## Appendix B — BC-250 setup (step-by-step, via the vr/ scripts)

### B1. Phase 0 — prereqs audit
- `./vr/00-check-prereqs.sh`
- **Expected:** PASS lines for meson/ninja/cmake/gcc/libusb/7z/steam; FAILs list
  exactly what Phase 1 installs.
- **Troubleshooting:** run from the repo root; PATH quirks → use bash.

### B2. Phase 1 — deps
- `./vr/10-install-deps.sh` (sudo)
- **Expected:** meson, libusb1-devel, hidapi, JDK installed.
- **Troubleshooting:** dnf conflicts → note the package; continue — only meson
  + libusb are build-critical.

### B3. Phase 2 — build OpenHMD
- `./vr/20-build-openhmd.sh`
- **Expected:** `~/vr-src/OpenHMD/build/src/openhmd_simple_example` exists.
- **Troubleshooting:** meson not found → Phase 1; clone failures → network.

### B4. Phase 3 — udev rules
- `sudo ./vr/30-udev-rules.sh`
- **Expected:** 60-xr-hardware.rules installed + reloaded.

### B5. Phase 4 — TRACKING SANITY (the DK2 moment)
- Plug the control box (power + USB) and camera; headset on.
- `./vr/40-test-openhmd.sh`
- **Expected:** ~40 lines of live orientation values; numbers CHANGE as the
  headset moves; position values change as you lean in the camera's view.
- **Troubleshooting:** "no device" → replug USB, check `lsusb` for the Oculus
  vendor ID, udev rules applied (unplug/replug after 30-udev-rules);
  segfault → GPU/driver unrelated (this test is USB+CPU only).

### B6. Phase 5 — SteamVR + driver
- `./vr/60-install-steamvr.sh` then `./vr/50-install-steamvr-driver.sh`
- **Expected:** SteamVR installed (steamcmd, anonymous); driver registered
  (register.sh backs up your vrsettings). Launch SteamVR: the DK2 shows as an
  HMD; room view renders on the desktop.
- **Troubleshooting:** SteamVR "HMD not found" → driver registration, then
  `~/.steam/steam/logs/vrserver.txt`; compositor errors → RADV + SteamVR is
  the least-tested link (document and report upstream).

### B7. Phase 6 — first VR game
- Vivecraft (needs Java license) or a light OpenVR title via Proton.
- `./vr/70-launch-vr-game.sh vivecraft | elite`
- **Expected:** in-headset rendering; Elite at 60-75 low (EST).

### B8. Living-room move
- See §8 (dual-DP, active USB extensions, camera IR environment, smart plug).
