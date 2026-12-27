# CI/CD Build Baseline Report

**Repository:** `Ildourol/TurtleSilicon` (Tortoise Silicon Mod / Tortoise WoW)  
**Baseline anchor:** `tortoise` @ `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`  
**Observation source:** GitHub Actions metadata observed via `gh` API  
**Last updated:** 2026-12-27

> [!NOTE]
> **Strict evidence labeling:** Every timing, status, and byte size below is **observed** from GitHub Actions runs or verified local/upstream artifacts. Queue wait time and runner execution time are reported separately. Where a value is computed from observed values (e.g., unattributed overhead), it is explicitly marked **inferred**. Post-optimization timings are **unmeasured / pending macOS CI**.

## 1. Observed GitHub Actions Runs (Queue Wait vs Runner Execution)

| Run ID | Commit | Runner | Attempt | Queue Window (UTC/observed) | Queue Wait | Runner Execution Window | Execution Duration | Outcome / Key Observation |
|---|---|---|---|---|---|---|---|---|
| `52157615348` | `e076383` | *(see GH UI)* | 1 | `19:10:24` → `19:25:38` | `15m14s` total | — | — | Failed (earlier run prior to `67e6a8e`) |
| `52160792279` | `67e6a8e` | `macos-26` | 1 | `19:36:57` → `19:51:58` | `15m01s` | — (never started) | `0s` | Cancelled — queue timeout |
| `52160792279` | `67e6a8e` | `macos-26` | 2 | *(not recorded in summary)* | *unrecorded* | *(Swift build only cited)* | Swift build `46s` (total *unrecorded*) | Failed `Run unit tests` (`194/195` passed; x87 diagnostic label bug fixed in `4c29c0c`) |
| `52169989808` | `4c29c0c` | `macos-26` | 1 | `20:54:07` → `21:09:08` | `15m01s` | — (never started) | `0s` | Cancelled — queue timeout |
| `52169989808` | `4c29c0c` | `macos-26` | 2 | `21:09:21` → `21:09:26` | `5s` | `21:09:26` → `21:14:54` | `5m28s` (`328s`) | Failed `Verify DMG contents` (`8s`): missing `Contents/Resources/Patching/DllLoader/libDllLdr.dll` (`196/196` tests passed) |
| `52170014295` | `4c29c0c` | `macos-15` | 1 | `20:54:19` → `21:09:20` | `15m01s` | — (never started) | `0s` | Cancelled — queue timeout |
| `52170019404` | `4c29c0c` | `macos-15-intel` | 1 | `20:54:38` → `21:09:38` | `15m00s` | — (never started) | `0s` | Cancelled — queue timeout |
| `52176350147` | `93adaee` | `macos-15-intel` | 1 | `21:47:21` → `21:57:26` | `10m05s` | `21:57:26` → *(in progress)* | `Build` `2m06s`, `Test` `56s` | Passed debug build + unit tests on Intel `x86_64`; moved to `mingw-w64` (read-only live run) |
| `52174515160` | `93adaee` | `macos-15` | 1 | `21:47:05` → `22:02:05` | `15m00s` | — (never started) | `0s` | Cancelled — queue timeout (read-only live run) |
| `52172634340` | `93adaee` | `macos-26` | 1 | `21:47:04` → `22:02:05` | `15m01s` | — (never started) | `0s` | Cancelled — queue timeout (read-only live run) |

### Key Queue Findings (*Observed*)

- **6 of 7 initial attempt-1 macOS jobs** (`52160792279`, `52169989808`, `52170014295`, `52170019404`, `52174515160`, `52172634340`) timed out in the GitHub macOS queue at **15m00s–15m01s** without executing a single build step.
- Queue contention affected **all three macOS runner labels** (`macos-26`, `macos-15`, and `macos-15-intel`).
- Even when `52169989808` attempt 2 acquired a `macos-26` runner in **`5s`**, that behavior was an exception rather than the norm; `52176350147` queued `10m05s` on `macos-15-intel` while `52174515160` and `52172634340` both hit the 15-minute queue timeout at `22:02:05Z`.

## 2. Step-Level Breakdown — Run `52169989808` Attempt 2 (`4c29c0c`, `macos-26`)

Total observed job execution time: **`5m28s` (`328s`)**, `21:09:26` → `21:14:54`.

| Step | Observed Duration | Seconds | Share of `328s` *(inferred)* | Result |
|---|---:|---:|---:|---|
| `Build package` (debug) | `1m12s` | `72s` | `22.0%` | Passed |
| `Run unit tests` | `43s` | `43s` | `13.1%` | Passed (`196/196`) |
| `Ensure mingw-w64` | `58s` | `58s` | `17.7%` | Passed |
| `Restore pinned Wine runtime` | `10s` | `10s` | `3.0%` | Passed |
| `Build ad-hoc signed test DMG` | `1m57s` | `117s` | `35.7%` | Passed |
| `Verify DMG contents` | `8s` | `8s` | `2.4%` | **Failed** — missing `libDllLdr.dll` at expected bundle path |
| `Post Cache SwiftPM build artifacts` | — | — | — | **Skipped** due to previous failure |
| *Other (checkout, toolchain, cache restore, teardown)* *(inferred residual)* | `20s` | `20s` | `6.1%` | *Inferred from `328s - 308s`* |
| **Total job execution** | **`5m28s`** | **`328s`** | **`100.0%`** | **Failed** |

### Execution Bottlenecks (*Observed* + *Inferred*)

1. **DMG build (`1m57s` / `117s`)** is the single largest execution step (includes release Swift build, `audio_helper`, `app_icon`, copying the `569.8 MB` `Wine/` tree, ad-hoc `codesign`, and `hdiutil create`). Individual sub-step timings inside this shell block were not separately timed in baseline (**unmeasured**).
2. **Debug Swift build (`1m12s` / `72s`)** runs before `Build ad-hoc signed test DMG` invokes a separate release build (`make build`, `ci-macos.yml:185`), meaning the package is compiled twice in a DMG dispatch (**observed in workflow source**).
3. **`Ensure mingw-w64` (`58s`)** spends nearly a full minute installing/checking `i686-w64-mingw32-gcc` via Homebrew on a cold runner.
4. **Runner queue wait (`15m01s` timeouts)** dominates wall-clock developer wait time by roughly **2.7×** over the `5m28s` execution window whenever a queue timeout occurs (*inferred comparison*).
5. **Cache loss on failure:** Because `Post Cache SwiftPM build artifacts` was skipped after `Verify DMG contents` failed, no SwiftPM cache was persisted from the `5m28s` run.

## 3. Verified Archive, Runtime, and DLL Sizes & Pins

### Runtime Archives and Extracted Tree (*Observed*)

| Artifact | Size (Bytes) | Approx. Size (MiB) | SHA-256 / Composition | Source |
|---|---:|---:|---|---|
| `WoWSilicon_3.3.0_Preview.zip` | `199,199,827` | `190.0` | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | Pinned in `.github/workflows/ci-macos.yml:153-155` |
| Extracted `Wine/` directory (Preview 3.3.0) | `569,826,716` | `543.4` | `1,836` regular files, `14` symlinks | Verified from unpacked Preview archive |
| `WoWSilicon-WineRuntime-r17.tar.xz` | `63,744,856` | `60.8` | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` | Pinned in `Packaging/WineRuntime/artifact-lock.json:1-8` |

*Inferred ratios:*
- The extracted Preview `Wine/` tree is **2.86×** larger than `WoWSilicon_3.3.0_Preview.zip` (`569,826,716 / 199,199,827`) and **8.94×** larger than `WoWSilicon-WineRuntime-r17.tar.xz` (`569,826,716 / 63,744,856`).

### Pinned Preview 3.3.0 DLLs (*Observed* from `upstream/WoWSilicon_3.3.0_Preview.app`)

| Relative Path (under `Patching/`) | Size (Bytes) | SHA-256 |
|---|---:|---|
| `DllLoader/libDllLdr.dll` | `11,776` | `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd` |
| `dxvk-kosmickrisp/d3d9.dll` | `20,064,716` | `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab` |
| `libSiliconPatch/vanilla/libSiliconPatch.dll` | `373,248` | `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592` |

## 4. What Is Not Measured Yet

The following metrics remain **unmeasured** and must not be estimated as achieved results:

- Total duration of `52160792279` attempt 2 (only the `46s` Swift build duration is recorded in the baseline dataset).
- Final outcome and total duration of live run `52176350147` on `93adaee` (`macos-15-intel`; `52174515160` and `52172634340` timed out/cancelled at `22:02:05Z`).
- Sub-step breakdown inside `Build ad-hoc signed test DMG` (`make build`, `audio_helper`, `app_icon`, `cp -R .wine-runtime`, `codesign`, `hdiutil create`).
- Warm-cache SwiftPM build/test duration and archive cache restore/extract duration on `macos-26`.
- `r17-rosetta` DMG build duration on `macos-26`, `macos-15`, or `macos-15-intel`.
- Any M4 MacBook Air runtime, Metal/DXVK, thermal, battery, or in-game metric.
