# Current State — Tortoise Silicon Mod

**Updated:** 2026-12-27 (Stage 1 Batch 1: Tortoise WoW UI rename, 1.12.1-only scope, and P0 fork features implemented locally on `stage1/isolation`)
**Destination:** `<fork-root>` (`https://github.com/Ildourol/TurtleSilicon`)
**Branches:**
- `main` @ `2d383ff` (**historic baseline** — untouched; matches upstream `WoWSilicon/WoWSilicon` `main` **and** `Preview3.3.0` tag!)
- `tortoise` (**new default branch**, branched from `stage1/isolation` @ `b640724` carrying all Tortoise WoW Stage 1–2 commits)
- `docs/migration-foundation` @ `fe37daa` (Stage 0 foundation)
- `stage1/isolation` @ `b640724` (previous working branch)
**Status:** **`tortoise` default branch active** — all Stage 1/Batch 1/TS-04–TS-08 commits sit directly on `2d383ff` (exact `Preview3.3.0` tag commit).

## Verified `Preview3.3.0` Release Reality (Checked via GitHub API)

- Tag `Preview3.3.0` in `WoWSilicon/WoWSilicon` points to **`2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`** — the **exact same commit** as `main` (zero separate 3.3.0 Swift source code exists on GitHub).
- Release asset: `WoWSilicon_3.3.0_Preview.zip` (`199,199,827` bytes, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a`). Prebuilt macOS **26.5+** binary containing ARM64 Wine + FEX + `mtld3d 0.13.0` + DXVK `3.1.1`/KosmicKrisp — **no Swift source code or LGPL source bundle included**.
- Therefore, **no revamp/re-port of Swift source is needed** — our `tortoise` branch is already built on top of `Preview3.3.0`'s exact Git tag (`2d383ff`). Using the `Preview3.3.0` **binary runtime** inside `Tortoise WoW` requires an explicit opt-in choice (see owner decision pending: keep reproducible `r17` default vs. add opt-in `preview-3.3.0-fex` personal test DMG mode in `ci-macos.yml`, macOS 26.5+ only, `VanillaHelpers.dll` disabled by default).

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

## Remaining Risks & Open Items

1. **[High — `ADR-002`]** Preview 3.3.0 / FEX source absent at `2d383ff` (still x86_64 Wine 11.13 `r17` / `mtld3d v0.7.0`). Bundled Wine delivery model retained by owner decision.
2. **[Medium — deferred to macOS CI verification]** `PRODUCT_NAME` / `CFBundleExecutable` / `Makefile` still produce `WoWSilicon.app` / `WoWSilicon` binary; rename after macOS CI `swift build` + `make bundle` verification.
3. **[Medium — Stage 1b CI]** Non-publishing `.github/workflows/ci-macos.yml` not yet added (`release.yml` remains neutralized).
4. **[Medium — Stage 2]** `TS-04` runtime provenance, remaining `TS-05` timeouts/env precedence (`isAudioBusy()`, `makeShellCommand` `baseEnv` precedence, `handleExistingWineBeforeLaunch`), live `user.reg` rewrite race, unhashed VC++ download, missing LGPL/third-party notices.

## Validation Status

- **Windows offline checks:** `python scripts/check-migration-docs.py`, `git diff --check`, `plistlib` (`Info.plist`), static scans for removed `2.4.3`/`3.3.5a` options and upstream endpoints — macOS `swift build`, `swift test`, and M4 MacBook Air DMG end testing remain **pending** (Windows host lacks macOS SDK and Swift 6 toolchain).

## Next Task — GitHub Actions macOS CI (`ci-macos.yml`) & `qa-security` Review

**Copy-paste T3 prompt to continue:**

> On `Ildourol/TurtleSilicon` branch `stage1/isolation`, run an independent `qa-security` review of the Batch 1 diff (UI rename to Tortoise WoW, 1.12.1-only scope, `CorruptFileBackup`, `TroubleshootingService` redaction, encoding/symlink-safe `Config.wtf`, bottle-scoped `forceQuitWine`, `WineOutputClassifier`, `ModService` order preservation, `TurtleClientFingerprint`), fix any findings, commit locally, and draft the non-publishing `.github/workflows/ci-macos.yml` workflow (`swift build`, `swift test`, optional unsigned test DMG artifact). Keep `release.yml` disabled and do not push without explicit approval.
