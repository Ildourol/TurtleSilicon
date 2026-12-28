# Roadmap

## Product releases (2026-12-28)

These release milestones supplement the engineering stages below. Keep the UI small and make all client changes deliberate and reversible.

| Release | Implementation and evidence required to advance |
|---|---|
| 0.1.0 baseline | Preserve the verified 93adaee DMG and checksum. Run 52176350147 passed 196 tests and mounted checks. No gameplay or M4 performance claim. |
| 0.2.0 compatibility | [Required DLL trial](V0.2.0.md), verified loader backups, recovery, then last user-confirmed good set and per-DLL load evidence. Capture the owner's ordered list. Test both 7272 and 7979 on isolated r17 and r18 profiles with all required DLLs active. Exercise login, reload, helper-dependent addons, camera, combat and exit. Fail the affected combination if any required mod is skipped. |
| 0.3.0 efficiency | Use the same full set, resolution, route, settings and power mode. Record idle and gameplay CPU, memory growth across launches, energy and thermal pressure on M4 Air. Reduce polling, redundant scans, retained tasks and idle work one change at a time. Repeat runs and reject regressions. |
| 0.4.0 graphics | Compare Metal and DXVK with identical settings, foreground and background frame pacing, p95/p99 frame times, cursor, Retina, focus, sleep and external display recovery. Test one limiter at a time. Keep experimental graphics off until measured. |
| 1.0.0 stable | Freeze the tested matrix. Require clean install, upgrade, backup restore, repeated launches and sustained M4 gameplay with every required DLL verified. Resolve blockers, review runtime source and notices, validate signing, mounted hashes and rollback. Obtain explicit release approval. |

### 0.3.0 Efficiency Stage Plan (Post-V3.0 Verified Distribution)

Prerequisite: V3.0 official full-archive lightweight DMG verified on M4 (both `rosetta-v3.2.2-r17` and `fex-preview-3.3.0-r18` cold download, local-archive import equivalence, offline switching, and isolated full-set DLL compatibility). Keep `WowTurbo` disabled and keep zero bundled runtime payloads.

1. **Matched M4 baseline (no tuning changes yet):** Run `scripts/ci/compare_benchmark.py` and `docs/migration/templates/five-way-benchmark.csv` using identical client build, resolution, route, graphics settings, DLL list, and power mode. Capture idle launcher CPU/RSS, active gameplay CPU/RSS, repeated-launch memory delta (5 launches), energy impact, thermal state, p95/p99 frame times, and cold/warm launch times.
2. **Launcher idle & polling efficiency (one change at a time):** Profile `WineProcessMonitor`, `RuntimeSession` warm-launch verification stamp (inner `wine.app` binary on FEX), dashboard refresh timers, and retained async tasks. Eliminate redundant filesystem scans and background polling while idle without loosening isolation or safety checks.
3. **Storage & cache hygiene (no compact repacks):** Measure real disk footprint of launcher `.app`/DMG, cold downloads (`160.10 MB` Rosetta / `199.20 MB` FEX), extracted runtimes (`407.60 MB` Wine + `19.13 MB` Patching for Rosetta; `569.83 MB` Wine + `27.14 MB` Patching for FEX), peak staging headroom, bottles, and shader caches. Verify safe cleanup of completed downloads/staging without ever deleting installed runtimes, bottles, or client data.
4. **Targeted regression gate:** Re-run identical matched M4 measurements after each single change; reject any regression in FPS, 1% lows, p95/p99 frame pacing, startup time, thermal throttling, or DLL compatibility. Record measured vs pending numbers strictly — never fabricate performance claims.
5. **Exit criteria:** Reproducible matched before/after benchmark tables, verified zero memory leak growth across repeated launches, zero disabled upstream optimizations in `config/performance/optimization-registry.json`, and explicit owner sign-off before advancing to `0.4.0 graphics`.

Next launch target: one approved native ARM64 test candidate, one isolated full-set end test and a written pass/fail report. CI alone cannot confirm a stable release.


Working milestones for **Tortoise Silicon Mod**, a fork of `WoWSilicon/WoWSilicon` at `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (zero drift from upstream at Stage 0). Validate every statement against the current checkout before implementation. **No calendar deadlines are set.** Progress is gated by evidence, not dates.

Related documents: [TASKS.md](TASKS.md) (17 dependency-ordered tasks), [SOURCE-MAP.md](SOURCE-MAP.md) (pinned upstream/donor refs), [decisions/README.md](decisions/README.md) (ADR-001–ADR-006, all Proposed), [CURRENT-STATE.md](CURRENT-STATE.md), [TESTING.md](TESTING.md), [PERFORMANCE.md](PERFORMANCE.md), and [RELEASE.md](RELEASE.md).

## Status Vocabulary (Keep Separate)

| Label | Meaning |
|---|---|
| **Documented** | Written in the handbook, source-referenced with a pinned path/SHA, and checked by `python scripts/check-migration-docs.py` and `git diff --check`. Does not mean code exists. |
| **Implemented** | Code merged on an approved branch for this fork. Does not mean built, run, or working on macOS. |
| **Tested on macOS** | Commands/checks were actually executed on macOS with recorded commands, exit codes, results, and skipped platform checks. A Windows/Linux offline check is not macOS testing. |
| **Verified in game** | Observed in a running supported client on the target hardware with recorded conditions. A build, version string, or synthetic fixture is not in-game verification. |
| **Released** | A signed/notarized artifact was published through a fork-owned channel after explicit approval and release-readiness review. No release has occurred. |

**Current Stage 0 snapshot:** the handbook and decisions are documented; no production Swift, CI, packaging, or release changes are implemented; no fork change is tested on macOS or verified in game; nothing is released. All 17 tasks in [TASKS.md](TASKS.md) are **Planned — not implemented**.

## Dependency Flowchart

```mermaid
flowchart TD
    subgraph ST0["Stage 0 — Documentation and Tooling Foundation"]
        FOUND["Stage 0 handbook and decisions (documented only)"]
    end

    subgraph ST1["Stage 1 — Isolated baseline (TS-01 to TS-04)"]
        T01["TS-01 Baseline (source and runtime versions)"]
        T02["TS-02 Identity and update isolation (no old hosts)"]
        T03["TS-03 Side-by-side bottles (fresh paths, no deletion)"]
        T04["TS-04 Runtime provenance (arch, license, checksum)"]
    end

    subgraph ST2["Stage 2 — Reliable lifecycle and measured baseline (TS-05 to TS-07)"]
        T05["TS-05 Process lifecycle (scoped ownership, no global kill)"]
        T06["TS-06 Private diagnostics (redacted export)"]
        T07["TS-07 Sustained baseline (matched runs and thermal soak)"]
    end

    subgraph ST3["Stage 3 — Selective feature migration (TS-08 to TS-12, TS-16, TS-17)"]
        T08["TS-08 Client recognition (read-only profile)"]
        T09["TS-09 Loader diagnostics (listed, loaded, verified)"]
        T10["TS-10 Realm audit (dry-run diff and backups)"]
        T11["TS-11 Safe addon checkout (validate and restore)"]
        T12["TS-12 Accessible launch UI (650x600 and VoiceOver)"]
        T16["TS-16 MPQ and patch review (inspection only)"]
        T17["TS-17 Developer CLI (archived until needed)"]
    end

    subgraph ST4["Stage 4 — Validated native controls (TS-13 to TS-14)"]
        T13["TS-13 Native controls (one writer per backend)"]
        T14["TS-14 Power and input (opt-in recommendations)"]
    end

    subgraph ST5["Stage 5 — Deferred experimental graphics (TS-15)"]
        T15["TS-15 Atmosphere and MSAA (gated, opt-in, rollback to stock)"]
    end

    REL["Release readiness review (fork sign, appcast, licenses; explicit approval)"]

    FOUND --> T01
    T01 --> T02
    T02 --> T03
    T03 --> T04
    T04 --> T05
    T05 --> T06
    T06 --> T07
    T07 --> T08
    T05 --> T17
    T08 --> T09
    T08 --> T10
    T08 --> T11
    T08 --> T16
    T09 --> T12
    T10 --> T12
    T11 --> T12
    T12 --> T13
    T13 --> T14
    T14 --> T15
    T15 --> REL
```

## Stage 0 — Documentation and Tooling Foundation

**Milestone:** verifiable handbook, role/skill routing, pinned reference map, and a dependency-ordered backlog with no production changes.

**Entry criteria**
- **Documented:** migration kit, 10 role cards, 12 project skills, and existing handbook files available for audit.
- **Implemented:** no production Swift, CI, packaging, or release changes required by this stage.
- **Tested on macOS:** not applicable; this stage uses dependency-free offline checks only.
- **Verified in game:** not applicable.
- **Released:** not applicable; tags, releases, notarization, and pushes require explicit approval.

**Exit criteria**
- **Documented:** [ROADMAP.md](ROADMAP.md), [TASKS.md](TASKS.md) (`TS-01`–`TS-17`), [SOURCE-MAP.md](SOURCE-MAP.md) (pinned upstream/donor URLs; fork/upstream labels correct), and [decisions/README.md](decisions/README.md) with `ADR-001`–`ADR-006` expanded from the decision template; `TEST-MAP.csv` remains valid with 105 routes; relative links resolve.
- **Implemented:** none — production code, CI workflows, packaging, and release scripts are untouched during Stage 0.
- **Tested on macOS:** none claimed; `python scripts/check-migration-docs.py` and `git diff --check` are offline checks run on the audit workstation, not macOS runtime verification.
- **Verified in game:** none.
- **Released:** none; no tags pushed, no GitHub release, no notarization, no publish.

## Stage 1 — Isolated Baseline (TS-01 to TS-04)

**Milestone:** reproduce the pinned baseline safely in isolation with a distinct fork identity, separate data paths, neutralized foreign update/telemetry routes, verified runtime provenance, and non-destructive install behavior.

**Entry criteria**
- **Documented:** Stage 0 exit met; ADR-001/ADR-002/ADR-003/ADR-005 reviewed against [BASELINES.md](BASELINES.md), [ISOLATION.md](ISOLATION.md), and [RELEASE.md](RELEASE.md).
- **Implemented:** inherited `2d383ff` checkout builds as-is on a disposable macOS account with Swift 6/macOS 14+ toolchain; no live user data paths are targeted.
- **Tested on macOS:** baseline package/app build and existing tests recorded separately from fork changes; available macOS build rig confirmed (or gap recorded).
- **Verified in game:** not required to enter; no live game folder or bottle is used.
- **Released:** none; no remote push of identity/release changes without approval.

**Exit criteria**
- **Documented:** exact source and runtime provenance recorded (Package/Project/Info.plist version `3.2.2`/`30202`, Wine `11.13` x86_64 r17, mtld3d `v0.7.0`, DXVK `3.1`, x87sidecar `v1.7.0`); Preview 3.3.0/FEX source gap stated; fresh identity/path map avoids both `WoWSilicon` and legacy `TurtleSilicon`; update/telemetry/CI neutralization documented.
- **Implemented:** `TS-01`–`TS-04` merged on an approved branch: fresh bundle/display/App Support/bottle/log identifiers, `MigrationService` legacy deletion neutralized for this fork, upstream Sparkle/appcast key and telemetry fallback disabled by default, fail-closed runtime provenance checks, and non-destructive side-by-side paths. No production release workflow, signing, or upstream publishing change is enabled.
- **Tested on macOS:** `swift test` on macOS 14+/Swift 6 passes; offline startup test observes no requests to `wowsilicon.github.io` or `telemetry.wowsilicon.workers.dev`; disposable fixture snapshots prove existing `WoWSilicon`, `TurtleSilicon`, `~/.wine`, and client files stay byte-identical after migration/launch attempts; bad/truncated/wrong-arch runtime archive preserves the last verified runtime.
- **Verified in game:** not required to exit Stage 1; any launch smoke is done on disposable copies and recorded as preliminary only.
- **Released:** none; release remains blocked until later gates and explicit approval.

## Stage 2 — Reliable Lifecycle, Private Diagnostics, Sustained Baseline (TS-05 to TS-07)

**Milestone:** deterministic launch/shutdown without global Wine termination or stuck UI, redacted diagnostics, and a measured baseline under current graphics on the target M4 MacBook Air.

**Entry criteria**
- **Documented:** Stage 1 exit met; lifecycle contract in [ARCHITECTURE.md](ARCHITECTURE.md), redaction requirements in [SECURITY-LICENSING.md](SECURITY-LICENSING.md), and experiment plan in [PERFORMANCE.md](PERFORMANCE.md) agreed.
- **Implemented:** Stage 1 isolated identity/paths/runtime available on a disposable macOS test account with a disposable duplicate client and fresh bottle.
- **Tested on macOS:** Stage 1 checks passing; baseline client copy hash recorded; target hardware availability confirmed or explicitly recorded as missing.
- **Verified in game:** disposable client launch reachable (preliminary evidence; not a stability claim).
- **Released:** none.

**Exit criteria**
- **Documented:** process ownership contract, timeout/cancellation behavior, error-category diagnostic spec, and baseline experiment record with deviations and unavailable metrics documented.
- **Implemented:** `TS-05`–`TS-07` merged: scoped process matching/termination (no global `SIGKILL`/`forceQuitWine`), bounded prepare/audio checks, captured exit status/stdout/stderr, preflight failure surfacing, UI state recovery, and redacted export with read-only permission option.
- **Tested on macOS:** cancel during start; double quit with an unrelated Wine child alive (child survives); forced reentrancy does not wedge `isGameOperationInProgress`; synthetic blocked/early exits export only error category and no usernames/hosts/args/tokens; three matched baseline runs plus 30-minute thermal soak (with 20 launch/exit cycles and two-hour soak as performance qualification).
- **Verified in game:** disposable client launch reaches usable game and exits cleanly with no leftover owned processes; observed behavior recorded, but no FPS/energy/stability improvement claim is made.
- **Released:** none; no public artifact.

## Stage 3 — Selective Feature Migration (TS-08 to TS-12, TS-16, TS-17)

**Milestone:** migrate only the client recognition, loader diagnostics, realm audit, safe addon checkout, accessible launch UI, read-only MPQ/patch review, and archived-CLI boundary needed for a valid comparison, re-running Stage 2 baseline checks after each slice.

**Entry criteria**
- **Documented:** Stage 2 exit met; `FEATURE-MATRIX.md` decisions and `TEST-MAP.csv` routes reviewed for each slice; donor licensing/attribution noted.
- **Implemented:** Stage 2 lifecycle/diagnostics/baseline is merged and passing; no duplicate launcher or global kill path remains.
- **Tested on macOS:** Stage 2 checks green; target client fingerprints documented (Turtle WoW 1.18.1 build 7272 exact size/hash; VanillaFixes 1.5.3; DLL compatibility list) using synthetic fixtures only in Git.
- **Verified in game:** Stage 2 disposable launch baseline recorded.
- **Released:** none.

**Exit criteria**
- **Documented:** per-slice acceptance evidence, excluded work, rollback, and updated compatibility/security notes recorded; `TEST-MAP.csv` routes still valid; CLI remains archived unless an approved user workflow requires it.
- **Implemented:** `TS-08`–`TS-12`, `TS-16`, and `TS-17` (where applicable) merged incrementally: read-only build 7272 profile with exact size+hash; loader states separated as listed/loaded/verified with BOM/unsafe path rejection and preserved `dlls.txt` order; realm dry-run diff + backups for `realmlist.wtf`/`WTF/Config.wtf`; safe addon checkout/update/remove with traversal/symlink/archive validation; accessible adaptive launch UI with preflight/path/status; MPQ/patch inspection only with unknown-build no-patch guarantee; developer CLI boundary.
- **Tested on macOS:** targeted tests pass for wrong size/hash -> unknown and unchanged client; BOM/unsafe path rejection; conflicting realm/patchlist preserved on cancel and restore byte-identical; traversal/failed addon update preserves favorites/files; narrow 650x600 window, large text, keyboard, VoiceOver, and truncated action-button regression; unknown build never triggers patch; `swift test` passes on macOS.
- **Verified in game:** recognized 7272 build under a documented server path; VanillaFixes alone and one documented DLL set tested one-at-a-time; listed/loaded/verified states match observed game logs; direct launch fallback works for one session; interface states and accessibility observed on macOS; `VanillaHelpers.dll` remains disabled by default; ComfyAtmosphere and advanced MSAA remain off.
- **Released:** none; no tag, release, or appcast publish.

## Stage 4 — Validated Native Controls and Hardware Recommendations (TS-13 to TS-14)

**Milestone:** validated native graphics, power, and input controls with one writer per backend, preserved user settings, honest hardware recommendations, and unsupported combinations unavailable with an explanation.

**Entry criteria**
- **Documented:** Stage 3 exit met; settings eligibility must establish version, type, range, and effective value; performance experiment plan updated for baseline comparisons.
- **Implemented:** Stage 2/3 services and tests stable; config backup/restore available.
- **Tested on macOS:** Stage 3 checks green; synthetic config fixtures cover comments, duplicate keys, CRLF, and non-UTF-8 cases.
- **Verified in game:** documented baseline graphics and loader behavior from Stage 3.
- **Released:** none.

**Exit criteria**
- **Documented:** per-backend control matrix, unsupported-combination explanations, power/input recommendations, and hardware guidance (M4 Air thermal/battery observations) recorded; no unsupported claims.
- **Implemented:** `TS-13`–`TS-14` merged: `ConfigService`/`DXVKConfigService`/`RetinaModeService` single-writer per backend and per-client/renderer scoping; `OptionAsAltService` and registry edits guarded against live `wineserver`; opt-in power/input recommendations; previous preferences restored cleanly.
- **Tested on macOS:** repeated saves preserve unrelated lines/comments/CRLF; backend switch writes only owning backend and restores exact original bytes; clean restoration proven; `user.reg` guard tests; battery/frame-time comparison against TS-07 protocol with matched conditions recorded; unsupported combinations disabled with visible explanation.
- **Verified in game:** native controls take effect and restore in the running client for supported backends; cursor alignment, text readability, `hardwareCursor` vs `gxCursor`, and input behavior confirmed before offering controls; no unmeasured multi-variable claims.
- **Released:** release-readiness review may begin only after this exit; still no tag/release without explicit approval, independent signing, appcast ownership, and license audit.

## Stage 5 — Deferred Experimental Graphics (TS-15)

**Milestone:** optional, separate experimental qualification of `ComfyAtmosphere v0.21.0-test.8`, advanced MSAA, and external INTZ `mtld3d` `7992d01317b3c5c1edb1e61132b049fe0d20234f` (v0.13.0), only after platform stability gates pass, with stock renderer/MSAA 1x as the default and exact rollback.

**Entry criteria**
- **Documented:** Stage 4 exit met; experimental renderer plan, provenance/license review, and explicit owner approval for Stage 5 work recorded; ADR-006 revisited.
- **Implemented:** stable Stage 4 baseline and configuration backup/restore; no game or mod binary edits; no private repository fetch.
- **Tested on macOS:** Stage 4 checks green; Metal Validation and log-capture procedures ready on qualifying Apple Silicon hardware.
- **Verified in game:** Stage 4 verified baseline under stock renderer and MSAA 1x.
- **Released:** none; experimental features are not part of default builds.

**Exit criteria**
- **Documented:** experimental renderer qualification report with provenance, test matrix, authentic `depth:` and `water:` log excerpts, hardware/version records, and rollback proof; ComfyAtmosphere and external INTZ `mtld3d` `7992d013` remain marked external/optional/hardware-unverified unless evidence says otherwise.
- **Implemented:** `TS-15` implemented only as a separate opt-in experimental path; stock renderer + MSAA 1x remains default; `ComfyAtmosphere` off by default; `VanillaHelpers.dll` stays disabled; no game/mod binary edits or private repo fetch.
- **Tested on macOS:** Metal Validation on qualifying M4 hardware; matrix for INTZ and D24S8, 1x copies, 2x/4x sample-zero resolves, both discard hints, stencil and live color/depth preservation, body-mask and water color resolves; rollback restores stock renderer and MSAA 1x.
- **Verified in game:** M4 validation with genuine `depth:` and `water:` log excerpts; water/fog/volumetric light/shadows/sun rays/SSAO reviewed separately; failures remain isolated from stable platform features.
- **Released:** only after a separate release-readiness approval with fork-owned signing, appcast, notarization, and completed [SECURITY-LICENSING.md](SECURITY-LICENSING.md)/[RELEASE.md](RELEASE.md) audit; otherwise remain unreleased and deferred.

## Queued for Next Release (`v1.1.0`)

- **One-click `MTLD3D_CONFIG` UI (`color.space` + `present.maxFps`):** Add optional `mtld3dColorSpace` (`accurate` / `passthrough`) and `mtld3dMaxFPS` fields on `GraphicsSettings`, emit `MTLD3D_CONFIG` in `LaunchService` only when `.mtld3d` is active (without overwriting user-set `MTLD3D_CONFIG`), and strip it on `.d9vk` (pattern observed in OctoMac `GameLauncher.swift:314-315`).
- **Actionable runtime-switch error message:** Replace the generic `"Profile unavailable or busy."` in `MainDashboardViewModel.switchRuntime()` (`MainDashboardViewModel.swift:179-180`) with the exact blocking reason (e.g. `wineProcessCount > 0`, active poll/check/config/audio flag, missing profile, or `versionsPersistenceBlocked`).
- **Show & toggle root DLLs directly in Mod Manager:** Extend `ModService.scanMods` / `ModManagerView` to list and toggle root DLLs beside `WoW.exe` (such as `actioncamera.dll`, `twow-voice-bridge.dll`, `nampower.dll`, `VanillaHelpers.dll`, `UnitXP_SP3.dll`, `ClassicAPI.dll`, `lexara112.dll`) alongside `mods/`, clearly labeling Root vs `mods/`.
- **Evaluate `mtld3d v0.15.5` & `x87sidecar v1.9.1` (upstream `athei/mtld3d`, `athei/x87sidecar`):**
  - `mtld3d v0.15.5` (`2026-11-17`): caps scaled Retina drawables to panel pixels (#1236, avoids wasted GPU work on MacBook Air) and zero-fills unwritten `MANAGED`/`SYSTEMMEM`/`SCRATCH` texture regions (#1238/#1237, fixes thin-line font atlas artifacts like `lexara112`).
  - `x87sidecar v1.9.1` (`2026-11-03`): fixes attach hang on macOS 15.8.1+ (#47), maps Rosetta opcode IDs by name (#37), and targets macOS 14.0 (CI-tested on 15, 26, 27).
  - Verify as an opt-in upgrade on M4 after `v1.0.0` baseline testing (do not change pinned official `r17`/`r18` archives silently).
- **Investigate `actioncamera.dll` & `twow-voice-bridge.dll` under Rosetta r17 (and FEX r18):**
  - `Project Voice/docs/architecture/MAC_CLIENT_COMPATIBILITY.md` confirms `TwowVoice` Lua 5.0 addon is expected to work on macOS, while `twow-voice-bridge.dll` (live mic/audio capture, UDP 9442 relay, worker spawn) is unverified under Wine/FEX/Rosetta. Note: headless TTS/STT workers run server-side on Oracle Cloud ARM64; the Mac only needs audio I/O / bridge support.
  - `Project tortoisecamera` marks the Wine/Proton track as separate/untested (`docs/compatibility/CLIENTS.md`).
  - Capture actual load/crash logs on Rosetta r17 once root DLLs are surfaced in Mod Manager.
