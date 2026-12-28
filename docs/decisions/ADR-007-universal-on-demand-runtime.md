# ADR-007 Universal On-Demand Runtime

- **Status:** Proposed — architecture direction implemented in working-tree code/manifests pending review, macOS CI compilation/tests, and M4 hardware/in-game verification; not released.
- **Date:** 2026-12-28
- **Related:** [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md), [Runtime Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md), [Runtime Storage](../architecture/RUNTIME_STORAGE.md), [Client Isolation](../architecture/CLIENT_ISOLATION.md), [FEX](../runtime/FEX.md), [Rosetta](../runtime/ROSETTA.md), [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md), [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md), [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md), [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md), [Hardware Validation](../testing/HARDWARE_VALIDATION.md), [Integration Ledger](../upstream/INTEGRATION_LEDGER.md), [STANDARD-STATUS](../build/STANDARD-STATUS.md), [CURRENT-STATE](../migration/CURRENT-STATE.md)

## Context

Tortoise Silicon Mod (`Tortoise WoW`, bundle `com.tortoisesilicon.mod`, retaining the `WoWSiliconSwift` module) needs one lightweight launcher that can run Turtle WoW `1.12.1` (builds 7272/7979) with either of two externally distributed Wine runtimes:

1. **FEX Preview 3.3.0 r18** — native arm64 Wine 11.13 + FEX (`e9c10341…`), `mtld3d v0.13.0`, DXVK 3.1.1 (`2a8f5f76…`) + KosmicKrisp 26.2.99. Requires Apple Silicon + **macOS 26.5+**; no Apple Rosetta 2 dependency. Official asset: `WoWSilicon_3.3.0_Preview.zip`, 199,199,827 B, SHA-256 `b9d7c960…`.
2. **Rosetta v3.2.2 r17** — x86_64 Wine 11.13 + Apple Rosetta 2, `mtld3d v0.7.0`, MoltenVK/KosmicKrisp, r17 D3D9 hashes `033cef34…`/`61fb0493…`. Actual v3.2.2 DMG Mach-O minos are `bin/wine`/`bin/wineserver` **26.2**, `mtld3d.so` 15.0, `libMoltenVK.dylib` 11.0, `libvulkan_kosmickrisp.dylib` **26.5**; conservative minimum is **26.2** and KosmicKrisp needs 26.5. Official asset: `WoWSilicon-3.2.2.dmg`, 160,097,681 B, SHA-256 `53771ef7…`. Apple Rosetta 2 is not redistributed.

Constraints and evidence:

- Neither complete runtime should be bundled in the default lightweight DMG; a preliminary **10–40 MB** size estimate awaits macOS build measurement.
- Upstream `Preview3.3.0` tag source matches `v3.2.2` plus two telemetry commits; FEX/ARM64 Wine/mtld3d 0.13.0/DXVK 3.1.1 exist only in the binary ZIP. The binary ZIP lacks matching r18 modified Wine source (patches `0014`–`0018` absent from tag), FEX is not vendored, and the `libDllLdr` recipe is absent — **public redistribution is blocked pending source/license review**.
- Live isolation boundaries remain: no writes to `~/WoWSilicon`, `~/.wine`, `~/Library/Application Support/WoWSilicon`, or legacy `TurtleSilicon`; no automatic migration; separate per-engine bottles/clients.
- The reported DXVK 1.10.3 `VK_KHR_surface` failure is addressed at `6ccd9d7` by binding FEX to Preview DXVK `2a8f5f76…` + KosmicKrisp ICD; hardware verification is still pending. `VanillaHelpers.dll` stays disabled by default.
- Offline Windows checks cannot prove macOS compilation, runtime behavior, Apple GPU rendering, or game compatibility.

## Options Considered

1. **One lightweight launcher with a universal provider boundary and on-demand verified external runtimes (chosen).** Keeps a single app/identity, lets users download/import either FEX or Rosetta, isolates engines, and fails closed without implicit fallback.
2. **Bundle the full FEX runtime in the default DMG.** Produces a large DMG, couples launcher release cadence to runtime revisions, and still faces the r18 source-availability gap before public release.
3. **Bundle both runtimes by default.** Larger, mixes licensing/source obligations, violates the lightweight on-demand goal, and Apple Rosetta 2 cannot be redistributed anyway.
4. **Ship separate FEX and Rosetta apps/side-by-side launchers.** Violates the one-launcher / no-duplicate-app boundary and duplicates identity, bottles, logs, and updater surface.
5. **Fall back silently to system Wine, another runtime, or Rosetta when a runtime is missing.** Masks configuration failures, breaks FEX independence from Apple Rosetta, and makes behavior unverifiable.
6. **Use upstream `Preview3.3.0` Git source as the runtime implementation.** Source contains no FEX/ARM64 runtime; cannot reproduce the binary preview and would misrepresent provenance.

## Decision

Adopt the **universal on-demand runtime architecture**:

1. **Provider abstraction.** A single `RuntimeProvider` contract (`FEXRuntimeProvider`, `RosettaRuntimeProvider`, registry) owns engine-specific host compatibility, graphics driver/backend capabilities, D3D9 hash pins, x87 rules, managed DLL loader, bottle naming, launch environment, manifest loading, and verification. Shared services never scatter engine conditionals.
2. **Declarative pinned manifests.** `Packaging/RuntimeManifests/{fex-preview-3.3.0-r18,rosetta-v3.2.2-r17}.json` (schemaVersion 2) pin archive size/SHA-256, per-file hashes/architectures, extraction layout, forbidden patching entries, graphics/DLL metadata, and license attribution. No shell/script fields; pins change only by code review; no automatic runtime updates.
3. **On-demand storage.** Runtime packages live under `~/Library/Application Support/TortoiseSiliconMod/Runtimes/<runtime-id>/{current,previous}` with staging; dedicated bottles (`Bottles/fex-preview-3.3.0-r18`, `Bottles/rosetta-v3.2.2-r17`) and Rosetta private client overlays (`Clients/rosetta-v3.2.2-r17/<sha256(profileID)>`). Lightweight DMG ships providers + manifests + shared resources only.
4. **Verify-then-activate lifecycle.** Exact archive size/SHA-256, URL allow-lists, read-only DMG mount, symlink/special-file containment, architecture/minimum-OS checks, per-file pins, forbidden-entry rejection, transactional staging, atomic activation with previous-copy rollback. Failed/unsupported installs never become active. Uninstall retains clients/bottles; `versions.json` is preserved.
5. **Runtime isolation and fail-closed launch.** `RuntimeLaunchContext` validates paths, engine-specific driver/x87/D3D9 hash, and bottle naming before launch. Rosetta requires a recognized `WoW.exe` (7272/7979, 4,907,008 B + hash) and link-free source for its private overlay. FEX refuses Rosetta helpers, `VanillaHelpers.dll` by default, and unprepared loaders. Switching engines requires closed Wine, uses separate bottles, and swaps saved profiles without syncing saves/addons/settings. No hidden fallback to Apple Rosetta or system Wine under FEX.
6. **Measurement-driven compatibility.** FEX minimum macOS is declared **26.5**; Rosetta minimum is **26.2** (KosmicKrisp 26.5). Never equate `.macOS(.v14)` launcher target with runtime support. `Repair Graphics` is explicit/reversible and targets only the graphics DLL.
7. **Evidence gates before claims.** Both runtimes remain unverified for gameplay until macOS CI (`swift build`/`swift test`, 27 runtime cases, packaging/mounted checks) and M4 hardware validation (launch/shutdown/render/switch/nine-DLL trial/disk/power) pass. Public redistribution of FEX Preview binaries is blocked until r18 source/notice gaps are resolved.

## Consequences

- Users get one small launcher with a choice between FEX (macOS 26.5+, no Rosetta 2) and Rosetta compatibility (macOS 26.2+, requires Apple Rosetta 2).
- Runtime updates are reviewable pin changes with rollback rather than silent background replacement; the tradeoff is explicit user action to download/import a runtime and larger combined disk footprint when both are installed.
- Per-engine bottles, clients, caches, and loaders consume additional disk space (allow ~408 MB r17 Wine + 19 MB patch resources, staging/rollback, bottles, and up to another client copy; ≥1.5 GB temporary headroom guidance) but prevent cross-engine contamination.
- Generic downloader/import/registry services (`RuntimeDownloader`, `RuntimeArchiveExtractor`, `RuntimeImportService`, `RuntimeRegistry`, `UniversalRuntimeManager`) are tracked in Git on `feat/0.2.0-dll-manager` with V3.0 official full-archive version locks (no separate Light/Lite edition, compact repacks, or unapproved supplements); end-to-end activation still requires macOS CI compilation/tests and M4 verification.
- FEX binaries cannot be publicly redistributed until source availability and notices are resolved; unsigned CI test artifacts remain for owner end-testing only.
- No stable release, performance, DMG-size, or in-game compatibility claim is made yet.

## Evidence / Refs

- Pinned manifests: `Packaging/RuntimeManifests/fex-preview-3.3.0-r18.json`, `rosetta-v3.2.2-r17.json`; upstream archive hashes and inventories in [STANDARD-STATUS](../build/STANDARD-STATUS.md) and [WINE_RUNTIME_INTEGRITY](../build/WINE_RUNTIME_INTEGRITY.md).
- Source: `Sources/WoWSiliconSwift/Services/{RuntimeModels,RuntimeProvider,StandardRuntime,RosettaInstaller,RuntimeSession,GraphicsRuntime}.swift`, `Sources/WoWSiliconSwift/Resources/Patching/`.
- Diagnostics and recovery: [TROUBLESHOOTING](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface), [CURRENT-STATE](../migration/CURRENT-STATE.md), [ADR-002](../migration/decisions/ADR-002.md), [ADR-003](../migration/decisions/ADR-003.md).
- Architecture set: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md), [Runtime Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md), [Runtime Storage](../architecture/RUNTIME_STORAGE.md), [Client Isolation](../architecture/CLIENT_ISOLATION.md).
- Runtime set: [FEX](../runtime/FEX.md), [Rosetta](../runtime/ROSETTA.md), [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md), [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md).
- Assurance: [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md), [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md), [Hardware Validation](../testing/HARDWARE_VALIDATION.md), [Integration Ledger](../upstream/INTEGRATION_LEDGER.md).

## Revisit Trigger

Reopen this decision if any of the following occurs:

- macOS CI compiles/tests fail in a way that changes the provider/storage/lifecycle contract, or M4 hardware validation rejects FEX (macOS 26.5) or Rosetta (macOS 26.2/26.5) behavior.
- r18 modified Wine source/patches, FEX source, or `libDllLdr` recipe availability changes (for better or worse) such that redistribution policy must be revised.
- A bounded, owner-approved alternative to the generic downloader/import/registry scope changes the observed implementation surface.
- Upstream releases a new verified runtime revision or breaks a pinned asset/license, requiring a superseding manifest/ADR rather than silent update.
