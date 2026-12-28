# Universal On-Demand Runtime Architecture

**Stage:** Architecture documentation plus pending implementation review; no macOS build, Swift test, or in-game verification has been run for this slice.
**Scope:** One `Tortoise WoW` launcher (`WoWSiliconSwift` module retained) with independently downloadable external Wine runtimes selected through a provider boundary.

## 1. Core decision

The default lightweight launcher DMG does **not** bundle a complete Wine runtime. Instead, each runtime is an independently downloadable, verified external package:

- **FEX runtime** — Native ARM64 Wine 11.13 + FEX (Preview 3.3.0, r18).
- **Rosetta compatibility runtime** — x86_64 Wine 11.13 + Apple Rosetta 2 (WoWSilicon v3.2.2, r17).

Each package is pinned by manifest, archive size/SHA-256, per-file hashes, architecture, minimum macOS version, and graphics/DLL metadata. Runtime providers translate those differences into one launch contract, and the launcher fails closed rather than silently substituting or mixing engines.

> **DMG size:** Preliminary lightweight DMG estimate is **10–40 MB**, excluding all downloaded runtimes and game clients. This is an estimate pending macOS build measurement, not a measured artifact size.

## 2. Pinned external runtime packages

Both packages are **inspected in the official upstream archive** on Windows; neither was executed, mounted as a live runtime, or verified in game.

| Field | FEX (`fex-preview-3.3.0-r18`) | Rosetta (`rosetta-v3.2.2-r17`) |
|---|---|---|
| Manifest | [`fex-preview-3.3.0-r18.json`](../../Packaging/RuntimeManifests/fex-preview-3.3.0-r18.json) | [`rosetta-v3.2.2-r17.json`](../../Packaging/RuntimeManifests/rosetta-v3.2.2-r17.json) |
| Channel | `fex-preview` | `rosetta-compatibility` |
| Upstream | `WoWSilicon/WoWSilicon` `Preview3.3.0` (`2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`) | `WoWSilicon/WoWSilicon` `v3.2.2` (`5276d92627f26334f6580270eabadf22361d3717`) |
| Runtime revision | 18 | 17 |
| Archive | `WoWSilicon_3.3.0_Preview.zip`, **199,199,827 B**, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `WoWSilicon-3.2.2.dmg`, **160,097,681 B**, SHA-256 `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` |
| Extracted Wine | `569,826,716` B regular + `127` B symlink targets = `569,826,843` B across `1,835` regular + `15` relative symlinks (`2,083` total ZIP entries); `Patching/` `27,144,355` B | `407,600,761` B regular (`Wine/`, `1,813` regular + `13` relative symlinks) + `19,132,099` B (`Patching/`, `14` regular) = `426,732,860` B |
| Host architecture | `arm64` | `arm64` (runs x86_64 Wine via Apple Rosetta 2) |
| Wine | 11.13, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` | 11.13, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` |
| Translation layer | FEX `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` | Apple Rosetta 2 (not redistributed; `requiredSystemComponents: ["apple-rosetta-2"]`) |
| Minimum macOS | **26.5** | **26.2** conservative Wine minimum; KosmicKrisp inside r17 requires **26.5** |
| Graphics | DXVK 3.1.1 (`2a8f5f76…`) + KosmicKrisp 26.2.99; `mtld3d` v0.13.0; backends `d9vk`/`mtld3d` | r17-bundled MoltenVK/KosmicKrisp; `mtld3d` v0.7.0; backends `d9vk`/`mtld3d`; drivers `moltenvk`/`kosmickrisp` |
| DLL loader | `Patching/DllLoader/libDllLdr.dll` (11,776 B, `f7ac6193…`) | `Patching/winerosetta/libDllLdr.dll` (17,408 B, `ff9955bd…`) |
| x87 strategies | `disabled` only | `disabled`, `rosettax87`, `x87sidecar` |
| Required system components | none | `apple-rosetta-2` |
| Compatibility status | `preview` | `compatibility` |

**FEX binary facts (inspected in official archive):** `bin/wine` is a 240-byte bash wrapper (`5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427`) that execs `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine` (71,408 B arm64 Mach-O, `e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad`, LC_BUILD_VERSION minos 11.0.0). Measured minimum macOS values in Preview 3.3.0: `bin/wineserver` 26.5.0, `bin/wowsilicon-launch` 26.5.0, `libarm64ecfex_macos.so` 26.5.0, `libwow64fex_macos.so` 26.5.0, `mtld3d.so` 15.0.0, `libvulkan.1.dylib` (fat x86_64+arm64) 11.0.0, `libvulkan_kosmickrisp.dylib` 11.0.0.

**Rosetta binary facts (inspected in official archive):** Actual v3.2.2 DMG Wine Mach-O `LC_BUILD_VERSION` (platform 1) `minos`: `bin/wine` **26.2**, `bin/wineserver` **26.2**, `mtld3d.so` **15.0**, `libMoltenVK.dylib` **11.0**, `libvulkan_kosmickrisp.dylib` **26.5**. Do **not** equate the launcher's `.macOS(.v14)` deployment target with r17 compatibility.

## 3. Component architecture

| Layer | Responsibility | Current evidence |
|---|---|---|
| Launcher UI / session state | Runtime selection, install/verify/repair/remove controls, status display | Observed in source (`RuntimeSection.swift`, `RuntimeSession`); UI integration pending macOS review |
| Provider contract | Engine-specific compatibility, graphics, x87, DLL loader, launch environment, verification rules | Observed in source ([`RuntimeProvider.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeProvider.swift), [`RuntimeModels.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeModels.swift)); tracked in Git, pending macOS CI compilation/tests |
| Declarative manifests | Pinned archive/file identity, extraction layout, symlink targets, forbidden entries, license/signing provenance | Present in [`Packaging/RuntimeManifests/`](../../Packaging/RuntimeManifests); V3.0 version-lock verified offline on Windows; macOS decode/tests pending |
| Storage | `Runtimes/<id>/{current,previous}`, staging, per-runtime bottles and client overlays | Observed in source (`StandardRuntime.swift`, `RuntimeSession.swift`); pending macOS CI tests |
| Lifecycle | Download, verify, extract, activate, equivalence check, rollback, uninstall, import/migration contract | Tracked in Git (`RosettaInstaller`, `StandardRuntime`, `RuntimeDownloader`, `RuntimeArchiveExtractor`, `RuntimeImportService`, `RuntimeRegistry`, `UniversalRuntimeManager`); pending macOS CI tests |
| Client isolation | Private per-runtime client overlays, DLL loader ownership, graphics isolation | Observed in source (`RuntimeSession.swift`, `PatchService`, `ModService`, `GraphicsRuntime.swift`); pending M4 verification |
| Supply chain | Pinned checksums, host allow-list, symlink containment, license/source review | Offline-checked on Windows; source availability gaps open; pending macOS tests |

See [Runtime Provider Contract](RUNTIME_PROVIDER_CONTRACT.md), [Runtime Storage](RUNTIME_STORAGE.md), and [Client Isolation](CLIENT_ISOLATION.md).

## 4. Runtime lifecycle contract

```
not_installed → available → checking_compatibility → downloading → downloaded
  → verifying_archive → extracting → verifying_components → installing
  → installed → initializing → ready → active
```

- Transitional states cannot become active; only `installed`, `ready`, `active`, and `updateAvailable` are usable.
- Archive size and SHA-256 are checked before extraction or read-only mounting.
- Extraction and validation happen in staging before atomic promotion; the last verified runtime remains usable on failure.
- Switching engines requires all managed Wine processes to be closed; the launcher refuses rather than stopping processes.
- Updates are explicit, code-reviewed manifest pin changes; **no automatic runtime updates**.
- Rollback and uninstall are transactional; uninstall keeps users' game clients and bottles.

Full runbooks: [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md), [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md), [FEX](../runtime/FEX.md), [Rosetta](../runtime/ROSETTA.md).

## 5. Graphics and custom DLL boundaries

- FEX `.d9vk` is bound to the Preview DXVK 3.1.1 DLL (`2a8f5f76…`) and KosmicKrisp ICD; Rosetta uses distinct r17 hashes for MoltenVK (`033cef34…`) and KosmicKrisp (`61fb0493…`). Cross-runtime selection is rejected.
- The reported **DXVK 1.10.3 `VK_KHR_surface`** failure matches the older graphics path; at `6ccd9d7` the launcher selects the Preview DLL and KosmicKrisp ICD. Actual loaded module path and surface creation remain **pending M4 hardware/in-game verification**. See [Troubleshooting](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface) and [FEX](../runtime/FEX.md).
- `VanillaHelpers.dll` is disabled by default as a reported FEX blocker; active Rosetta-only helpers and unprepared FEX launches are refused. Nine-DLL trials are explicit, backed up, and never auto-remove mods. See [Client Isolation](CLIENT_ISOLATION.md).

## 6. Evidence status

| Claim class | Status in this documentation set |
|---|---|
| Observed in source | Provider, lifecycle, storage, isolation, V3.0 version-lock, and manifest schema facts are cited to repo files tracked on `feat/0.2.0-dll-manager` |
| Inspected in official archive | Runtime hashes, sizes, Mach-O minimum macOS values, wrapper details, archive inventory, and licenses were inspected offline on Windows |
| Offline-checked on Windows | Documentation/link checks and static script checks only; no Swift compilation or macOS runtime behavior |
| Pending macOS CI compilation/tests | `swift build`, `swift test` (including 27 new runtime cases reported in [STANDARD-STATUS](../build/STANDARD-STATUS.md)), ad hoc DMG packaging and mounted verification |
| Pending M4 hardware/in-game verification | Launch/shutdown, Metal/DXVK rendering, input/cursor, battery/thermal soak, disk use, both renderers, and all nine mods together |

**Non-claims:** Windows offline checks never establish macOS compilation, runtime stability, Apple GPU behavior, or in-game compatibility. Installer mocks do not establish end-to-end activation. No stable release or performance claim is made.

## 7. Related documents

- [Runtime Provider Contract](RUNTIME_PROVIDER_CONTRACT.md) · [Runtime Storage](RUNTIME_STORAGE.md) · [Client Isolation](CLIENT_ISOLATION.md)
- [FEX](../runtime/FEX.md) · [Rosetta](../runtime/ROSETTA.md) · [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md) · [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md)
- [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md)
- [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md) · [Hardware Validation](../testing/HARDWARE_VALIDATION.md)
- [Integration Ledger](../upstream/INTEGRATION_LEDGER.md) · [ADR-007](../decisions/ADR-007-universal-on-demand-runtime.md)
- Existing evidence: [STANDARD-STATUS](../build/STANDARD-STATUS.md) · [CURRENT-STATE](../migration/CURRENT-STATE.md) · [WINE_RUNTIME_INTEGRITY](../build/WINE_RUNTIME_INTEGRITY.md)
