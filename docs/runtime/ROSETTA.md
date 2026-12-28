# Rosetta Compatibility Runtime (v3.2.2, r17)

**Manifest:** [`rosetta-v3.2.2-r17.json`](../../Packaging/RuntimeManifests/rosetta-v3.2.2-r17.json)
**Evidence status:** Values below are **inspected in the official archive** and **observed in source/manifest**; offline-checked on Windows only. Launch, rendering, and in-game behavior are **pending macOS CI compilation/tests** and **pending M4 hardware/in-game verification**.

## 1. Package identity and pins

| Field | Value |
|---|---|
| Runtime ID | `rosetta-v3.2.2-r17` |
| Family / channel | `rosetta` / `rosetta-compatibility` |
| Display name | Rosetta 2 — Compatibility (WoWSilicon v3.2.2) |
| Upstream | `WoWSilicon/WoWSilicon`, tag `v3.2.2`, commit `5276d92627f26334f6580270eabadf22361d3717` |
| Runtime revision | 17 |
| Compatibility status | `compatibility` |
| Launcher bounds | minimum `0.2.0`, no maximum (`null`) |
| Supported game profiles | `world_of_warcraft:1.12.1:7272`, `world_of_warcraft:1.12.1:7979` |

### Archive

| Field | Value |
|---|---|
| Asset | `WoWSilicon-3.2.2.dmg` |
| Format | DMG |
| Expected size | **160,097,681 bytes** |
| SHA-256 | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` |
| Download URL | `https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg` |
| Extracted Wine | **427,819,008 bytes** (`extractedWineBytes`) |
| Extraction layout | root `WoWSilicon.app`; Wine from `Contents/Resources/Wine` → staged `Wine`; Patching from `Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching` → staged `Patching`; optional X87 from `Contents/Resources/X87` |
| Host architecture | `arm64` (launches x86_64 Wine through Apple Rosetta 2) |

## 2. Components

| Component | Version / pin |
|---|---|
| Wine | **11.13**, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` |
| FEX | none (`fexCommitSHA: null`) |
| `mtld3d` | `v0.7.0` |
| DXVK / d9vk | `r17-bundled`; MoltenVK path `Patching/d9vk/d3d9.dll` = **3,399,680 B**, SHA-256 `033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e` |
| KosmicKrisp | `r17-bundled`; `Patching/dxvk-kosmickrisp/d3d9.dll` = **7,843,840 B**, SHA-256 `61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa` |
| Required system component | **`apple-rosetta-2`** (never redistributed; installed via Apple `softwareupdate` after explicit user approval) |
| Required Wine directories | `lib/wine/i386-windows`, `lib/wine/x86_64-windows`, `lib/wine/x86_64-unix` |

## 3. Measured macOS compatibility (critical DMG audit finding)

Actual `WoWSilicon-3.2.2.dmg` Wine Mach-O `LC_BUILD_VERSION` (platform 1) `minos`:

| Binary | Minos |
|---|---|
| `bin/wine` | **26.2** |
| `bin/wineserver` | **26.2** |
| `lib/wine/x86_64-unix/mtld3d.so` | **15.0** |
| `lib/external/libMoltenVK.dylib` | **11.0** |
| `lib/external/libvulkan_kosmickrisp.dylib` | **26.5** |

- **Conservative minimum macOS for Rosetta r17: 26.2** (`bin/wine`/`bin/wineserver`).
- **KosmicKrisp inside r17 requires macOS 26.5.**
- **Do not equate the launcher's `.macOS(.v14)` deployment target with r17 compatibility.** macOS 14–26.1 is not supported by these Wine binaries.
- On macOS 26.2–26.4, use MoltenVK or MTLD3D; `RosettaRuntimeProvider` reports this note and exposes KosmicKrisp availability only on 26.5+.
- `RosettaInstaller` enforces macOS **26.2** (`HostEnvironment.isSupportedMacOS`) in the current working tree; `StandardRuntime.rosetta.minimumMacOSVersion` is `26.2`; manifest `minimumMacOSVersion` is `26.2` and `kosmicKrispMinimumMacOSVersion` is `26.5`.

## 4. Graphics, x87, and DLL pins

| Capability | Value |
|---|---|
| Backends | `d9vk`, `mtld3d` (default `d9vk`) |
| Vulkan drivers | `moltenvk`, `kosmickrisp` (default `moltenvk`) |
| ICDs | `lib/vulkan/icd.d/MoltenVK_icd.json` (`2ae0bb2c…`), `lib/vulkan/icd.d/KosmicKrisp_icd.json` (`d8ffd12d…`) |
| x87 strategies | `disabled`, `rosettax87`, `x87sidecar` |
| Managed DLL loader | `Patching/winerosetta/libDllLdr.dll`, 17,408 B, SHA-256 `ff9955bdd994c27afcca4d319d6a41c6a5bac6091eacae5fd86a58148a1492c3`, `requiresWineRosetta: true`; companion `Patching/winerosetta/winerosetta.dll`, 11,264 B, `6178fac1…` |
| `libSiliconPatch` (vanilla) | `Patching/libSiliconPatch/vanilla/libSiliconPatch.dll`, 373,248 B, SHA-256 `1ec2b165…` |
| `vanilla-tweaks` | `Patching/vanilla-tweaks/vanilla-tweaks.exe`, 5,920,384 B, SHA-256 `26312691…` |
| Forbidden patching entry | `DllLoader` |

Rosetta requires the `winerosetta` loader pair and an **isolated private client overlay** (`requiresIsolatedClientOverlay = true`), unlike FEX's `DllLoader` and disposable client copy. FEX rejects `winerosetta`/Rosetta-only helpers.

## 5. Provider and installer behavior

`RosettaRuntimeProvider` (see [`RuntimeProvider.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeProvider.swift)):

- Host compatibility: Apple Silicon + macOS ≥ 26.2; reports missing `apple-rosetta-2` when Apple Rosetta 2 is not installed; not marked recommended (compatibility runtime, secondary to FEX).
- Preserves saved Vulkan driver and x87 strategy; injects `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1` and `DXVK_ASYNC=1` in `extraLaunchEnvironment()`.
- Expected D3D9 hash: `033cef34…` (MoltenVK) or `61fb0493…` (KosmicKrisp). Launch context rejects the FEX Preview hash `2a8f5f76…` and any bottle name containing `fex`.
- Bottle directory: `Bottles/rosetta-v3.2.2-r17`.

**Installer transaction (observed in `RosettaInstaller.swift`, pending macOS CI tests):** requires Apple Rosetta 2 first; verifies archive size/SHA-256 before read-only DMG mount; extracts only runtime resources (`Wine/`, matching `Patching/`, optional `X87/`) into isolated staging; validates before atomic activation. Friendly errors cover missing Apple Rosetta 2, unsupported host, redirect/URL violation, insufficient space, size/checksum mismatch, mount/detach failure, unsafe archive entry, invalid runtime, and activation failure. Apple's installer opens Terminal without `--agree-to-license` so the user approves system software installation.

Protected constants observed in `RosettaInstaller.swift`: allowed initial host `github.com`; allowed redirect hosts `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`, `github-releases.githubusercontent.com`; expected release path prefix `/WoWSilicon/WoWSilicon/releases/download/`; max download attempts **3**; max extraction entries **50,000**; max extraction depth **64**; max symlink hops **16**; minimum headroom **768 MiB**.

## 6. Licensing and notices

Manifest attribution: WoWSilicon (GPL-3.0); Wine 11.13 (LGPL-2.1+); MoltenVK (Apache-2.0); KosmicKrisp (MIT); DXVK/d9vk (zlib/libpng); `mtld3d v0.7.0` (see license); vanilla-tweaks (MIT).

`sourceAvailabilityNote`: Verified v3.2.2 release DMG (160,097,681 bytes). **Apple Rosetta 2 is NOT redistributed** and must be installed through Apple `softwareupdate`.

## 7. Status and checks

- **Inspected in official archive:** real v3.2.2 DMG Mach-O minos, `bin/wine`/`bin/wineserver`, `mtld3d.so`, MoltenVK/KosmicKrisp dylibs; archive size/SHA-256 metadata.
- **Observed in source:** manifest pins, provider behavior, `RosettaInstaller` 26.2 host gate and transaction constants, private client overlay flow in `RuntimeSession`.
- **Pending macOS CI compilation/tests:** installer mocks (unavailable Apple Rosetta, interrupted download, low space, invalid hash, symlink rejection, failed detach), activation/rollback, mounted checks, full Swift tests.
- **Pending M4 hardware/in-game verification:** Apple Rosetta 2 prompt, launch, MoltenVK/KosmicKrisp/MTLD3D rendering, x87 helpers, profile round trip, disk use, shutdown.

Related: [FEX Runtime](FEX.md) · [Runtime Manifest](RUNTIME_MANIFEST.md) · [Runtime Lifecycle](RUNTIME_LIFECYCLE.md) · [Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md) · [Client Isolation](../architecture/CLIENT_ISOLATION.md) · [Hardware Validation](../testing/HARDWARE_VALIDATION.md)
