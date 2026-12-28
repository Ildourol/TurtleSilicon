# Runtime Provider Contract

**Status:** Observed in source in the working tree at `dde4d33c7f8cea46dcb0aea2c62f87441b2dae53` (`RuntimeModels.swift` and `RuntimeProvider.swift` are untracked here and pending review). **Pending macOS CI compilation/tests.** No provider implementation is claimed to pass tests or run in game.

## 1. Purpose

`RuntimeProvider` isolates FEX- and Rosetta-specific behavior from the shared launcher. Shared services call the provider instead of scattering engine conditionals, and the launch path validates a single `RuntimeLaunchContext` before spawning Wine.

Source: [`RuntimeProvider.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeProvider.swift), [`RuntimeModels.swift`](../../Sources/WoWSiliconSwift/Services/RuntimeModels.swift).

## 2. Protocol surface

### Required members

| Member | Purpose | FEX value | Rosetta value |
|---|---|---|---|
| `descriptor` | Canonical pinned runtime descriptor (`StandardRuntime.RuntimeDescriptor`) | `StandardRuntime.fex` | `StandardRuntime.rosetta` |
| `channel` | Release channel | `.fexPreview` (`fex-preview`) | `.rosettaCompatibility` (`rosetta-compatibility`) |
| `manifestFilename` | Manifest resource name | `fex-preview-3.3.0-r18.json` | `rosetta-v3.2.2-r17.json` |
| `requiredSystemDependencies` | External OS components | none | `apple-rosetta-2` |
| `availableGraphicsBackends` | Supported D3D9 backends | `.d9vk`, `.mtld3d` | `.d9vk`, `.mtld3d` |
| `availableVulkanDrivers` | Supported Vulkan drivers | `.kosmicKrisp` only | `.moltenVK`, `.kosmicKrisp` |
| `supportedX87Strategies` | Permitted x87 helper strategies | `.disabled` only | `.disabled`, `.rosettaX87`, `.x87Sidecar` |
| `bottleDirectoryName` | Dedicated Wine bottle directory name | `fex-preview-3.3.0-r18` | `rosetta-v3.2.2-r17` |
| `dllLoaderSubdirectory` | Managed loader directory | `Patching/DllLoader` | `Patching/winerosetta` |
| `usesWineRosettaDLL` | Whether the loader pair requires `winerosetta.dll` | `false` | `true` |
| `requiresIsolatedClientOverlay` | Whether the engine uses a private client copy | `false` | `true` |
| `checkHostCompatibility(...)` | Validates host architecture, macOS version, and system dependencies | ARM64 + macOS ≥ 26.5 | ARM64 + macOS ≥ 26.2; reports missing Apple Rosetta 2; notes KosmicKrisp needs 26.5 |
| `effectiveVulkanDriver(saved:)` | Resolves saved driver without mutating saved preferences | Always `.kosmicKrisp` | Preserves saved driver |
| `effectiveX87Backend(saved:)` | Resolves saved x87 strategy without mutating saved preferences | Always `.disabled` | Preserves saved strategy |
| `expectedD3D9SHA256(for:)` | Expected graphics DLL hash | `GraphicsRuntime.previewHash` = `2a8f5f76…` | Per-driver r17 hash (`033cef34…` MoltenVK / `61fb0493…` KosmicKrisp) |
| `extraLaunchEnvironment()` | Engine-specific environment additions | Empty | `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1`, `DXVK_ASYNC=1` |
| `verify(stageURL:fileManager:)` | Staged runtime validation | `StandardRuntime.verifyStage` | `StandardRuntime.verifyStage` |
| `verifyGraphics(wineRoot:backend:)` | Graphics stack validation | `GraphicsRuntime.validateRuntime` | Required Rosetta graphics files exist and are non-empty regular files inside the runtime root |
| `loadManifest(from:)` | Loads and matches bundled manifest | Extension default | Extension default |
| `diagnosticsNotes(currentMacOS:)` | Redacted diagnostics notes | FEX + DXVK/KosmicKrisp/MTLD3D notes | Rosetta + Mach-O minos + Apple Rosetta notes |

### Extension defaults

- `id`, `family`, `displayName`, `releaseTag`, and `archiveFormat` derive from `descriptor`.
- `loadManifest(from:)` checks `Resources/RuntimeManifests/<filename>` and then `Resources/<filename>`, decodes `RuntimeReleaseManifest`, and requires `manifest.id == descriptor.id`. A missing or mismatched manifest returns `nil`.
- `verify(stageURL:fileManager:)` delegates to `StandardRuntime.verifyStage(stageURL, descriptor:fileManager:)`.
- `installedRoot(storageBase:)` and `rollbackRoot(storageBase:)` delegate to `StandardRuntime`.

## 3. Provider registry

`RuntimeProviders` exposes `fex`, `rosetta`, and `all`, plus `provider(id:)` and `provider(for engine:)`. Unknown runtime IDs resolve to `nil`; engine lookup maps non-`.fex` values to Rosetta.

## 4. Host compatibility rules

| Host requirement | FEX | Rosetta |
|---|---|---|
| Host CPU | Apple Silicon (`arm64`) | Apple Silicon (`arm64`) |
| Minimum macOS | **26.5** (`minimumMacOSVersion`) | **26.2** (`minimumMacOSVersion`; `minimumWineMacOSVersion`) |
| Apple Rosetta 2 | Not required; never a fallback | Required; if absent, reported in `missingSystemDependencies` (`isSupported` remains true only if macOS/arm64 pass) |
| KosmicKrisp note | Default and only driver | Available only on macOS **26.5+**; on 26.2–26.4 the provider notes to use MoltenVK or MTLD3D |
| Recommendation flag | Recommended when supported | Not recommended (compatibility/secondary runtime) |

`RuntimeSemanticVersion` compares dotted versions numerically (`26.2` < `26.5`). `RuntimeHostProbe.isARM64Host()` uses compile-time `arm64` or `sysctl hw.optional.arm64`; it does not spawn a subprocess.

## 5. Launch context invariants

`RuntimeLaunchContext.validate()` fails closed unless all of the following hold:

1. `wineRoot` and `patchingRoot` are inside `runtimeInstallRoot`.
2. `wineExecutable`, `wineserverExecutable`, `dllLoaderURL`, `libSiliconPatchURL`, and `d3d9SourceURL` belong to their expected runtime subtrees.
3. For FEX:
   - `vulkanDriver == .kosmicKrisp`
   - `x87Backend == .disabled`
   - `expectedD3D9SHA256 == GraphicsRuntime.previewHash` (`2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`)
   - bottle name does not contain `rosetta` (case-insensitive)
4. For Rosetta:
   - bottle name does not contain `fex` (case-insensitive)
   - `expectedD3D9SHA256 != GraphicsRuntime.previewHash`
5. `hostCompatibility.isSupported` is true.

`RuntimeSession.buildLaunchContext` resolves the provider, effective driver/x87, manifest path, D3D9 source, managed DLL loader, `libSiliconPatch`, cache directory (`<bottle>/graphics-cache`), provenance revision, and host compatibility, then calls `context.validate()` in universal/downloaded-runtime modes.

## 6. Non-goals and guardrails

- Providers cannot add arbitrary shell commands or unverified URLs; manifests are declarative (`RuntimeReleaseManifest`).
- Providers must never silently fall back between FEX, Rosetta, bundled Wine, or a different bottle.
- Saving a MoltenVK preference under FEX resolves at runtime to KosmicKrisp **without** rewriting saved profile preferences; switching back to Rosetta restores the saved preference.
- Rosetta's cache/x87 preferences are preserved; FEX ignores Rosetta x87 helpers and never requires Apple Rosetta 2.
- Host compatibility checks are advisory errors until enforced by `RuntimeSession.verify` and launch context validation.

## 7. Verification status

- **Observed in source:** protocol members, provider values, manifest search paths, extension defaults, registry, host compatibility logic, `RuntimeLaunchContext.validate()`.
- **Offline-checked on Windows:** static reading only.
- **Pending macOS CI compilation/tests:** Swift type-checking, provider unit tests, context invariant tests, manifest decoding tests.
- **Pending M4 hardware/in-game verification:** actual launch behavior for each provider.

Related: [Universal Runtime Architecture](UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md) · [FEX](../runtime/FEX.md) · [Rosetta](../runtime/ROSETTA.md) · [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md)
