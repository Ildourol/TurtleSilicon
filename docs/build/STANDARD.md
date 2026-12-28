# TurtleSilicon Standard — Baseline Audit, Dual-Runtime Architecture & Roadmap

> Historical audit and design at 64484cc. See [implementation and verification status](STANDARD-STATUS.md) for subsequent archive inspection, delivered changes, limitations and recovery.

**Status:** **Audit & architecture specification only — dual-runtime Standard features are NOT implemented.**
**Audited commit:** `64484ccc6368650d89174314d3de9d7538bc37fb` (`feat/0.2.0-dll-manager`).
**Companion document:** [STANDARD-UPSTREAM.md](STANDARD-UPSTREAM.md) (immutable tags, three-way comparison, integration ledger, verified binary hashes, licensing audit).
**Primary target:** Turtle WoW `1.18.1`, build `7272` (read-only recognition also covers `7979`) on Apple Silicon macOS.
**Build policy:** **On demand only** — no Swift compilation, DMG creation, commits, pushes, or macOS CI dispatches without explicit approval.

> **Evidence boundary:** Statements distinguish *observed in source*, *observed on GitHub*, *inferred*, *proposed*, *tested on macOS*, *verified in game*, and *unknown*. Windows offline inspection never proves macOS compilation, runtime stability, graphics correctness, or Apple Silicon performance.

---

## 1. Product Definition & Hard Boundaries

**TurtleSilicon Standard** evolves the existing single-launcher app (`Tortoise WoW` / `com.tortoisesilicon.mod`, retaining the `WoWSiliconSwift` Swift module name) into a **unified dual-runtime launcher**:

- **Primary bundled runtime:** FEX (`fex-preview-3.3.0-r18`, from pinned `WoWSilicon_3.3.0_Preview.zip`, SHA-256 `b9d7c960...`).
- **Secondary downloadable runtime:** Rosetta 2 (`rosetta-v3.2.2-r17`, extracted on demand from pinned `WoWSilicon-3.2.2.dmg`, SHA-256 `53771ef7...`, **NOT** bundled in the default Standard DMG).
- **One launcher, one install experience, independent runtimes:** Separate Wine bottles, runtime-scoped graphics components, runtime-scoped DLL loaders/compatibility profiles, runtime-scoped executable patch profiles, shared read-only game assets where safe, transactional install/switch/repair/rollback/uninstall, and honest diagnostics.
- **Hard invariants preserved from [AGENTS.md](../../AGENTS.md):**
  - Never create separate FEX and Rosetta apps or replace FEX with Rosetta.
  - Never bundle the full Rosetta Wine runtime in the default Standard DMG.
  - Never launch an unisolated build against live user data (`~/WoWSilicon`, `~/.wine`, `~/Library/Application Support/WoWSilicon`, legacy `TurtleSilicon`).
  - Never run the upstream app to extract runtimes or touch upstream `WoWSilicon/wowsilicon.github.io`.
  - Keep `.github/workflows/release.yml` disabled and Sparkle/telemetry neutralized.
  - Keep `VanillaHelpers.dll` disabled by default (except explicit pinned companion trial); defer `ComfyAtmosphere`/advanced MSAA until Stage 5.
  - Keep `WoW.exe`, MPQs, `WTF/`, `dlls.txt`, and `AddOns/` protected from inspection side effects.

---

## 2. Mandatory Existing Project Audit — Baseline Architecture Map (`64484cc`)

### 2.1 Application Inventory (Observed in Source)

- **Source tree:** `64` Swift files under `Sources/WoWSiliconSwift/` (`AppSupport/`, `Models/`, `Services/`, `Stores/`, `ViewModels/`, `Views/`), `38` Swift test files under `Tests/WoWSiliconSwiftTests/` (note: [BUILD_ARCHITECTURE.md](BUILD_ARCHITECTURE.md) still cites `36` — drift noted for later cleanup), `13` project skills under `.agents/skills/*/SKILL.md` (routed in [agents/README.md](../../agents/README.md)), `10` role cards + index under `agents/`.
- **Manifests & build:** [Package.swift](../../Package.swift) (Swift `6.0`, `.macOS(.v14)`, executable `WoWSilicon`, `Sparkle` `from: "2.9.1"`), [Project.swift](../../Project.swift) (`0.2.0` / `30204`, `com.tortoisesilicon.mod`, `MACOSX_DEPLOYMENT_TARGET: 14.0`, `ENABLE_HARDENED_RUNTIME: YES`), [Info.plist](../../Packaging/Info.plist) (`Tortoise WoW`, `0.2.0` / `30204`, `LSMinimumSystemVersion: 14.0`, empty Sparkle feed/key, `SUEnableAutomaticChecks: false`), [Makefile](../../Makefile) (deferred variables, `audio_helper` via `mingw-w64`, `app_icon`, `verify_bundle`).
- **Identity:** [AppIdentity.swift](../../Sources/WoWSiliconSwift/AppSupport/AppIdentity.swift) centralizes `displayName = "Tortoise WoW"`, `bundleIdentifier = "com.tortoisesilicon.mod"`, `supportDirectoryName = "TortoiseSiliconMod"`, `defaultBottleDirectoryName = "TortoiseSiliconMod"`, `telemetryEndpointURL = nil`, `legacyMigrationEnabled = false`.
- **UI window:** Fixed non-resizable `650x600` window enforced by [WoWSiliconSwiftApp.swift](../../Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift) and [WindowConfigurator.swift](../../Sources/WoWSiliconSwift/AppSupport/WindowConfigurator.swift).

### 2.2 Current Runtime Lifecycle

- **Discovery:** [BundledWineRuntime.swift](../../Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift) resolves a **single** root from `WOWSILICON_WINE_RUNTIME` or `Bundle.main.resourceURL/Wine` (`bin/wine`, `bin/wineserver`, `lib/mtld3d.conf`, `lib/aarch64`, `lib/external`).
- **FEX detection:** `BundledWineRuntime.usesFEX(root:)` checks existence of `share/wowsilicon/arm64-runtime-lock.json`.
- **Provenance:** `BundledWineRuntime.validateProvenance(rootURL:)` (TS-04) validates executables, `mtld3d.conf`, `runtime-lock.json`, and optional `arm64-runtime-lock.json` read-only.
- **x87 helpers:** [BundledRosettaRuntime.swift](../../Sources/WoWSiliconSwift/Services/BundledRosettaRuntime.swift) (`BundledX87Runtime`) resolves `Patching/rosettax87` and `Patching/x87sidecar` (`v1.7.0`); `BundledWineRuntime.effectiveX87(_:root:)` forces `.disabled` when `usesFEX()` without modifying saved prefs.
- **Dependencies:** [DependencyService.swift](../../Sources/WoWSiliconSwift/Services/DependencyService.swift) provides Apple Rosetta 2 detection (`/usr/bin/arch -x86_64 /usr/bin/true`) and Terminal install prompt (`/usr/sbin/softwareupdate --install-rosetta`), Git check, Wine Mono, and VC++ redistributables.
- **Shutdown:** [WineProcessMonitor.swift](../../Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift) + `LaunchService.forceQuitWine(bottle:)` scope kills strictly to `WINEPREFIX` and `/.wine-<uid>/server-<dev>-<ino>` via `lsof` (no global `SIGKILL`).

### 2.3 Current Launch Sequence

1. `MainDashboardViewModel` → `GameLaunchCoordinator` (preflight, cancellation, busy state).
2. `LaunchService.launch(version:)` ([LaunchService.swift](../../Sources/WoWSiliconSwift/Services/LaunchService.swift)):
   - Optional `VanillaTweaks` build mismatch check (`WoW.exe` vs `WoW_tweaked.exe`).
   - `AudioOutputService.applySavedDevices(...)`.
   - `prepareLaunchArtifacts(for:)` checks profile kind (rejects `.unknown`), game path, `CompanionTrial.validate` or `PatchService.checkFEXLoader`, `effectiveX87` helper resolution, `BundledWineRuntime.wineExecutableURL()`, `GraphicsRuntime.check(version)`, `VulkanDriver` OS support + manifest presence, target executable (`WoW_tweaked.exe` / `WoW.exe`), WDB cleanup, audio control file writes (`SpatialAudioService`), and `makeShellCommand`.
   - `PatchingStatusChecker.evaluateGamePatch(for:)`.
   - `launchIntegrated` (with `WineOutputCapture` + `WineOutputClassifier`) or `launchViaTerminal`.
3. `makeShellCommand` protects `WINEPREFIX`, `DYLD_LIBRARY_PATH`, `WOWSILICON_SPATIAL_AUDIO_CONTROL`, `WOWSILICON_NORMALIZE_AUDIO_CONTROL`, and `VK_*` keys from user env overrides.

### 2.4 Current Configuration Ownership

| Store / Service | Owns | Safeguards Present |
|---|---|---|
| `UserPrefsStore` / [UserPrefs.swift](../../Sources/WoWSiliconSwift/Models/UserPrefs.swift) | Global prefs (`x87Backend`, `wineBottlePath`, `telemetryEnabled`, etc.) | `CorruptFileBackup` + `persistenceBlocked` |
| `VersionStore` / [GameVersion.swift](../../Sources/WoWSiliconSwift/Models/GameVersion.swift) | Game profiles, `VersionSettings`, `GraphicsSettings` (`backend`, `vulkanDriver`, `x87Backend`, env vars) | Tolerant `GameProfileKind.unknown`, `CorruptFileBackup`, `1.12.1`-only defaults |
| `ConfigService` / `DXVKConfigService` | `WTF/Config.wtf`, `mtld3d.conf`, `dxvk.conf` | Encoding/CRLF/symlink safe |
| `RetinaModeService` / `OptionAsAltService` | Wine `user.reg` MacDriver keys | **Gap:** rewrites `user.reg` directly without live `wineserver` guard |
| `ModService` / `CompanionTrial` / `LoaderDiagnostics` | `dlls.txt`, `mods/`, pinned 9-DLL trial snapshot | Preserves comments/order/CRLF; read-only inspection; SHA-256 trial backup |
| `RealmlistService` / `RealmAuditService` | `realmlist.wtf` vs `Config.wtf` | Read-only audit diff |
| `StarterAddonCatalog` | Pinned metadata for 5 starter addons | Metadata only (no installer) |

### 2.5 Current Filesystem Layout

- **App bundle:** `Tortoise WoW.app/Contents/Resources/Wine/` (single runtime), `Contents/Resources/Audio/wowsilicon-audio.exe`, `Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/{Contents/Resources/Patching | Patching}/` (resolved fail-closed by `verify-bundle-dlls.py`).
- **Application Support:** `~/Library/Application Support/TortoiseSiliconMod/` (`logs/launch-*.log` capped 20 MB × 10 files, `Backups/Companions/<sha256>.json`, prefs/versions JSON, audio control files).
- **Default Wine bottle:** `~/TortoiseSiliconMod` (single path; **not** split per runtime).
- **Client directory (user-selected):** launcher writes directly into the client folder (`d3d9.dll`, `libDllLdr.dll`, `mods/libSiliconPatch.dll`, `mods/winerosetta.dll` on Rosetta, `mtld3d.conf`, `dxvk.conf`, `dlls.txt`, `vanilla-tweaks.exe`, `DivxDecoder.dll.bak`, `WoW_tweaked.exe`). **No APFS CoW overlay / shared-asset split yet.**

### 2.6 Existing Runtime Assumptions, FEX Hardcoding & Reusable Rosetta Code

- **Single-runtime assumptions:** Only one `Contents/Resources/Wine` root; `WineRegistrySupport` & `WineBottleService` assume one active `wineBottlePath`; `PatchService` assumes one `Patching/` tree.
- **FEX-specific hardcoding:**
  - `GraphicsRuntime.swift` pins `previewHash = "2a8f5f76..."` and `arm64-runtime-lock.json` SHA-256 `"4b47fbc1..."`.
  - `PatchService.loaderDirectory` toggles between `"Patching/DllLoader"` and `"Patching/winerosetta"` via `BundledWineRuntime.usesFEX()`.
  - `LaunchService.swift` omits `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1 DXVK_ASYNC=1` when `usesFEX()` is true; `BundledWineRuntime.driverAssignments` sets both `VK_ICD_FILENAMES` and `VK_DRIVER_FILES` on FEX vs `VK_DRIVER_FILES` only on Rosetta.
  - `BundledWineRuntime.effectiveX87` forces `.disabled` on FEX.
- **Reusable Rosetta assets & code:** `BundledX87Runtime`, `DependencyService.isRosettaInstalled()` / `installRosetta()`, `Packaging/WineRuntime/{runtime-lock.json,artifact-lock.json}`, `tools/wine-runtime/{restore.sh,validate.sh}`, `scripts/ci/restore-runtime.sh` (`r17-rosetta` channel), `Patching/{d9vk,winerosetta,rosettax87,x87sidecar}`, and `GraphicsRuntime.expectedHash(.moltenVK/.kosmicKrisp, fex: false)`.
- **Upstream divergence:** 51 commits ahead of `2d383ff` (see [STANDARD-UPSTREAM.md](STANDARD-UPSTREAM.md) §4).

### 2.7 Known Technical Debt & Security Gaps (Observed)

1. `DependencyService.swift` downloads VC++ installers synchronously via `Data(contentsOf:)` with no size cap, progress, cancel, or SHA-256 (`BL-S4`).
2. `RetinaModeService.swift` & `OptionAsAltService.swift` rewrite `user.reg` without checking whether `wineserver` is running (`BL-S3`).
3. `TroubleshootingService.generateDebugLog` still includes raw `Config.wtf`, paths, directory listings, and permission probe writes (despite `LogRedactor`, `hidingAccountNames`, and hidden env values).
4. `WineBottleService.validateSelectedBottleURL` symlink resolution follow-up remains open (`TASKS.md` TS-03).
5. `Sources/WoWSiliconSwift/Resources/Patching/rosettax87/` has no lock file or license; `libSiliconPatch/wotlk/` is leftover from removed `3.3.5a` profile.
6. `GraphicsSettings.default.vulkanDriver` is still `.moltenVK` (mapped to `.kosmicKrisp` at runtime on FEX by `GraphicsRuntime`).
7. `LaunchService.swift` still runs `bin/wine` directly rather than checking `bin/wowsilicon-launch` inside Preview `r18`.
8. `docs/build/BUILD_ARCHITECTURE.md` cites `36` test files; actual count at `64484cc` is `38`.
9. `TelemetryService.swift` and `UpdaterService.swift` are neutralized (zero network), and `.github/workflows/release.yml` is disabled (`exit 1`).

---

## 3. Critical Existing FEX Startup Regression (`DXVK 1.10.3` / `VK_KHR_surface`)

Observed report: Turtle WoW `1.18.1` build `7272`, macOS `26.6`, ARM64 FEX, Wine `11.13` `r18`, `mtld3d 0.13.0` reported `DXVK: v1.10.3-20230507-async (macOS)` → `Required Vulkan extension VK_KHR_surface not supported` → `DxvkError`, exit code `3`.

- **Confirmed source mechanism before `6ccd9d7` (observed at `7331749`):** Default `vulkanDriver` was `.moltenVK` (`GameVersion.swift:159,228`); `PatchService` deployed `Patching/d9vk/d3d9.dll` (SHA-256 `033cef34...`, D9VK `1.10.3`); `LaunchService` omitted Vulkan driver assignments when `MoltenVK_icd.json` was absent, while Preview `r18` contains only `KosmicKrisp_icd.json`.
- **Implemented partial fix at `6ccd9d7` (not yet macOS-verified):** [GraphicsRuntime.swift](../../Sources/WoWSiliconSwift/Services/GraphicsRuntime.swift) binds FEX `.d9vk` to `.kosmicKrisp` (`2a8f5f76...`), validates `arm64-runtime-lock.json` (`4b47fbc1...`), `KosmicKrisp_icd.json`, and loader libraries, checks client `d3d9.dll` hash on launch, and adds reversible `repairGraphics` (creates `d3d9.dll.backup-<UUID>`). [WineOutputClassifier.swift](../../Sources/WoWSiliconSwift/Services/WineOutputClassifier.swift) classifies `VK_KHR_surface not supported` explicitly.
- **Still unverified / required before closing regression:**
  - Actual loaded DLL path + module trace + client `d3d9.dll` SHA-256 on the affected Mac.
  - Windows-extracted `lib/wine/aarch64-unix/libvulkan.1.dylib` is 0 bytes on Windows vs `1,555,360` B target in `lib/external/libvulkan.1.dylib` (`2f2bacd1...`); verify symlink integrity after macOS `ditto -x -k`.
  - Whether Preview `bin/wowsilicon-launch` sets additional FEX/Vulkan env vars required for surface creation.
  - Metal (`mtld3d`) fallback path and all 9 companion DLLs after fixing `d3d9.dll`.
  - Add Standard regression test guaranteeing `d9vk` `033cef34...` and `dxvk-kosmickrisp` `61fb0493...` can **never** be selected or staged under FEX.

---

## 4. Target Dual-Runtime Architecture (Proposed — Not Implemented)

Reuse existing services additively; **do not** create duplicate launchers, trackers, or config stores.

### 4.1 Component Mapping (Reuse vs Extend vs Add)

| Proposed Responsibility | Existing Anchor | Action |
|---|---|---|
| Runtime manifest & immutable pins | `Packaging/WineRuntime/*.json` | **Add** `RuntimeManifest` (schema v1) + bundled JSON describing `fex-preview-3.3.0-r18` & `rosetta-v3.2.2-r17` |
| Runtime registry & discovery | `BundledWineRuntime` | **Extend / add** `RuntimeRegistry` (discovers bundled FEX + installed Rosetta in App Support) |
| Resolved launch context | `LaunchService.LaunchConfiguration` | **Extend** into `RuntimeLaunchContext` consumed by launch, patcher, diagnostics, and shortcut export |
| Runtime compatibility & Apple Rosetta check | `BundledWineRuntime.validateProvenance`, `DependencyService` | **Extend** into host OS/arch/Rosetta/component checks |
| On-demand Rosetta downloader, DMG extractor & verifier | *None (new)* | **Add** `RuntimeDownloader` (async HTTPS, progress, cancel, resume, size cap), `RuntimeVerifier` (SHA-256, size, Mach-O, symlinks, licenses), `RuntimeInstaller` (transactional staging → atomic swap) |
| Storage, rollback, repair & removal | *None (new)* | **Add** `RuntimeStorageManager` (path confinement, disk space, cleanup) + rollback pointer |
| Runtime-specific bottles | `WineBottleService`, `WineRegistrySupport` | **Extend** to manage per-runtime-family prefixes (`bottles/fex`, `bottles/rosetta`) + legacy bottle detection (`unknown` provenance) |
| Graphics backend registry | `GraphicsRuntime`, `GameVersion` | **Extend** per-runtime backend matrix (`d9vk` KosmicKrisp `3.1.1` / `mtld3d v0.13.0` on FEX; `d9vk` MoltenVK/KosmicKrisp `3.1` / `mtld3d v0.7.0` on Rosetta) |
| DLL loader & compatibility DB | `ModService`, `LoaderDiagnostics`, `CompanionTrial` | **Extend** with per-runtime profiles & evidence-backed status classifications |
| Switching transaction & failure recovery | `MainDashboardViewModel`, `GameLaunchCoordinator`, `WineOutputClassifier` | **Extend** with atomic 16-step switch transaction & non-looping contextual recovery actions |
| Config schema migration | `UserPrefsStore`, `VersionStore`, `CorruptFileBackup` | **Extend** with versioned, backed-up, idempotent migrations preserving existing settings |
| Diagnostics | `TroubleshootingService`, `LogRedactor` | **Extend** to report configured vs observed runtime/DLL/x87/bottle metadata with strict redaction |

### 4.2 `RuntimeLaunchContext` (Single Source of Truth)

Every launch path (integrated, Terminal, shortcut export, preflight, repair, diagnostics) must consume one resolved `RuntimeLaunchContext`:

`runtimeID`, `runtimeVersion`, `runtimeRevision`, `wineExecutable`, `wineserverExecutable`, `runtimeRoot`, `winePrefix`, `graphicsBackend`, `graphicsDriver`, `graphicsComponentPaths` + expected checksums, `dllLoader`, `libSiliconPatch`, `x87Strategy` (saved vs effective), `environmentVariables` (protected keys enforced), `executablePatchProfile`, `dllCompatibilityProfile`, `cacheLocations`, `runtimeCapabilities`, `hostRequirements`.

### 4.3 Proposed Versioned Runtime Manifest (Bundled Offline-First)

| Field | `fex-preview-3.3.0-r18` (Bundled) | `rosetta-v3.2.2-r17` (Downloadable) |
|---|---|---|
| Engine / upstream tag | ARM64 Wine + FEX / `Preview3.3.0` | x86_64 Wine + Rosetta 2 / `v3.2.2` |
| Upstream commit SHA | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (asset-only) | `5276d92627f26334f6580270eabadf22361d3717` |
| Wine version / revision | `11.13` / `r18` (commit `37540b5d...`) | `11.13` / `r17` (commit `37540b5d...`) |
| Archive format / size | `zip` / `199,199,827` B (pre-bundled in `.app`) | `dmg` / `160,097,681` B (on-demand HTTPS) |
| Archive SHA-256 | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` |
| Min macOS / host arch | `26.5` / `arm64` | *Verify from DMG metadata; inherited launcher target `14.0`* / `arm64` + Apple Rosetta 2 |
| Graphics stack | DXVK `3.1.1` + KosmicKrisp `26.2.99` (`2a8f5f76...`); `mtld3d v0.13.0` | D9VK `1.10.3` (`033cef34...`) / DXVK `3.1` KosmicKrisp (`61fb0493...`); `mtld3d v0.7.0` |
| x87 strategy | FEX internal (Rosetta helpers ignored) | Stock Rosetta / `rosettax87` / `x87sidecar v1.7.0` |
| DLL loader | `DllLoader/libDllLdr.dll` (`f7ac6193...`) | `winerosetta/{winerosetta.dll,libDllLdr.dll}` (`6178fac1...`, `ff9955bd...`) |
| Extracted tree / component hashes | `arm64-runtime-lock.json` (`1,646` entries, `569,826,716` B) | **Pending** separate DMG inspection (`unknown`) |
| Install method | Bundled read-only in signed `.app` | Transactional DMG read-only mount + extract to App Support |

Remote manifest updates are **not** trusted automatically; pinned checksums may never be silently overwritten by remote data.

### 4.4 Storage Layout & Bottle Isolation (Preserving `TortoiseSiliconMod`)

```text
Tortoise WoW.app/
  Contents/Resources/Runtimes/FEX/          # Primary bundled FEX runtime (signed, immutable)
  Contents/Resources/RuntimeManifest/       # Offline-first pinned manifest + schemas
  Contents/Resources/Shared/                # Shared launcher resources, audio helper, icons
  Contents/Resources/.../Patching/          # Runtime-scoped patch/DLL resources (no cross-runtime path collisions)

~/Library/Application Support/TortoiseSiliconMod/
  runtimes/rosetta/<version>/               # Downloaded Rosetta runtime(s) (supports rollback)
  runtime-registry/                         # Installed state, provenance, active/last-working pointers
  bottles/fex/                              # Dedicated FEX Wine prefix (NEVER shared with Rosetta)
  bottles/rosetta/                          # Dedicated Rosetta Wine prefix (NEVER shared with FEX)
  profiles/                                 # Versioned per-profile runtime, graphics, x87 & DLL settings
  compatibility/                            # Runtime-specific DLL compatibility records
  backups/                                  # Config, dlls.txt, d3d9.dll & legacy migration backups
  logs/                                     # Bounded rotated logs (existing 20 MB x 10 policy)
  cache/downloads/  cache/graphics/         # Verified archives & per-runtime shader caches
  staging/          recovery/               # Transactional temp dirs & interrupted-op cleanup
```

- **Legacy compatibility:** Existing `~/TortoiseSiliconMod` is **never deleted automatically**. Detect provenance; if unknown, classify as `unknown` and offer *preserve*, *create clean FEX bottle*, *create clean Rosetta bottle*, *import compatible user settings*, *repair*, *reset with confirmation*, or *restore backup*.
- **No symlink traversal / no privilege escalation / no app-bundle mutation / no upstream `WoWSilicon` data interaction.**
- **Isolated client overlay:** Keep original read-only game archives (`Data/*.MPQ`, textures, models, sound) shared safely; isolate runtime-specific files (`WoW_tweaked.exe`, `d3d9.dll`, `libDllLdr.dll`, `libSiliconPatch.dll`, `dlls.txt`, `dxvk.conf`, `mtld3d.conf`, shader caches, generated settings); preserve user-owned `AddOns/`, `WTF/`, `SavedVariables/`, `Screenshots/`, macros, custom DLLs. Evaluate APFS CoW cloning (`clonefile`) — **never hardlink** files that executable patchers modify.

### 4.5 On-Demand Rosetta Installation & Apple Rosetta 2 Prerequisite

1. **Separate concepts clearly:** (a) Apple's Rosetta 2 OS translation service, (b) WoWSilicon `v3.2.2` Wine runtime (`r17`), (c) TurtleSilicon's Rosetta compatibility profile.
2. **Pre-flight:** Check host architecture/OS compatibility, free disk space (exact threshold set after measuring extracted `WoWSilicon-3.2.2.dmg`), and Apple Rosetta 2 status via `DependencyService.isRosettaInstalled()` (offer explicit user-approved install via Apple mechanism if missing; handle future macOS restrictions gracefully).
3. **23-step transactional flow:** Request user approval → HTTPS download (`curl`/URLSession) with progress, cancel, retry, resume → verify exact size (`160,097,681` B) and SHA-256 (`53771ef7...`) → mount DMG read-only (`-nobrowse -readonly`) → locate expected upstream `.app` (never execute it!) → extract only required runtime/graphics/loader/license components to `staging/` preserving permissions & safe symlinks → verify Mach-O archs (`x86_64`), dependencies, graphics DLL hashes, and licenses → atomically activate under `runtimes/rosetta/<version>/` keeping prior working version until success → update `runtime-registry/` → unmount DMG & clean `staging/` → offer to select Rosetta.
4. **Offline after install:** Must work offline once installed; uninstalling Rosetta never deletes game assets, user settings, `AddOns/`, or the FEX bottle.

### 4.6 Deployment Target Analysis (macOS `14.0` vs `26.5`)

- **Current repo compile target:** `Package.swift` and `Project.swift` target macOS `14.0` (`LSMinimumSystemVersion: 14.0`), while `ci-macos.yml` stamps `LSMinimumSystemVersion: 26.5` into the Preview FEX DMG.
- **Proposed Standard design:** Keep the launcher binary at macOS `14.0` **only if verified on macOS CI** that Swift/SwiftUI/Sparkle APIs and signing permit running on macOS 14–26.4 while keeping the bundled FEX runtime marked incompatible (requiring `26.5+`) and offering downloadable Rosetta instead. If any dependency/signing constraint prevents `14.0`, document the concrete blocker and preserve the verified minimum. *Status: unverified until macOS CI testing.*

### 4.7 Runtime Switching, UI, DLL Compatibility & Failure Recovery

- **UI (preserving `650x600` fixed window):** Add a compact Runtime section in Settings distinguishing *Selected*, *Installed*, *Bundled*, *Currently running*, *Recommended*, and *Last known working*. Disable switching while a game process is active; default new compatible installs (`26.5+`) to FEX; preserve existing users' valid selections; provide accessible progress & actionable errors.
- **16-step switching transaction:** Verify idle → resolve runtime → check installed/compatible/integrity → resolve matching bottle (init if needed) → resolve graphics backend & DLLs → resolve exe patch & DLL profiles → prepare isolated client → validate full `RuntimeLaunchContext` → activate & persist → log result. Any failure keeps the previous working runtime and cleans `staging/`.
- **x87 translation:** Clear UI message when FEX ignores a saved Rosetta x87 preference; switching back to Rosetta restores the saved compatible preference without loss.
- **Executable patching:** Original `WoW.exe` remains read-only; validate against exact build `7272` hash (`23c3aa49...`, `4,907,008` B) and record patch provenance; prevent double patching; never destroy the previous working executable on failure.
- **DLL compatibility database:** Track `ClassicAPI.dll`, `nampower.dll`, `SuperWoWhook.dll`, `UnitXP_SP3.dll`, `comfyatmos.dll`, `twow-voice-bridge.dll`, `TortoiseCamera.dll`, `VanillaHelpers.dll`, `winerosetta.dll`, `transmogfix.dll`, `twloader.dll`, `libDllLdr.dll`, `LibSiliconPatch.dll`. Do **not** mark DLLs incompatible solely due to the DXVK crash; require evidence per classification (`verified compatible`, `loaded successfully`, `experimental`, `untested`, `known incompatible`, `requires version/dependency`, `conflicting`, `disabled by user`). Never delete user DLLs.
- **Failure diagnostics & non-looping recovery:** Classify missing runtime, unsupported macOS, missing Apple Rosetta, corrupt runtime, invalid bottle, graphics init/missing `VK_KHR_surface`/wrong DLL version/missing DLL, DLL compat, patch failure, crash, permissions, unknown. Offer explicit actions (*retry*, *repair*, *change backend*, *launch without optional DLLs*, *restore last working*, *switch/download Rosetta*, *open log*, *export redacted report*). Never auto-download or auto-switch without approval.
- **Extended debug report:** Add configured vs *actually observed* runtime ID/tag/rev/Wine/provenance/integrity/path, bottle provenance/path, graphics backend/loaded DLL path/expected vs actual SHA-256, x87 selected vs active, DLL loader/profile, exe hash/patch profile, failure category, exit code, recovery hints — strictly redacted via `LogRedactor`.

---

## 5. Standard Packaging, CI & Storage Strategy (Proposed)

Adapt existing [ci-macos.yml](../../.github/workflows/ci-macos.yml), [package-dmg.sh](../../scripts/ci/package-dmg.sh), [verify-bundle-dlls.py](../../scripts/ci/verify-bundle-dlls.py), [restore-runtime.sh](../../scripts/ci/restore-runtime.sh), and [runtime-cache-key.py](../../scripts/ci/runtime-cache-key.py):

- **Included in Standard DMG:** Launcher (`Tortoise WoW`), shared resources/audio helper/icons, bundled FEX (`r18`) runtime + matching DXVK `3.1.1`/KosmicKrisp + `DllLoader/libDllLdr.dll` + `libSiliconPatch/vanilla`, bundled offline `RuntimeManifest`, runtime manager/installer code, required licenses/notices.
- **Excluded (add fail-closed verifier check):** Full Rosetta Wine runtime (`x86_64`), duplicate Wine distributions, duplicate game assets, upstream launcher binaries, debug archives, temp staging dirs, dev-only dependencies.
- **Cache keys:** Keep immutable runtime ID + SHA-256 keys; never mix caches across runtime families; keep checksum validation mandatory.
- **Storage measurements:**

| Metric | Value | Status |
|---|---:|---|
| Bundled FEX archive (`WoWSilicon_3.3.0_Preview.zip`) | `199,199,827` B (~199.2 MB) | Observed (GitHub + lock) |
| Bundled FEX extracted `Wine/` tree | `569,826,716` B (~569.8 MB, 1,836 files, 14 symlinks) | Observed in [CACHE_STRATEGY.md](CACHE_STRATEGY.md) |
| Rosetta archive (`WoWSilicon-3.2.2.dmg`) | `160,097,681` B (~160.1 MB) | Observed (GitHub) |
| Rosetta `r17` Wine tarball (`WoWSilicon-WineRuntime-r17.tar.xz`) | `63,744,856` B (~63.7 MB) | Observed (GitHub + lock) |
| Extracted Rosetta runtime size & temp install space | **Unknown** | Pending separate DMG inspection |
| Existing Preview 1 FEX-only DMG (`0.1.0-pre.1`) | Recorded by SHA-256 `e600b297...` in [0.1.0-pre.1.md](../releases/0.1.0-pre.1.md) (byte size not stored in repo `.sha256` file) | Pending CI manifest lookup |
| Standard DMG size (target: `<= +5%` vs FEX-only DMG) | **Not built** | Proposed target |
| FEX/Rosetta bottle, overlay, shader cache sizes | **Unknown** | Pending macOS measurement |

---

## 6. Phased Implementation Roadmap, Testing & Acceptance Matrix

Aligns spec Phases 0–13 with [ROADMAP.md](../migration/ROADMAP.md) (`0.2.0`–`1.0.0`) and [TASKS.md](../migration/TASKS.md) (`TS-01`–`TS-17`):

| Phase | Scope | Maps To | Gate / Status |
|---|---|---|---|
| 0 | Baseline audit (`STANDARD.md`) | `TS-01`, `TS-03` | **Documented** (this file) |
| 1 | Three-way upstream comparison & ledger (`STANDARD-UPSTREAM.md`) | `TS-01` | **Documented** (pending separate DMG archive inspection) |
| 2 | Dual-runtime interfaces, manifest schema, storage & ADR | New Standard ADR | Proposed |
| 3 | `RuntimeRegistry`, `RuntimeResolver`, `RuntimeLaunchContext`, `RuntimeVerifier` | `TS-04` ext. | Proposed |
| 4 | On-demand Rosetta downloader, DMG extractor, Apple Rosetta check, uninstall | New + `DependencyService` (`BL-S4`) | Proposed |
| 5 | Separate `bottles/fex` & `bottles/rosetta`, isolated overlays, `user.reg` guard | `TS-03` ext., `BL-S3` | Proposed |
| 6 | Close FEX `DXVK 1.10.3` / `VK_KHR_surface` regression + macOS trace | `6ccd9d7` follow-up | Partial (`6ccd9d7` pending macOS verify) |
| 7 | SwiftUI Runtime section (`650x600`), status badges, recovery actions | `TS-12` ext. | Proposed |
| 8 | Versioned config/profile/bottle migration with backups | `TS-03`, `CorruptFileBackup` | Proposed |
| 9 | Unit, integration, regression tests & manual M1–M4+ matrix | `TS-05`–`TS-14` | Proposed |
| 10 | Standard DMG packaging + anti-Rosetta contamination verifier | `ci-macos.yml`, `package-dmg.sh` | Proposed |
| 11 | Docs, `AGENTS.md`, `README.md`, existing `agents/` & `.agents/skills/` updates | Single-writer `lead` | Proposed |
| 12 | Independent `qa-security` review (reviewer != implementer) | `agents/qa-security.md` | Proposed |
| 13 | Explicit build/CI approval gate & M4 Air end testing | On-demand policy | Not requested yet |

### Required Automated Test Suites (Planned — Extend Existing 38 Swift Test Files)

- **Unit:** Manifest parsing/pinning, registry discovery, selection, host OS/arch compat, `RuntimeLaunchContext` resolution, SHA-256/size verification, install state machine, config migration, DLL compat DB, graphics backend resolution, rollback, failure classifier.
- **Integration:** Fresh Standard install, FEX discovery, Rosetta download/install/cancel/corrupt/low-disk/failed-extract/missing-Apple-Rosetta, switching FEX↔Rosetta, repair, uninstall, migration, separate bottles, runtime-scoped graphics & DLL activation.
- **Regression:** FEX loading DXVK `1.10.3` (`033cef34...`) or `v3.2.2` KosmicKrisp (`61fb0493...`), missing `VK_KHR_surface`, stale `d3d9.dll`/`dlls.txt`, shared incompatible bottles, wrong x87 application, overwriting original game files, corrupting user prefs, missing FEX payload, Standard DMG accidentally bundling Rosetta, partial install marked complete.

### User Acceptance Scenarios & Hardware Matrix (All Pending)

- **Scenarios A–I** (per spec §31): A fresh FEX-ready install (no auto-download); B user-approved Rosetta install; C switch FEX→Rosetta (game untouched); D return Rosetta→FEX (no contamination); E graphics failure diagnosis & recovery; F offline launch of both installed runtimes; G interrupted install leaves launcher intact; H Rosetta removal leaves FEX/game/data intact; I existing TurtleSilicon user migration.
- **Hardware validation matrix:** M1 / M2 / M3 / M4 (fanless Air primary) / newer Apple Silicon across supported macOS versions (`14.x`–`26.x+`), recording matched settings, FPS/1% low/frame-time, launch/exit time, CPU/GPU/RAM/energy/thermal behavior. **Zero hardware claims recorded yet.**

### Proposed Documentation & Skill Extensions (Do Not Duplicate Frameworks)

Extend existing `agents/` role cards and `.agents/skills/` (never create a parallel framework). Suggested target docs once implementation begins: `docs/architecture/{RUNTIME_ARCHITECTURE,RUNTIME_STORAGE,CLIENT_ISOLATION}.md`, `docs/runtime/{FEX,ROSETTA,RUNTIME_MANIFEST,RUNTIME_INSTALLATION,RUNTIME_SWITCHING,RUNTIME_ROLLBACK,GRAPHICS_BACKENDS,DLL_COMPATIBILITY}.md`, `docs/troubleshooting/{FEX_STARTUP_FAILURES,DXVK_VULKAN_ERRORS}.md`, `docs/testing/{RUNTIME_TEST_MATRIX,HARDWARE_VALIDATION}.md`, `docs/security/{RUNTIME_SUPPLY_CHAIN,THIRD_PARTY_COMPONENTS}.md`.

---

## 7. On-Demand Build & Approval Policy

No compilation, DMG assembly, or macOS CI dispatch is authorized during this audit. Any future build request must specify:
- Exact commit SHA, branch, and workflow (`.github/workflows/ci-macos.yml`, `workflow_dispatch`, non-publishing).
- Runner (`macos-26` arm64), mode (`test-only` or `package`), runtime channel.
- Expected artifacts, estimated duration & storage, test suites executed, and remaining M4 hardware validation.
- Keep `.github/workflows/release.yml` disabled; never push `v*.*.*` tags.
