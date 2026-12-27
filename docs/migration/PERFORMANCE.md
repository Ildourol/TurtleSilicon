# Performance

Working protocol for **Tortoise Silicon Mod** on the target Apple Silicon M4 MacBook Air (fanless). This document defines the experiment plan, fillable result tables, tooling, leak checks, regression policy and decision gates. It does **not** contain measured results: every result cell is `TBD` until a run is executed on the named hardware and committed with its raw logs. Do not estimate, copy upstream numbers, or promote a placeholder into evidence.

Related documents: [README.md](README.md), [BASELINES.md](BASELINES.md), [GRAPHICS.md](GRAPHICS.md), [COMPATIBILITY.md](COMPATIBILITY.md), [TESTING.md](TESTING.md), [agents/performance.md](../../agents/performance.md), and [templates/benchmark.csv](templates/benchmark.csv).

## Evidence Status (Stage 0)

| Item | State |
|---|---|
| M4 MacBook Air runs | **Not run** — no macOS hardware available in the Windows audit environment ([CURRENT-STATE.md](CURRENT-STATE.md)) |
| Stock WoWSilicon baseline at `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | **Not run** |
| Tortoise v0.4.5 Test 1 (`74877eb9c0f27203c0455afdf661cfcf99658c8d`) | **Not run** in this fork |
| New fork baseline | **Not run** — no production code changed in Stage 0 |
| Performance claims (FPS, energy, stability, thermals) | **None**; no claim is permitted without measured evidence |

Separate *observed in source*, *proposed*, *tested on macOS*, and *verified in game*. A successful build or test suite is not performance evidence.

## Fixed Baseline Protocol (M4 MacBook Air, Fanless)

### Hardware and environment

Record for every series: exact Mac model identifier (`sysctl -n hw.model`), chip, RAM, macOS version and build (`sw_vers`), display configuration, power source (battery vs. AC), starting battery percentage, ambient conditions, and whether any other user apps are running. Use a dedicated disposable macOS account with no background sync, Spotlight indexing in progress, or other Wine/CrossOver/Whisky processes.

### Default measurement configuration

Begin with **Metal** (`mtld3d`), **native scale**, the existing bundled graphics settings, **MSAA 1x**, a **60 FPS target**, and **no atmosphere mods** (`ComfyAtmosphere` off). Record VSync, effective resolution in physical pixels, Retina mode, cursor settings and every mod present, even when they are defaults.

### Variant ladder

Change one variable at a time, in this order:

1. **Direct launch** (no VanillaFixes, no custom DLL mods).
2. **VanillaFixes alone**.
3. **VanillaFixes + one known-working mod** at a time. Do not stack multiple mods in the baseline series.
4. **DXVK** only on a **separate duplicate client** (never on the baseline client, never by overwriting `WoW.exe`, MPQs, `WTF/`, `dlls.txt` or `AddOns/` of a live install). Record the exact `d3d9.dll` hash and backend.

Keep `VanillaHelpers.dll` disabled by default (reported FEX blocker). Do not install `wow_turbo` or `libSiliconPatch` automatically. Document each mod's filename, byte size and SHA-256.

### Cold versus warm starts

Measure cold and warm starts as separate series. Define and record the cache state in every row:

- **Cold**: first launch after a documented reset (for example, reboot or a fresh disposable account) with declared caches cleared or absent (shader caches, Wine prefix caches, OS file cache). Use a disposable account or duplicate client; never purge a user's live caches.
- **Warm**: subsequent launch with the same caches populated and no reboot in between.

Do not mix cold and warm values in one median. Record which cache directories were removed or preserved.

### Required series before stable promotion

| Test | Minimum scope | Purpose |
|---|---|---|
| Comparable runs | At least **3** matched runs per variant/scene | Median and run-to-run variance |
| Fanless thermal test | **30 minutes** sustained in a fixed scene | Thermal throttling and frame stability |
| Launch/exit cycles | **20** cycles | Leaks, orphan processes, launch-time drift, UI recovery |
| Soak test | **2 hours** sustained | Post-warm-up memory trend, thermal and stability |
| Short smoke test | One cold launch, short session, clean exit; inspect orphans | Per-change sanity only; never sufficient for stable promotion |

### Short smoke test versus release qualification

| Check | Short smoke test (per change) | Release qualification (before stable promotion) |
|---|---|---|
| Comparable runs | 1 | At least 3 per variant |
| Duration | Until in-game, 5–10 minutes, exit | Includes 30-minute thermal test and 2-hour soak |
| Launch/exit cycles | 1–2 | 20 |
| Cold and warm starts | Both recorded once | Both recorded per protocol |
| Leak investigation | Check exit and orphan list | `leaks`/Instruments review and post-warm-up memory trend |
| Launcher idle cost | Optional | Measured separately (see below) |
| Hardware evidence | Single machine recorded | Named M4 Air, same macOS build, deviations logged |
| Result | May allow internal testing | Required for stable promotion and Stage 4/5 gates |

## Comparison Matrix

Compare, at recorded commits:

- Stock WoWSilicon at the selected base (`2d383ff` currently, zero drift from upstream at Stage 0).
- Tortoise v0.4.5 Test 1 (`74877eb`).
- The new fork at a recorded commit.
- WoWSilicon v3.2.2 (`5276d92`) only if its prerequisites are already available and the owner chooses that comparison. Do not silently substitute a different release.

Match or explicitly record deviations for: client build and hash, resolution in **physical pixels**, camera path and scene, server population/other players, addons, display brightness, power source, thermal starting state, FPS cap, VSync, renderer, GPU/runtime, mods, and cache state.

Never attribute a multi-variable change solely to FEX or Rosetta. If runtime, renderer and resolution changed together, the experiment is confounded; rerun with one variable isolated.

## Metrics, macOS Tools, Cadence, Units, Permissions and Overhead

Verify tool availability on the target macOS build. If a metric cannot be captured, write `unavailable` with the reason; never infer it.

| Metric | macOS tool / method (proposed) | Cadence | Unit | Permissions / caveats | Overhead and placement |
|---|---|---|---|---|---|
| Launch time to usable game | External stopwatch/screen recording or log timestamp from Play to character/usable UI | Per launch | seconds | Screen recording needs Screen Recording permission; log timestamps may differ from wall clock | Run launch-timing series without Instruments attached; recording itself adds some load |
| Frame times p50/p95/p99 and spikes | Metal HUD (`enableMetalHud` setting) and/or Xcode Instruments (Metal System Trace / Game Performance) via `xcrun xctrace` | Continuous per scene; export percentiles | ms | Developer tools authorization/admin prompt may be required; HUD must be recorded as present/absent | Instrumentation distorts results; do not combine with thermal/battery runs. Record whether the HUD was on |
| Process-tree CPU | `ps -axo pid,ppid,%cpu,rss,command` filtered to app + owned Wine/process tree; `sample <pid> <seconds>` for profiles | 1–5 s polling; `sample` for short windows | `%CPU` (100% = one core; sum may exceed 100%) | `ps` on own processes; `sample` may need developer authorization | Higher cadence and logging cost CPU; keep logs off the measured volume where practical |
| Memory footprint and post-warm-up trend | `footprint <pid>` (physical footprint), `ps -o rss=`, `vmmap -summary <pid>` | Every 60 s during soak; at idle/exit | MB (state RSS vs. physical footprint separately) | `vmmap`/`footprint` may need admin/developer authorization | Periodic `vmmap` is heavier than `ps`; do not sample `vmmap` at frame-time cadence |
| GPU load | `powermetrics --samplers gpu_power,cpu_power,thermal` (sudo) and/or Instruments Metal traces | 1–5 s | reported units from tool (record sampler output verbatim; `%` only if tool reports it) | `powermetrics` requires root/sudo | `powermetrics` sampling adds some load; intervals below 1000 ms are unnecessary |
| Thermal pressure | `pmset -g thermlog` (CPU speed limit / thermal notices) and `powermetrics --samplers thermal` | Continuous log for 30-minute test; start/end state for short runs | tool-reported state/limit | `pmset -g thermlog` generally needs no root; `powermetrics` needs sudo | Low overhead; leave running for the whole 30-minute test |
| Battery drain per hour | `pmset -g batt` and `ioreg -rn AppleSmartBattery` before/after; normalized to %/h (and mWh/h where readable) | Start/end of run on battery | %/h (and mWh/h) | No root for basic output; record starting %, brightness and background load | Normalize to actual elapsed time; do not mix AC and battery runs |
| Energy Impact | Activity Monitor Energy Impact and `powermetrics` package power separately | Spot checks during idle/game | **Relative indicator** for Activity Monitor; mW only from `powermetrics` | Activity Monitor Energy Impact is a relative indicator, **not watts**; never convert it or compare across machines | Activity Monitor polling itself adds small overhead; do not run two samplers for the same claim |
| Input symptoms | Manual notes (missed inputs, cursor alignment, stutter tied to input) | Continuous observation | qualitative + timestamp | None | Keep a fixed camera/movement script |
| Exit time and leftover processes | Process exit timestamp; `pgrep -fl` / `ps` scoped to the session and process tree | Per exit and after 10 s | seconds; process count | `pgrep` on own user processes | Check both app-owned processes and any unrelated Wine processes still alive |
| Launcher idle cost | App only, dashboard open, game not running; `ps`, `footprint`, Activity Monitor, `powermetrics` for wakeups/CPU | 5–10 min steady window | %CPU, MB, wakeups/s, relative Energy Impact | Separate from game runs; same account/state | Quit the game and helper processes first; same sampling overhead caveats |

**Separate launcher idle from game cost.** Report the launcher process footprint/CPU/wakeups with no game running as one table, and the game process tree (app + `wine`/`wineserver` + game children, excluding unrelated processes) as another. Never report a combined number as "launcher idle". Polling scripts should record the exact `ps` filter and whether the launcher was frontmost or occluded.

**Sampling overhead.** Use a pilot run to confirm overhead is small relative to run-to-run noise. Keep one heavy profiling method per run (for example, don't run Instruments Metal trace, `powermetrics` at 100 ms, and Activity Monitor simultaneously with a battery measurement). Record every active tool and cadence alongside results.

## Fillable Result Tables

All cells are `TBD` until filled from a named run. Preserve raw outputs (`.log`, CSV, exported traces) beside the branch evidence or in the PR description summary; never commit credentials, server addresses or personal paths.

### Table 1 — Run Metadata

| Field | Value |
|---|---|
| Build / commit SHA | TBD |
| Variant (stock / Tortoise v0.4.5-test.1 / fork) | TBD |
| Hardware (`hw.model`, chip, RAM) | TBD |
| macOS version / build | TBD |
| Display / physical resolution | TBD |
| Power source and start battery % | TBD |
| Brightness setting | TBD |
| Client build and hash | TBD |
| Runtime (Wine, mtld3d, x87 backend) | TBD |
| Renderer (Metal / DXVK; separate duplicate client?) | TBD |
| Scene / camera path / duration | TBD |
| Server population / addons / mods | TBD |
| Thermal starting state | TBD |
| FPS cap / VSync / MSAA / scale / Retina | TBD |
| Cache state (cold / warm, caches cleared) | TBD |
| Tools active and cadence | TBD |

### Table 2 — Launcher Idle Cost (game not running)

| Build SHA | Variant | Window (min) | CPU % | Footprint (MB) | RSS (MB) | Wakeups/s | Energy Impact (relative) | Notes |
|---|---|---|---|---|---|---|---|---|
| TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 3 — Comparable Runs (game; at least 3 matched runs per variant)

Columns mirror [templates/benchmark.csv](templates/benchmark.csv) where practical.

| Build SHA | Variant | Run | Cold/Warm | Minutes | Renderer | Mods | Physical px | MSAA | VSync | Cap | Launch (s) | p50 (ms) | p95 (ms) | p99 (ms) | CPU % | GPU (tool unit) | Footprint (MB) | Battery (%/h) | Exit (s) | Orphans | Notes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| TBD | TBD | 1 | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |
| TBD | TBD | 2 | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |
| TBD | TBD | 3 | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 4 — Cold vs. Warm Start Series

| Build SHA | Variant | Start type | Cache state | Launch 1 (s) | Launch 2 (s) | Launch 3 (s) | Median (s) | Notes |
|---|---|---|---|---|---|---|---|---|
| TBD | TBD | Cold | TBD | TBD | TBD | TBD | TBD | TBD |
| TBD | TBD | Warm | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 5 — 30-Minute Fanless Thermal Test

| Build SHA | Variant | Start thermal state | Minute | Frame p50 (ms) | Frame p95 (ms) | Frame p99 (ms) | CPU % | GPU (tool unit) | Footprint (MB) | Thermal limit/state | Battery (%/h) | Notes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 6 — 20 Launch/Exit Cycles

| Build SHA | Variant | Cycle | Cold/Warm | Launch (s) | Exit (s) | Orphans left | Footprint after exit (MB) | UI returned idle? | Notes |
|---|---|---|---|---|---|---|---|---|---|
| TBD | TBD | 1–20 | TBD | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 7 — 2-Hour Soak

| Build SHA | Variant | Elapsed (min) | Footprint (MB) | RSS (MB) | CPU % | GPU (tool unit) | Thermal state | Frame p95 (ms) | Frame spikes | Notes |
|---|---|---|---|---|---|---|---|---|---|---|
| TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD | TBD |

### Table 8 — Deviations and Unavailable Metrics

| Run | Expected condition | Observed deviation | Impact on comparability | Unavailable metric | Reason |
|---|---|---|---|---|---|
| TBD | TBD | TBD | TBD | TBD | TBD |

## Leak Investigation (Instruments, `leaks`, ASAN)

Use a disposable account and duplicate client. Distinguish **caches** (bounded, reused, stable after warm-up) from **persistent growth** (continues across repeated idle or scene cycles).

1. **Instruments** (Xcode): attach to the launcher and/or game process tree with Allocations and Leaks; run a fixed cycle (idle dashboard → open Settings/manager → start game → play fixed scene → exit → repeat). Snapshot generations and compare persistent allocations, not transient spikes. Export the trace and record Xcode/Instruments version.
2. **Post-warm-up soak sampling**: sample `footprint`/`ps` every 60 s during the 2-hour soak and after each of the 20 launch/exit cycles. A rise followed by a plateau during warm-up is normal cache behavior; a continuing positive slope in post-warm-up footprint, or growth per cycle that does not return near baseline after idling, is a suspected leak.
3. **CLI checks** on macOS where available: `leaks <pid>` (or `leaks --atExit -- <command>`), `vmmap -summary <pid>`, and heap growth comparisons. Confirm whether tooling requires developer authorization. Never run destructive commands against a live installation.
4. **Sanitizer tests** on the test target: `swift test --sanitize=address` on macOS (not runnable on Windows/Linux). AddressSanitizer covers memory errors in Swift/Objective-C/C test paths; it is not a substitute for Instruments leak checks in Wine/game binaries.
5. **Preserved legacy recipe**: the donor's legacy `origin/audit-display-memory` branch at commit `f2b2fb8` (outside the v0.4.5 bundle; see [CURRENT-STATE.md](CURRENT-STATE.md)) used a throwaway CI recipe that launched the app to Settings, polled RSS, ran `leaks`, and ran `swift test --sanitize=address`. Preserve that procedure as reference only; do not execute archived CI workflows or publish their artifacts. Re-express the same checks manually on a disposable macOS account for the fork.
6. Record each finding with process, cycle count, start/end footprint, trace/log link and whether it reproduces after relaunch. Do not call one noisy sample a leak.

## Regression Thresholds Relative to Run-to-Run Variance

No numeric regression threshold is fixed in Stage 0 because there is no M4 pilot data yet. Use this pre-registration method once baseline runs exist:

1. Run at least 3 (prefer 5 for variance estimation) matched baseline runs; compute run-to-run variability for each primary metric (median/spread of p50, p95, p99 frame time, launch seconds, steady-state footprint, battery %/h).
2. Before testing a candidate change, write down the comparison rule in the PR or task record. Proposed rule: a change is a regression only when the candidate's 3-run median differs from baseline in the worse direction by more than **3× the pooled run-to-run variability** and exceeds the smallest difference the tools can resolve; confirmed by a rerun with at least 3 fresh comparable runs. If observed variance is larger than the expected effect, the experiment cannot resolve the change; report that instead of claiming a win or regression.
3. Treat memory separately: post-warm-up slope and per-cycle residue compared against baseline noise; any monotonic growth across cycles is investigated with Instruments before a threshold verdict.
4. Thresholds are hardware-, macOS-, runtime- and scene-specific. A threshold established on the M4 Air does not transfer to another Mac. Record the baseline commit and raw data used to derive each threshold.
5. Never claim improved FPS, energy use, launch time or stability without measured, comparable evidence; never convert Activity Monitor Energy Impact to watts.

## Decision Gates

### Gate A — Before Stage 4 (native graphics controls, TS-13/TS-14)

- Stable baseline qualified on the fork: at least 3 comparable runs, 30-minute fanless thermal test, 20 launch/exit cycles, 2-hour soak, idle cost separated, no unexplained orphan processes, no global process termination, leak review complete.
- Isolation and shutdown verified in a disposable account; no writes to live user data.
- Only after baseline qualification evaluate `present.maxFps`, `present.maxFrameLatency`, `cursor.scale`, `cursor.software`, `shader.asyncCompile`, `render.scale` and `render.lodBias` against the **exact bundled mtld3d** version.
- For each control verify: backend-specific behavior, effective config precedence, Retina and MetalFX interaction, cursor alignment, text readability, `hardwareCursor` versus `gxCursor`, and a tested rollback. Validate the actual game CVars before exposing any control. Avoid undocumented CPU flags and never change unrelated settings in the same experiment. See [GRAPHICS.md](GRAPHICS.md).

### Gate B — Before Stage 5 (ComfyAtmosphere and advanced MSAA, TS-15)

- Gate A met and Stage 4 controls validated with measured rollback.
- Evaluate ComfyAtmosphere `v0.21.0-test.8` with independent settings and backups; cover water, fog, volumetric light, shadows, sun rays, SSAO and their performance cost against the stable Metal baseline.
- Separate experimental renderer work: the mtld3d change reported at `7992d01317b3c5c1edb1e61132b049fe0d20234f` on `v0.13.0` is **external, optional and hardware-unverified**. Do not assume it exists in either launcher; do not fetch a private repository; do not substitute unverified binaries into a live prefix.
- Required tests before any promotion: INTZ and D24S8 handling, 1x copies, 2x/4x sample-zero resolves, both discard hints, stencil and live color/depth preservation, body-mask and water color resolves, Metal Validation, and authentic `depth:` and `water:` log excerpts. Hardware-unverified Linux/cross-build results do not satisfy this gate.

### Gate C — Release/stable promotion

- Hardware evidence meets release qualification; no performance claim exceeds the measured data. Release packaging/signing/licensing blockers in [RELEASE.md](RELEASE.md) and [SECURITY-LICENSING.md](SECURITY-LICENSING.md) are resolved and independently reviewed.
