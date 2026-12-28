# Rosetta v3.2.2 & FEX Preview 3.3.0 Upstream Parity Report

**Updated:** 2026-12-28 · **Branch:** `feat/0.2.0-dll-manager` · **Base audited:** `6b93df41e2ea0a6b607d5fa1008dd9a240a60017`  
**References:** WoWSilicon `v3.2.2` (`5276d92627f26334f6580270eabadf22361d3717`), WoWSilicon `Preview3.3.0` (`2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`), Tortoise-Mac `v0.4.5-test.1` (`74877eb9c0f27203c0455afdf661cfcf99658c8d`), OctoMac `v0.1.17` (`248bb41d4a55b19e7f24dbe4821784ef4a42a564`).

> **Important evidence boundary:** All checks in this session were performed offline on Windows. **Zero Swift compilation, `swift test`, macOS CI dispatches, DMG builds, or M4 gameplay benchmarks were executed.** Performance parity is **NOT claimed** until matched five-way M4 MacBook Air measurements confirm it.

## Critical Upstream Finding: Git Source vs Binary Payloads

- `git diff --stat 5276d926..2d383ffa` touches **only two files**: `tools/telemetry-worker/schema.sql` (+2) and `tools/telemetry-worker/worker.js` (+114/-20). **Zero Swift/packaging/runtime differences exist in Git source.**
- Actual runtime payloads differ drastically between official releases:
  - **`WoWSilicon-3.2.2.dmg`** (`160,097,681` B, `53771ef7…`): x86_64 Wine 11.13 r17 (`bin/wine` & `wineserver` Mach-O `minos` **26.2**), `mtld3d` **v0.7.0** (`minos` 15.0), `d9vk` 1.10.3 (`033cef34…`, MoltenVK `minos` 11.0), KosmicKrisp (`61fb0493…`, `minos` **26.5**), patch `0003` compiled into `ntdll.so`, `rosettax87` (`67cbdd70…`, `minos` 26.0), `x87sidecar` v1.7.0 (`30c151a7…`, `minos` 14.0), `winerosetta.dll` (`6178fac1…`), `libDllLdr.dll` (`ff9955bd…`).
  - **`WoWSilicon_3.3.0_Preview.zip`** (`199,199,827` B, `b9d7c960…`): ARM64 Wine 11.13 r18 (`bin/wine` 240 B wrapper → `wine.app` `LSMinimumSystemVersion` **26.5**), FEX `e9c10341…` statically linked inside `xtajit.dll` (5.26 MB) & `xtajit64.dll` (5.84 MB), `mtld3d` **v0.13.0**, DXVK **3.1.1** (`2a8f5f76…`, 20.06 MB) + KosmicKrisp (`26.2.99`), `wowsilicon-launch` sets `FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, `WINEDEBUG=-all`.

## Master Parity Matrix (Rosetta v3.2.2 Focus + FEX Preview 3.3.0)

| Feature | Original v3.2.2 | Previous TurtleSilicon (`6b93df4`) | Updated TurtleSilicon | Verification status |
|---|---|---|---|---|
| Wine binary & arch (`r17`) | x86_64 Wine 11.13 r17 (`minos` 26.2) | Downloaded r17 verified, but `static let trustedSession` latched `false` if installed after boot | Generation/stat-keyed `RuntimeSession` trust & verification cache; instant launch after same-session install | `source_verified` (macOS CI pending) |
| `x87sidecar` cooperative attach | Patch `0003` + `X87_SIDECAR_PATH` (`v1.7.0`) | Preserved; `expectedBundlePath` pointed into `.app` instead of managed root | Preserved; `expectedBundlePath` resolves managed runtime root; gated strictly off on FEX | `archive_verified` + `source_verified` |
| `rosettax87` JIT helper | Default enabled (`ROSETTA_X87_PATH` + `libRuntimeRosettax87`) | Preserved as Rosetta default; gated off on FEX via `effectiveX87` | Preserved; mutual exclusion with `x87sidecar` and FEX enforced; Safe Mode disables helper | `archive_verified` + `source_verified` |
| FEX `wowsilicon-launch` env | N/A (Rosetta only) | **Missing** (`FEXRuntimeProvider.extraLaunchEnvironment` returned `[:]` and had zero callers) | **Restored:** `FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, `WINEDEBUG=-all` wired into `LaunchService` & `BundledWineRuntime` | `archive_verified` + `source_verified` (M4 A/B pending) |
| Cross-runtime env isolation | N/A (single runtime) | Custom/host `FEX_*`, `DXVK_ASYNC`, `MVK_*` could leak across runtimes | `PerformanceProfile.stripCrossRuntimeEnvironment` strips opposite-runtime keys in `makeEnvironment` & `shellEnvironmentAssignments` | `source_verified` |
| Rosetta `MVK_*` / `DXVK_ASYNC` | `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1 DXVK_ASYNC=1` | Hardcoded inline in `LaunchService` (`extraLaunchEnvironment()` dead) | Provider-driven from `RosettaRuntimeProvider.extraLaunchEnvironment()` in both game & third-party launch paths | `source_verified` |
| `WINE_LARGE_ADDRESS_AWARE=1` | Enabled on game/third-party/tweaks/patch | Preserved | Preserved and surfaced in `OptimizationDiagnostics` | `source_verified` |
| D9VK / DXVK / KosmicKrisp pins | D9VK 1.10.3 (`033cef34…`) + MoltenVK; KK (`61fb0493…`, 26.5+) | Correct pins, fragile `PatchingStatusChecker.bundledD3D9Checksum`, no log verification | Aligned `bundledD3D9Checksum` with `activeProvider`; `OptimizationDiagnostics` parses *actual* `DXVK:` banner from latest launch log to catch `1.10.3` on FEX | `archive_verified` + `source_verified` |
| MTLd3D version separation | `v0.7.0` (`minos` 15.0) | `v0.7.0` (Rosetta) / `v0.13.0` (FEX) | Strictly preserved per runtime; never downgraded or cross-mixed | `archive_verified` |
| Shader & pipeline caches | Default bottle/game behavior | `DXVK_STATE_CACHE_PATH`/`MESA_SHADER_CACHE_DIR` omitted from `makeShellCommand` (lost in Terminal/shortcuts); dir never created; Rosetta overlay missed `mtld3d_shaders.bin`/`mtld3d-logs`/`*.dxvk-cache` | Exported in `makeShellCommand`; `<bottle>/graphics-cache` created before launch; Rosetta overlay isolates `mtld3d_shaders.bin`, `mtld3d-logs`, `*.dxvk-cache` | `source_verified` (POSIX vs `Z:\` pending macOS) |
| Cursor scaling (`dxvk.conf` / `mtld3d.conf`) | `d3d9.enlargeHardwareCursor` + `cursor.scale` | Case-sensitive writer; collapsed intentional blank lines on remove | Case-insensitive regex; stops collapsing blank lines | `source_verified` |
| `winerosetta.dll` & `dlls.txt` safety | Required first-loaded shim; lossy `updateDllsTxt` | Lossy Rosetta `updateDllsTxt`/`removeDllEntries` stripped comments/CRLF/encoding; `PatchingStatusChecker` showed `Applied` on FEX even with `winerosetta.dll` listed | Byte-preserving Rosetta `updateDllsTxt`/`removeDllEntries` (prepends `winerosetta.dll` only if absent); `checkFEXLoader` also blocks `rosettax87`/`x87sidecar`; `PatchingStatusChecker` runs `checkFEXLoader` | `source_verified` |
| `LibSiliconPatch` | Default ON (`mods/libSiliconPatch.dll`) | Default ON, yet deletable/replaceable as ordinary mod in `ModService` | Protected as managed runtime component in `ModService` when `enableLibSiliconPatch` is true; explicit profile toggle & Safe Mode preserved | `source_verified` |
| `VanillaHelpers.dll` | Not shipped | Disabled by default behind `CompanionTrial` | Remains disabled by default behind pinned reversible trial | `source_verified` |
| Vanilla Tweaks (`WoW_tweaked.exe`) | Opt-in `--no-frilldistance --no-farclip` | Bug: `MainDashboardViewModel:1129,1957` treated `WoW.exe` path as directory; deleted `WoW_tweaked.exe` before regeneration | Fixed to use `gameDirectoryURL` and backup/restore `WoW_tweaked.exe` until regeneration succeeds | `source_verified` |
| Turtle 7272 fingerprint gate | None (vanilla 1.12.1) | Recognizes `23c3aa…` (7272) & `4cbd65…` (7979) read-only | Preserved; `23c3aa…` vs stock hotfix `6c511221…` discrepancy documented (not auto-added pending owner review) | `source_verified` |
| OctoMac / Tortoise-Mac exe tweaks | Absent | Excluded | Permanently documented as incompatible (`OPT-EXE-003`); `binaryPatchesAllowed: false` | `source_verified` |
| Wine patches `0001`–`0013` | `0001`–`0013` (includes `0003` x87sidecar) | LF-normalized hashes match r18 lock (`0001`, `0004`–`0013`); `0014`–`0018` source gap | Verified intact; `UseGCMouse` (`0012`) surfaced in diagnostics | `archive_verified` |
| `RetinaMode` registry safety | `reg add`/`delete` + direct `user.reg` rewrite (no lock) | Same race hazard + fixed `wine_retina_mode.bat` | Guarded against live `wineserver` in active bottle + UUID-scoped batch filename | `source_verified` |
| Launcher gameplay overhead | 1 s tick loop; 2 s `ps`/`lsof` poll; `.default` animation fallback | Same overhead | Single cancellable sleep; 5 s game / 15 s idle polling; `ECOAnimationModifier` uses `nil` when disabled | `source_verified` |
| Runtime onboarding actions | N/A | Dead callbacks in `MainDashboardView` discarded arguments | Wired directly into `UniversalRuntimeManager` install / import / local archive flows | `source_verified` |
| Performance profiles | Single config | None | Persisted `PerformanceProfile` (`upstreamReference`, `enhanced`, `safeMode`, `experimental`) selectable in Options UI; `TemporaryOptionalDLLExclusion` safely excludes optional DLLs on isolated copies only with verified byte-for-byte backup/restore (refuses original folders/symlinks/`Show Terminal`); Reference/Safe exclude custom env vars for that session | `source_verified` |
| Effective optimization diagnostics | Basic debug log | Missing profile, actual DXVK log banner, resolution/VSync/refresh, `UseGCMouse`, env leaks | `OptimizationDiagnostics` wired into `TroubleshootingService.generateDebugLog` | `source_verified` |

## x87 Capability Matrix

| Backend | Env Key | Rosetta r17 | FEX r18 | Status |
|---|---|---|---|---|
| `disabled` (Stock) | none | Supported (Safe Mode default) | **Required** (FEX handles x87 natively inside `xtajit.dll`) | `archive_verified` |
| `rosettax87` | `ROSETTA_X87_PATH` | Supported (**default**; requires `libRuntimeRosettax87`, arm64 `minos` 26.0) | **Blocked** | `archive_verified` |
| `x87sidecar` | `X87_SIDECAR_PATH` | Supported (optional; patch `0003` cooperative attach, v1.7.0, arm64 `minos` 14.0) | **Blocked** | `archive_verified` |

## Known Remaining Gaps / Blockers (Honest Record)

1. **No macOS compilation or `swift test` executed** (Windows host; on-demand compilation policy).
2. **No M4 MacBook Air five-way benchmark results yet** (`docs/migration/templates/five-way-benchmark.csv` ready).
3. **r18 patch provenance gap:** `arm64-runtime-lock.json` cites 16 patches (`0001`, `0004`–`0018`), while public tag `Preview3.3.0` only ships `0001`–`0013`.
4. **FEX `vanilla-tweaks.exe` packaging pin:** `Sources/WoWSiliconSwift/Resources/Patching/vanilla-tweaks/vanilla-tweaks.exe` (`5,920,384` B, `26312691…`) exists in repo, not yet pinned in `fex-preview-3.3.0-r18.json`.
5. **Stock 7272 hotfix signature `6c511221…`:** observed in `tortoise-mac`, pending owner approval before adding to `TurtleClientFingerprint.swift`.
6. **`DXVK_STATE_CACHE_PATH` path semantics:** POSIX path vs Wine `Z:\` path requires macOS runtime check.
7. **`CompanionTrial` external-edit lockout & `HARDWARE_VALIDATION.md` ComfyAtmosphere note:** documented for follow-up.
8. **Actual `d3d9.dll` loading under FEX/Rosetta & `UseGCMouse` responsiveness:** require isolated M4 in-game verification.
