# FEX Runtime (Preview 3.3.0, r18)

**Manifest:** [`fex-preview-3.3.0-r18.json`](../../Packaging/RuntimeManifests/fex-preview-3.3.0-r18.json)
**Evidence status:** Values below are **inspected in the official archive** and **observed in source/manifest**; offline-checked on Windows only. Launch, rendering, and compatibility are **pending macOS CI compilation/tests** and **pending M4 hardware/in-game verification**.

## 1. Package identity and pins

| Field | Value |
|---|---|
| Runtime ID | `fex-preview-3.3.0-r18` |
| Family / channel | `fex` / `fex-preview` |
| Display name | FEX — Next Generation (WoWSilicon Preview 3.3.0) |
| Upstream | `WoWSilicon/WoWSilicon`, tag `Preview3.3.0`, commit `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` |
| Runtime revision | 18 |
| Compatibility status | `preview` |
| Launcher bounds | minimum `0.2.0`, no maximum (`null`) |
| Supported game profiles | `world_of_warcraft:1.12.1:7272`, `world_of_warcraft:1.12.1:7979` |

### Archive

| Field | Value |
|---|---|
| Asset | `WoWSilicon_3.3.0_Preview.zip` |
| Format | ZIP |
| Expected size | **199,199,827 bytes** |
| SHA-256 | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` |
| Download URL | `https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip` |
| Extracted `Wine/` | **569,826,843 bytes** across **1,850 entries** (1,836 regular files + 14 relative symlinks, **0 special files**; **2,083 total ZIP entries**) |
| Extraction layout | root `WoWSilicon_3.3.0_Preview.app`; Wine from `Contents/Resources/Wine` → staged `Wine`; Patching from `Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching` → staged `Patching`; no optional X87 source (`null`) |

The 14 relative symlinks are 12 command aliases in `bin/` (`msidb`, `msiexec`, `notepad`, `regedit`, `regsvr32`, `wineboot`, `winecfg`, `wineconsole`, `winedbg`, `winefile`, `winemine`, `winepath` → `wine`), `lib/aarch64/libfreetype.dylib` → `libfreetype.6.dylib`, and `lib/wine/aarch64-unix/wine` → `wine.app/Contents/MacOS/wine`.

## 2. Components and measured macOS minima

| Component | Version / pin |
|---|---|
| Wine | **11.13**, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` |
| FEX | commit `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` |
| `mtld3d` | `v0.13.0` |
| DXVK | `3.1.1`, `dxvkD3D9SHA256` = `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab` (20,064,716 B) |
| KosmicKrisp | `26.2.99` (driver), SDK `1.4.363.0` per `preview-runtime-lock.json`; minimum macOS **26.5** |
| Host architecture | `arm64` only |

### `bin/wine` wrapper

Preview 3.3.0 `bin/wine` is **not** a Mach-O binary. It is a **240-byte bash wrapper**:

- SHA-256: `5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427`
- Sets `DYLD_LIBRARY_PATH` to `<runtime_root>/lib/aarch64` (prepended) and `exec`s `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine`.
- Real executable: **71,408 bytes**, arm64 Mach-O, SHA-256 `e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad`, `LC_BUILD_VERSION` minos **11.0.0**.

### Measured `LC_BUILD_VERSION` minos (Preview 3.3.0)

| File | Minos |
|---|---|
| `bin/wineserver` | **26.5.0** |
| `bin/wowsilicon-launch` (34,880 B) | **26.5.0** |
| `lib/wine/aarch64-unix/libarm64ecfex_macos.so` | **26.5.0** |
| `lib/wine/aarch64-unix/libwow64fex_macos.so` | **26.5.0** |
| `lib/wine/aarch64-unix/mtld3d.so` | **15.0.0** |
| `lib/external/libvulkan.1.dylib` (fat x86_64 + arm64, 1,555,360 B) | **11.0.0** |
| `lib/external/libvulkan_kosmickrisp.dylib` (15,453,184 B) | **11.0.0** |

**Minimum macOS for FEX: 26.5.** Do not infer a lower requirement from the Wine executable's 11.0.0 minos or the launcher's `.macOS(.v14)` target; the ARM64 FEX helpers, `wineserver`, and `wowsilicon-launch` require 26.5.

## 3. Graphics and DLL pins

| Capability | Value |
|---|---|
| Backends | `d9vk`, `mtld3d` (default `d9vk`) |
| Vulkan drivers | `kosmicKrisp` only (default `kosmicKrisp`) |
| ICD | `lib/vulkan/icd.d/KosmicKrisp_icd.json` (`1013f83c…`); Preview ships **no** MoltenVK ICD |
| x87 strategies | `disabled` only |
| Required system components | none (no Apple Rosetta 2 dependency and **no Rosetta fallback**) |
| Managed DLL loader | `Patching/DllLoader/libDllLdr.dll`, 11,776 B, SHA-256 `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd`, `requiresWineRosetta: false` |
| `libSiliconPatch` (vanilla) | `Patching/libSiliconPatch/vanilla/libSiliconPatch.dll`, 373,248 B, SHA-256 `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592` |
| Forbidden patching entries | `winerosetta`, `d9vk`, `rosettax87`, `x87sidecar` |
| Runtime lock files | `share/wowsilicon/runtime-lock.json` (`3f1a063a…`), `arm64-runtime-lock.json` (`4b47fbc1…`), `arm64-components.json` (`6b1aa88a…`), `arm64-pe-layout.json` (`9c50648b…`) |
| Required Wine directories | `lib/wine/aarch64-unix`, `lib/wine/aarch64-windows`, `lib/wine/i386-windows` |

## 4. Provider behavior

`FEXRuntimeProvider` (see [`RuntimeProvider.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeProvider.swift)):

- Host compatibility: Apple Silicon + macOS **26.5+**.
- Saved Vulkan driver resolves to `kosmicKrisp` at launch **without rewriting saved profile values**.
- Saved x87 strategy resolves to `disabled` without rewriting saved profile values; no `rosettax87`/`x87sidecar` env injection.
- `extraLaunchEnvironment()` returns upstream Preview 3.3.0 `bin/wowsilicon-launch` defaults (`FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, `WINEDEBUG=-all`) and is wired into `BundledWineRuntime` and `LaunchService`. Cross-runtime Rosetta keys (`MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS`, `DXVK_ASYNC`, `ROSETTA_X87_PATH`, `X87_SIDECAR_PATH`) are stripped on FEX.
- Expected D3D9 hash is always `2a8f5f76…`; `RuntimeLaunchContext` rejects any other hash, any driver other than `kosmicKrisp`, any x87 strategy other than `disabled`, and any bottle name containing `rosetta`.
- Bottle directory: `Bottles/fex-preview-3.3.0-r18`; client isolation: user-provided disposable client copy (`requiresIsolatedClientOverlay = false`).

## 5. Startup failure: DXVK 1.10.3 / `VK_KHR_surface`

**Reported observation (not reproduced here):** Turtle WoW `1.18.1` build `7272`, macOS 26.6, Wine 11.13 r18 FEX, `mtld3d 0.13.0`; log showed DXVK `1.10.3-20230507-async`, required Vulkan extension `VK_KHR_surface` not supported, `DxvkError`, exit code 3.

**Root cause at `7331749`:** default Vulkan driver `.moltenVK` and `PatchService` selecting `Patching/d9vk/d3d9.dll` (D9VK 1.10.3, `033cef34…`), while Preview r18 ships only `KosmicKrisp_icd.json` and the launch code could omit driver assignments. The log alone does not prove which on-disk DLL Wine loaded or establish a custom DLL failure.

**Fix at `6ccd9d7` (pending M4 verification):** `GraphicsRuntime` binds FEX to Preview DLL hash `2a8f5f76…`, validates the ARM runtime lock (`4b47fbc1…`), KosmicKrisp ICD, native libraries, and selected client DLL; `Repair Graphics` targets only `d3d9.dll`, preserving a differing original as `d3d9.dll.backup-UUID`. No automatic DXVK upgrade or mod removal. Actual loaded module path, Vulkan surface creation, Metal behavior, restart, and all nine mods remain **pending M4 hardware/in-game verification**. Test MTLD3D explicitly with `d3d9=b` if Vulkan still fails; no automatic retry. See [Troubleshooting](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).

Verify the resolved `lib/wine/aarch64-unix/libvulkan.1.dylib` symlink on macOS: Windows extraction shows a 0-byte artifact because of symlink handling, while the authoritative ZIP contains a 32-byte relative symlink targeting `../../external/libvulkan.1.dylib` (1,555,360 B, `2f2bacd1…`). FEX core is statically linked inside `lib/wine/aarch64-windows/xtajit.dll` (5,259,264 B) and `xtajit64.dll` (5,844,992 B); `wine.app/Contents/Info.plist` sets `LSMinimumSystemVersion = 26.5`. Preview `bin/wowsilicon-launch` contains `VK_DRIVER_FILES`, `VK_ICD_FILENAMES`, `FEX_HOSTFEATURES=disableafp`, `FEX_STRICTINPROCESSSPLITLOCKS=0`, `FEX_SILENTLOG=1`, and `WINEDEBUG=-all` (static inspection only — actual execution order pending hardware verification).

## 6. Licensing and source availability

Manifest attribution: WoWSilicon (GPL-3.0); Wine 11.13 (LGPL-2.1+); FEX (MIT); DXVK 3.1.1 (zlib/libpng); KosmicKrisp (MIT); `mtld3d v0.13.0` (see `MTLD3D-LICENSE`); vanilla-tweaks (MIT).

> **Source availability gap:** Preview 3.3.0 distributes a binary ZIP without a matching r18 source tarball. `arm64-runtime-lock.json` references 16 patches (`0001`, `0004`–`0018`), while the Preview 3.3.0 tag source contains only `0001`–`0013`. FEX source is an external checkout not vendored; the `libDllLdr.dll` recipe is absent. Verify source availability and notices before any public redistribution; unsigned CI test artifacts are for owner end-testing only. See [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md).

## 7. Status and checks

- **Inspected in official archive:** archive size/SHA-256 metadata, extracted Wine size/entry counts, wrapper bytes/hash, Mach-O minos, per-file hashes, ICD/License entries.
- **Observed in source:** manifest pins, provider rules, `GraphicsRuntime` binding at `6ccd9d7`.
- **Pending macOS CI compilation/tests:** manifest decode, stage verification, provider/context tests, packaged DMG mounted checks.
- **Pending M4 hardware/in-game verification:** FEX launch, DXVK/KosmicKrisp, MTLD3D fallback, all nine mods, shutdown and disk use.

Related: [Rosetta Runtime](ROSETTA.md) · [Runtime Manifest](RUNTIME_MANIFEST.md) · [Runtime Lifecycle](RUNTIME_LIFECYCLE.md) · [Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md) · [Hardware Validation](../testing/HARDWARE_VALIDATION.md)
