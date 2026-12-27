# Current State — Tortoise Silicon Mod

**Updated:** 2026-12-27 (Stage 1 `TS-01`/`TS-02`/`TS-03` implemented locally on `stage1/isolation`)
**Destination:** `<fork-root>` (`https://github.com/Ildourol/TurtleSilicon`)
**Branches:**
- `docs/migration-foundation` @ `fe37daa` (Stage 0 foundation committed locally; **not pushed**)
- `stage1/isolation` (current branch, branched from `fe37daa`; **uncommitted working tree, no pushes, no tags, no releases**)
**Status:** **Stage 1 — Baseline, Identity & Isolation** (`TS-01` documented offline; `TS-02` and `TS-03` implemented locally, pending macOS `swift build`/`swift test`)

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

## Remaining Risks & Open Items

1. **[Critical — Stage 2 `TS-05`]** Global, un-scoped `forceQuitWine()` kills unrelated Wine apps (`CrossOver`, `Whisky`, other bottles).
2. **[High — `ADR-002`]** Preview 3.3.0 / FEX source absent at `2d383ff` (still x86_64 Wine 11.13 `r17` / `mtld3d v0.7.0`).
3. **[Medium — deferred to macOS build validation]** `PRODUCT_NAME` / `CFBundleExecutable` / `Makefile` still produce `WoWSilicon.app` / `WoWSilicon` binary; rename after macOS `swift build` + `make bundle` verification.
4. **[Medium — Stage 1 `TS-03` follow-up]** `WineBottleService.validateSelectedBottleURL` still uses `.standardizedFileURL` rather than `resolvingSymlinksInPath()`, and `Makefile` still contains upstream `SPARKLE_ACCOUNT`/`DOWNLOAD_URL_PREFIX` defaults (inert while `release.yml` is disabled).
5. **[Medium — Stage 2]** Silent early exits, `handleExistingWineBeforeLaunch` busy deadlock, unbounded `isAudioBusy()` loop, `ModService.writeDllsFile` alphabetical sort bug, `ConfigService` non-UTF-8 clobber, live `user.reg` rewrite race, unhashed VC++ download, missing third-party licenses.

## Validation Status

- **Windows offline checks:** `python scripts/check-migration-docs.py`, `git diff --check`, `plistlib` (`Info.plist`), YAML (`release.yml`), and static endpoint scan — run after edits; macOS `swift build`, `swift test`, and in-game verification remain **pending** (no macOS SDK/Swift toolchain on Windows).

## Next Task — Re-review & Stage 1 `TS-04` / macOS Verification

**Copy-paste T3 prompt to continue:**

> On `Ildourol/TurtleSilicon` branch `stage1/isolation`, review the updated diff (including fixes for H1 audio env vars, M1 profile migration gate, M3 log/script paths, M4 `realmlist = nil`, telemetry consent gate, and `Packaging/Info.plist` unit test). Run `swift build` and `swift test` on macOS if available (fixing any compiler warnings), verify `TS-01`–`TS-03` against disposable fixtures, then start `TS-04` (runtime provenance checks) or `TS-05` (scoped `forceQuitWine()` and launch lifecycle). Keep `release.yml` disabled and do not push tags.
