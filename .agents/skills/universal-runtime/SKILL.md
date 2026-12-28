---
name: universal-runtime
description: Maintain and verify TurtleSilicon's universal on-demand FEX and Rosetta runtime architecture, manifests, downloader, extractors, import/migration, and lightweight DMG packaging.
---

# Universal On-Demand Runtime Skill

Permission class: `read-only` for audits; `writes local files` only inside approved scope.

## Core Invariants

1. **One lightweight launcher** (`Tortoise WoW`, bundle ID `com.tortoisesilicon.mod`) compiles both `FEXRuntimeProvider` and `RosettaRuntimeProvider`. Neither complete Wine runtime is bundled inside the default `lightweight` DMG.
2. **External managed storage** lives under `~/Library/Application Support/TortoiseSiliconMod/` (`Runtimes/`, `RuntimeRegistry/`, `Bottles/`, `Clients/`, `Downloads/`, `Staging/`).
3. **Pinned official manifests** (`Packaging/RuntimeManifests/*.json`, schemaVersion 2) are purely declarative — never allow shell/script execution fields.
4. **Measured macOS compatibility** (do NOT equate launcher target `.macOS(.v14)` with runtime compatibility):
   - FEX Preview 3.3.0 (`r18`): **macOS 26.5+**. Note `bin/wine` is a 240-byte bash wrapper; the real arm64 Mach-O is `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine`.
   - Rosetta v3.2.2 (`r17`): conservative **macOS 26.2+** (`bin/wine` & `bin/wineserver` Mach-O `LC_BUILD_VERSION` minos 26.2; `mtld3d.so` 15.0; `libMoltenVK.dylib` 11.0; `libvulkan_kosmickrisp.dylib` **26.5**).
5. **Security gates**: HTTPS allowlist + redirect allowlist, exact byte size + streaming SHA-256 (constant-time compare), ZIP central-directory inspection before extraction, read-only DMG mount, symlink containment, transactional staging + atomic activation, zero execution of upstream `.app` bundles, non-destructive import from existing bundles.
6. **Runtime isolation**: FEX and Rosetta never share writable Wine bottles, `d3d9.dll` binaries, loader DLLs, or shader caches. Validate `RuntimeLaunchContext` before every launch.
7. **On-demand compilation**: Never run `swift build`, `swift test`, or dispatch macOS CI without explicit user approval.

## Offline Verification Commands

```sh
python scripts/ci/validate-runtime-manifests.py
python scripts/ci/validate-optimization-registry.py
python scripts/ci/check-linux-static.py
python -B -m unittest discover -s scripts/ci/tests -v
python scripts/check-migration-docs.py
git diff --check
```

## Key Files

- Manifests: `Packaging/RuntimeManifests/{fex-preview-3.3.0-r18,rosetta-v3.2.2-r17}.json`
- Models & providers: `Sources/WoWSiliconSwift/Services/{RuntimeModels,RuntimeProvider}.swift`
- Shared services: `RuntimeDownloader.swift`, `RuntimeArchiveExtractor.swift`, `RuntimeRegistry.swift`, `RuntimeImportService.swift`, `StandardRuntime.swift`, `RosettaInstaller.swift`, `RuntimeSession.swift`
- UI: `Views/RuntimeOnboardingView.swift`, `Views/RuntimeSection.swift`
- Packaging: `scripts/ci/lightweight_payload.py`, `scripts/ci/validate-runtime-manifests.py`, `scripts/ci/package-dmg.sh`
