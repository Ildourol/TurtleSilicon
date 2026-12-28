# Current State - Tortoise Silicon Mod

**Updated:** 2026-12-28. Default branch: tortoise. Historic main remains at 2d383ff.

## 1.0.0-rc.1 prep & internal audit fixes (`feat/1.0.0-rc-prep`)

Branch `feat/1.0.0-rc-prep` (stacked on `0130460`; `feat/0.2.0-dll-manager`, `feat/0.3.0-runtime-efficiency`, and `feat/0.4.0-graphics-frame-pacing` untouched; runtime manifests, `optimization-registry.json`, `Packaging/Info.plist`, `Project.swift`, `WowTurbo` disabled, `VanillaHelpers.dll` disabled, and Stage 5 experimental graphics untouched; no pushes, tags, or CI runs):

- `4d6990b` — `RetinaModeService`: switched to exact key matching (`"RetinaMode"="Y"`/`"N"`) in `isRetinaModeEnabled(in:)` / `isRetinaModeKeyLine(_:)` (exact-key matching is now done).
- `f8f2aff` — Added `1.0.0-rc.1` readiness checklist and matrix.
- `e13f098` — `fix(security): reject symlinks in DXVKConfigService and ConfigService`: added `lstat` (`S_IFLNK`) symlink rejection and resolved-path containment checks inside `gameDirURL` across `DXVKConfigService` (`cursorSizeMultiplier`, `setCursorSizeMultiplier`, `updateMtld3dCursorSize`) and `ConfigService` (`applyMtld3dSettings`, `existingConfigFileURL`, `configFileURL`); stopped silently swallowing rollback write/delete errors in `DXVKConfigService.setCursorSizeMultiplier`; added unit tests covering live/dangling symlinks with zero external write/delete.
- `b51e60c` — `fix(graphics): fix CRLF line ending bugs in ConfigService and DXVKConfigService`: changed trailing newline expression in `removeSetting` and `removeCursorSizeLine` to `hadTrailingNewline ? "\n" : ""` (fixes `\r\r\n` on CRLF files without trailing newline); simplified `ConfigService.updateMtld3dSetting` append branch to avoid extra blank lines or `\r\n\n`; added CRLF unit tests.
- `fccba6c` — `fix(retina): fail closed when process monitor returns nil`: `RetinaModeService.setRetinaMode` now treats `nil` from `WineProcessMonitor.processIDs(inBottle:)` as an error before `runBatch`, and re-checks `processIDs(inBottle:)` after `runBatch` before calling `setRegistryValueFast(enabled:)`.
- `5de5d2b` — `fix(storage,ci): propagate backup dir flag and align lightweight DMG excludes`: propagated `(url: URL, insideBackupDir: Bool)` through `RuntimeRegistry.backupFilesByteSize`; added `"x87"` to `EXCLUDED` and set `RUNTIME_LOCK_PATH=""` for `lightweight` in `scripts/ci/package-dmg.sh`.

**Status:** `feat/1.0.0-rc-prep` has passed all 3 internal offline audits and is **ready for an unsigned `lightweight` macOS DMG CI build** (`ci-macos.yml`, `mode=package`, `runtime_channel=lightweight`), pending macOS runner compile/`swift test` and M4 hardware end testing. Do not push tags or publish.

## 0.4.0 graphics & frame-pacing offline prep (branched from `5721643`)

Branch `feat/0.4.0-graphics-frame-pacing` (on top of `5721643`; `feat/0.2.0-dll-manager` `74423a4` and `feat/0.3.0-runtime-efficiency` `5721643` untouched; manifests/locks/`optimization-registry.json` locked; `WowTurbo`, `VanillaHelpers.dll`, `ComfyAtmosphere`, INTZ, and advanced MSAA untouched/disabled; no pushes, tags, or CI runs):

- `bfc9556` — `ConfigService` & `ConfigServiceTests` (`Sources/WoWSiliconSwift/Services/ConfigService.swift`, `Tests/WoWSiliconSwiftTests/ConfigServiceTests.swift`): added non-creating `existingConfigFileURL(for:)` so `readGraphicsSettings(for:)` performs zero writes (no longer creates `WTF/` on inspection) and decodes ISO Latin-1 via `readConfigText(from:)`; anchored `readSetting` to line start (`(?im)^[ \t]*SET[ \t]+`) to ignore commented `SET` lines; preserved CRLF and encoding across `updateMtld3dSetting` and `applyMtld3dSettings` (with symlink resolution); added 4 unit tests covering zero-write read, commented/Latin-1 read, CRLF/comment preservation in `mtld3d.conf`, and repeated save / backend switch round-trip.
- `fc81266` — `DXVKConfigService` & `DXVKConfigServiceTests` (`Sources/WoWSiliconSwift/Services/DXVKConfigService.swift`, `Tests/WoWSiliconSwiftTests/DXVKConfigServiceTests.swift`): added `DXVKConfigServiceError.readFailed` so unreadable/non-decodable existing `dxvk.conf` is never silently overwritten; resolved symlinks on `dxvk.conf`/`mtld3d.conf`; preserved ISO Latin-1 encoding and CRLF line endings in `updateCursorSizeLine`/`removeCursorSizeLine`; matched `d3d9.enlargeHardwareCursor` key exactly (ignoring `#`/`;` comments and prefix collisions); rolled back `dxvk.conf` (restore original bytes or remove if newly created) if `mtld3d.conf` update fails; added 4 unit tests.
- `92ac759` — `GraphicsSectionView` (`Sources/WoWSiliconSwift/Views/GraphicsSectionView.swift`): updated `vulkanDriverLabel(_:)` to append `(unavailable)` when a Vulkan driver is supported on the current macOS version but its manifest URL is missing. Confirmed zero config writes on status display and experimental graphics remain off by default.

**Deferred / pending macOS & M4 verification:**
- `RetinaModeService.swift`: live `wineserver` guard (`WineProcessMonitor.processIDs(inBottle:)`) and UUID batch filename verified present; external display/sleep recovery, exact-key matching (`"RetinaMode"="Y"`/`"N"` vs substring match) in `isRetinaModeEnabledFast()`, and rollback if `setRegistryValueFast` fails after `runBatch` are deferred pending macOS testing.
- `ConfigService.applyGraphicsSettings` still calls `applyMtld3dSettings` on `.d9vk` switches solely to reset `color.hdr.enable = false` when reverting from `.mtld3d`.
- No Metal vs DXVK FPS, p95/p99 frame-time, cursor alignment, Retina, focus, sleep, or external display recovery measurements exist yet (require macOS CI `swift test` + isolated M4 runs).

**Offline verification (Windows — not macOS/GPU verification):**
- `python scripts/check-migration-docs.py` — exit `0` (`Handbook OK. Tasks 17 test routes 105 skills 16`)
- `python scripts/ci/check-linux-static.py` — exit `0` (`21 checks, 0 failed, 2 warning(s), 0 notice(s)`)
- `python -m unittest discover -s scripts/ci/tests` — exit `0` (`Ran 68 tests in 5.761s`, `OK (skipped=1)`)
- `git diff --check` — exit `0`
- Swift delimiter/comment/string/interpolation balance check on all 5 `.swift` files modified since `5721643` — exit `0` (5/5 `OK`).

## 0.3.0 efficiency follow-up to 74423a4

Branch `feat/0.3.0-runtime-efficiency` (on top of frozen `74423a4`; `feat/0.2.0-dll-manager` untouched, no pushes/tags/CI runs, `WowTurbo` disabled, zero bundled runtimes):

- `e7bf2e3` — `RuntimeSection.refresh` reuses discovered installed sizes from `RuntimeRegistry.discoverOffline` (removes two extra enumerations when both engines are installed).
- `8215a15` — `WineProcessMonitor` (`Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift:168,219,272`): hoisted `normalizedRuntimeRoot` out of per-row closures, switched matching/helpers to zero-copy `Substring` with first-token check before case-insensitive scans, replaced `Array(command)` in `looksLikeWindowsExecutable` with a 2-character lookback scan, and added case-insensitive/quoted/Windows-path unit tests (`Tests/WoWSiliconSwiftTests/WineProcessMonitorTests.swift`).
- `972810d` — `RuntimeRegistry` (`Sources/WoWSiliconSwift/Services/RuntimeRegistry.swift:595,878,894,940`): added single-`lstat` `entryStat`, rewrote `storageSummary` to collect `graphicsCacheBytes` and `backupBytes` in a single pass per subtree (walking only uncategorized entries for stray backups), reused `existingData` in `save`, and added `testStorageSummarySinglePassMatchesExpectedBuckets` (`Tests/WoWSiliconSwiftTests/RuntimeRegistryAndImportTests.swift`).
- `a594a63` — `RuntimeSection` (`Sources/WoWSiliconSwift/Views/RuntimeSection.swift:285,334`): deferred `RuntimeRegistry.storageSummary` until "Storage, import & diagnostics" is expanded, precomputed `isInstalled`/`hasRollback`/`compatibility` inside `refresh()` off the main thread, and skipped unchanged `@State` assignments.
- `ab2d5dd` — `OptimizationDiagnostics` & `TroubleshootingService` (`Sources/WoWSiliconSwift/Services/OptimizationDiagnostics.swift:102,325`, `TroubleshootingService.swift:426,494`): added single-pass `readMacDriverRegistryValues` (reads `user.reg` once for `RetinaMode` + `UseGCMouse`), replaced full-file mmap tail read with `FileHandle` seek in `readFileTail`, reused `runtimeProvenance` inside `generateDebugLog`, and added unit tests (`Tests/WoWSiliconSwiftTests/OptimizationProfileAndDiagnosticsTests.swift`).

- `4cf8865` — `AGENTS.md`: defaulted delegated tasks to AGY1 Gemini Helium Medium and documented `ci-macos.yml` DMG CI monitoring.
- `7ffee80` — `Tests/WoWSiliconSwiftTests/RuntimeRegistryAndImportTests.swift:101`: passed non-optional `launcherAppURL` (`base.appendingPathComponent("Launcher.app", isDirectory: true)`) instead of `nil` (only `nil` call site found across `Sources/` and `Tests/`).
- `f27d9d6` — `MainDashboardViewModel` (`Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift`): added `CursorSyncKey` and `PatchCheckKey` with `refreshSnapshot(skipUnchangedChecks: Bool = false)`; `updateCurrentVersion(_:)` passes `true` to skip redundant synchronous `syncCursorSizeMultiplierFromConfig` (`dxvk.conf` read) and avoid resetting `gamePatchStatus` to `"Checking..."` on unrelated setting toggles when client/renderer/version/runtime inputs are unchanged.
- `0f9fd28` — `OptimizationDiagnostics` & `TroubleshootingService` (`Sources/WoWSiliconSwift/Services/OptimizationDiagnostics.swift`, `TroubleshootingService.swift`): extracted `parseConfigWTFValues(from:)` and added optional `precomputedConfigValues` / `precomputedLoaderReport` parameters on `buildReport(...)` so `generateDebugLog()` reads `Config.wtf` and runs `LoaderDiagnostics.inspect` once without changing output format or privacy redaction.

**Remaining deferred findings (not changed in this slice):**
- `TroubleshootingService.generateDebugLog()` still reads raw `dlls.txt` separately (on-demand debug log only; `LoaderDiagnosticsReport` intentionally does not store raw file text).
- `WineProcessMonitor.applicationProcessCount(inBottle:)` spawns a second `/bin/ps` when `bottlePIDs` is non-empty (idle path already returns `0` early); deferred pending macOS `ps -p` verification.
- `WineProcessMonitor.processIDs(inBottle:)` line 69 runs `processIDs(in: envList, ...)` over the full `ps eww` output (including env values); deferred to avoid changing `lsof` candidate discovery without macOS testing.
- `RuntimeDownloader`, `RuntimeArchiveExtractor`, and `RuntimeImportService` already clean up `stageDir`/`workDir` and detach mounted DMGs in `defer`/`catch` while intentionally preserving resumable `.part`/`.etag` and user-cleanable cached archives; no cleanup edits needed. Note: FEX ZIP extraction temporarily unpacks full archive + filtered staging before deleting `workDir`.

**Offline verification (Windows — not macOS/GPU verification):**
- `python scripts/check-migration-docs.py` — exit `0` (`Handbook OK. Tasks 17 test routes 105 skills 16`)
- `python scripts/ci/check-linux-static.py` — exit `0` (`21 checks, 0 failed, 2 warning(s), 0 notice(s)`)
- `python -m unittest discover -s scripts/ci/tests` — exit `0` (`Ran 68 tests in 3.996s`, `OK (skipped=1)`)
- `git diff --check` — exit `0`
- Swift delimiter/comment/string/interpolation balance check on all 4 `.swift` files modified since `6e1c88f` — exit `0` (4/4 `OK`).
- CPU, RSS, energy, thermal, and frame-pacing savings remain **unmeasured** (require macOS CI build/`swift test` + matched M4 Air runs).

**Status:** `feat/0.3.0-runtime-efficiency` offline preparation is complete and **ready to push for a lightweight macOS DMG CI build** (`ci-macos.yml`, `mode=package`, `runtime_channel=lightweight`), pending macOS compile, `swift test`, and matched M4 benchmarks against `74423a4`. Do not push tags or publish.

Next prompt: Push `feat/0.3.0-runtime-efficiency` (with approval), dispatch one `macos-26` `ci-macos.yml` run with `mode=package` and `runtime_channel=lightweight`, monitor until completion, and compare idle launcher CPU/RSS, Options open latency, and matched M4 benchmarks against `74423a4` before promotion.

## V3.0 Official Full-Archive Runtime Distribution (feat/0.2.0-dll-manager, base `9813239`)

Completed five parallel read-only AGY1 audits (architecture/Light-block/isolation, Rosetta DMG archive inventory, FEX ZIP archive inventory, manifests/services/CI, tests/docs/skills/upstream parity) and applied V3.0 version-lock & safety updates without changing launcher features, DLL behavior, defaults, `Packaging/Info.plist`, or `Project.swift`.

- **No Light/Lite edition block exists:** Confirmed zero reduced-feature edition gates or compact-repack proposals in code/config/docs. `lightweight` is strictly the packaging channel excluding full Wine payloads from the default DMG; both complete official upstream archives remain on demand (`WoWSilicon-3.2.2.dmg` `160,097,681` B / `53771ef7…`, self-contained incl. `rosettax87` & `x87sidecar v1.7.0`; `WoWSilicon_3.3.0_Preview.zip` `199,199,827` B / `b9d7c960…`).
- **Manifest & lock alignment:** Fixed `rosetta-v3.2.2-r17.json` flat bundle `patchingSourceRelativePath`, exact regular/symlink byte counts (`407,600,761` + `19,132,099` B Rosetta; `569,826,716` + `127` B symlink targets + `27,144,355` B FEX), fixed `preview-runtime-lock.json` `extractedStats` (`1835` regular / `15` symlinks), added 5 FEX `lib/aarch64/*.dylib` pins, 12 Rosetta `lib/external/*.dylib` pins, `lib/wine/x86_64-unix/libvulkan.1.dylib` symlink pin, 3 Rosetta x87 pins, and additive V3.0 fields (`guestArchitectures`, `pinnedSymlinkTargets`, `requiredLicenseEntries`, `signingRequirement`, `recoverySources`).
- **Services, validators & CI hardening:** Added `RuntimeProvider.validateManifestParity`, `StandardRuntime.verifyInstalledEquivalence`, `pinnedSymlinkTargets` & `arm64-runtime-lock.json` header checks, `RuntimeArchiveExtractor` Wine/Patching subtree symlink bounds, `setuid/setgid` rejection in `RosettaInstaller`/`RuntimeImportService`, x87 SHA/byte checks in `RosettaInstaller`, inner `wine.app` stamp in `RuntimeSession`, `UniversalRuntimeManager.installFromLocalArchive` host/lifecycle/failure-classification fixes, active-runtime `.repairRequired` Repair button, fresh-install Rosetta prompt fix, `retryWineProfileMigration` guard, expanded `validate-runtime-manifests.py` cross-checks, `lightweight_payload.py` manifest/DLL/lock checks, `verify-bundle-dlls.py` DXVK 3.1.1 contamination check, `check-linux-static.py` Makefile checks, stale `'preview-3.3.0-fex'` fallbacks in `ci-macos.yml`, `package-dmg.sh` r17 `MIN_MACOS=26.2`, and `Makefile` default `lightweight` + `appcast` `exit 1`.
- **Docs, skills & 0.3 roadmap:** Updated `AGENTS.md`, `agents/README.md`, skills, `OPTIMIZATION_REGISTRY.md` (`31` → `32`, added `OPT-DLL-005`), `DMG_PACKAGING.md`, `WINE_RUNTIME_INTEGRITY.md`, `INTEGRATION_LEDGER.md`, `RUNTIME_LIFECYCLE.md`, `UNIVERSAL_RUNTIME_ARCHITECTURE.md`, `ADR-007`, and added the `0.3.0 Efficiency Stage Plan` to [ROADMAP.md](ROADMAP.md).
- **Still pending (owner/parent thread):** Version bump (`Packaging/Info.plist` & `Project.swift`), commit/push, macOS CI build/test/DMG run, release/publish decision, and M4 hardware end-testing. Keep `WowTurbo` disabled and zero bundled runtimes.

## 0.2.0 test candidate and efficiency follow-up

Runner validation at 8b854ca now accepts lightweight ARM64 packages. The efficiency follow-up filters unrelated process rows before parsing, recognizes bottles with spaces and avoids publishing unchanged counts. Check Wine process ownership and shutdown on both managed prefixes. The benchmark comparison tool uses recorded data only. No measured performance or stability claim.

Next prompt: Verify the lightweight CI artifact and checksum, then test clean install, upgrade, private client recovery and every required DLL on M4 before promoting the candidate. Keep WowTurbo disabled.

## `wow_turbo` Integration Phase (0.2.0 preview, fail-closed)

Local Windows toolchain verified at 0111c16 plus integration changes. [Native build evidence](../WOW_TURBO_BUILD.md) records the unmodified upstream x86 build. It remains outside the client and repository. Next prompt: Review the local artifact and remaining FMOD and companion compatibility gates without changing the official hash or enabling Turbo.


Added narrowly scoped `wow_turbo` source integration (no `wow_translate`, zero protected runtime edits, no commits/pushes/builds) pinned to `athei/wow-mods` `v1.13.3` (`fa1274f2…`, MIT, `383` default detours + `2` byte patches). Target client `WoW.exe` (`4cbd65eb…`) passed **`444/444` static signature checks** (PE version still `1.12.1.5875`; embedded `1.18.1`/`7272`), but stays **disabled by default and fail-closed** (`signature_matched_pending_runtime`) pending `fmod.dll` unpacked checks and Rosetta r17 / FEX r18 M4 testing. `VanillaHelpers.dll` is always preserved. See [WOW_TURBO_INTEGRATION.md](../WOW_TURBO_INTEGRATION.md), [WOW_TURBO_CLIENT_COMPATIBILITY.md](../WOW_TURBO_CLIENT_COMPATIBILITY.md), [WOW_TURBO_DLL_COMPATIBILITY.md](../WOW_TURBO_DLL_COMPATIBILITY.md), [WOW_TURBO_BUILD.md](../WOW_TURBO_BUILD.md), [WOW_TURBO_TESTING.md](../WOW_TURBO_TESTING.md), and [WOW_TURBO_UPSTREAM_SYNC.md](../WOW_TURBO_UPSTREAM_SYNC.md).

## Upstream Optimization Preservation, Rosetta Parity & Regression Prevention (feat/0.2.0-dll-manager)

Completed full read-only DeepSeek V4.1 Flash specialist audits (A01–A08) across upstream WoWSilicon `v3.2.2` (`5276d926`), `Preview3.3.0` (`2d383ffa`), Tortoise-Mac (`74877eb`), OctoMac (`248bb41`), and both official runtime archives (`WoWSilicon-3.2.2.dmg` and `WoWSilicon_3.3.0_Preview.zip`).

- **Permanent registry & CI gates:** Added `config/performance/optimization-registry.json` (32 entries), `scripts/ci/validate-optimization-registry.py`, `scripts/ci/tests/test_optimization_registry.py`, and wired into `check-linux-static.py` and `.github/workflows/ci-macos.yml` (`docs-and-static`).
- **Verified bugs fixed & upstream parity restored:**
  - `OPT-CPU-003`: Restored Preview 3.3.0 `wowsilicon-launch` FEX env defaults (`FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, `WINEDEBUG=-all`) via `FEXRuntimeProvider.extraLaunchEnvironment()` wired into `LaunchService` and `BundledWineRuntime`; stripped cross-runtime env leakage (`FEX_*` on Rosetta; `MVK_*`, `DXVK_ASYNC`, x87 keys on FEX); deduplicated `lib/aarch64` in `DYLD_LIBRARY_PATH`.
  - `OPT-CPU-007`: Replaced one-shot `RuntimeSession.trustedSession` boot latch (which blocked launching a newly installed runtime until app restart) with a lock-protected generation/stat-keyed verification cache + invalidation hooks in `UniversalRuntimeManager`.
  - `OPT-GFX-005`: Exported `DXVK_STATE_CACHE_PATH` & `MESA_SHADER_CACHE_DIR` inside `makeShellCommand` (fixing Terminal/shortcut launches), created `<bottle>/graphics-cache`, and isolated `mtld3d_shaders.bin`, `mtld3d-logs`, and `*.dxvk-cache` in `prepareRosettaClient`.
  - `OPT-DLL-001/002/003`: Protected `mods/libSiliconPatch.dll` as managed when enabled; made Rosetta `updateDllsTxt`/`removeDllEntries` byte-preserving (prepends `winerosetta.dll` only if absent); blocked `rosettax87`/`x87sidecar` in `checkFEXLoader`; aligned `PatchingStatusChecker` with `checkFEXLoader` and `activeProvider.expectedD3D9SHA256`.
  - `OPT-EXE-001`: Fixed `MainDashboardViewModel.swift` (`gameDirectoryURL` instead of treating `WoW.exe` as directory) and backed up/restored `WoW_tweaked.exe` during regeneration.
  - `OPT-DISPLAY-001` / `OPT-POWER-001`: Guarded `RetinaModeService.setRetinaMode` against live `wineserver` + UUID batch filename; replaced 1 s wake loop with single cancellable sleep (5 s active / 15 s idle); changed `ECOAnimationModifier` disabled animation from `.default` to `nil`; wired dead `RuntimeOnboardingView` callbacks in `MainDashboardView` to `UniversalRuntimeManager`.
- **Profiles, diagnostics & benchmarks:** Added `PerformanceProfile.swift` (`upstreamReference`, `enhanced`, `safeMode`, `experimental`) persisted via `MainDashboardViewModel.performanceProfileBinding()` and selectable in `OptionsView`, plus `TemporaryOptionalDLLExclusion` (isolated-client-only byte-for-byte `dlls.txt` exclusion/restore, refusing non-isolated folders, symlinks, active `CompanionTrial`, and `Show Terminal`), `OptimizationDiagnostics.swift` (log-parsed loaded DXVK version vs installed hash, resolution/VSync/refresh, `UseGCMouse`/`RetinaMode`, env leaks, managed vs optional DLLs) wired into `TroubleshootingService`, `Tests/WoWSiliconSwiftTests/OptimizationProfileAndDiagnosticsTests.swift`, `docs/performance/{OPTIMIZATION_REGISTRY,ROSETTA_AND_UPSTREAM_PARITY,BENCHMARK_AND_PROFILES}.md`, `docs/upstream/OPTIMIZATION_CHANGE_HISTORY.md`, `docs/migration/templates/five-way-benchmark.csv`, and skills `.agents/skills/{optimization-audit,upstream-sync}/SKILL.md`.
- **Verification (this slice):** Windows offline checks & `tree_sitter_swift` AST validation only (no Swift compilation, `swift test`, macOS CI dispatch, DMG build, push, or M4 gameplay benchmark yet).

## Universal On-Demand Runtime Architecture (feat/0.2.0-dll-manager)

Supersedes the earlier bundled-FEX Standard layout: **both** FEX (`fex-preview-3.3.0-r18`, Preview 3.3.0 ZIP, `199,199,827` B, `b9d7c960...`, macOS **26.5+**) and Rosetta (`rosetta-v3.2.2-r17`, v3.2.2 DMG, `160,097,681` B, `53771ef7...`, conservative macOS **26.2+** / KosmicKrisp **26.5+**) are independently downloadable external runtime packages. Neither complete runtime is bundled in the default `lightweight` DMG (`TortoiseWoW-Lightweight-test.dmg`, estimated ~10–40 MB pending macOS build measurement).

- **Verified audit fixes applied:**
  - Preview 3.3.0 `Wine/bin/wine` is a 240-byte bash wrapper (`5df1faee...`) exec'ing `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine` (`71,408` B, `arm64` Mach-O, `e17ca748...`). Removed `requiredArch: .arm64` from `bin/wine` and pinned the inner `wine.app` Mach-O.
  - Measured v3.2.2 DMG Mach-O `LC_BUILD_VERSION` (platform 1) `minos`: `bin/wine` & `bin/wineserver` **26.2**, `mtld3d.so` **15.0**, `libMoltenVK.dylib` **11.0**, `libvulkan_kosmickrisp.dylib` **26.5**. Enforced conservative `26.2` minimum for `rosetta-v3.2.2-r17` (never equate launcher `.macOS(.v14)` target with r17 compatibility).
  - Fixed dropped hex digit (`7`) in `Packaging/RuntimeManifests/rosetta-v3.2.2-r17.json` for `libvulkan_kosmickrisp.dylib`, verified against the extracted binary and `StandardRuntime.swift`.
  - Anchored `.gitignore` `upstream/` → `/upstream/` so `docs/upstream/INTEGRATION_LEDGER.md` is tracked while the root reference dir remains ignored.
- **New/updated modules:** Declarative manifests (`Packaging/RuntimeManifests/*.json`), `RuntimeModels`, `RuntimeProvider`, `RuntimeDownloader`, `RuntimeArchiveExtractor`, `RuntimeRegistry`, `RuntimeImportService`, `UniversalRuntimeManager`, `RuntimeOnboardingView`, upgraded `RuntimeSection`, `StandardRuntime`, `RosettaInstaller`, `RuntimeSession`, `BundledWineRuntime`, `PatchService`, `LaunchService`, `scripts/ci/{lightweight_payload,validate-runtime-manifests}.py`, updated `package-dmg.sh` & `ci-macos.yml`, `.agents/skills/universal-runtime/SKILL.md`, 13 architecture/runtime/security/testing/ADR docs, Python & Swift tests.
- **Status (universal runtime slice):** Offline validation only (Windows). No Swift compilation, `swift test`, macOS CI dispatch, DMG build, push, or M4 gameplay verification performed for this slice (earlier Preview 1 run `52176350147` built at `93adaee`).

Next prompt after approval: Dispatch one `macos-26` `ci-macos.yml` run with `mode=package` and `runtime_channel=lightweight` to compile, run all Swift tests (including the new universal runtime suites), verify the signed and mounted lightweight DMG with `lightweight_payload.py`, and measure actual `.app` and DMG sizes. Do not publish.

## Standard preview

Feature branch feat/0.2.0-dll-manager adds optional r17 at 5105794 and Standard packaging checks at 6172bb4. [Evidence, risks and rollback](../build/STANDARD-STATUS.md). No Mac build or gameplay verification yet.

Next prompt after approval: Run one macos-26 Standard FEX package job for the reviewed feature SHA, inspect Swift tests and signed and mounted inventory checks, then report the verified artifact or first failure. Do not publish.

## FEX graphics follow-up

TS-09 / TS-15 diagnostic follow-up at 6ccd9d7 on feat/0.2.0-dll-manager. [Evidence, component pins and recovery](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface). Windows offline checks only. The reported Mac module path, Vulkan surface creation and Metal fallback are unverified. No live client files touched.

Next prompt: With approval push the graphics fix and run one macos-26 FEX package workflow. Check all Swift tests and the mounted DMG, then validate both renderers separately on disposable 7272 copies without changing the nine-DLL list.

## 0.2.0 development

See [DLL manager and roadmap](V0.2.0.md). Local branch feat/0.2.0-dll-manager adds an inventory, import guards and root TortoiseCamera loader toggling. The DLL owns its INI. No launcher camera editor is planned. No new build or runtime validation yet.

2026-12-28: [Release plan](ROADMAP.md) and opt-in companion trial on top of 663af0380613165ddc54418c2101a6dcf43d86be. Requires both pinned DLLs and the user-owned INI. A listing is not proof of loading. No macOS validation yet.

TS-09 on 61004f5682d4f2c170dc659d6fd4844bfb6d7ac5 adds the [nine-DLL trial](V0.2.0.md#nine-dll-trial). The requested order is a candidate. Check libSiliconPatch conflicts, the actual loader, FEX startup and overlapping UnitXP offsets.

Next prompt: After approval, validate the trial against synthetic fixtures in approved macOS CI, then verify every required DLL together on isolated M4 profiles. Do not silently drop mods.

## TS-09 companion follow-up

Base 93adaeeadd7ad1c9f46fc51c773a5b6d9033f371 passed 196 tests and mounted verification in run 52176350147. Commit ad7e306 adds read-only companion fingerprints and preserves root DLL placement. It is not in the DMG. The earlier blanket FEX block is now conditional on the explicit pinned trial. Camera and UnitXP interaction is untested. Windows verified three hashes and two i386 headers. No client or DLL execution.

Pipeline and release records through 1b5f7b5 are integrated alongside the companion changes. Neither update is included in Preview 1.

**Status:** [Preview 1](../releases/0.1.0-pre.1.md) built successfully in run 52176350147 at 93adaee. Downloaded DMG hash matches CI. Draft assets are for testing pending Wine r18 source and notice review. Next prompt: Verify the Preview runtime source and notices before public distribution, and keep the optimized macOS build on demand.

## CI/CD Pipeline Optimization (integrated)

- **Workflow & runner gating:** `.github/workflows/ci-macos.yml` keeps Linux `docs-and-static` automatic on push/PR (with `labeled` PR event type added), gates macOS builds/DMGs to `workflow_dispatch` or PR label `run-macos-ci`, separates concurrency groups (`ci-package-*`, `ci-compat-*` non-cancelling; `ci-dev-*` cancelling), adds pre-flight `scripts/ci/check-runner-compat.sh`, uses `HOMEBREW_NO_AUTO_UPDATE=1` for `mingw-w64`, splits SwiftPM cache restore/save (keyed on OS/arch/Xcode/Swift/`Package.swift`/`Package.resolved`), retains default upload compression pending benchmarking, and emits job summaries via `scripts/ci/write-build-report.py`. `.github/workflows/release.yml` remains disabled.
- **Verified archive-first runtime caching:** Added `Packaging/WineRuntime/preview-runtime-lock.json` (`199,199,827` B ZIP vs `569,826,716` B extracted `Wine/`), `scripts/ci/runtime-cache-key.py`, `scripts/ci/restore-runtime.sh` (verifies archive size/SHA-256, `arm64-runtime-lock.json` SHA-256, symlink containment, regular/symlink target hashes, licenses, and 3 pinned DLLs staged outside `Sources/`), and hardened `tools/wine-runtime/restore.sh` with sibling staging, free-space check, and dangling-symlink guard.
- **12-stage DMG packaging & DLL integrity:** Added `scripts/ci/verify-bundle-dlls.py` (supports both flat `<bundle>/Patching/` and nested `<bundle>/Contents/Resources/Patching/`, fails closed on dual/missing/empty/corrupt/symlink DLLs) and `scripts/ci/package-dmg.sh` (pre-sign, post-sign, and mounted read-only DMG verification + `build-manifest.json` + timing JSON).
- **Makefile, Linux checks & tests:** Deferred macro evaluation and added `test`, `bin-path-release`, `build-info`, `verify_bundle` in `Makefile`; added `scripts/ci/check-linux-static.py` and `scripts/ci/tests/test_ci_pipeline.py` (20 synthetic tests).
- **Docs, ADR, reports & skill:** Added `docs/build/{BUILD_ARCHITECTURE,CI_CD_AUDIT,RUNNER_COMPATIBILITY,CACHE_STRATEGY,WINE_RUNTIME_INTEGRITY,DMG_PACKAGING,BUILD_PERFORMANCE,TROUBLESHOOTING,SELF_HOSTED_RUNNER,ROLLBACK}.md`, `docs/decisions/CI_CD_OPTIMIZATION_ADR.md`, `docs/reports/{BUILD_BASELINE,BUILD_OPTIMIZATION_REPORT,REGRESSION_REPORT}.md`, and `.agents/skills/ci-pipeline-audit/SKILL.md` (routed in `agents/README.md`).

## Candidate changes

- `Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift` and `Sources/WoWSiliconSwift/Services/LaunchService.swift` (integrated in `HEAD`) use `effectiveX87` / `PerformanceProfile.resolve` to skip Rosetta helpers on FEX without changing saved profiles.
- Sources/WoWSiliconSwift/Services/WineOutputClassifier.swift:39,78-80,144-172,183-186 at eaee0c2d67b2eebe9e312fc068f045988af2dc31 adapts m4chin3/WoWSilicon a0ff803e148e998e75e3987df38d0513d6e466c7 (ten launch logs and runtime fault alerts) and izo/WoWSilicon-silo 51fb6b5979748f9376eb841d5d7a62b23997edf8 (fatal exception on clean exit). See Tests/WoWSiliconSwiftTests/WineOutputClassifierTests.swift:5-48.
- 756f307f27f528234f9e7249e561f06b2faacc78, .github/workflows/ci-macos.yml:133-235 runs tests and manual DMG packaging on one runner. Preview stages Tortoise WoW.app separately from upstream. Never replace the upstream app or reuse its bottle.
- 7f9e324 preserves backups on reset. e076383 adds starter catalog metadata only. Safe installation remains open.

## Verified Local Upstream Reference (`upstream/`, gitignored)

- `upstream/WoWSilicon_3.3.0_Preview.app`: ARM64 Wine `11.13` (`runtimeRevision: 18`, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8`, patches `0001`–`0018`, `macOSMinimumVersion: 26.5`), FEX `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6`, `mtld3d v0.13.0`, DXVK `3.1.1` / KosmicKrisp `26.2.99`, full `share/wowsilicon/licenses/`.
- `upstream/WoWSilicon-Preview3.3.0/`: verified **159/159 files byte-for-byte identical** (LF-normalized) to `main` (`2d383ff`).
- `upstream/WoWSilicon-Preview3.3.0.tar`: `22,056,960` B, SHA-256 `bf635f1fb6c76e95589899f05bb398b7f512ce11255559b9ed7d6f1abfda79d9`.

## Completed Commits on `tortoise`

- **Identity, isolation & UI (`Tortoise WoW`, `1.12.1`-only, builds `7272` & `7979`):** `AppIdentity`, `Info.plist`, Sparkle disabled, telemetry nil, `MigrationService` no-op, `TortoiseSiliconMod/` isolation, `2.4.3`/`3.3.5a` removed, `TurtleClientFingerprint.swift`.
- **Fork ports (`izo-WoWSilicon-silo`, `m4chin3-WoWSilicon`, `tortoise-mac`):** `CorruptFileBackup`, `GameProfileKind.unknown`, `ConfigService` UTF-8/ISO-Latin-1/CRLF/symlink safety, `ModService` comment/order/CRLF/case-insensitive safety, bottle-scoped `forceQuitWine(bottle:)`, `WineOutputClassifier`, `LogRedactor`, `TS-04` runtime provenance (supports both `r17` Rosetta and `r18` ARM64/FEX), `TS-05` audio-busy timeout & protected env keys, `TS-09` `LoaderDiagnostics` (BOM/unsafe/duplicates/`VanillaFixes`/`VanillaHelpers.dll` FEX blocker), `TS-10` read-only `RealmAuditService`, privacy-safe shortcut log filenames (`m4chin3` `a2659f6`).
- **CI:** non-publishing `.github/workflows/ci-macos.yml` on `macos-26` with `workflow_dispatch` `runtime_channel`: **`lightweight`** (default, no Wine bundled), **`preview-3.3.0-fex`** (opt-in integration, SHA-256 pinned `b9d7c960...`, `LSMinimumSystemVersion: 26.5`), or **`r17-rosetta`** (opt-in integration, conservative Wine Mach-O minos **26.2+** / KosmicKrisp **26.5+**).

## Next Step

Verify the latest manual build and tests before M4 end testing. The Preview workflow also stages the matching DllLoader, KosmicKrisp and vanilla libSiliconPatch resources from the verified ZIP. The FEX guard refuses active Rosetta and VanillaHelpers entries. End-to-end launch and patch behavior remain unverified.

## Inspected References

| Reference | Commit / State | Notes |
|---|---|---|
| Fork `Ildourol/TurtleSilicon` (`origin/main`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Zero drift from `WoWSilicon/WoWSilicon` `main` |
| Upstream `WoWSilicon/WoWSilicon` (`v3.2.2`) | `5276d92627f26334f6580270eabadf22361d3717` | Actual tree version in `Project.swift` & `Packaging/Info.plist` is `3.2.2` (`30202`) |
| Upstream `WoWSilicon/WoWSilicon` (`main`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | **Only 2 telemetry commits after `v3.2.2`. No FEX/ARM64 Wine/mtld3d 0.13.0/DXVK 3.1.1/macOS 26.5 in source!** |
| Donor `tortoise-mac-0.4.5.zip` / `tortoise-mac.bundle` | `74877eb9c0f27203c0455afdf661cfcf99658c8d` | 101 tracked files preserved in external `<kit-root>` |
| Legacy local checkout `Project Mac client` | `de01091` (v0.4.1) | Verified strict subset (99/101 files); `f2b2fb8` `leaks`/ASAN recipe preserved in `PERFORMANCE.md` & `memory-lifecycle/SKILL.md`; deleted as requested |

## Completed on `stage1/isolation` (Pending macOS Build/Test)

1. **`AppIdentity.swift` (single source of truth):** `displayName = "Tortoise Silicon Mod"`, `bundleIdentifier = "com.tortoisesilicon.mod"`, `supportDirectoryName = "TortoiseSiliconMod"`, `defaultBottleDirectoryName = "TortoiseSiliconMod"`, `osLogSubsystem = "com.tortoisesilicon.mod"`, `launchQueueLabel = "com.tortoisesilicon.mod.launchservice.processes"`, `telemetryEndpointURL = nil`, `legacyMigrationEnabled = false`.
2. **Identity, updater, telemetry & CI isolation (`TS-02`):**
   - `Packaging/Info.plist` & `Project.swift`: updated display name/bundle ID/organization; cleared `SUFeedURL`/`SUPublicEDKey` and set `SUEnableAutomaticChecks = false`.
   - `UpdaterService.swift`: exposed `static var isConfigured` for tests.
   - `TelemetryService.swift`: defaulted `baseURL` to `nil` (zero outbound requests), flipped `TelemetryConfig.fallback` to fail-closed (`false`/`0.0`), and stopped capturing raw `realmlist` addresses.
   - `MainDashboardViewModel.swift`: gated `updateTelemetryConsentPromptState()` on `AppIdentity.telemetryEndpointURL != nil` and gated `startWineProfileMigrationIfNeeded()` on `AppIdentity.legacyMigrationEnabled`.
   - `.github/workflows/release.yml`: removed `v*.*.*` tag trigger, switched to `workflow_dispatch` only with `contents: read` and immediate abort (`exit 1`).
   - `.gitignore`: un-ignored `.agents/` so the 12 project skills can be tracked in Git.
3. **Side-by-side bottles & log isolation (`TS-03`):**
   - `MigrationService.swift`: disabled legacy `TurtleSilicon` directory prompt and deletion (`migrate()` is a guaranteed no-op when disabled).
   - `WineBottleService.swift`: isolated `defaultBottleURL` to `~/TortoiseSiliconMod` and gated `shouldOfferLegacyMigration` behind `AppIdentity.legacyMigrationEnabled`.
   - `UserPrefsStore.swift`, `VersionStore.swift`, `SpatialAudioService.swift`, `TroubleshootingService.swift` (`resetApplicationSupport`): switched to `AppIdentity.supportDirectoryName`. Fixed force-index `[0]` in `SpatialAudioService.controlURL`.
   - `LaunchService.swift` & `AudioOutputService.swift`: passed `WOWSILICON_SPATIAL_AUDIO_CONTROL` and `WOWSILICON_NORMALIZE_AUDIO_CONTROL` so the bundled Wine audio patch reads `TortoiseSiliconMod` instead of falling back to `WoWSilicon`; moved shortcut logs under `<AppSupport>/TortoiseSiliconMod/logs/` and Terminal launch scripts to `TortoiseSiliconMod-Launch-<UUID>.sh`.
   - `LaunchPerformance.swift` & `AppAssets.swift` & `WoWSiliconSwiftApp.swift`: switched OSLog subsystem, stale `"2.5.0"` fallback (`"0.0.0-dev"`), and window title to `AppIdentity`.
4. **Tests:** Updated `UserPrefsStoreTests`, `VersionStoreTests`, `WineBottleServiceTests`, and added `IsolationAndIdentityTests` (including direct `Packaging/Info.plist` assertion).

## Two Independent `qa-security` Reviews & Fixes Applied

Both independent reviewers (Agy1 Gemini Helium 4 & OpenCode Go DeepSeek V4.1 Flash 1214) returned **Request Changes** on the first pass and independently caught:
- **High (fixed):** Bundled Wine audio patch (`0007-winecoreaudio-add-spatialized-stereo.patch`) defaulted to `~/Library/Application Support/WoWSilicon/` without `WOWSILICON_SPATIAL_AUDIO_CONTROL` / `WOWSILICON_NORMALIZE_AUDIO_CONTROL`. Now passed in `LaunchService` and `AudioOutputService`.
- **Medium (fixed):** `startWineProfileMigrationIfNeeded()` was not gated by `AppIdentity.legacyMigrationEnabled` — now gated.
- **Medium (fixed):** `testUpdaterIsUnconfiguredWhenFeedAndKeyAreEmpty()` was vacuous under `swift test` — added direct `Packaging/Info.plist` test.
- **Medium (fixed):** Telemetry consent prompt & raw `realmlist` capture — prompt gated and `realmlist` set to `nil`.
- **Medium (fixed):** Shortcut log & Terminal launch temp script names moved to `TortoiseSiliconMod`.

## Completed on `stage1/isolation` Batch 1 (Pending macOS CI Build/Test)

Full plan in [STAGE1-FORK-FEATURES-PLAN.md](STAGE1-FORK-FEATURES-PLAN.md).

1. **UI Rename → `Tortoise WoW`:** Updated `AppIdentity.displayName`, `Packaging/Info.plist`, and user-facing strings across views, view models, and service errors (preserving `WoWSiliconSwift` module name and internal Wine env vars).
2. **1.12.1-Only Focus:** Removed `burningsilicon` (2.4.3) and `wrathsilicon` (3.3.5a) from `VersionManager.defaultOrder`/`defaultVersions`, `AddVersionSheet`, `GameVersion.libSiliconPatchSubdirectory`, and `ModService.descriptionForMod`; removed TBC+ `Projected Textures` toggle from `GraphicsSectionView`.
3. **Corrupt JSON Protection (`izo-WoWSilicon-silo` `51e35ab`):** Added `CorruptFileBackup.swift`, `.corrupt-<timestamp>` preservation & `persistenceBlocked` guard in `VersionStore`/`UserPrefsStore`/`MainDashboardViewModel`, and tolerant `GameProfileKind.unknown(String)` (blocked from launch in `LaunchService`).
4. **Debug Log Privacy (`m4chin3-WoWSilicon` `6b6550b`):** Added `TroubleshootingService.hidingAccountNames(in:)`, hid custom env-var values (keys only), and updated the copy notice in `TroubleshootingView`.
5. **Encoding-Safe & Symlink-Safe `Config.wtf` (`izo-WoWSilicon-silo` `3526d8c`/`bcf6dc1` + `m4chin3-WoWSilicon` `b34668d`):** `ConfigService` resolves symlinks, preserves UTF-8 / lossless ISO Latin-1 + CRLF, matches tabs/spaces, and throws typed `readFailed` instead of clobbering unreadable files.
6. **Bottle-Scoped `forceQuitWine()` (`m4chin3-WoWSilicon` `b34668d`):** Added `WineProcessMonitor.processIDs(inBottle:running:)` / `processIDs(inOpenFiles:serverFolder:)` and scoped `LaunchService.forceQuitWine(bottle:)` to the active bottle's Wine server folder (eliminates global `SIGKILL` risk).
7. **Wine Output Capture & 32-bit Crash Classification (`izo-WoWSilicon-silo` `d9812ee`/`249bc6d`/`3cf0405`/`51fb6b5` adapted):** Added `WineOutputClassifier.swift` logging under `<AppSupport>/TortoiseSiliconMod/logs/`, wired into `LaunchService.launchIntegrated` and `MainDashboardViewModel` (`ERROR #132`, signal, Vulkan, missing exe, startup failure; no x64/GnuTLS checks).
8. **`ModService` `dlls.txt` Comment & Order Preservation:** Stops treating `#` comments as DLLs and preserves comments, blank lines, and existing DLL load order (replacing `enabledMods.sorted()`).
9. **Turtle WoW `1.18.1` Client Recognition (`TS-08` foundation):** Added read-only `TurtleClientFingerprint.swift` verifying both size (`4,907,008` bytes) and SHA-256 for build `7272` and build `7979` (distinguishes identical-size builds without touching client files).

## Remaining risks and validation

The Preview release lists one binary ZIP. No matching modified Wine r18 source package was identified. Resolve source availability, donor notices and binary provenance before distributing the DMG publicly. No public updater, signing identity or notarization is configured. Keep VanillaHelpers disabled. macOS 26.5+ launch, shutdown, rendering and client compatibility require isolated end testing.

Windows checks for this slice include `python scripts/check-migration-docs.py`, `git diff --check`, and `git status --short` (exit 0). Swift build, Swift tests and DMG verification require macOS CI. Windows checks do not establish macOS compatibility.

## Next Task

**Copy-paste T3 prompt to continue**

> After approval, push `feat/1.0.0-rc-prep` and dispatch one `macos-26` `ci-macos.yml` run with `mode=package` and `runtime_channel=lightweight`. Verify all Swift tests (including `DXVKConfigServiceTests`, `ConfigServiceTests`, `OptimizationProfileAndDiagnosticsTests`, and universal runtime suites), manifest/registry checks, and the signed + mounted lightweight DMG via `lightweight_payload.py`, then run isolated M4 end testing before promoting `1.0.0-rc.1`. Keep `WowTurbo` and `VanillaHelpers.dll` disabled by default. Do not push tags or publish.
