# Current State — Tortoise Silicon Mod

**Updated:** 2026-12-27 (Stage 0 complete pending final validation)
**Destination:** `<fork-root>` (`https://github.com/Ildourol/TurtleSilicon`)
**Branch:** `docs/migration-foundation` (branched from `main` at `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`, **no commits pushed, no tags pushed, no releases**)
**Status:** **Stage 0 — Documentation & Tooling Foundation** (no production Swift, CI, packaging, or release code modified)

## Inspected References

| Reference | Commit / State | Notes |
|---|---|---|
| Fork `Ildourol/TurtleSilicon` (`origin/main`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Zero drift from `WoWSilicon/WoWSilicon` `main` |
| Upstream `WoWSilicon/WoWSilicon` (`v3.2.2`) | `5276d92627f26334f6580270eabadf22361d3717` | Actual tree version in `Project.swift` & `Packaging/Info.plist` is `3.2.2` (`30202`) |
| Upstream `WoWSilicon/WoWSilicon` (`main`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | **Only 2 telemetry commits after `v3.2.2`. No FEX/ARM64 Wine/mtld3d 0.13.0/DXVK 3.1.1/macOS 26.5 in source!** |
| Donor `tortoise-mac-0.4.5.zip` / `tortoise-mac.bundle` | `74877eb9c0f27203c0455afdf661cfcf99658c8d` | 101 tracked files preserved in external kit |
| Legacy local checkout `Project Mac client` | `de01091fe418b8bab60ccaeb1710f7e188690f9e` (v0.4.1) | Verified strict subset (99/101 files) of `tortoise-mac-0.4.5.zip`; only `origin/audit-display-memory` (`f2b2fb8`, throwaway CI `leaks`/ASAN script) sits outside bundle |
| Migration kit | `<kit-root>` (external extracted `tortoisesilicon` kit) | All 134 `SHA256SUMS` entries verified (0 failures); 11/11 `tools/test_kit.py` tests passed; importer dry run planned 61 docs-only files |

## Critical Source Findings Discovered in Stage 0

1. **Preview 3.3.0 Source Mismatch:** `2d383ff` still builds `3.2.2` with x86_64 Wine `11.13` (`r17`), `mtld3d v0.7.0`, and DXVK `3.1` — it cannot reproduce the advertised Preview 3.3.0 ARM64 Wine + FEX + `mtld3d 0.13.0` + DXVK `3.1.1` build.
2. **Active `TurtleSilicon` Directory Collision:** `MigrationService.swift` sets `legacyDirectoryName = "TurtleSilicon"` and deletes colliding files when migrating into `WoWSilicon`.
3. **System-Wide `forceQuitWine()` Kill Risk:** `WineProcessMonitor.isWineProcess` matches any Wine/`.exe` command line system-wide without filtering by `WINEPREFIX` or `runtimeRoot`, and `LaunchService.forceQuitWine()` sends `SIGKILL` to every matched PID.
4. **Silent Launch Failures & UI Deadlock:** `handleExistingWineBeforeLaunch(cleanUp: true)` permanently wedges `isGameOperationInProgress = true` if `isForceQuittingWine` is already `true`; `prepareLaunch` polls `isAudioBusy()` without a timeout; `launchIntegrated` discards exit status and stdout/stderr.
5. **Data/Config Hazards:** `ModService.writeDllsFile` sorts alphabetically (destroying DLL load order); `ConfigService.applyGraphicsSettings` clobbers non-UTF-8 `Config.wtf`; `handleVersionMismatchConfirmation` deletes `WoW_tweaked.exe` before regeneration succeeds; `LaunchService.makeShellCommand` puts user env vars before `baseEnv` (silently overriding them); `OptionAsAltService`/`RetinaModeService` rewrite `user.reg` without checking if `wineserver` is live.
6. **Upstream Release/Update/Telemetry Hazards:** `Packaging/Info.plist` enables Sparkle against `https://wowsilicon.github.io/appcast.xml`; `TelemetryService.swift` targets `https://telemetry.wowsilicon.workers.dev` with permissive fallback config and includes raw `realmlist` values; `.github/workflows/release.yml` fires on any `v*.*.*` tag and targets `WoWSilicon/wowsilicon.github.io`.

## Reusable Existing Services

- `RealmlistService`, `ConfigService` (fix encoding read), `DXVKConfigService`, `RetinaModeService`, `OptionAsAltService` (add `wineserver` guard), `AudioOutputService`, `SpatialAudioService`, `BinaryVersionReader`, `VersionStore`, `UserPrefsStore`, `PatchingStatusChecker`, `VanillaTweaksService`, `ModService` (preserve `dlls.txt` order), `AddonService`, `TroubleshootingService` (add central redaction + read-only permission option), `WineBottleService`, `BundledWineRuntime`, `BundledX87Runtime` (in `BundledRosettaRuntime.swift`), `ProcessRunner`, `WineProcessMonitor` (scope to bottle), `LaunchService`, `GameLaunchCoordinator`, `UpdaterService`.

## Top 5 Risks

1. **[Critical]** Global, un-scoped `forceQuitWine()` kills unrelated Wine apps (`CrossOver`, `Whisky`, other bottles).
2. **[High]** Preview 3.3.0 / FEX source gap leaves `2d383ff` pinned to x86_64 Wine 11.13 + Rosetta + `mtld3d v0.7.0`.
3. **[High]** Identity/path collisions (`TurtleSilicon` legacy dir in `MigrationService`, `com.wowsilicon.swift`, `~/WoWSilicon`, upstream Sparkle feed & telemetry, tag-triggered `release.yml`).
4. **[High]** Silent launch exits, stuck `isGameOperationInProgress` deadlock, and unbounded `isAudioBusy()` loop.
5. **[Medium]** Destructive config/file mutations (`dlls.txt` sorting, non-UTF-8 `Config.wtf`, `WoW_tweaked.exe` premature delete, `user.reg` live edits, unhashed VC++ download, missing third-party licenses).

## Open Decisions (With Recommended Defaults)

1. **Runtime baseline (`ADR-002`):** *Recommended default:* Validate Stage 1 isolation/lifecycle against `2d383ff` (x86_64 Wine 11.13 `r17` / `mtld3d v0.7.0`) first, and wait to evaluate FEX/ARM64 Wine until upstream pushes the actual Preview 3.3.0 source or the owner supplies it.
2. **Fork bundle ID & App Support name (`ADR-003`):** *Recommended default:* `com.tortoisesilicon.mod`, `~/Library/Application Support/TortoiseSiliconMod`, `~/TortoiseSiliconMod` bottle — explicitly avoiding `TurtleSilicon` (legacy `MigrationService` dir) and `WoWSilicon`.
3. **Updater & telemetry in dev builds (`ADR-005`):** *Recommended default:* Disable Sparkle auto-checks, clear upstream `SUFeedURL`/`SUPublicEDKey`, remove upstream telemetry fallback URL, and neutralise tag publishing targets in Stage 1.
4. **Importing Stage 1 `--tests` scaffolding:** *Recommended default:* Keep `Migration/LegacyParity` and `optional/Tests/WoWSiliconSwiftTests/TortoiseSiliconMigrationTests.swift` unimported until Stage 1 approval on a dedicated review branch.
5. **macOS hardware test rig:** Needed to run `swift build`/`swift test`, Instruments/leaks checks, and M4 Air baseline runs.

## Role Card & Skill Discovery

- **10 role cards** in `agents/` (`agents/README.md`) and **12 skills** in `.agents/skills/<slug>/SKILL.md` are installed locally.
- **Discovery note:** These are portable Markdown instructions; do **not** assume T3 Code auto-discovers or executes them across all providers. Load the relevant Markdown file explicitly when starting a task.

## Next Task — Stage 1 (`TS-01`)

**Copy-paste T3 prompt to start Stage 1:**

> We have approved starting Stage 1 on `Ildourol/TurtleSilicon` (`docs/migration-foundation` @ `2d383ff`). Create a Stage 1 implementation branch from `docs/migration-foundation`. Load `agents/runtime.md`, `agents/qa-security.md`, `.agents/skills/isolation-audit/SKILL.md`, and `.agents/skills/migration-slice/SKILL.md`. Execute `TS-01` first (and review `TS-02` dependency): establish isolated bundle/display/App Support/bottle/log identifiers for Tortoise Silicon Mod (avoiding both `WoWSilicon` and `TurtleSilicon`), disable `MigrationService` legacy deletion on this fork, neutralize upstream Sparkle/telemetry defaults, and add targeted unit tests without touching any live user files or running release workflows. Also inspect whether we should run `import_kit.py --tests` on a separate review branch first.
