# Upstream Integration Ledger

**Snapshot:** Tracked on `feat/0.2.0-dll-manager` (base `98132396fdb0ede798ad5d1786bc51c21b410672` + V3.0 full-archive version-lock updates) and verified official upstream release archives. **No pushes, tags, releases, or upstream app execution occurred.**
**Evidence labels:** *Observed in source*, *inspected in official archive*, *offline-checked on Windows*, *pending macOS CI compilation/tests*, *pending M4 hardware/in-game verification*.

## 1. Upstream references

| Reference | Repository / ref | Immutable SHA | State / notes |
|---|---|---|---|
| Fork target | `Ildourol/TurtleSilicon`, `feat/0.2.0-dll-manager` | Working tree at `dde4d33c7f8cea46dcb0aea2c62f87441b2dae53` | Local changes in progress; no push |
| Fork default | `Ildourol/TurtleSilicon`, `tortoise` | — | Historic audit references `7901e91b…`; verify before basing work |
| Historic `main` | `Ildourol/TurtleSilicon` / upstream `main` | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Same commit as upstream `Preview3.3.0` tag |
| Upstream Rosetta tag | `WoWSilicon/WoWSilicon` `v3.2.2` | `5276d92627f26334f6580270eabadf22361d3717` | Release preparation commit |
| Upstream FEX tag | `WoWSilicon/WoWSilicon` `Preview3.3.0` | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Lightweight tag identical to `main` and `v3.2.2 + 2 telemetry commits` |
| Upstream r17 runtime tag | `WoWSilicon/WoWSilicon` `wine-runtime-r17` | `4e2f96df328abfb8a3d3a2d104e203e249f9b715` | Publishes standalone `.tar.xz` (legacy CI reference; V3.0 uses self-contained `WoWSilicon-3.2.2.dmg`) |
| Donor `tortoise-mac` | `Ildourol/tortoise-mac` `v0.4.5-test.1` | `74877eb9c0f27203c0455afdf661cfcf99658c8d` | Distribution/parity research reference (ExeSignatureGate, shader cache isolation) |
| Reference `octomac` | `noinstances/octomac` `v0.1.17` | `248bb41d4a55b19e7f24dbe4821784ef4a42a564` | Distribution/patch research reference (`OPT-EXE-003` binary patches disabled/incompatible for 7272) |

Between `v3.2.2` and `Preview3.3.0`: **2 commits**, both telemetry-worker-only (`tools/telemetry-worker/schema.sql`, `worker.js`); **zero Swift/packaging/build/runtime differences**. The upstream `upstream/WoWSilicon-Preview3.3.0/` source tree was reported in [CURRENT-STATE](../migration/CURRENT-STATE.md) as **159/159 files byte-for-byte identical (LF-normalized) to `main` (`2d383ff`)**.

## 2. Official release assets and archives

| Asset | Tag | Bytes | SHA-256 | Use / verification |
|---|---|---:|---|---|
| `WoWSilicon_3.3.0_Preview.zip` | `Preview3.3.0` | 199,199,827 | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | FEX r18 official full archive. Extracted `Wine/`: `569,826,716` B regular + `127` B symlink targets = `569,826,843` B across `1,835` regular + `15` relative symlinks (`2,083` total ZIP entries); `Patching/`: `27,144,355` B (`7` regular files). **Inspected in official archive.** |
| `WoWSilicon-3.2.2.dmg` | `v3.2.2` | 160,097,681 | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` | Rosetta r17 package. Actual DMG Mach-O minos inspected: `bin/wine` 26.2, `bin/wineserver` 26.2, `mtld3d.so` 15.0, `libMoltenVK.dylib` 11.0, `libvulkan_kosmickrisp.dylib` 26.5. **Inspected in official archive.** |
| `WoWSilicon-WineRuntime-r17.tar.xz` | `wine-runtime-r17` | 63,744,856 | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` | Legacy standalone r17 tarball in `Packaging/WineRuntime/artifact-lock.json`; not the on-demand DMG source. |
| `WoWSilicon-Preview3.3.0.tar` | source snapshot | 22,056,960 | `bf635f1fb6c76e95589899f05bb398b7f512ce11255559b9ed7d6f1abfda79d9` | Local upstream reference only; lacks r18 patches/FEX source. |

## 3. Runtime component provenance matrix

| Dimension | FEX `fex-preview-3.3.0-r18` | Rosetta `rosetta-v3.2.2-r17` |
|---|---|---|
| Upstream release | `Preview3.3.0` (`2d383ff…`) | `v3.2.2` (`5276d92…`) |
| Revision | 18 | 17 |
| Host requirement | arm64, macOS **26.5+**, no system dependency | arm64 host + x86_64 Wine, macOS **26.2+**; Apple Rosetta 2 required; KosmicKrisp needs **26.5** |
| Wine | 11.13, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` | 11.13, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` |
| Translation | FEX `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` (external, not vendored) | Apple Rosetta 2 (not redistributed) |
| `bin/wine` | 240 B bash wrapper `5df1faee…` → inner wine Mach-O 71,408 B arm64 `e17ca748…` | x86_64 Wine binary, Mach-O minos 26.2 |
| `mtld3d` | `v0.13.0` | `v0.7.0` |
| Graphics | DXVK `3.1.1` `2a8f5f76…` (20,064,716 B) + KosmicKrisp `26.2.99`; no MoltenVK ICD | `d9vk` `033cef34…` (3,399,680 B) + KosmicKrisp `61fb0493…` (7,843,840 B); MoltenVK default |
| x87 | `disabled` only | `disabled`, `rosettax87`, `x87sidecar` |
| Loader | `Patching/DllLoader/libDllLdr.dll` (11,776 B, `f7ac6193…`) | `Patching/winerosetta/libDllLdr.dll` (17,408 B, `ff9955bd…`) + `winerosetta.dll` (11,264 B, `6178fac1…`) |
| Client isolation | Disposable client copy (`requiresIsolatedClientOverlay: false`) | Private overlay under `Clients/rosetta-v3.2.2-r17/<sha256(profileID)>/` |
| Licensing | GPL-3.0 upstream; LGPL-2.1+ Wine; MIT FEX/KosmicKrisp; zlib/libpng DXVK; MTLD3D; MIT vanilla-tweaks | GPL-3.0 upstream; LGPL-2.1+ Wine; Apache-2.0 MoltenVK; MIT KosmicKrisp; zlib/libpng DXVK/d9vk; MTLD3D; MIT vanilla-tweaks |
| Source availability | **Gap:** r18 binary ZIP has 16 patches referenced (`0001`, `0004`–`0018`) vs `0001`–`0013` in tag; FEX not vendored; DllLoader recipe absent | DMG verified; manifest notes Apple Rosetta 2 not redistributed; `rosettax87` provenance gap tracked separately |

## 4. Integrated / pending in this fork

| Item | Status | Evidence |
|---|---|---|
| Identity `Tortoise WoW`, bundle `com.tortoisesilicon.mod`, App Support `TortoiseSiliconMod`, telemetry/Sparkle neutralized, `MigrationService` no-op | Committed earlier on branch (no macOS verification claim) | [CURRENT-STATE](../migration/CURRENT-STATE.md) |
| Isolation paths, snapshots, logs under `TortoiseSiliconMod` | Committed earlier; pending macOS tests | [CURRENT-STATE](../migration/CURRENT-STATE.md) |
| Dual-runtime manifests (`fex-preview-3.3.0-r18.json`, `rosetta-v3.2.2-r17.json`) | Tracked in Git + extended with V3.0 version-lock inventory (`pinnedSymlinkTargets`, `guestArchitectures`, `requiredLicenseEntries`, `signingRequirement`, `recoverySources`, exact `lib/aarch64` & `lib/external` & `x87` pins, flat Rosetta `Patching` path); **inspected in official archives** | `Packaging/RuntimeManifests/` |
| `RuntimeModels.swift`, `RuntimeProvider.swift` (`FEXRuntimeProvider`, `RosettaRuntimeProvider`, registry, launch context & manifest parity validation) | Tracked in Git; **observed in source**, **pending macOS CI compilation/tests** | `Sources/WoWSiliconSwift/Services/` |
| `StandardRuntime` multi-runtime storage/verify/activate/rollback/equivalence + `RosettaInstaller` macOS 26.2/atomic staging/x87 SHA verification | Tracked in Git; pending CI/tests | `StandardRuntime.swift`, `RosettaInstaller.swift`, [STANDARD-STATUS](../build/STANDARD-STATUS.md) |
| `RuntimeSession` engine switching, private Rosetta client overlay, inner `wine.app` verification stamp | Tracked in Git; pending CI/tests | `RuntimeSession.swift` |
| `RuntimeOnboardingView.swift` runtime UI | Tracked in Git; pending review/tests | `Sources/WoWSiliconSwift/Views/` |
| Generic `RuntimeDownloader` / `RuntimeArchiveExtractor` / `RuntimeRegistry` / `RuntimeImportService` | **Tracked in Git; Wine/Patching subtree symlink guard & setuid/setgid rejection hardened in V3.0; pending macOS CI compilation/tests.** | [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) |
| Optimization preservation registry (32 entries), parity fixes (`OPT-CPU-003`, `OPT-CPU-007`, `OPT-GFX-005`, `OPT-DLL-001/002/003/005`, `OPT-EXE-001`, `OPT-DISPLAY-001`, `OPT-POWER-001`), `PerformanceProfile`, `OptimizationDiagnostics`, five-way M4 template | **Implemented offline; validated with Python checks and `tree_sitter_swift` AST; pending macOS CI & M4 hardware verification.** | [Optimization Registry](../performance/OPTIMIZATION_REGISTRY.md), [Parity Report](../performance/ROSETTA_AND_UPSTREAM_PARITY.md) |
| Lightweight packaging channel (`lightweight`) + `universal-runtime` marker | Default channel tracked in Git (`docs/build/LIGHTWEIGHT_PACKAGING.md`, `scripts/ci/package-dmg.sh`, `Makefile`, `ci-macos.yml`), **pending macOS CI build/mount verification** | [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md) |
| Graphics fix at `6ccd9d7` binding FEX to `2a8f5f76…` + KosmicKrisp checks | Committed; **pending macOS CI tests and M4 hardware/in-game verification** | [TROUBLESHOOTING](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface) |
| Universal runtime documentation set (13 docs) | Created in this slice; **offline-checked on Windows** only | [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md), [ADR-007](../decisions/ADR-007-universal-on-demand-runtime.md) |
| M4 hardware validation | **Pending**; no results recorded | [Hardware Validation](../testing/HARDWARE_VALIDATION.md) |

## 5. Upstream claims vs verified state

| Upstream claim / assumption | Verified state |
|---|---|
| Preview 3.3.0 source contains FEX/ARM64 Wine/mtld3d 0.13.0/DXVK 3.1.1/macOS 26.5 | **False for Git source.** Tag source matches `v3.2.2` plus 2 telemetry commits; those components exist only in the binary ZIP. Do not derive runtime behavior by merging upstream source. |
| Preview requires deleting previous Wine bottle | Upstream recommendation only; fork keeps separate bottles and never deletes user data automatically. |
| Launcher `.macOS(.v14)` means r17 runs on macOS 14+ | **False.** Actual v3.2.2 DMG `bin/wine`/`bin/wineserver` minos **26.2**; KosmicKrisp 26.5. |
| Preview full ARM64/FEX stack is redistributable as-is | **Blocked pending source/license review.** Modified Wine r18 source/patches and FEX source availability unresolved. |
| Builds from `upstream/main` include FEX | **No.** Both `Preview3.3.0` and `main` point to `2d383ff` without FEX source. |

## 6. Open items and review gates

1. Resolve r18 modified source/patches, FEX source, DllLoader recipe, and notices before any public redistribution.
2. Independent review of untracked/modified runtime code and lightweight packaging scripts; no claims until reviewed.
3. macOS CI: `swift build`, `swift test` (including 27 new runtime cases), manifest validation, lightweight DMG build/mount inventory, legacy channel checks as approved.
4. M4 hardware: both runtimes, both renderers, nine-DLL trial, switching/rollback/offline failures, loaded D3D9 path/hash, disk/battery/thermal evidence.
5. Confirm lightweight DMG size by measurement (estimate only: 10–40 MB).

Related: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Provider Contract](../architecture/RUNTIME_PROVIDER_CONTRACT.md) · [FEX](../runtime/FEX.md) · [Rosetta](../runtime/ROSETTA.md) · [Runtime Supply Chain](../security/RUNTIME_SUPPLY_CHAIN.md) · [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md) · [STANDARD-STATUS](../build/STANDARD-STATUS.md) · [CURRENT-STATE](../migration/CURRENT-STATE.md)
