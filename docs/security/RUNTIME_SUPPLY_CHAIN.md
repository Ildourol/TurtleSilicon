# Runtime Supply Chain

**Scope:** Integrity, provenance, licensing, and threat controls for the on-demand FEX and Rosetta runtime packages.
**Evidence status:** Controls below are **observed in source/manifests** and **offline-checked on Windows** statically; macOS runtime verification is **pending macOS CI compilation/tests** and **pending M4 hardware/in-game verification**. No runtime package is executed on Windows.

## 1. Pinned inputs

Every runtime package is pinned in [`Packaging/RuntimeManifests/`](../../Packaging/RuntimeManifests):

| Input | Pin |
|---|---|
| FEX archive | `WoWSilicon_3.3.0_Preview.zip`, **199,199,827 B**, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` |
| FEX upstream | `WoWSilicon/WoWSilicon` `Preview3.3.0` (`2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`), Wine 11.13 (`37540b5d94ac1c86e2599ef55d7f3a15e3237ce8`), FEX `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` |
| Rosetta archive | `WoWSilicon-3.2.2.dmg`, **160,097,681 B**, SHA-256 `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` |
| Rosetta upstream | `WoWSilicon/WoWSilicon` `v3.2.2` (`5276d92627f26334f6580270eabadf22361d3717`), Wine 11.13 (`37540b5d…`) |
| Per-file pins | FEX: `runtime-lock.json`, `arm64-runtime-lock.json`, helper/DLL hashes; Rosetta: lock, ICDs, D3D9, mtld3d, MoltenVK, patching DLLs |
| Launcher bounds | `minimumLauncherVersion: 0.2.0`, `maximumLauncherVersion: null` |

Pins change only through code review. There are **no automatic runtime updates**. Manifests are declarative and must not contain shell/script execution fields.

## 2. Integrity gates

1. **Archive identity before use:** exact byte size and SHA-256; fail closed on mismatch or truncation.
2. **URL allow-listing (Rosetta installer, observed):** HTTPS initial host `github.com`; redirect hosts limited to `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`, `github-releases.githubusercontent.com`; expected path prefix `/WoWSilicon/WoWSilicon/releases/download/`.
3. **Extraction safety:** reject absolute/traversal paths, escaping symlinks, and special files; allow relative symlinks only where manifest permits (`lib/wine/aarch64-unix/libvulkan.1.dylib` for FEX). Preview ZIP contains **14 relative symlinks, 0 special files** across `Wine/`'s 1,850 entries.
4. **Read-only DMG mount:** Rosetta DMG is mounted read-only (`hdiutil` path via installer) and detached on all paths; upstream `.app` is never executed.
5. **Component/stage validation:** required directories non-empty; required files exist with exact SHA-256/bytes/executable bit; Mach-O architecture and minimum OS checks (`arm64` for FEX; `x86_64` Wine modules plus `arm64` host for Rosetta); required lock JSON hashes; forbidden patching entries absent; no cross-engine loader/graphics contamination.
6. **Launch-context validation:** `RuntimeLaunchContext.validate()` rejects mixed paths, wrong driver/x87/D3D9 hash, wrong-engine bottle names, and unsupported hosts.
7. **Managed path containment:** all managed storage under `~/Library/Application Support/TortoiseSiliconMod/`; symlink components rejected (`validateManaged`).
8. **Transaction:** verify in staging before atomic promotion; keep previous verified runtime; failed activation restores current; never delete last verified copy before replacement verifies.
9. **No fallback:** no silent substitution with system Wine, another runtime, another bottle, or Apple Rosetta under FEX.
10. **Apple Rosetta 2:** never redistributed; installed only through Apple `softwareupdate` after explicit user action (no `--agree-to-license` automation). Installer also requires macOS 26.2+ for v3.2.2 Wine binaries.

## 3. Privacy, updater, and release safety

- Telemetry is neutralized (`telemetryEndpointURL = nil`, fail-closed fallback, raw `realmlist` not captured); consent prompt gated.
- Sparkle is unconfigured: empty feed/public key, `SUEnableAutomaticChecks = false`.
- `.github/workflows/release.yml` has no tag trigger and aborts immediately (`workflow_dispatch` only, `contents: read`). No pushes, tags, or releases.
- Logs redact user paths/account names and hide custom env values; debug exports remain under review.
- Runtime manifests, docs, and scripts must contain no credentials, personal paths, or game binaries.

## 4. Licensing and attribution

| Component | License / requirement |
|---|---|
| Upstream WoWSilicon | GPL-3.0 |
| Wine 11.13 | LGPL-2.1+ (modified source/patches obligations) |
| FEX | MIT |
| DXVK 3.1.1 / DXVK / d9vk | zlib/libpng |
| KosmicKrisp | MIT |
| `mtld3d v0.13.0` / `v0.7.0` | See `MTLD3D-LICENSE` / release license |
| vanilla-tweaks | MIT |
| MoltenVK (Rosetta runtime) | Apache-2.0 |
| Apple Rosetta 2 | Apple system component; **not redistributed** |

- Preview `Wine/share/wowsilicon/licenses/` contains 15 required license files (DXVK, FEX MIT, MTLD3D, VulkanSDK, and FEX dependency licenses including `xxhash/cli/COPYING` GNU GPLv2). They must remain intact in any packaged runtime tree.
- Preserve upstream GPL/MIT notices for any reused code or assets.

## 5. Open source-availability and distribution risk

> **Do not publicly redistribute `preview-3.3.0-fex` binaries as a release until these gaps are resolved.** Unsigned CI test artifacts are for owner end-testing only.

1. **FEX Preview 3.3.0 r18 modified Wine source is missing:** `arm64-runtime-lock.json` references 16 patches (`0001`, `0004`–`0018`), while the Preview 3.3.0 tag source contains only `0001`–`0013`. The release ZIP is binary-only with no matching r18 source tarball.
2. **FEX source is not vendored:** `arm64-components.json` records an external fex-mac checkout at `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6`.
3. **`libDllLdr.dll` recipe absent:** referenced `Packaging/DllLoader/libDllLdr-divx-entry.patch` is not in the Preview tag source.
4. **In-game validation pending:** `arm64-components.json` notes x87 flag forwarding gameplay validation and macOS 26.5+ gameplay validation as pending.
5. **`rosettax87` provenance gap (legacy path):** repo resources under `Sources/WoWSiliconSwift/Resources/Patching/rosettax87/` have no lock file/pinned revision in the baseline audit; Rosetta r17 manifest uses explicit hashes for its own patching payloads, but x87 helper provenance/license review remains open.
6. **Notice/source review required before public distribution.**

## 6. Threat and control summary

| Threat | Control | Status |
|---|---|---|
| Truncated/corrupted/mirror-swapped archive | Exact size + SHA-256 before use | Observed in code/scripts; installer mocks pending macOS tests |
| Malicious redirect/URL | Host allow-lists + expected path prefix | Observed in `RosettaInstaller`; tests pending |
| Zip-slip / symlink escape / special file | Path containment, symlink rules, forbidden entries, 0 special files inspected | Offline static/archive inspection; negative fixtures pending macOS tests |
| Wrong architecture/OS | Mach-O architecture/minimum-version checks; provider host checks | Manifest pins measured; Swift tests pending |
| Cross-runtime contamination | Forbidden patching entries; launch context validation | Observed in source; tests pending |
| Partial/DAMAGED install activation | Evidence-first staging + atomic swap + previous copy | Observed; interruption/kill tests pending |
| Disk exhaustion | Free-space preflight (`RosettaInstaller` 768 MiB headroom; install guidance ≥1.5 GB) | Pending macOS tests |
| Unsafe upstream app execution | Extract resources only; never execute upstream `.app` | Design/observed script behavior; macOS DMG tests pending |
| License/source noncompliance | Notices retained; source-availability gate blocks public release | Open blockers documented above |
| Unverified custom DLL | FEX blocks VanillaHelpers/WineRosetta/unprepared list; graphics hash pins | Pending M4 hardware verification |

## 7. Verification status

- **Inspected in official archive:** archive hashes/sizes, Wine inventory/symlinks, Mach-O minos, license file inventory, wrapper/hash checks.
- **Observed in source:** provider/context checks, `StandardRuntime` verification, `RosettaInstaller` URL/space/size/hash/mount gates, `validateManaged`.
- **Offline-checked on Windows:** docs/static scripts only (`python scripts/check-migration-docs.py`, static checks; no execution of Wine, Rosetta, FEX, or archives' apps).
- **Pending macOS CI compilation/tests:** manifest validation, stage verification, installer mocks, negative security fixtures, signed/mounted inventory checks.
- **Pending M4 hardware/in-game verification:** runtime launch/render/shutdown and actual loaded module provenance.

Related: [Universal Runtime Architecture](../architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Manifest](../runtime/RUNTIME_MANIFEST.md) · [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) · [Runtime Test Matrix](../testing/RUNTIME_TEST_MATRIX.md) · [Hardware Validation](../testing/HARDWARE_VALIDATION.md) · [STANDARD-STATUS](../build/STANDARD-STATUS.md) · [WINE_RUNTIME_INTEGRITY](../build/WINE_RUNTIME_INTEGRITY.md)
