# Runtime Manifest

**Location:** [`Packaging/RuntimeManifests/`](../../Packaging/RuntimeManifests)
**Files:** [`fex-preview-3.3.0-r18.json`](../../Packaging/RuntimeManifests/fex-preview-3.3.0-r18.json) · [`rosetta-v3.2.2-r17.json`](../../Packaging/RuntimeManifests/rosetta-v3.2.2-r17.json)
**Evidence status:** Manifest contents and schema are **observed in source**; values are **inspected in official archives** and **offline-checked on Windows**. Swift decoding/verification is **pending macOS CI compilation/tests**; runtime use is **pending M4 hardware/in-game verification**.

## 1. Purpose and rules

Each manifest is a declarative pin for one external runtime package. Manifests:

- Are data only: **no shell commands, scripts, hooks, or arbitrary executable fields** are allowed.
- Must decode as `RuntimeReleaseManifest` (`RuntimeModels.swift`) and match the active `RuntimeDescriptor.id`.
- Are bundled only for discovery in the lightweight app (`Resources/RuntimeManifests/<filename>`); runtime binaries and patch payloads are downloaded/imported on demand and verified against the pins.
- Change only through code review. **No automatic runtime updates.** Rules are enforced by the provider and `StandardRuntime` verification path.

Schema versions:

- The JSON files use `"schemaVersion": 2`.
- `RuntimeReleaseManifest` (Swift model) decodes schemaVersion 2 manifests.
- `StandardRuntime.manifestSchemaVersion = 1` applies to the internal `RuntimeDescriptor` structs (`StandardRuntime.fex` / `.rosetta`).

## 2. Field reference

| Field | Meaning | FEX r18 | Rosetta r17 |
|---|---|---|---|
| `schemaVersion` | Manifest schema | `2` | `2` |
| `id` | Runtime identity; storage directory name | `fex-preview-3.3.0-r18` | `rosetta-v3.2.2-r17` |
| `family` | Engine family | `fex` | `rosetta` |
| `displayName` | User-facing name | FEX — Next Generation (WoWSilicon Preview 3.3.0) | Rosetta 2 — Compatibility (WoWSilicon v3.2.2) |
| `channel` | Release channel | `fex-preview` | `rosetta-compatibility` |
| `upstreamRepository` / `upstreamTag` / `upstreamCommitSHA` | Provenance | `WoWSilicon/WoWSilicon`, `Preview3.3.0`, `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | `WoWSilicon/WoWSilicon`, `v3.2.2`, `5276d92627f26334f6580270eabadf22361d3717` |
| `runtimeRevision` | Revision number | `18` | `17` |
| `wineVersion` / `wineCommitSHA` | Wine pin | `11.13` / `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` | `11.13` / `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` |
| `fexCommitSHA` | FEX pin (null for Rosetta) | `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` | `null` |
| `downloadURL` | Pinned official HTTPS release asset | `https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip` | `https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg` |
| `archiveFormat` / `archiveFilename` | Asset type and filename | `zip` / `WoWSilicon_3.3.0_Preview.zip` | `dmg` / `WoWSilicon-3.2.2.dmg` |
| `expectedArchiveBytes` / `archiveSHA256` | Archive size and hash | `199199827` / `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `160097681` / `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` |
| `extractedWineBytes` | Extracted `Wine/` byte total | `569826843` | `427819008` |
| `extractionLayout` | Archive-root app, source paths, staged dirs, optional X87 path | zip app root; `Wine`, `Patching`; optional X87 `null` | DMG app root; `Wine`, `Patching`; optional `Contents/Resources/X87` |
| `supportedHostArchitectures` | Host CPU | `["arm64"]` | `["arm64"]` |
| `minimumMacOSVersion` | Conservative runtime minimum | `26.5` | `26.2` |
| `measuredBinaryMinOS` | Inspected Mach-O minos evidence | `bin/wineserver` 26.5.0, `bin/wowsilicon-launch` 26.5.0, ARM helper `.so`s 26.5.0, `wine` inner 11.0.0, `mtld3d.so` 15.0.0, Vulkan libs 11.0.0 | `bin/wine` 26.2.0, `bin/wineserver` 26.2.0, `mtld3d.so` 15.0.0, `libMoltenVK.dylib` 11.0.0, `libvulkan_kosmickrisp.dylib` 26.5.0 |
| `requiredSystemComponents` | OS dependencies | `[]` | `["apple-rosetta-2"]` |
| `graphicsCapabilities` | Backends, drivers, versions, hashes | `d9vk`/`mtld3d`, `kosmicKrisp`, mtld3d `v0.13.0`, DXVK `3.1.1`, KosmicKrisp `26.2.99` (min 26.5), `dxvkD3D9SHA256` `2a8f5f76…` | `d9vk`/`mtld3d`, `moltenvk`/`kosmickrisp`, mtld3d `v0.7.0`, r17-bundled, `dxvkD3D9SHA256` `033cef34…`, `kosmicKrispD3D9SHA256` `61fb0493…`, KosmicKrisp min 26.5 |
| `supportedX87Strategies` | Permitted x87 helpers | `["disabled"]` | `["disabled", "rosettax87", "x87sidecar"]` |
| `dllLoaderMetadata` | Managed loader path/hash/bytes and `requiresWineRosetta` | `Patching/DllLoader/libDllLdr.dll`, 11,776 B, `f7ac6193…`, false | `Patching/winerosetta/libDllLdr.dll`, 17,408 B, `ff9955bd…`, true |
| `libSiliconPatchMetadata` | Vanilla patch DLL | 373,248 B, `1ec2b165…` | 373,248 B, `1ec2b165…` |
| `requiredWineDirectories` | Non-empty module trees | `lib/wine/aarch64-unix`, `aarch64-windows`, `i386-windows` | `lib/wine/i386-windows`, `x86_64-windows`, `x86_64-unix` |
| `requiredWineFiles` | Per-file pins (`relativePath`, `sha256`, `bytes`, `isExecutable`, `requiredArch`, `allowRelativeSymlink`) | Executables, inner arm64 wine Mach-O, lock JSONs, `mtld3d.conf`, D3D9/mtld3d DLLs/SOs, FEX helpers, KosmicKrisp ICD/dylibs | Executables, lock JSON, Vulkan ICDs/dylibs, loader-required `secur32.so`, `mtld3d.conf`, D3D9/mtld3d DLLs/SO, `libMoltenVK.dylib` |
| `requiredPatchingFiles` | Per-file patching pins | `DllLoader/libDllLdr.dll`, `dxvk-kosmickrisp/d3d9.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll` | `vanilla-tweaks/vanilla-tweaks.exe`, `d9vk/d3d9.dll`, `dxvk-kosmickrisp/d3d9.dll`, `winerosetta/libDllLdr.dll`, `winerosetta/winerosetta.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll` |
| `forbiddenPatchingEntries` | Entries that must not exist in stage | `winerosetta`, `d9vk`, `rosettax87`, `x87sidecar` | `DllLoader` |
| `supportedGameProfiles` | Permitted clients | `world_of_warcraft:1.12.1:7272`, `world_of_warcraft:1.12.1:7979` | same |
| `compatibilityStatus` | Support level | `preview` | `compatibility` |
| `minimumLauncherVersion` / `maximumLauncherVersion` | Launcher bounds | `0.2.0` / `null` | `0.2.0` / `null` |
| `licenseAttribution` | Upstream/components/source note | GPL-3.0; Wine/FEX/DXVK/KosmicKrisp/mtld3d/vanilla-tweaks; source gap warning | GPL-3.0; Wine/MoltenVK/KosmicKrisp/DXVK/d9vk/mtld3d/vanilla-tweaks; Apple Rosetta not redistributed |

## 3. Selected pin quick reference

| Pin | Value |
|---|---|
| FEX Preview ZIP SHA-256 | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` (199,199,827 B) |
| Rosetta v3.2.2 DMG SHA-256 | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` (160,097,681 B) |
| FEX `bin/wine` wrapper | 240 B, `5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427` |
| FEX inner wine Mach-O | `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine`, 71,408 B arm64, `e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad` |
| FEX D3D9 (KosmicKrisp) | 20,064,716 B, `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab` |
| Rosetta MoltenVK D3D9 (`d9vk`) | 3,399,680 B, `033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e` |
| Rosetta KosmicKrisp D3D9 | 7,843,840 B, `61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa` |
| FEX `libDllLdr.dll` | 11,776 B, `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd` |
| Rosetta `libDllLdr.dll` / `winerosetta.dll` | 17,408 B `ff9955bd…` / 11,264 B `6178fac1…` |
| `libSiliconPatch.dll` (both) | 373,248 B, `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592` |

## 4. Verification rules

1. **Archive first:** exact byte size and SHA-256 must match before extraction or read-only mounting; mismatch/truncation fails closed and leaves staging unusable states absent.
2. **Containment:** reject absolute/parent traversal paths, escaping symlinks, symlink components in managed roots, and special files. Relative symlinks are allowed only where `allowRelativeSymlink` is true (`lib/wine/aarch64-unix/libvulkan.1.dylib` in FEX); all other pins reject or disallow links.
3. **Extraction layout:** extract only the declared Wine/Patching/optional X87 resources from the archive root app; never execute the upstream `.app` bundle.
4. **Per-file pins:** verify SHA-256, optional byte size, executable bit, required Mach-O architecture (`arm64` / `x86_64`), and fat binary handling; required directories must be non-empty.
5. **Forbidden entries:** fail if `forbiddenPatchingEntries` exist in the staged patching tree (prevents cross-engine loader/graphics contamination).
6. **Lock integrity:** embedded runtime lock (`runtime-lock.json`, FEX `arm64-runtime-lock.json`) is verified against pinned hashes and expected values.
7. **Provider/context:** `RuntimeLaunchContext.validate()` rejects cross-runtime driver, x87, D3D9 hash, and bottle-name mismatches; host compatibility must be supported.
8. **No fallback:** never silently substitute a different archive, release, bottle, or engine.

## 5. Change control

- Any pin/schema change requires code review (manifest + `StandardRuntime` descriptor/provider + tests) and a new archive digest/size entry where applicable.
- `preview-3.3.0-fex` source availability is unresolved (r18 patches `0014`–`0018` absent from the tag; FEX not vendored); do not distribute publicly until reviewed.
- Manifests contain no secrets, credentials, or machine-specific paths.

Related: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md) · [FEX](FEX.md) · [Rosetta](ROSETTA.md) · [Runtime Lifecycle](RUNTIME_LIFECYCLE.md) · [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md)
