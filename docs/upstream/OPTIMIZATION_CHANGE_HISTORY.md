# Upstream Optimization Change History (Synchronization Ledger)

Permanent ledger recording every upstream optimization synchronization review. Do not auto-merge upstream changes without updating this file and [`config/performance/optimization-registry.json`](../../config/performance/optimization-registry.json).

## 2026-12-28 — Initial Audit & Parity Restoration (`feat/0.2.0-dll-manager`)

- **Audited baseline:** `6b93df41e2ea0a6b607d5fa1008dd9a240a60017`
- **Compared upstream refs:**
  - WoWSilicon `v3.2.2`: `5276d92627f26334f6580270eabadf22361d3717`
  - WoWSilicon `Preview3.3.0`: `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (source diff vs `v3.2.2` is 2 telemetry files only; actual binary payloads differ completely)
  - Tortoise-Mac `v0.4.5-test.1`: `74877eb9c0f27203c0455afdf661cfcf99658c8d`
  - OctoMac `v0.1.17`: `248bb41d4a55b19e7f24dbe4821784ef4a42a564`
- **Restored / fixed optimizations:**
  - `OPT-CPU-003`: restored upstream Preview 3.3.0 `wowsilicon-launch` FEX env defaults (`FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, `WINEDEBUG=-all`) via `FEXRuntimeProvider.extraLaunchEnvironment()` wired into `LaunchService` & `BundledWineRuntime`.
  - `OPT-CPU-007`: replaced one-shot `RuntimeSession.trustedSession` boot latch with generation/stat-keyed verification cache + invalidation hooks in `UniversalRuntimeManager`.
  - `OPT-GFX-005`: exported `DXVK_STATE_CACHE_PATH` & `MESA_SHADER_CACHE_DIR` in `makeShellCommand`, created `<bottle>/graphics-cache`, and isolated `mtld3d_shaders.bin`/`mtld3d-logs`/`*.dxvk-cache` in `prepareRosettaClient`.
  - `OPT-DLL-002` / `OPT-DLL-003`: made Rosetta `updateDllsTxt`/`removeDllEntries` byte-preserving; blocked `rosettax87`/`x87sidecar` entries in `checkFEXLoader`; aligned `PatchingStatusChecker` with `checkFEXLoader` and `activeProvider.expectedD3D9SHA256`.
  - `OPT-DLL-001`: protected `mods/libSiliconPatch.dll` as a managed component in `ModService` when enabled.
  - `OPT-EXE-001`: fixed `MainDashboardViewModel.swift:1129,1957` (`gameDirectoryURL`) and stopped deleting `WoW_tweaked.exe` prior to regeneration.
  - `OPT-DISPLAY-001`: added live-`wineserver` guard and UUID batch filename to `RetinaModeService`.
  - `OPT-POWER-001`: single cancellable sleep, 5 s/15 s polling backoff, `ECOAnimationModifier` `nil` animation disable.
  - Wired dead `RuntimeOnboardingView` callbacks in `MainDashboardView` into `UniversalRuntimeManager`.
- **Intentionally excluded / deferred:**
  - `OPT-EXE-003` (`OctoExe`/`ExeTweaks`/`wow_turbo`): incompatible / unverified for Turtle WoW 1.18.1 build 7272.
  - `OPT-DLL-004` (`VanillaHelpers.dll`): disabled by default behind pinned reversible `CompanionTrial`.
  - `OPT-CPU-006` (experimental FEX `xtajit` disk cache/TSO tuning): disabled pending M4 A/B testing.
- **Verification:** Windows offline checks & `tree_sitter_swift` AST validation only; macOS CI & M4 five-way benchmarks pending approval.
