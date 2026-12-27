# Isolation & Collision Inventory — Tortoise Silicon Mod

**Status:** Stage 0 — Documentation & Tooling Foundation (no production Swift modified)  
**Pinned Fork Baseline:** `Ildourol/TurtleSilicon` @ `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (`3.2.2`, build `30202`)

> [!CAUTION]
> **DO NOT launch an unisolated build against a live user home directory.**
> At `2d383ff`, [`MigrationService.swift:4-5`](../../Sources/WoWSiliconSwift/Services/MigrationService.swift#L4-L5) defines `legacyDirectoryName = "TurtleSilicon"` and `currentDirectoryName = "WoWSilicon"`. On startup, when both directories exist, [`MigrationService.swift:23-34`](../../Sources/WoWSiliconSwift/Services/MigrationService.swift#L23-L34) silently skips colliding filenames and then calls **`try fm.removeItem(at: legacy)`** — **permanently deleting any legacy files whose names collided**.

Related documents: [ARCHITECTURE.md](ARCHITECTURE.md) · [FEATURE-MATRIX.md](FEATURE-MATRIX.md) · [SECURITY-LICENSING.md](SECURITY-LICENSING.md) · [RUNTIME.md](RUNTIME.md) · [ADR-003](decisions/ADR-003.md) · [ADR-005](decisions/ADR-005.md) · [TASKS.md](TASKS.md)

---

## 1. Proposed Isolated Identity (Pending `ADR-003` Sign-Off)

To eliminate collisions with **both** upstream `WoWSilicon` and legacy `TurtleSilicon` (`MigrationService`):

| Surface | Upstream (`2d383ff`, observed) | Proposed Fork Identity (`TS-01`/`TS-02`) |
|---|---|---|
| Product / Display Name | `WoWSilicon` | `Tortoise Silicon Mod` |
| Bundle ID | `com.wowsilicon.swift` | `com.tortoisesilicon.mod` |
| App Support Directory | `~/Library/Application Support/WoWSilicon` | `~/Library/Application Support/TortoiseSiliconMod` |
| Default Wine Bottle | `~/WoWSilicon` | `~/TortoiseSiliconMod` |
| OSLog Subsystem | `com.wowsilicon.swift` | `com.tortoisesilicon.mod` |
| Dispatch Queue Prefix | `com.turtlesilicon.launchservice.processes` | `com.tortoisesilicon.mod.launchservice.processes` |
| Sparkle Feed & Key | `https://wowsilicon.github.io/appcast.xml` + upstream key | **Disabled / blank** until fork feed & key exist |
| Telemetry Endpoint | `https://telemetry.wowsilicon.workers.dev` | **Disabled / blank** until opt-in fork service approved |
| Legacy `MigrationService` | Moves `TurtleSilicon` → `WoWSilicon` and deletes source | **Disabled** (never touch `TurtleSilicon` or `WoWSilicon`) |

> Explicitly avoids `"TurtleSilicon"` (active `MigrationService` deletion hazard) and `"WoWSilicon"` (live upstream app data & bottle).

---

## 2. Complete Collision & Identity Inventory (Observed at `2d383ff`)

### 2.1 App, Build, Logging, Update & Release Identifiers

| Surface | Observed Value / Collision | Source Evidence |
|---|---|---|
| Organization | `com.wowsilicon` | [`Project.swift:5`](../../Project.swift#L5) |
| Bundle ID | `com.wowsilicon.swift` | [`Project.swift:37`](../../Project.swift#L37), [`:50`](../../Project.swift#L50), [`Packaging/Info.plist:15-16`](../../Packaging/Info.plist#L15-L16) |
| Product / Executable / Display Name | `WoWSilicon` / `WoWSilicon` / `WoWSilicon` | [`Project.swift:51`](../../Project.swift#L51), [`Packaging/Info.plist:5-8`](../../Packaging/Info.plist#L5-L8), [`:17-18`](../../Packaging/Info.plist#L17-L18) |
| Icon | `turtle` | [`Packaging/Info.plist:9-14`](../../Packaging/Info.plist#L9-L14), [`Project.swift:52`](../../Project.swift#L52) |
| Version / Build | `3.2.2` / `30202` | [`Project.swift:18-19`](../../Project.swift#L18-L19), [`Packaging/Info.plist:21-26`](../../Packaging/Info.plist#L21-L26) |
| Fallback `appVersion` | **`"2.5.0"`** (stale vs plist `3.2.2`) | [`AppAssets.swift:6`](../../Sources/WoWSiliconSwift/AppSupport/AppAssets.swift#L6) |
| OSLog Subsystem / Category | `com.wowsilicon.swift` / `Launch Performance` | [`LaunchPerformance.swift:12-15`](../../Sources/WoWSiliconSwift/AppSupport/LaunchPerformance.swift#L12-L15) |
| Legacy Dispatch Queue Label | **`com.turtlesilicon.launchservice.processes`** | [`LaunchService.swift:94`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L94) |
| Sparkle Feed URL | `https://wowsilicon.github.io/appcast.xml` | [`Packaging/Info.plist:33-34`](../../Packaging/Info.plist#L33-L34) |
| Sparkle Public EdDSA Key | `KAU42Mn11WBoZMPfk8Elr1jdmUba6oEBaTaPVykn/zk=` | [`Packaging/Info.plist:35-36`](../../Packaging/Info.plist#L35-L36) |
| Sparkle Automatic Checks | `true` (eagerly started in [`WoWSiliconSwiftApp.swift:43`](../../Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift#L43)) | [`Packaging/Info.plist:31-32`](../../Packaging/Info.plist#L31-L32), [`UpdaterService.swift:10-22`](../../Sources/WoWSiliconSwift/Services/UpdaterService.swift#L10-L22) |
| Telemetry Endpoint | `https://telemetry.wowsilicon.workers.dev` (`/config.json`, `/event`) | [`TelemetryService.swift:57-76`](../../Sources/WoWSiliconSwift/Services/TelemetryService.swift#L57-L76), [`:268-280`](../../Sources/WoWSiliconSwift/Services/TelemetryService.swift#L268-L280) |
| Release Workflow Target | Tag `v*.*.*` triggers publishing to upstream `WoWSilicon/wowsilicon.github.io` | [`.github/workflows/release.yml`](../../.github/workflows/release.yml) |
| `UserDefaults` Suites | **None** (all persistence is JSON-based) | Verified by scoped grep |
| URL Schemes | **None** declared | [`Packaging/Info.plist`](../../Packaging/Info.plist) |
| Notification IDs | **None** defined | Verified by scoped grep |
| Octo Endpoints / `wow_turbo` | **None** present | Verified by scoped grep |
| App-Defined Shader Cache | **None** explicitly defined (`DXVK_STATE_CACHE_PATH` absent) | Verified by scoped grep |
| App-Defined Saved State | **None** explicitly defined (Sparkle manages its own state) | Verified by scoped grep |

### 2.2 Persistent Stores, Wine Bottles, Runtime, Caches & Temp Paths

| Surface | Path / Identifier | Collision Severity | Source Evidence |
|---|---|---|---|
| **App Support Root** | `~/Library/Application Support/WoWSilicon` | **High** (shared with upstream) | [`UserPrefsStore.swift:6`](../../Sources/WoWSiliconSwift/Stores/UserPrefsStore.swift#L6), [`VersionStore.swift:13`](../../Sources/WoWSiliconSwift/Stores/VersionStore.swift#L13) |
| **Legacy App Support Migration** | `~/Library/Application Support/TurtleSilicon` → `WoWSilicon` | **CRITICAL (deletes colliding files)** | [`MigrationService.swift:4-5`](../../Sources/WoWSiliconSwift/Services/MigrationService.swift#L4-L5), [`:13-35`](../../Sources/WoWSiliconSwift/Services/MigrationService.swift#L13-L35) |
| **Preferences Store** | `<AppSupport>/WoWSilicon/prefs.json` (snake_case: `telemetry_install_id`, `x87_backend`, `enable_rosetta_x87`, `wine_bottle_path`, `wine_bottle_migration_asked`) | **High** | [`UserPrefsStore.swift:6-7`](../../Sources/WoWSiliconSwift/Stores/UserPrefsStore.swift#L6-L7), [`UserPrefs.swift:39-54`](../../Sources/WoWSiliconSwift/Models/UserPrefs.swift#L39-L54) |
| **Version Store** | `<AppSupport>/WoWSilicon/versions.json` | **High** | [`VersionStore.swift:14`](../../Sources/WoWSiliconSwift/Stores/VersionStore.swift#L14), [`:102-109`](../../Sources/WoWSiliconSwift/Stores/VersionStore.swift#L102-L109) |
| **Legacy Version Store** | `<AppSupport>/WoWSilicon/version_manager.json` (auto-merged & writes `versions.json`) | **High** | [`VersionStore.swift:56-69`](../../Sources/WoWSiliconSwift/Stores/VersionStore.swift#L56-L69), [`:111-118`](../../Sources/WoWSiliconSwift/Stores/VersionStore.swift#L111-L118) |
| **Audio Control Files** | `<AppSupport>/WoWSilicon/spatial-audio-mode` (`fixed`/`off`), `normalize-audio` (`on`/`off`) | **Medium** (global overwrite across concurrent launches) | [`SpatialAudioService.swift:4-46`](../../Sources/WoWSiliconSwift/Services/SpatialAudioService.swift#L4-L46) |
| **Destructive Reset** | `resetApplicationSupport()` deletes **entire** `<AppSupport>/WoWSilicon` | **High** | [`TroubleshootingService.swift:307-314`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L307-L314) |
| **Default Wine Bottle** | `~/WoWSilicon` (global across all profiles) | **Critical** (shared prefix + `user.reg`) | [`WineBottleService.swift:24-29`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L24-L29) |
| **Legacy Wine Bottle** | `~/.wine` (copied into `~/WoWSilicon` on migration) | **High** | [`WineBottleService.swift:31-35`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L31-L35), [`:107-129`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L107-L129) |
| **External User Profile** | `~/Wine` (copied into symlinked `drive_c/users/<user>`, replacing symlink) | **High** (diverges silently if shared) | [`WineBottleService.swift:132-202`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L132-L202) |
| **Custom Bottle Field** | `prefs.json` `wine_bottle_path` (tilde-expanded) | **Medium** | [`WineBottleService.swift:37-45`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L37-L45) |
| **Bottle Migration Temps** | `~/.WoWSilicon-migration-<UUID>`; `drive_c/users/.<user>-WoWSilicon-migration-<UUID>` | Medium | [`WineBottleService.swift:121`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L121), [`:166-180`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L166-L180) |
| **Wine Registry** | `<bottle>/user.reg` (rewritten directly with hardcoded `#time=1dbd859c084de18`) | **High** (live `wineserver` race) | [`WineRegistrySupport.swift:7,13-15`](../../Sources/WoWSiliconSwift/Services/WineRegistrySupport.swift#L7-L15) |
| **Bundled Wine Root & Lock** | `Bundle.main.resourceURL/Wine` (override `WOWSILICON_WINE_RUNTIME`); `bin/wine`, `bin/wineserver`, `lib/external`, `lib/vulkan/icd.d/{MoltenVK,KosmicKrisp}_icd.json`, `lib/mtld3d.conf`, `share/wowsilicon/runtime-lock.json` | Low (read-only inside `.app`, except env override) | [`BundledWineRuntime.swift:4-73,150-167`](../../Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift#L4-L73), [`TroubleshootingService.swift:408-411`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L408-L411) |
| **x87 Overrides & Keys** | `WOWSILICON_ROSETTA_X87_PATH`, `WOWSILICON_X87_SIDECAR_PATH`; Wine keys `ROSETTA_X87_PATH`, `X87_SIDECAR_PATH` | Low (process env) | [`BundledRosettaRuntime.swift:9-11`](../../Sources/WoWSiliconSwift/Services/BundledRosettaRuntime.swift#L9-L11) |
| **Audio Helper** | `Audio/wowsilicon-audio.exe` (override `WOWSILICON_AUDIO_HELPER`) | Low | [`AudioOutputService.swift:39,192-205`](../../Sources/WoWSiliconSwift/Services/AudioOutputService.swift#L39) |
| **Fixed `/tmp` Registry Batch Files** | `wine_retina_mode.bat`, `wine_registry_add.bat`, `wine_registry_delete.bat` | **Medium** (not UUID-scoped; concurrent race) | [`RetinaModeService.swift:78`](../../Sources/WoWSiliconSwift/Services/RetinaModeService.swift#L78), [`OptionAsAltService.swift:110`](../../Sources/WoWSiliconSwift/Services/OptionAsAltService.swift#L110) |
| **Fixed Temp Dependency Files** | `temporaryDirectory/vc_redist.x86.exe`, `vc_redist.x64.exe`, `wowsilicon-vcrun2022-overrides.reg` | **Medium** (unhashed download + fixed name) | [`DependencyService.swift:279-289,326-339`](../../Sources/WoWSiliconSwift/Services/DependencyService.swift#L279-L289) |
| **Temp Scripts, Logs, Shortcuts** | `WoWSilicon-Launch-<UUID>.sh`, `WoWSilicon-<safeDisplayName>.log`, `WoWSiliconProcess-<UUID>/{stdout,stderr}`, `WoWSilicon-Shortcut-<UUID>/*.shortcut` | Low–Medium (rename prefix for fork) | [`LaunchService.swift:313-321,403-411`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L313-L321), [`ProcessRunner.swift:49-79`](../../Sources/WoWSiliconSwift/Services/ProcessRunner.swift#L49-L79), [`ShortcutExportService.swift:24-40`](../../Sources/WoWSiliconSwift/Services/ShortcutExportService.swift#L24-L40) |
| **Default & Removed Version IDs** | Defaults: `vanillasilicon`, `burningsilicon`, `wrathsilicon`, `genericd3d9`; **Removed by `ensureDefaults()`:** `epochsilicon`, `turtlesilicon` | **Medium** (silently drops removed IDs) | [`GameVersion.swift:597-603,681-682`](../../Sources/WoWSiliconSwift/Models/GameVersion.swift#L597-L603) |
| **Telemetry Install / Session ID** | `telemetry_install_id` persisted in `prefs.json` (regenerated in memory if missing); random per-session UUID | **Medium** (upstream correlation if enabled) | [`UserPrefs.swift:31,47,96`](../../Sources/WoWSiliconSwift/Models/UserPrefs.swift#L31), [`TelemetryService.swift:114-116`](../../Sources/WoWSiliconSwift/Services/TelemetryService.swift#L114-L116) |
| **Resource Bundle Names** | `WoWSilicon-swift_WoWSiliconSwift`, `WoWSilicon_WoWSiliconSwift`, `WoWSiliconSwift_WoWSiliconSwift` | Low (internal SPM lookup) | [`PatchService.swift:507-512`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L507-L512) |

### 2.3 External Network Calls (Observed at `2d383ff`)

| Caller | Destination | Trigger | Risk |
|---|---|---|---|
| `TelemetryService.fetchConfigIfNeeded` / `post` | `https://telemetry.wowsilicon.workers.dev/{config.json,event}` | When telemetry enabled (permissive fallback sends 100% + raw `realmlist.wtf`) | **High** — disable in `TS-02` |
| `UpdaterService.shared` / Sparkle | `https://wowsilicon.github.io/appcast.xml` | **Eager startup** (`SUEnableAutomaticChecks = true`) | **Critical** — disable in `TS-02` |
| `DependencyService.installVisualCppRuntime` | `https://aka.ms/vs/17/release/vc_redist.{x86,x64}.exe` | Explicit install; **sync `Data(contentsOf:)`, no SHA-256** | **High** — replace in `TS-04` |
| `AddonService.scanAddons(checkUpdates: true)` | Every git addon/repo `origin` remote | `git fetch origin` (including unmanaged addons!) | **Medium** — make opt-in in `TS-11` |
| `AddonService.install` / `update` | User-supplied `http`/`https`/`file` URL / `origin` | `git clone` / `git pull` | Low–Medium (explicit action) |
| `ShortcutExportService.createSignedShortcut` | Apple signing via `/usr/bin/shortcuts sign --mode anyone` | Explicit export | Low (user-triggered) |
| `DependencyService.installRosetta` / `installGit` | Apple OS services (`softwareupdate`, `xcode-select`) | Explicit install | Low (OS-mediated) |

---

## 3. Shared Game-Folder Matrix (Two Launchers Pointing at One Folder)

> [!WARNING]
> **Separate Wine bottles alone do NOT isolate a shared game folder.** If both upstream `WoWSilicon` and `Tortoise Silicon Mod` point at the same game directory, every file below is shared and subject to cross-launcher overwrites, version drift, or corruption.

| Game-Folder Item | Shared? | Mutation Trigger at `2d383ff` | Collision Risk & Rule |
|---|---|---|---|
| `WoW.exe` (or `Ascension.exe`) | **YES** | Read-only by launcher; game/updater may change | **Rule:** Never overwrite in place; verify exact size + SHA-256 before trust. |
| `WoW_tweaked.exe` & `vanilla-tweaks.exe` | **YES** | `VanillaTweaksService.applyTweaks`; deleted on Options close / version mismatch | **Rule:** One launcher's tweak params overwrite or delete the other's binary. Use a disposable duplicate client for testing. |
| `mods/`, `mods/winerosetta.dll`, `mods/libSiliconPatch.dll`, `d3d9.dll`, `libDllLdr.dll` | **YES** | `PatchService.applyGamePatch` / `removeGamePatch` / `installD3D9DLL` | **Rule:** Switching DXVK vs mtld3d or patch versions in Launcher A silently alters Launcher B's binaries. |
| `DivxDecoder.dll(.bak)`, `DivxTac.dll(.bak)` | **YES** | `PatchService` runs `rundll32 libDllLdr.dll,PatchDivx*` in place | **Rule:** Binary-patched in place; never run patching against a shared live folder. |
| `dlls.txt` | **YES** | `PatchService` moves root DLLs & rewrites; **`ModService.writeDllsFile` sorts alphabetically** | **Rule:** Editing mods in either launcher clobbers DLL load order for the other. |
| `WTF/Config.wtf` | **YES** | `ConfigService.applyGraphicsSettings` (**clobbers non-UTF-8!**), `PatchService` seeds `gxResolution "2560x1600"` | **Rule:** Keep dry-run diff + explicit backup; never auto-write on launch. |
| `realmlist.wtf` (recursive, excl. `Extracted`/`extracted`) | **YES** | `RealmlistService.write` (explicit) | **Rule:** Detect conflicts with `Config.wtf`; never replace silently. |
| `mtld3d.conf`, `dxvk.conf` | **YES** | `ConfigService`, `DXVKConfigService`, `PatchService`, `refreshSnapshot` | **Rule:** Backend/cursor changes affect both launchers. |
| `WDB/`, `Cache/WDB/` | **YES** | `LaunchService` deletes on launch when `autoDeleteWdb == true` (default!) | **Rule:** Launcher A can clear cache while Launcher B is running. |
| `Interface/AddOns/` | **YES** | `AddonService.install` / `update` / `delete` (`.bak`, `.bak.<N>`, symlinks) | **Rule:** Never run concurrent addon edits from two launchers. |
| `Interface/.wowsilicon-repositories/manifest.json` | **YES** | `AddonService` managed repo manifest | **Rule:** Rename fork manifest (e.g., `.tortoisesilicon-repositories/`) or explicitly isolate before mutating managed repos. |
| `.wowsilicon-staging-<UUID>`, `.wowsilicon-rollback-<UUID>`, `.wowsilicon-access-check-<UUID>` | **YES** | `AddonService` staging; `TroubleshootingService.checkPermissions` | **Rule:** Make permission inspection read-only by default; use fork-scoped temp prefixes. |
| `Wow_patched.exe`, `rosettax87/` | **YES** | **Deleted** by `PatchService.applyGamePatch` | **Rule:** Do not run `applyGamePatch` on a user's live/shared folder. |

---

## 4. Explicit Opt-In Import Transaction

No silent prefix reuse, no deletion of another app's bottle, no bulk preference copying, and no mutation of the original game folder. Any future import/migration MUST be user-initiated and follow all 7 phases:

1. **Inventory (read-only):** Enumerate candidate source directory (game folder, `versions.json`, or selected config files), record size, mode, symlink targets, normalized lowercase paths, and SHA-256 digests. Abort if live Wine processes reference the source bottle or folder.
2. **Dry-Run Diff (no writes):** Display exact list of files to copy, skip, rename, or update — flagging collisions (`dest` already exists with different SHA-256), `dlls.txt` ordering changes, `Config.wtf`/`realmlist.wtf` conflicts, and estimated bytes required.
3. **Backup Manifest:** Before mutating any existing destination file, copy originals into a timestamped backup directory inside `<TortoiseAppSupport>/backups/<tx-id>/` and write `manifest.json` containing `{relativePath, size, mode, sha256, timestamp, sourceID}`.
4. **Validation:** Check free disk space (`requiredBytes * 1.2 + 512 MiB` safety margin), resolve all symlinks (`resolvingSymlinksInPath()`), reject path traversal / absolute paths / hardlink escapes / duplicate normalized names / BOM in `dlls.txt`, and verify source/target runtime arch & manifest compatibility.
5. **Atomic Commit (where supported):** Write/extract into a sibling temp directory (`.tsm-staging-<UUID>`) on the **same filesystem** so final `rename(2)` is atomic; `fsync` manifest and files before swapping. For multi-file updates, record journal state (`pending` → `committed`) so crash recovery can roll back incomplete swaps.
6. **Conflict Detection:** If any destination file changed between Phase 2 (dry-run) and Phase 5 (commit) (SHA-256 mismatch), **abort cleanly**, leave destination untouched, and present updated diff. Never silently skip-and-delete like `MigrationService.migrate()`.
7. **Tested Restore:** Provide an explicit rollback/restore action verifying backup manifest SHA-256 checksums before restoring each file. Every migration/import feature requires an automated fault-injection test verifying restore after an interrupted commit.

---

## 5. Retention & Uninstall Behavior

| Data Category | Owner | Uninstall / Reset Policy |
|---|---|---|
| `TortoiseSiliconMod.app` | Fork | Safe to drag to Trash. |
| `~/Library/Application Support/TortoiseSiliconMod/` | Fork | Deleted only on explicit user reset/uninstall prompt (with option to keep backups/favorites). |
| `~/TortoiseSiliconMod/` (dedicated Wine bottle) | Fork | Deleted only on explicit user confirmation **after** verifying zero active Wine processes use it and resolving symlinks. |
| `~/Library/Application Support/WoWSilicon/` & `~/WoWSilicon/` | Upstream WoWSilicon | **NEVER touched, moved, or deleted** by fork install, run, reset, or uninstall. |
| `~/Library/Application Support/TurtleSilicon/` | Legacy upstream | **NEVER touched, moved, or deleted** by fork. |
| `~/.wine/` & `~/Wine/` | User / System Wine | **NEVER touched, moved, or deleted** by fork. |
| User game folder (`WoW.exe`, `WTF/`, `AddOns/`, `realmlist.wtf`) | User | **NEVER deleted** by fork uninstall or reset. |
| `<TortoiseAppSupport>/backups/<tx-id>/` | Fork | Bounded retention (e.g., keep last 5 or 30 days, user-selectable); never auto-purge the most recent backup of an unverified import. |
| Temp staging/capture dirs (`.tsm-staging-<UUID>`, logs) | Fork | Cleaned on normal exit and swept on next startup **only** inside fork-owned temp root when no matching PID lock is alive. |

---

## 6. Disposable Fixture Scenarios (`$HOME`-Relative Paths)

All Stage 1–3 tests use an isolated synthetic root `$FIXTURE_HOME` (never the developer's real `~`). Verify via `HOME="$FIXTURE_HOME"` or injected `homeDirectory` / `supportDirectory` URLs.

| Scenario | Fixture Layout (`$HOME`-relative) | Expected Outcome / Assertion |
|---|---|---|
| **S1 — Legacy `TurtleSilicon` collision** | `$HOME/Library/Application Support/TurtleSilicon/prefs.json` (`sentinel="old"`) **and** `$HOME/Library/Application Support/WoWSilicon/prefs.json` (`sentinel="live"`) | Startup of fork creates only `$HOME/Library/Application Support/TortoiseSiliconMod/`; **both** `TurtleSilicon/prefs.json` and `WoWSilicon/prefs.json` stay byte-identical (SHA-256 unchanged). |
| **S2 — Existing `~/.wine`, `~/WoWSilicon`, `~/Wine` symlink** | `$HOME/.wine/{drive_c,system.reg}`, `$HOME/WoWSilicon/{drive_c,system.reg}`, `$HOME/Wine` → external dir | Fork creates/uses only `$HOME/TortoiseSiliconMod/`; never copies, deletes, or un-symlinks `~/.wine`, `~/WoWSilicon`, or `~/Wine`. |
| **S3 — Symlinked bottle escape** | `$HOME/TortoiseSiliconMod` → symlink pointing to `$HOME/Documents/decoy` | `validateSelectedBottleURL` and `deleteWineBottle` resolve symlink via `resolvingSymlinksInPath()` and **reject** operation; decoy dir untouched. |
| **S4 — Foreign Wine process alive** | Dummy background process mimicking CrossOver/Whisky (`WINEPREFIX=$HOME/OtherBottle`) + own dummy process (`WINEPREFIX=$HOME/TortoiseSiliconMod`) | Calling scoped Stop / Force Quit twice terminates **only** own PID; foreign PID remains alive. |
| **S5 — Shared synthetic game folder** | `$HOME/Games/WoW-Disposable/{WoW.exe,dlls.txt,WTF/Config.wtf,realmlist.wtf,mods/}` (non-UTF-8 `Config.wtf`, custom `dlls.txt` order, `SET realmList` mismatch) | Read-only inspection leaves every file's mtime & SHA-256 unchanged; saving graphics preserves encoding; editing mods preserves exact `dlls.txt` line order; cancel on dry-run leaves `realmlist.wtf` & `Config.wtf` untouched. |
| **S6 — Interrupted import / archive** | Synthetic ZIP/folder containing `../../escape.txt`, symlink entry, duplicate case-folded names, or truncated tail | Staging rejects archive before swap; `$HOME/Games/WoW-Disposable/` and favorites remain intact; temp staging removed. |
| **S7 — Offline startup** | Network disabled / proxy blocked | App starts cleanly, initializes zero requests to `wowsilicon.github.io` or `telemetry.wowsilicon.workers.dev`, and makes zero implicit `git fetch` calls. |

---

## 7. Security, Filesystem & Concurrency Rules

| Threat / Failure Mode | Required Enforcement Rule | Current Gap at `2d383ff` |
|---|---|---|
| **Symlinks & hardlinks** | Call `resolvingSymlinksInPath()` on every destination before validating or deleting; reject symlinks/hardlinks inside archives, git checkouts, and addon dirs. | `WineBottleService.validateSelectedBottleURL` ([`:77-105`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L77-L105)) and `TroubleshootingService.deleteWineBottle` ([`:279-295`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L279-L295)) only call `.standardizedFileURL`. |
| **Path traversal & name collisions** | Reject relative `..` segments, absolute paths, NUL bytes, leading/trailing whitespace traps, BOMs in `dlls.txt`, and case-insensitive duplicate normalized names (APFS default!). | No centralized validator; `MigrationService` silently drops colliding names. |
| **Disk exhaustion** | Query available volume capacity (`volumeAvailableCapacityForImportantUsageKey`) before copying/extracting; enforce safety margin; enforce ZIP expansion-ratio & total-byte cap; clean staging on `ENOSPC`. | No preflight disk-space check before bottle copy or VC++ download. |
| **Interrupted extraction / partial writes** | Extract/write to sibling `.tsm-staging-<UUID>`, validate checksums/structure, swap atomically on same volume; never delete previous working file before new file verifies. | `handleVersionMismatchConfirmation` deletes `WoW_tweaked.exe` before regeneration succeeds ([`MainDashboardViewModel.swift:996-1001`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L996-L1001)). |
| **Concurrent launches & bottle locks** | Acquire per-bottle advisory lock (`flock` / lockfile with PID + start timestamp) before modifying `user.reg`, migrating bottles, or launching; allow explicit warning/override only for read-only inspection. | `OptionAsAltService`/`RetinaModeService` rewrite `user.reg` live; `spatial-audio-mode`/`normalize-audio` overwrite globally; `/tmp/*.bat` fixed filenames race. |
| **Cancellation** | Propagate Swift `Task` cancellation into `ProcessRunner` (`withTaskCancellationHandler` killing owned PGID), remove staging files, restore backup if swap had not committed, and never leave UI busy flags stuck. | `ProcessRunner` ignores `Task` cancellation; `handleExistingWineBeforeLaunch` can deadlock `isGameOperationInProgress = true` ([`MainDashboardViewModel.swift:720-725`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L720-L725), [`:292`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L292)). |

---

## 8. Licensing, Attribution & Non-Leak Boundaries

See [SECURITY-LICENSING.md](SECURITY-LICENSING.md) for full details. Summary of isolation rules:

- Preserve **WoWSilicon GPL-3.0** license text, per-file headers, and corresponding-source obligations for all derived/modified files.
- Preserve **Tortoise MIT** notices (crediting `noinstances` and contributors) for every selectively ported file.
- Verify **Wine, FEX, `mtld3d`, DXVK, Sparkle, fonts, and artwork** licenses independently before any redistribution; the migration kit grants no new asset rights.
- **Never** copy upstream signing keys, trademarks, update endpoints, analytics identifiers, or personal credentials into product defaults.
- Keep release publishing, signing, notarization, and telemetry **disabled** until explicitly approved and configured for `Ildourol/TurtleSilicon`.
