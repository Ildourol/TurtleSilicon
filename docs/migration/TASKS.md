# Implementation Tasks

Canonical dependency-ordered backlog for **Tortoise Silicon Mod** (Stage 0–5 roadmap in [ROADMAP.md](ROADMAP.md)). All 17 tasks are **Planned — not implemented in Stage 0**; no production Swift, CI, packaging, or release code is included or changed. Review each slice against the corresponding [SOURCE-MAP.md](SOURCE-MAP.md) and [TEST-MAP.csv](TEST-MAP.csv) (105 donor test routes; do not edit during documentation-only work). Exclude unrelated client profiles, binary edits, and work outside each task's stated outcome. Prioritize Stages 1–2.

Status vocabulary: **Planned** means not started/not implemented; every task remains **Planned — not implemented** until implemented and verified through the separate documented/implemented/tested on macOS/verified in game/released gates in [ROADMAP.md](ROADMAP.md). A fixture test or synthetic validation does not mean verified in game.

---

## TS-01 | Baseline

**Stage:** 1 · **Priority:** P0 · **Owner role:** upstream · **Reviewer role:** qa-security · **Status:** Implemented/documented offline (`docs/migration-foundation` @ `fe37daa`); macOS build verification pending.

Requires none.

**Affected symbols/files:** `Package.swift`, `Project.swift`, `Packaging/Info.plist`, `Packaging/WineRuntime/runtime-lock.json`, `Packaging/WineRuntime/artifact-lock.json`, `Packaging/X87Sidecar/x87sidecar-lock.json`, `Sources/WoWSiliconSwift/Stores/VersionStore.swift` (`VersionStore`), `Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift` (`BundledWineRuntime`), `Sources/WoWSiliconSwift/Services/BundledRosettaRuntime.swift` (`BundledX87Runtime`), `Sources/WoWSiliconSwift/Services/MigrationService.swift` (`MigrationService`), `.github/workflows/release.yml`.

**User outcome:** A maintainer can state the exact source tree and runtime versions this fork builds from, including the `2d383ff` versus Preview 3.3.0 discrepancy, before any behavior changes.

**Excluded work:** No version bump, runtime download, FEX/ARM64 implementation, release workflow execution, tag/release creation, game/companion binary edit, or upstream merge.

**Concrete acceptance tests:** Record and cross-check: `Package.swift` Swift tools 6.0/macOS 14.0 and executable `WoWSilicon`; `Project.swift`/`Packaging/Info.plist` version `3.2.2` build `30202` and bundle id `com.wowsilicon.swift`; `runtime-lock.json` revision r17 Wine `11.13` + mtld3d `v0.7.0`; `artifact-lock.json` r17 asset size/SHA-256; `x87sidecar-lock.json` v1.7.0; `git rev-parse HEAD` `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` zero drift from `WoWSilicon/WoWSilicon`; note the preview claims not present in source. All checks offline; no production code diff.

**Rollback:** Keep original `2d383ff` checkout tagged/recorded; discard only documentation branch edits if approved.

---

## TS-02 | Identity and update isolation

**Stage:** 1 · **Priority:** P0 · **Owner role:** release-docs · **Reviewer role:** qa-security · **Status:** Implemented locally on `stage1/isolation` (macOS `swift build`/`swift test` pending; `PRODUCT_NAME`/binary rename deferred until macOS build check).

Requires TS-01.

**Affected symbols/files:** `Packaging/Info.plist` (`CFBundleIdentifier` `com.wowsilicon.swift`, `SUFeedURL` `https://wowsilicon.github.io/appcast.xml`, `SUPublicEDKey`), `Project.swift` (`PRODUCT_BUNDLE_IDENTIFIER`, `PRODUCT_NAME`, `organizationName`), `Sources/WoWSiliconSwift/Services/UpdaterService.swift` (`UpdaterService`, `SPUStandardUpdaterController`, `isConfigured`), `Sources/WoWSiliconSwift/Services/TelemetryService.swift` (`TelemetryService`, `TelemetryEventContext`, `TelemetryPayload`, base URL `https://telemetry.wowsilicon.workers.dev`), `Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift`, `.github/workflows/release.yml`.

**User outcome:** The fork identifies as Tortoise Silicon Mod, never contacts inherited WoWSilicon update or telemetry hosts, and cannot accidentally publish to upstream.

**Excluded work:** No signing keys, notarization, appcast hosting, telemetry backend deployment, removal of GPL-3.0 notices, or changes to another app's data.

**Concrete acceptance tests:** Static scan finds no active upstream `wowsilicon.github.io/appcast.xml`, `telemetry.wowsilicon.workers.dev`, or inherited `SUPublicEDKey` default in the fork identity; `UpdaterService.isConfigured` is false when feed/key are empty and `checkForUpdates()` stays offline; isolated offline startup records zero requests to old hosts; `.github/workflows/release.yml` cannot publish to `WoWSilicon/wowsilicon.github.io` and tag-triggered release jobs are neutralized before any push; no `git tag` executed.

**Rollback:** Restore previous `Info.plist`/`Project.swift` identity values only in a disposable test account and revert the changed defaults in git; no live installation state touched.

---

## TS-03 | Side-by-side bottles

**Stage:** 1 · **Priority:** P0 · **Owner role:** runtime · **Reviewer role:** qa-security · **Status:** Implemented locally on `stage1/isolation` (macOS `swift build`/`swift test` pending; symlink resolution in `validateSelectedBottleURL` tracked for follow-up).

Requires TS-02.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/WineBottleService.swift` (`WineBottleService`, `defaultBottleURL`, `legacyBottleURL`, `currentBottleURL`, `validateSelectedBottleURL`, `copyLegacyBottle`, `migrateExternalUserProfileIfNeeded`), `Sources/WoWSiliconSwift/Services/MigrationService.swift` (`legacyDirectoryName = "TurtleSilicon"`, `currentDirectoryName = "WoWSilicon"`, `migrate()`), `Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift` (`startWineProfileMigrationIfNeeded`, `handleWineBottleMigration`), `Sources/WoWSiliconSwift/ViewModels/WineMigrationViewModel.swift`.

**User outcome:** The fork uses a fresh isolated Application Support directory, bottle/home, and log paths while leaving existing `WoWSilicon` and legacy `TurtleSilicon` data and prefixes untouched.

**Excluded work:** No automatic import, move, or deletion of live user files; no `TurtleSilicon`/`WoWSilicon`/`~/.wine` mutation; no prefix reuse; no silent preference copying; no destructive upgrade path.

**Concrete acceptance tests:** Disposable fixture with sentinel files under `~/Library/Application Support/WoWSilicon`, `~/Library/Application Support/TurtleSilicon`, `~/WoWSilicon`, and `~/.wine`; resolve/initialize new fork paths and run launch/migration checks; assert sentinel SHA-256 values unchanged and new isolated directory created; confirm `MigrationService.migrate()` is disabled/no-op in this fork unless an explicit opt-in import is approved; failed migration leaves old directories byte-identical; fresh install only creates fork paths.

**Rollback:** Discard new fixture root; switch back to prior path values without moving or deleting old data.

---

## TS-04 | Runtime provenance

**Stage:** 1 · **Priority:** P0 · **Owner role:** runtime · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-03.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift` (`BundledWineRuntime`, `rootURL`, `wineExecutableURL`, `wineserverExecutableURL`, `makeEnvironment`), `Sources/WoWSiliconSwift/Services/BundledRosettaRuntime.swift` (`BundledX87Runtime`), `Sources/WoWSiliconSwift/Services/DependencyService.swift` (`DependencyService`, `DependencyInstallStatus`), `Packaging/WineRuntime/runtime-lock.json`, `Packaging/WineRuntime/artifact-lock.json`, `Packaging/X87Sidecar/x87sidecar-lock.json`.

**User outcome:** Runtime verification/installation fails closed on wrong architecture, bad license/notice, checksum mismatch, or interrupted download while preserving the last verified working runtime.

**Excluded work:** No fetching FEX/Preview 3.3.0 assets, no runtime version bump, no copying donor `wine-fex-r18` download URLs into production, no executing downloaded binaries in tests.

**Concrete acceptance tests:** Synthetic fixtures for wrong architecture, corrupted SHA-256, truncated/interrupted archive, missing license/notice, and insufficient free space; assert staging stays on destination volume and last verified pointer/binary remains usable; verify promotion only after layout/checksum/arch checks; test offline retry; confirm host-architecture mismatch fails with a visible error and no silent fallback.

**Rollback:** Restore last verified runtime pointer/artifact record; remove only staging temp files.

---

## TS-05 | Process lifecycle

**Stage:** 2 · **Priority:** P0 · **Owner role:** runtime · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-04.

**Affected symbols/files:** `Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift` (`GameLaunchCoordinator`, `GameLaunchPreflight`, `GameLaunchOutcome`, `PendingGameLaunch`), `Sources/WoWSiliconSwift/Services/LaunchService.swift` (`LaunchService`, `forceQuitWine()`, `makeShellCommand`, `launch(version:)`, `launchIntegrated`, `prepareLaunchArtifacts`), `Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift` (`WineProcessMonitor`, `processIDs(in:runtimeRoot:)`, `applicationProcessIDs(in:runtimeRoot:)`), `Sources/WoWSiliconSwift/Services/ProcessRunner.swift` (`ProcessRunner`, `ProcessRunResult`), `Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift` (`isGameOperationInProgress`, `isForceQuittingWine`, `launchGame`, `handleExistingWineBeforeLaunch`, `handleVersionMismatchConfirmation`).

**User outcome:** Launch, cancellation, and shutdown are deterministic; preflight failures are visible; cancel/quit never kills unrelated Wine apps; the UI always returns to idle.

**Excluded work:** No global `SIGKILL`/`pkill wine`/wineserver-wide termination; no global process matcher without `WINEPREFIX`/`runtimeRoot` scope; no deleting `WoW_tweaked.exe` before regeneration succeeds; no live user bottle/client tests; no graphics or telemetry changes.

**Concrete acceptance tests:** Unit/integration tests for cancel during start; double quit while an unrelated Wine child process stays alive (sentinel PID survives); scoped matching ignores processes outside this bottle/runtime; forced reentrancy does not leave `isGameOperationInProgress` true; `isAudioBusy`/prepare polling has a finite timeout; exit status/stdout/stderr captured; `makeShellCommand` environment precedence puts `baseEnv` above user variables; main-actor UI returns idle on success, failure, and cancellation with session ID filtering for stale completions.

**Rollback:** Revert coordinator/process slice; keep previous launch path behind an explicit revert commit if needed.

---

## TS-06 | Private diagnostics

**Stage:** 2 · **Priority:** P0 · **Owner role:** qa-security · **Reviewer role:** lead · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-05.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/TroubleshootingService.swift` (`TroubleshootingService`, `TroubleshootingContext`, `PermissionAccessCheck`, `generateDebugLog`, `checkPermissions`), `Sources/WoWSiliconSwift/ViewModels/TroubleshootingViewModel.swift`, `Sources/WoWSiliconSwift/Views/TroubleshootingView.swift`, `Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift`, `Sources/WoWSiliconSwift/Services/ProcessRunner.swift`; donor concepts `DiagnosticsSnapshot`, `LogRedactor`, `MacCrashReport`.

**User outcome:** Users can export useful diagnostics for support while usernames, hosts, arguments, tokens, and server addresses are redacted, and blocked/early exits retain only an error category.

**Excluded work:** No network/telemetry upload, no automatic deletion of WDB, bottles, or client files during export, no raw secrets/account/server values, no fabricated crash reports.

**Concrete acceptance tests:** Synthetic log/context containing username, hostname, home path, `WINEPREFIX`, custom launch arguments, bearer token, and realmlist address; exported output contains none of those raw strings; synthetic blocked preflight and early-exit cases retain error category only; read-only permission check option works; writes occur only to a temp/test output; zero network calls.

**Rollback:** Disable export action/feature and keep logs local only.

---

## TS-07 | Sustained baseline

**Stage:** 2 · **Priority:** P0 · **Owner role:** performance · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-06.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/ConfigService.swift` (`ConfigService`, `applyGraphicsSettings`, `readGraphicsSettings`, `applyMtld3dSettings`), `Sources/WoWSiliconSwift/Services/RetinaModeService.swift` (`RetinaModeService`), `Sources/WoWSiliconSwift/Services/DXVKConfigService.swift` (`DXVKConfigService`), `Sources/WoWSiliconSwift/Stores/UserPrefsStore.swift` (`UserPrefsStore`), `Sources/WoWSiliconSwift/Services/LaunchService.swift` (`LaunchService`), `docs/migration/PERFORMANCE.md`.

**User outcome:** A reproducible matched baseline on the target Apple Silicon M4 MacBook Air with current stock graphics (Metal/mtld3d, MSAA 1x, no atmosphere mods, 60 FPS target).

**Excluded work:** No graphics/backend changes, no FEX/Rosetta performance attribution without matched evidence, no ComfyAtmosphere, no simultaneous multi-variable changes, no invented performance numbers.

**Concrete acceptance tests:** Follow [PERFORMANCE.md](PERFORMANCE.md): at least three matched runs per variant with identical client/resolution/camera/addons/power/thermal/VSync/FPS cap; 30-minute fanless thermal soak; 20 launch/exit cycles; two-hour soak; record launch time to usable game, median/p95/p99 frame times where supported, process-tree CPU, memory trend, GPU load, thermal pressure, battery drain per hour, input symptoms, exit time, leftover processes; record deviations/unavailable metrics; restore recorded display settings and prefs.

**Rollback:** Restore recorded display settings/configuration backups; discard results if experimental settings changed.

---

## TS-08 | Client recognition

**Stage:** 3 · **Priority:** P1 · **Owner role:** compatibility · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-07.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/BinaryVersionReader.swift` (`BinaryVersionReader`), `Sources/WoWSiliconSwift/Services/PatchService.swift` (`PatchService`), `Sources/WoWSiliconSwift/Stores/VersionStore.swift` (`VersionStore`), `Sources/WoWSiliconSwift/Models/GameVersion.swift` (`GameVersion`), donor mapping in [SOURCE-MAP.md](SOURCE-MAP.md).

**User outcome:** The fork recognizes the exact modified Turtle WoW 1.18.1 build 7272 (`WoW.exe` 4,907,008 bytes; SHA-256 `23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577`) read-only and reports unknown for anything else without modifying the client.

**Excluded work:** No automatic binary patching, no client writes/renames, no replacing upstream profiles, no accepting size-only or hash-only mismatches, no proprietary binaries committed to Git.

**Concrete acceptance tests:** Synthetic metadata and temporary duplicate fixture: exact size+hash yields build 7272 profile; wrong size yields unknown; wrong hash yields unknown; client files byte-identical before/after inspection; existing upstream profiles retained; no patching triggered by recognition; no network required.

**Rollback:** Remove custom profile mapping; preserve upstream profile entries untouched.

---

## TS-09 | Loader diagnostics

**Stage:** 3 · **Priority:** P1 · **Owner role:** compatibility · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-08.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/ModService.swift` (`ModService`, `scanMods`, `installMod`, `setMod`, `writeDllsFile`), `Sources/WoWSiliconSwift/Services/PatchingStatusChecker.swift` (`PatchingStatusChecker`, `PatchStatusDescriptor`), `Sources/WoWSiliconSwift/ViewModels/ModManagerViewModel.swift`, `Sources/WoWSiliconSwift/Views/ModManagerView.swift`; donor `DLLCompatibility`, `DllsTxt`, `Community`.

**User outcome:** Loader diagnostics separate listed, loaded, and verified states; reject BOM/unsafe paths with visible explanation; preserve `dlls.txt` order; keep `VanillaHelpers.dll` disabled by default.

**Excluded work:** No duplicate loaders or automated DLL injection, no automatic patching, no treating a warning dialog as proof of loading, no enabling `VanillaHelpers.dll` by default, no client file overwrite.

**Concrete acceptance tests:** Fixtures for `dlls.txt` with BOM, comments before/after whitespace, CRLF, duplicate/case-variant names, unsafe paths, oversize entries, and missing components; rejection shows explanation and preserves original; round-trip preserves existing order and unrelated lines; synthetic status distinguishes listed vs loaded vs verified; direct launch fallback works for one session with loader diagnostics disabled.

**Rollback:** Allow direct launch for one session and restore previous `dlls.txt` from backup.

---

## TS-10 | Realm audit

**Stage:** 3 · **Priority:** P1 · **Owner role:** compatibility · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-08.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/RealmlistService.swift` (`RealmlistService`, `RealmlistServer`, `RealmlistResult`), `Sources/WoWSiliconSwift/Services/ConfigService.swift` (`ConfigService`), `Sources/WoWSiliconSwift/Views/RealmlistEditorView.swift`, `Sources/WoWSiliconSwift/Services/WineRegistrySupport.swift`; donor `ConfigWtf`, `ServerProfile`, `RealmlistManager`.

**User outcome:** Users see a dry-run diff comparing `realmlist.wtf` and `WTF/Config.wtf` before writes; cancelling preserves conflicting `realmList`/`patchlist` values and unrelated settings/encoding.

**Excluded work:** No silent server replacement, no writes during display/status inspection, no dropping comments/non-UTF-8/CRLF, no network realm-status requirement.

**Concrete acceptance tests:** Fixture with conflicting realmList and patchlist values; cancel leaves both files byte-identical; apply requires confirmation and writes a backup manifest; restore backup is byte-identical; comments, duplicate keys, CRLF, UTF-8 BOM/non-UTF-8 fixture preserved; dry-run diff is read-only; no writes when client path is unknown.

**Rollback:** Restore explicit backups listed in the manifest; restore original files byte-for-byte.

---

## TS-11 | Safe addon checkout

**Stage:** 3 · **Priority:** P1 · **Owner role:** addons · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-08.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/AddonService.swift` (`AddonService`, `AddonInfo`, `scanAddons`), `Sources/WoWSiliconSwift/ViewModels/AddonManagerViewModel.swift`, `Sources/WoWSiliconSwift/Views/AddonManagerView.swift`; donor `AddonCheckout` (`GitCheckout`, `GitIndex`), `AddonInfo` (`AddonRepository`, `AddonMetadata`), `Addons`, `FavoriteAddons` (`FavoriteAddon`), `ZipInstaller`, `NetworkDownloader` (`HTTPDownloader`).

**User outcome:** Addon install, update, and removal preserve favorites and local edits; malicious or failed archives never replace working addons.

**Excluded work:** No writes outside staging/addon directories, no traversing archives or symlink/hardlink escapes, no unbounded extraction, no auto-overwriting locally modified files, no executing archive scripts/hooks.

**Concrete acceptance tests:** Cases for `../` traversal, absolute paths, symlink/hardlink escapes, duplicate normalized names, zip bomb/oversize, nested archives, and failed update mid-swap; staged backup restores favorites and files; local modifications are detected and stop swap with explanation; offline behavior documented; git checkout rejects unsafe state/symlinks; no network in unit tests.

**Rollback:** Restore staged backup and leave existing enabled addons unchanged.

---

## TS-12 | Accessible launch UI

**Stage:** 3 · **Priority:** P1 · **Owner role:** macos-ui · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-09, TS-10, TS-11.

**Affected symbols/files:** `Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift` (`MainDashboardViewModel`, `isGameOperationInProgress`), `Sources/WoWSiliconSwift/Views/MainDashboardView.swift`, `Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift` (`GameLaunchCoordinator`), `Sources/WoWSiliconSwift/Views/Modifiers/PlayButtonStyle.swift`, `Sources/WoWSiliconSwift/AppSupport/WindowConfigurator.swift`.

**User outcome:** An accessible adaptive launch experience shows clear client path and status on Play, surfaces preflight failures, and keeps primary actions usable at compact sizes and with assistive technology.

**Excluded work:** No unrelated redesign, no new graphics backend behavior, no claiming ready while checks are pending, no coincident feature work from Stages 4–5.

**Concrete acceptance tests:** Narrow 650x600 window layout; large accessibility text; keyboard focus/activation; VoiceOver labels/states; truncated action-button regression; all states (Play, Starting, Running, Stopping, Failed, idle) return to idle; stale scan results ignored by session ID; outstanding scans canceled on client change; view updates stay on main actor.

**Rollback:** Revert view/UI slice only; keep underlying services and contracts.

---

## TS-13 | Native controls

**Stage:** 4 · **Priority:** P2 · **Owner role:** graphics · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-12.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/ConfigService.swift` (`ConfigService`, `updateMtld3dSetting`, `applyMtld3dSettings`, `applyGraphicsSettings`, `readGraphicsSettings`), `Sources/WoWSiliconSwift/Services/DXVKConfigService.swift` (`DXVKConfigService`, `setCursorSizeMultiplier`, `cursorSizeMultiplier`), `Sources/WoWSiliconSwift/Services/RetinaModeService.swift` (`RetinaModeService`), `Sources/WoWSiliconSwift/Views/GraphicsSectionView.swift`; donor `DisplayMatch`, `GameLauncher`.

**User outcome:** Validated native graphics controls with one writer per backend, per-client/renderer scoping, preserved user settings, and clean restoration.

**Excluded work:** No unsupported combination exposed; no undocumented flags; no combining GPU and game caps without measurement; no ComfyAtmosphere/INTZ/advanced MSAA; no config writes merely to display status.

**Concrete acceptance tests:** Synthetic configs with comments, duplicate keys, CRLF, and non-UTF-8 content preserved across repeated saves; backend switch writes only its backend and restores cleanly; exact original bytes restored after rollback; cursor multiplier checked in both `dxvk.conf` and `mtld3d.conf`; `readGraphicsSettings` has zero writes; unsupported combinations disabled with explanation; repeated saves idempotent.

**Rollback:** Reset profile override and restore original config backup; return to stock renderer defaults.

---

## TS-14 | Power and input

**Stage:** 4 · **Priority:** P2 · **Owner role:** performance · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-13.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Stores/UserPrefsStore.swift` (`UserPrefsStore`), `Sources/WoWSiliconSwift/Services/OptionAsAltService.swift` (`OptionAsAltService`, `setOptionAsAlt`, `isOptionAsAltEnabled`), `Sources/WoWSiliconSwift/Services/RetinaModeService.swift` (`RetinaModeService`), `Sources/WoWSiliconSwift/Models/UserPrefs.swift`, `Sources/WoWSiliconSwift/Views/OptionsView.swift`.

**User outcome:** Opt-in power and input recommendations based on measured Apple Silicon M4 Air behavior, with safer preference and registry updates.

**Excluded work:** No default-on power policy, no silent Option-as-Alt changes, no rewriting `user.reg` while `wineserver` is live without a guard, no exposing `hardwareCursor`/`gxCursor` before in-game validation, no unmeasured battery claims.

**Concrete acceptance tests:** `OptionAsAltService`/`RetinaModeService` detect live `wineserver` and refuse/queue with visible explanation; synthetic `user.reg` preserves unrelated lines/CRLF; preference round-trip and rollback restore previous values; battery drain/frame-time comparison against TS-07 uses matched conditions; recommendations are opt-in and explain unsupported hardware; `hardwareCursor` vs `gxCursor` validated before UI exposure.

**Rollback:** Restore previous preferences and registry backup; disable recommendation controls.

---

## TS-15 | Atmosphere and MSAA

**Stage:** 5 · **Priority:** P3 · **Owner role:** graphics · **Reviewer role:** qa-security · **Status:** Planned — not implemented in Stage 0; deferred to Stage 5 (Stage 0 documentation only).

Requires TS-14.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/ConfigService.swift` (`ConfigService`), `Sources/WoWSiliconSwift/Services/ModService.swift` (`ModService`), `docs/migration/PERFORMANCE.md`, `docs/migration/GRAPHICS.md`; external optional `ComfyAtmosphere v0.21.0-test.8` (`comfyatmos.dll`) and external INTZ `mtld3d` candidate `7992d01317b3c5c1edb1e61132b049fe0d20234f` (v0.13.0); `VanillaHelpers.dll` remains disabled by default.

**User outcome:** Optional separate experimental renderer qualification without destabilizing platform features; stock renderer and MSAA 1x remain the default with exact rollback.

**Excluded work:** No ComfyAtmosphere/MSAA in baseline; no private repository fetch; no game or mod binary edits; no assuming INTZ patch exists in either launcher; no enabling `VanillaHelpers.dll`; no unverified hardware/performance claims.

**Concrete acceptance tests:** Only after Stage 4 exit gate and owner approval: offline config/backup/restore tests; Metal Validation on qualifying macOS hardware; matrix for INTZ and D24S8, 1x copies, 2x/4x sample-zero resolves, both discard hints, stencil and live color/depth preservation, body-mask and water color resolves; authentic `depth:` and `water:` log excerpts on M4; rollback restores stock renderer and MSAA 1x; ComfyAtmosphere off by default.

**Rollback:** Return to stock renderer and MSAA 1x; restore config backups and disable/remove the experimental mod path.

---

## TS-16 | MPQ and patch review

**Stage:** 3 · **Priority:** P1 · **Owner role:** qa-security · **Reviewer role:** lead · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-08.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/PatchService.swift` (`PatchService`, `CandidateBundles`), `Sources/WoWSiliconSwift/Services/VanillaTweaksService.swift` (`VanillaTweaksService`); donor `MPQ` (`MPQArchive`, `MPQError`, `GameFonts`) and `PatchManager` (`PatchRecord`, `ManagedPatch`, `PatchBackup`).

**User outcome:** Read-only MPQ and patch format inspection/review with dry-run diffs; unknown build never triggers a patch; no automatic binary edits.

**Excluded work:** No automatic binary patch application, no MPQ repacking/writes, no bundled proprietary client binaries, no enabling custom patch controls by default, no extraction escaping staging.

**Concrete acceptance tests:** Synthetic MPQ fixture and unknown build fingerprint: inspection only, zero writes, patch never triggered; malformed/truncated archive rejected safely; traversal/extraction limits enforced; patch dry-run diff shown read-only; unknown build leaves client untouched; custom patch controls remain disabled.

**Rollback:** Keep custom patch controls disabled; discard inspection cache only.

---

## TS-17 | Developer CLI

**Stage:** 3 · **Priority:** P1 · **Owner role:** lead · **Reviewer role:** qa-security · **Status:** Planned — not implemented (Stage 0 documentation only).

Requires TS-05.

**Affected symbols/files:** `Sources/WoWSiliconSwift/Services/ProcessRunner.swift` (`ProcessRunner`, `ProcessRunResult`), donor `ToolRunner` (`ToolRunner`, `ToolResult`) kept in `Migration/LegacyParity`/archive; `docs/migration/TESTING.md`.

**User outcome:** The app launches and tests without a CLI dependency; the donor CLI stays archived until an approved user workflow requires it.

**Excluded work:** No shipping CLI target/binary, no coupling app launch or tests to CLI, no importing donor CLI/UI into the app, no live flags/network in tests.

**Concrete acceptance tests:** `swift build`/`swift test` on macOS require no CLI target/path; app launch succeeds with CLI absent; `Migration/LegacyParity` remains excluded from `Project.swift` and the `.app` bundle; parity tests run offline only through the separate package path when approved; launch path spawns no CLI process.

**Rollback:** Remove proposed CLI integration; keep archived donor untouched.
