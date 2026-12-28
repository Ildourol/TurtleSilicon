# Runtime Storage

**Evidence status:** Storage paths and operations below are **observed in source** at working tree `dde4d33c7f8cea46dcb0aea2c62f87441b2dae53`; archive sizes are **inspected in official archives**; capacity checks are **pending macOS CI compilation/tests** and disk measurements are **pending M4 hardware verification**. This document does not claim measured build sizes.

## 1. Root and isolation boundary

All managed launcher state lives under:

```
~/Library/Application Support/TortoiseSiliconMod/
```

Observed root: `RuntimeSession.home` (`URL.applicationSupportDirectory/TortoiseSiliconMod`, `AppIdentity.supportDirectoryName`) and `StandardRuntime.defaultStorageBase` (application support directory + `TortoiseSiliconMod`).

Hard boundaries:

- Never reuse or mutate upstream `~/WoWSilicon`, `~/.wine`, `~/Wine`, `~/Library/Application Support/WoWSilicon`, or legacy `~/Library/Application Support/TurtleSilicon`.
- `MigrationService` is a no-op (`legacyMigrationEnabled = false`); no automatic legacy migration or deletion.
- `RuntimeSession.validateManaged(_:)` requires every managed path to remain under `home`, to have no symlink component, and to resolve to the standardized path. Failure is fail-closed with a user-visible error.

## 2. Managed runtime tree (observed in source)

`StandardRuntime` resolves runtime storage as:

```
~/Library/Application Support/TortoiseSiliconMod/
└── Runtimes/
    ├── staging/                         # temp extraction/verification root (stagingRoot)
    ├── fex-preview-3.3.0-r18/
    │   ├── current/                     # installedRoot
    │   │   ├── Wine/                    # extracted Wine tree
    │   │   ├── Patching/                # DllLoader, dxvk-kosmickrisp, libSiliconPatch
    │   │   └── (optional X87/ if staged)
    │   └── previous/                    # rollbackRoot (last verified copy)
    └── rosetta-v3.2.2-r17/
        ├── current/
        │   ├── Wine/
        │   ├── Patching/                # d9vk, dxvk-kosmickrisp, winerosetta, libSiliconPatch, vanilla-tweaks
        │   └── X87/ (optional; only if present in source archive)
        └── previous/
```

Key functions (observed in [`StandardRuntime.swift`](../../Sources/WoWSiliconSwift/Services/StandardRuntime.swift)):

- `runtimeContainerURL(descriptor:storageBase:)` → `Runtimes/<runtime id>/`
- `installedRoot(descriptor:storageBase:)` → `Runtimes/<runtime id>/current/`
- `rollbackRoot(descriptor:storageBase:)` → `Runtimes/<runtime id>/previous/`
- `stagingRoot(storageBase:)` → `Runtimes/staging/`
- `isInstalled` / `hasRollback` require real directories (not symlinks) for `current` and `Wine/` + `Patching/`, a real regular `Wine/bin/wine`, the descriptor's embedded lock file, and all required patching files.

The runtime model also defines source kinds `remoteDownload`, `localArchive`, `importedBundle`, and `migratedManaged` plus lifecycle states (`RuntimeModels.swift`). Registry/download/import directories mentioned in the target architecture — e.g. `RuntimeRegistry/`, `Downloads/`, `Staging/` — are **modeled/planned** and not yet observed as implemented storage roots in the inspected tree.

## 3. Per-runtime bottles, clients, and caches (observed in source)

```
~/Library/Application Support/TortoiseSiliconMod/
├── Bottles/
│   ├── fex-preview-3.3.0-r18/           # dedicated FEX Wine prefix
│   └── rosetta-v3.2.2-r17/              # dedicated Rosetta Wine prefix
│       └── graphics-cache/              # RuntimeLaunchContext.cacheDirectory
├── Clients/
│   └── rosetta-v3.2.2-r17/
│       └── <sha256(profileID)>/         # private APFS client overlay (Rosetta only)
├── Backups/
│   └── Companions/                      # DLL loader trial snapshots (not binary DLLs)
├── logs/                                # launcher/Wine output logs
├── versions.json                        # profiles; pre-switch backups versions.json.*.backup
└── prefs.json
```

- `RuntimeSession.bottle` = `Bottles/rosetta-v3.2.2-r17`; `fexBottle` = `Bottles/fex-preview-3.3.0-r18`; `selectedBottle` follows the active engine. Bottles are **never shared** between FEX and Rosetta.
- `RuntimeSession.overlay(for:)` hashes the profile ID with SHA-256 to derive the private Rosetta client path under `Clients/rosetta-v3.2.2-r17/`.
- A bottle is valid only when it has `drive_c` directory and `system.reg` (observed in `WineBottleService`). Changing bottles uses `RuntimeSession.changeBottle(restore:)`, which moves the live bottle aside and keeps a `.previous` sibling for restoration.
- `versions.json` is preserved during runtime/bottle repair; manual recovery backs it up and restores a matching pre-switch backup without merging prefixes.

## 4. Capacity and disk footprint

### Measured external archive / extracted figures

| Item | Bytes | Notes |
|---|---:|---|
| Preview 3.3.0 ZIP (`WoWSilicon_3.3.0_Preview.zip`) | 199,199,827 | Official asset, SHA-256 `b9d7c960…` |
| Preview 3.3.0 extracted `Wine/` | 569,826,843 | 1,850 entries (1,836 regular files + 14 relative symlinks, 0 special files; 2,083 total ZIP entries). `preview-runtime-lock.json` records 569,826,716 regular-file bytes. |
| v3.2.2 DMG (`WoWSilicon-3.2.2.dmg`) | 160,097,681 | Official asset, SHA-256 `53771ef7…` |
| v3.2.2 extracted Wine | 427,819,008 | Manifest `extractedWineBytes` |
| Preliminary lightweight launcher DMG | ~10–40 MB | **Estimate only — pending macOS build measurement** |

### Capacity guidance (from `STANDARD-STATUS`)

- Allow about **408 MB** for r17 Wine and **19 MB** for r17 patch resources based on extracted regular files.
- Add staging, rollback (`previous/`), caches, bottles, and up to another complete client copy.
- Allow at least **1.5 GB** temporary free space plus client and bottle capacity.
- `RosettaInstaller` source sets `minimumHeadroomBytes = 768 * 1024 * 1024` (768 MiB) and queries available disk space before staging; actual low-space rejection is **pending macOS tests**.
- On Windows offline inspection, symlink extraction is incomplete (for example `lib/wine/aarch64-unix/libvulkan.1.dylib` appears as 0 bytes while `lib/external/libvulkan.1.dylib` is 1,555,360 B, SHA-256 `2f2bacd1…`). Verify resolved symlinks after macOS `ditto -x -k`; never substitute the Windows extraction.

## 5. Retention and ownership

| Operation | Runtime `current/` | Runtime `previous/` | Bottles | Clients | `versions.json` |
|---|---|---|---|---|---|
| Install / activate | Replaced atomically after staging verification | Previous current retained if valid | Not touched | Not touched | Not modified by activation |
| Verify | Read-only hashes/directories | Read-only | Read-only | Read-only | Read-only |
| Repair | Reinstalls verified runtime | Kept | Not touched | Not touched | Preserved |
| Switch engine | Unchanged | Unchanged | Separate bottle per engine; `.previous` backup supported | Rosetta overlay created/validated as needed | Saved profiles swapped |
| Rollback runtime | Swapped with `previous/` | Former current becomes rollback | Retained | Retained | Preserved |
| Uninstall runtime | Removed | Removed | **Retained** | **Retained** | Preserved; profiles pointing to removed runtime require reinstall |

Exact rollback/uninstall side effects are observed in `StandardRuntime.swift`; end-to-end behavior is pending macOS CI and M4 tests. See [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) and [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md).

## 6. Storage invariants

1. No symlinked managed path components; no runtime path escaping `~/Library/Application Support/TortoiseSiliconMod/`.
2. Staging must complete verification before atomic promotion; interrupted staging must not block retry forever.
3. The last verified runtime (`current/` or `previous/`) and bottle are never deleted before a replacement is verified.
4. Bottles, graphics caches, loaders, and D3D9 DLLs are runtime-scoped; never mix FEX and Rosetta artifacts.
5. Never merge Wine prefixes or copy system DLLs between engines.

Related: [Universal Runtime Architecture](UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Client Isolation](CLIENT_ISOLATION.md) · [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) · [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md)
