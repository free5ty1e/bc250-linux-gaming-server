# Plan: "DK2 Revive" — a LibOVR 0.4–0.8 compatibility layer for modern Linux VR

**Status:** planning (pre-implementation) · **Created:** 2026-12-10
**Sibling doc:** [oculus-dk2-vr-on-bc250.md](oculus-dk2-vr-on-bc250.md) (the VR stack itself)
**The dream:** `Aaaaculus!`, Tuscany, Dreadhalls RT8, Don't Let Go! — the DK2-era
Windows demos that died with the Oculus PC SDK — running again, on an AMD BC-250,
inside Proton, on a fully open VR stack (SteamVR → SteamVR-OpenHMD → OpenHMD → DK2).

> To our knowledge **nobody has built this**. The closest prior art proves the
> pattern: **Revive** (LibreVR) translated the *newer* Oculus 1.x API to OpenVR on
> Windows (drop-in `LibOVR.dll` replacement — it worked brilliantly), and
> **XRizer** translates OpenVR→OpenXR on Linux today. What's missing is the
> **DK2-generation shim on Linux**. This plan is the design for it.

---

## 1. The problem, precisely

DK2-era Windows VR apps (2014–2016) talk to one of these:

| API generation | Files shipped with the app | Render path | Examples |
|---|---|---|---|
| **LibOVR 0.3/0.4.x** | `LibOVR.dll` (+ `OculusOverlay.dll`) | **Extended mode** (app renders a distorted image to the HMD-as-monitor) or **Direct mode** (0.4.2+: app renders eye textures, SDK does timewarp+distortion+present) | Tuscany 0.4.3.1, Aaaaculus!, SightLine, most Unity 4 demos |
| **LibOVR 0.5–0.8** | `LibOVR.dll` (renamed types: `ovrSession`, `ovr_SubmitFrame`, layers) | Direct mode only (0.6+ drops extended; 0.8 drops OpenGL) | Dreadhalls RT8, Don't Let Go (RT 7/8), SAO demo |
| OpenVR (rare then) | none (talks to SteamVR) | native OpenVR | few DK2-era titles |

**The compatibility layer:** a clean-room reimplementation of the LibOVR DLL ABI
that, when dropped into a Proton prefix as a native DLL override, translates every
call to the modern stack:

```
DK2 app (Unity/native, D3D11/D3D9, 32/64-bit)
   └─> our LibOVR.dll shim (mingw-w64 PE, in the Proton prefix)
         ├─ device/tracking ──> vrclient.dll (Proton's OpenVR translation)
         │                        └─> native SteamVR (Linux)
         │                              └─> SteamVR-OpenHMD driver ─> OpenHMD ─> DK2 HMD + camera
         └─> frame submit ──> IVRCompositor::Submit(eye textures)
                               (D3D11 textures interop'd to Vulkan via vkd3d-proton;
                                SteamVR compositor does timewarp + distortion for the DK2)
```

Why this works where a "Linux Oculus runtime" never could: we don't need the DK2
to be a Windows monitor at all (Direct mode = render-to-texture), we don't need
Oculus servers, and Proton already ships the OpenVR plumbing our shim can call.

## 2. Toolchain: REA ("Reverse Engineer Anything")

[morluto/rea](https://github.com/morluto/rea) (MIT, 495k★) gives the agent
first-class binary-analysis tooling: PE export/import tables, Ghidra/Hopper
headless analysis, .NET inspection, and structured evidence-backed workflows.

- **Setup on this box:** Node is present (`pi-node`). `npx rea-agents setup`
  configures an MCP server + installs the REA workflow into `~/.agents/skills`
  (Pi reads that directory). **Requires owner approval** (it modifies agent
  config) — and per the repo guardrails it must be run by/with the user.
- **How we'll use it** (clean-room: no decompilation-then-copy of Oculus code):
  1. **ABI surface mapping** — export/import tables of every archived demo's
     `LibOVR.dll` (0.4.3 → 0.8.0): exact symbol sets, ordinals, 32/64-bit.
  2. **Behavior probes** — trace which functions a demo actually calls at
     startup/in-frame, argument patterns, call order (REA workflows + Ghidra
     headless on the DLL; run the app under Proton with WINEDEBUG tracing).
  3. **Struct-layout verification** — validate our header assumptions
     (`ovrHmdDesc`, `ovrTrackingState`, `ovrEyeRenderDesc`, `ovrFrameTiming`)
     against observed usage, not guesswork.
- **Legal hygiene:** official Oculus SDK **headers** were freely distributed
  (archived copies of SDK 0.4.3–0.8 exist) and define the ABI; we reimplement
  behavior for interoperability, never redistribute Oculus binaries or code.
  All RE output stays as notes/evidence, not copied code.

## 3. What the shim must implement (per generation)

| Area | LibOVR 0.4.x | LibOVR 0.5–0.8 |
|---|---|---|
| Handles | `ovrHmd` | `ovrSession` |
| Init | `ovr_Initialize`, `ovrHmd_Create/Detect` | `ovr_Initialize`, `ovr_Create` (+ `ovrInitParams` flags) |
| Tracking | `ovrHmd_GetTrackingState`, `ovrHmd_GetEyePoses`, `BeginFrameTiming/EndFrameTiming` | `ovr_GetTrackingState`, `ovr_GetEyePoses`, `ovr_GetEyePoses2` |
| Render submit | `ovrHmd_EndFrame` (SDK distortion+present) | `ovr_SubmitFrame` (layers: `ovrLayerEyeFov`) |
| Swapchains | `ovrHmd_CreateSwapTextureSetD3D11/D3D9/OpenGL` | same + `ovr_CreateSwapTextureSetD3D11` (D3D9/OpenGL removed in 0.6/0.8) |
| Extras | HSW warning (`ovrHmd_DismissHSWDisplay`), latency tester, distortion mesh API, `ovr_RecenterPose` | layers, `ovr_SetProcessingTiming2`, HUD |
| Bits | mostly **32-bit** (Unity 4 era) | 32- and 64-bit |

Key translations:
- `ovrFovPort` (4 tangents) ⇄ OpenVR `IVRSystem::GetProjectionRaw`; DK2 constants
  baked into our fake `ovrHmdDesc` (1920×1080, 75 Hz, DK2 lens profile).
- `ovrTrackingState.HeadPose.ThePose` ⇄ `IVRSystem::GetDeviceToAbsoluteTrackingPose`
  (OpenHMD gives 6DoF via the DK2 camera) + prediction-time mapping
  (`absTime` seconds → OpenVR `-nSecondsFromNow`).
- `EndFrame`/`SubmitFrame` ⇄ `IVRCompositor::Submit(Eye_Left/Right, texture, bounds,
  submitFlag)`; texture sets are the app's D3D11 textures — under Proton, submit
  through **vrclient.dll** so vkd3d-proton hands the compositor the real Vulkan
  images. SteamVR's compositor then performs timewarp/distortion (this is the
  architectural gift of translating INTO OpenVR rather than reimplementing timewarp).
- `ovrHmd_CreateSwapTextureSetD3D11` ⇄ create our own D3D11 texture pairs on the
  app's device (Wine/vkd3d) and hand them out — the app never needs a "DK2 monitor".
- HSW warning: auto-dismiss (call-through no-op + flag), matching community practice.
- `ovr_RecenterPose` ⇄ `IVRSystem::ResetZeroPose`.

## 4. Phases (each has a go/no-go gate)

| Phase | Work | Gate |
|---|---|---|
| 0 | **Corpus recon**: download archived demos; REA/objdump catalog of LibOVR exports/imports/versions/D3D-API/64-vs-32-bit per demo → `versions.md` matrix | matrix complete for ≥6 demos |
| 1 | **Headers**: collect archived official SDK headers 0.4.3/0.5/0.6/0.7/0.8; diff ABI per version | header set committed |
| 2 | **Skeleton shim**: mingw-w64 DLL exporting the symbol set, logs every call, returns fake DK2 desc; demo launches in Proton and reaches "initialized" (DLL override `libovr=n`) | Tuscany 0.4.3.1 initializes |
| 3 | **Tracking**: poses via vrclient/OpenVR; demo renders (frozen view OK) with correct orientation response | head-look works in Tuscany |
| 4 | **Frame submit**: direct-mode swapchains → IVRCompositor::Submit; SteamVR compositor shows both eyes | first real VR image in the DK2 |
| 5 | **Fidelity**: FOV/distortion match vs archived YouTube reference footage; prediction tuning; latency check | playable without nausea |
| 6 | **Corpus sweep**: Aaaaculus, Dreadhalls RT8, Don't Let Go, SAO, Proton Pulse — per-demo fixes logged | ≥3 demos playable |
| 7 | **Extended-mode research** (0.3/0.4 extended-only apps): fake Wine display + pre-distorted frame capture — hardest, isolated | research verdict |
| 8 | **Publish** as `dk2-revive` (own repo; MIT; clean-room statement; this repo's docs link it) | public |

## 5. Test corpus (the archive IS the test suite)

| Demo | LibOVR version | Bits | D3D | Notes |
|---|---|---|---|---|
| Aaaaculus! | 0.4.x (Unity 4) | 32 | D3D11 | 376 MB; recon download in progress |
| Tuscany 0.4.3.1 | 0.4.3 | 32 | D3D11 | **primary integration test** (simple, well-documented scene) |
| Dreadhalls RT8 | 0.8 | 32 | D3D11 | 0.8-layer path test |
| Don't Let Go (RT 7/8) | 0.7/0.8 | 32 | D3D11 | second 0.8 test |
| Proton Pulse KS build | 0.4-ish | 32 | D3D9? | D3D9 path if present |
| SAO VR demo | 0.4.x | 32 | D3D11 | variety |

(Exact versions come out of Phase 0 recon — the table is updated with evidence.)

## 6. Risks & honest unknowns
1. **ABI subtleties**: struct packing/padding differences per compiler era — mitigated by header diffing + call-behavior verification (REA).
2. **Unity 4 D3D9/D3D11 interplay under vkd3d-proton** — older Unity used flip-ex semantics that vkd3d handles well, but swapchain-content access (reading app textures in EndFrame) is the risky interop.
3. **32-bit shim** — many demos are 32-bit; mingw-w64 32-bit build + Proton's 32-bit vrclient path needed (Proton supports it).
4. **Timewarp ownership** — we delegate to SteamVR's compositor (good), but LibOVR's prediction timing (`ovrFrameTiming`) semantics differ; expect tuning (phase 5).
5. **Extended-only apps** (rare for DK2, common for DK1) — phase 7 research, no promise.
6. **Perf** — trivial: these scenes ran on a GTX 580; the BC-250 iGPU is ~4× that ([[gpu-compute]]). Wine/Proton overhead is the only tax.
7. **Legal** — clean-room interop only; no Oculus code/binaries redistributed; headers sourced from archived public SDKs; RE artifacts = notes, not copied code.

## 7. Repository skeleton (when implementation starts)

```
dk2-revive/
├── headers/            # archived official SDK headers 0.4.3/0.5/0.6/0.7/0.8 (+ provenance)
├── shim/               # mingw-w64 LibOVR reimplementation (per-generation sources)
├── tools/
│   └── catalog.sh      # PE export/import/version dumper (objdump + REA workflows)
├── tests/              # one dir per demo: expected call traces, configs, notes
├── docs/               # ABI notes per version, findings, evidence
└── README.md
```

Development happens on this box (builds are CPU-only — safe per [[gpu-compute]]
guardrails; VR test sessions are supervised by definition). REA setup requires
owner approval (modifies agent config); run `npx rea-agents setup` together.

## 8. Relationship to this repo
This plan lives here; the implementation gets its own public repo (`dk2-revive`)
once Phase 2 produces a running skeleton. Until then, recon artifacts
(export catalogs, version matrix) are checked in under `docs/plans/dk2-revive/`.
