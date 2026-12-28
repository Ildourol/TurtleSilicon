# Runtime Lifecycle

**Covers:** downloads, installation, import, migration, engine switching, updates, rollback, repair, uninstall, and offline install.
**Evidence status:** Transaction details are **observed in source** (`StandardRuntime.swift`, `RosettaInstaller.swift`, `RuntimeDownloader.swift`, `RuntimeArchiveExtractor.swift`, `RuntimeImportService.swift`, `RuntimeRegistry.swift`, `UniversalRuntimeManager.swift`, `RuntimeSession.swift`, `RuntimeModels.swift`) tracked on `feat/0.2.0-dll-manager`; **offline-checked on Windows** statically only. End-to-end behavior is **pending macOS CI compilation/tests** and **pending M4 hardware/in-game verification**.

## 1. Lifecycle state model

`RuntimeLifecycleState` in [`RuntimeModels.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeModels.swift):

`not_installed` · `available` · `checking_compatibility` · `downloading` · `download_paused` · `download_cancelled` · `downloaded` · `verifying_archive` · `extracting` · `verifying_components` · `installing` · `installed` · `initializing` · `ready` · `active` · `update_available` · `repair_required` · `incompatible` · `installation_failed` · `removing` · `removed`

Rules:

- Transitional states (`checking_compatibility`, `downloading`, `verifying_archive`, `extracting`, `verifying_components`, `installing`, `initializing`, `removing`) are not usable.
- Only `installed`, `ready`, `active`, and `update_available` are usable (`isUsable`), and a `RuntimeRecord` is usable only when it also has an `installPath`.
- `canTransition(to:)` forbids jumping directly from `not_installed`/`available`/`downloading`/etc. to `active`; an unverified install cannot become active.
- `RuntimeRecord` persists `id`, `family`, `version`, `channel`, `state`, `installPath`, `previousVersionID`, `sourceKind`, `installedBytes`, verification timestamps/fingerprint, last successful launch, and failure stage/reason.

## 2. Downloads

**Observed for Rosetta r17 (`RosettaInstaller.swift`):**

1. Verify host is Apple Silicon and macOS ≥ **26.2** (conservative Wine minimum; KosmicKrisp inside r17 needs 26.5).
2. Require Apple Rosetta 2 (probe via `/usr/bin/arch -x86_64 /usr/bin/true` or equivalent async process check). If missing, direct the user to the explicit Terminal installer (`/usr/sbin/softwareupdate --install-rosetta` without `--agree-to-license`). Launcher never silently installs system software.
3. Use pinned `ArchiveSpec` (URL, size **160,097,681 B**, SHA-256 `53771ef7…`).
4. Enforce URL security: initial host allow-list `github.com`; redirect allow-list `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`, `github-releases.githubusercontent.com`; expected release path prefix `/WoWSilicon/WoWSilicon/releases/download/`.
5. Check free space before staging (`minimumHeadroomBytes = 768 MiB` observed constant; low-space path pending macOS test).
6. Download with retry, max **3** attempts; verify exact size and SHA-256; fail closed on mismatch, truncation, HTTP error, or redirect violation.
7. Mount DMG read-only; extract only required runtime resources into staging; never execute the upstream `.app`; detach even on failure.
8. Validate staged runtime (`Wine/`, matching `Patching/`, optional `X87/`, pins, no forbidden entries) before activation.

**FEX r18:** the package is the official `WoWSilicon_3.3.0_Preview.zip` (**199,199,827 B**, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a`). Manifest schema, extraction layout, forbidden entries, stage verification, and the shared `RuntimeDownloader`/`RuntimeArchiveExtractor`/`RuntimeImportService`/`UniversalRuntimeManager` services are tracked in Git; **pending macOS CI compilation/tests and M4 runtime verification**.

## 3. Installation

Staging layout (observed): `Runtimes/staging/` under `~/Library/Application Support/TortoiseSiliconMod/`; staged tree contains `Wine/` + `Patching/` (+ optional `X87/`).

`StandardRuntime.activate(stage:descriptor:storageBase:fileManager:)`:

1. Requires a real staging directory (rejects symlink/missing stage with typed error).
2. Verifies stage (strip/layout/hash/architecture/forbidden entries) before promotion.
3. Moves existing `current/` to a temporary backup, moves stage into `current/`, and moves the previous current into `previous/`; restores backup on error.
4. Creates parent container safely; rejects symlink paths; removes temporary artifacts.
5. Does not modify bottles, clients, or `versions.json`.

`RuntimeSession.verify(_:)` checks managed root safety and `StandardRuntime.verifyInstalled` plus provider host compatibility/system dependencies. `StandardRuntime.verifyFEX()` checks managed `Runtimes/fex-preview-3.3.0-r18/current/` first and only falls back to bundled `Resources/Wine` in legacy Standard builds.

## 4. Import

`RuntimeSourceKind` defines `localArchive`, `importedBundle`, `remoteDownload`, `migratedManaged`. The **contract** for import:

- Import copies/extracts into managed staging; it never runs the upstream `.app`, uses an existing bottle, or treats presence as trust.
- Imported/local archive content must match a reviewed manifest's pins (archive size/SHA-256 where available, extracted file hashes, architecture, layout, forbidden entries). Mismatch fails closed.
- Import must not modify the source bundle/archive; source is read-only.
- Import from game clients or live prefixes is disallowed; clients stay user-owned.
- **Status:** `RuntimeImportService` and `UniversalRuntimeManager.installFromLocalArchive` are tracked in Git (with V3.0 host-compatibility, lifecycle-state, setuid/setgid rejection, and Wine/Patching symlink boundary guards); **pending macOS CI compilation/tests**.

## 5. Migration

- **Legacy app/bottle migration is disabled:** `MigrationService` is a guaranteed no-op (`AppIdentity.legacyMigrationEnabled = false`); legacy directories (`~/WoWSilicon`, `~/.wine`, `~/Wine`, `~/Library/Application Support/WoWSilicon`, legacy `TurtleSilicon`) are never moved, merged, or deleted automatically.
- **Storage relocation/upgrade:** managed paths live only under `~/Library/Application Support/TortoiseSiliconMod/`; existing separate bottles remain separate; never merge FEX and Rosetta prefixes.
- **Manual recovery/migration of `versions.json`:** quit the launcher, archive current `versions.json`, copy the matching pre-switch `versions.json.*.backup` back as `versions.json`. Preserve orphaned private clients untouched for review.
- `migratedManaged` source kind is modeled for importing a previously managed runtime tree; it must pass full verification (pending implementation/tests).

## 6. Switching engines

Prerequisites and steps (observed in `RuntimeSession.swift`):

1. **Close Wine and the game.** `ensureIdle()` checks both `Bottles/rosetta-v3.2.2-r17` and `Bottles/fex-preview-3.3.0-r18` via `WineProcessMonitor.processIDs(inBottle:)`; if any process exists it throws "Close Wine and the game before managing runtimes. No process was stopped." It never kills processes.
2. `verify(toRosetta:)` validates target runtime, host compatibility (FEX needs macOS 26.5; Rosetta needs 26.2 + Apple Rosetta 2), and managed path safety.
3. Inside `$preparing.withValue(toRosetta)`, the selected bottle is created/validated. If missing `drive_c`/`system.reg`, `wineboot --init` is run with the runtime Wine environment (180 s timeout); failure keeps the previous profile selected. Rosetta also requires its private client overlay; FEX does not.
4. Saved profiles are swapped atomically in `VersionManager.switchRuntime(toRosetta:target:)` (`rosettaProfiles` and `alternateProfiles`); the active in-memory engine is immutable except within the scoped staging transaction. Reopen/relaunch after selection.
5. First Rosetta selection: `prepareRosettaClient(from:)` creates the private APFS copy and verifies patch/hash (see [Client Isolation](../architecture/CLIENT_ISOLATION.md)). Failure leaves the original profile retained.
6. Saves, addons, and settings are **not** synchronized between copies; each engine uses its own bottle and client.
7. Restoring a bottle requires the matching engine selected; bottle rotation uses `<bottle>.previous`.

`RuntimeLaunchContext` is built and validated per launch; it rejects mixed engine paths, driver/x87/D3D9 hash mismatches, and wrong-engine bottle names.

## 7. Updates

- **No automatic runtime updates.** Pins change via code-reviewed manifest/descriptor/provider updates; `update_available` is a lifecycle state, not an auto-download trigger.
- The app updater (Sparkle) is neutralized: empty feed/public key, automatic checks disabled; release workflow disabled. No public updater is configured.
- Replacing a runtime uses the same verify → stage → activate transaction, retaining the prior verified copy for rollback.
- Future check-only release pin checks must verify size/hash/architecture/license and never silently replace DLLs or runtimes.

## 8. Rollback and repair

- **Runtime rollback:** `StandardRuntime.rollback(...)` swaps `current/` with `previous/` using a temporary backup and restores on error; it refuses when no rollback layout is present.
- **r17 repair:** verified reinstallation (re-download pinned DMG, re-extract/verify, activate) or rollback when `previous/` exists. `install()` is gated against concurrent installs.
- **Graphics repair:** `Repair Graphics` (at `6ccd9d7`) targets only `d3d9.dll`; preserves differing original as `d3d9.dll.backup-UUID`; restore only with matching runtime.
- **Manual recovery:** quit launcher → archive assigned `versions.json` → restore matching pre-switch backup → retain orphaned private client for review → avoid merging prefixes. Restore graphics backups only with corresponding runtime.
- **Source rollback:** revert feature commits newest first on a working branch; `7331749` is the pre-graphics baseline. Reverting the graphics fix reopens the startup risk.
- **Uninstall:** removes managed downloaded Wine and its rollback copy only; retains clients and bottles. Profiles pointing to the removed runtime require reinstall.
- **DGX/GPU test failures:** close Wine first, capture exact error, verify runtime, test MTLD3D separately; never auto-retry or silently remove mods.

## 9. Offline install / operation

- **Operation:** an already-installed runtime + bottle + client can launch without network (Sparkle/telemetry neutralized). Wine Mono/VC++ dependency installs and addon git checks are separate network-dependent paths.
- **Offline install:** import/local archive path is the intended offline mechanism (source kind `localArchive`), validated against reviewed pins; it is pending implementation and macOS tests. A remote download cannot succeed offline and must fail closed with a visible error while leaving the last verified runtime and staging clean.
- **Offline repair:** cannot fetch a missing archive; rollback from `previous/` remains available locally. Never substitute an unverified local copy or system Wine.
- Homebrew/Xcode/git downloads are build-time only, not runtime installs.
- Test with network disabled/proxied before claiming offline support.

## 10. Failure and recovery matrix

| Failure | Expected behavior |
|---|---|
| Wrong host arch / macOS too old | Host compatibility check fails with reason; runtime not usable |
| Apple Rosetta 2 missing (Rosetta) | `missingAppleRosetta` guidance; explicit Apple installer; no silent install/fallback |
| Download interrupted/truncated | Retry (max 3) / error; staging cleaned; no partial activation |
| Size/SHA-256 mismatch | Fail closed before extraction/activation; keep existing verified runtime |
| Unsafe URL/redirect | Refuse before download |
| Insufficient disk space | Refuse before staging; last verified runtime remains |
| Symlink/special file/path traversal | Refuse archive/stage; visible error |
| Failed mount/detach | Error; detach attempted; no activation |
| Activation failure | Restore previous `current/`; report typed error |
| Busy launch (Wine running) | Refuse runtime management with message; no processes stopped |
| Failed Rosetta overlay creation | Original profile/client retained; no partial profile switch |
| Unsupported host / missing component | Typed error (`invalidRuntime`, `missingComponent`, etc.) |

Related: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Storage](../architecture/RUNTIME_STORAGE.md) · [Runtime Manifest](RUNTIME_MANIFEST.md) · [FEX](FEX.md) · [Rosetta](ROSETTA.md) · [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md) · [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md)
