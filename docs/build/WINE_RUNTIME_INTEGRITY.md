# Wine Runtime Integrity & Compliance Notes

This document records the verified integrity metadata, verification steps, licensing obligations, and open source-availability gaps for both runtime channels used by Tortoise Silicon Mod.

## Pinned Runtime Channels

| Property | `preview-3.3.0-fex` (ARM64 / FEX) | `r17-rosetta` (x86_64 / Rosetta) |
|---|---|---|
| Lock file(s) | [preview-runtime-lock.json](../../Packaging/WineRuntime/preview-runtime-lock.json) | [artifact-lock.json](../../Packaging/WineRuntime/artifact-lock.json), [runtime-lock.json](../../Packaging/WineRuntime/runtime-lock.json) |
| Release tag / revision | `Preview3.3.0` / r18 | `wine-runtime-r17` / r17 |
| Asset | `WoWSilicon_3.3.0_Preview.zip` | `WoWSilicon-WineRuntime-r17.tar.xz` |
| Archive size (bytes) | `199199827` | `63744856` |
| Archive SHA-256 | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` |
| Runtime arch | `arm64` | `x86_64` |
| Minimum macOS | `26.5` (observed in `arm64-runtime-lock.json` and `arm64-components.json`) | Conservative **`26.2`** measured in v3.2.2 DMG `bin/wine` & `bin/wineserver` (`libvulkan_kosmickrisp.dylib`: **`26.5`**; unspecified in standalone r17 lock JSON) |
| Wine commit | `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` (`wine-11.13-macos`) | `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8` (`wine-11.13-macos`) |
| FEX commit | `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6` | None |
| `mtld3d` version | `v0.13.0` | `v0.7.0` |
| DXVK / KosmicKrisp | DXVK `3.1.1`, KosmicKrisp SDK `1.4.363.0`, driver `26.2.99` | None (MoltenVK + mtld3d overlay) |

*Status distinction:* All `preview-3.3.0-fex` component values, sizes, and SHA-256s were **observed locally** in `upstream/WoWSilicon_3.3.0_Preview.app` and verified via GitHub release asset metadata reported by the orchestrator. All `r17-rosetta` values were **observed locally** in `Packaging/WineRuntime/artifact-lock.json` and `runtime-lock.json`. No macOS runtime execution was performed on Windows.

## Verification Layers

### 1. Archive Verification

Both [scripts/ci/restore-runtime.sh](../../scripts/ci/restore-runtime.sh) and [tools/wine-runtime/restore.sh](../../tools/wine-runtime/restore.sh) verify exact byte size and SHA-256 before extraction.

- `scripts/ci/restore-runtime.sh` additionally rejects symlinked archives, supports `--offline` (fail closed) and `--verify-only`, and verifies cache hits before trusting them.
- For `r17-rosetta`, the first `tar -tJf` entry must equal `.wine-runtime/`.

### 2. Symlink & Permission Preservation

- `preview-3.3.0-fex` extracts via `ditto -x -k` on macOS (falling back to `unzip -q` only with a warning on non-macOS hosts).
- **Observed symlinks in Preview3.3.0 `Contents/Resources/Wine/` (14 total):**
  - 12 command aliases in `bin/`: `msidb`, `msiexec`, `notepad`, `regedit`, `regsvr32`, `wineboot`, `winecfg`, `wineconsole`, `winedbg`, `winefile`, `winemine`, `winepath` → `wine`
  - `lib/aarch64/libfreetype.dylib` → `libfreetype.6.dylib`
  - `lib/wine/aarch64-unix/wine` → `wine.app/Contents/MacOS/wine`
- Cross-device promotion copies use `ditto` (macOS) or `cp -R -P` (POSIX) so symlinks are not dereferenced.
- Required executables (`bin/wine`, `bin/wineserver`, `bin/wowsilicon-launch` for Preview) must satisfy `-x`.
- **Windows extraction artifact note (observed locally):** On this Windows workspace, `lib/wine/aarch64-unix/libvulkan.1.dylib` is a 0-byte regular file while `lib/external/libvulkan.1.dylib` is `1,555,360` bytes with the exact SHA-256 `2f2bacd1f5d3dcc3b7103801bd9371b5b40fbe0cf68869ed419dc77ab380233c` listed in `arm64-runtime-lock.json` (1,644 of 1,646 entries matched as regular files, 1 was symlink `lib/wine/aarch64-unix/wine`, and 1 was this 0-byte entry). This is **inferred** to be a macOS symlink flattened during Windows extraction; macOS extraction via `ditto -x -k` remains required and unverified until run on a macOS runner. Do **not** weaken the hash check in `restore-runtime.sh`.

### 3. Internal Manifest & Hash Checks

- For `preview-3.3.0-fex`, `restore-runtime.sh`:
  - Checks every entry in `requiredRuntimeFiles` (rejects missing files and broken symlinks).
  - Checks every entry in `requiredLicenseEntries` (exists and non-empty).
  - Parses `share/wowsilicon/arm64-runtime-lock.json` and verifies `schemaVersion == 1`, matching `wineCommit`, matching `macOSMinimumVersion`, and **all 1,646 regular-file SHA-256 entries** listed in `.files`.
- For `r17-rosetta`, both `scripts/ci/restore-runtime.sh` and `tools/wine-runtime/restore.sh` run [tools/wine-runtime/validate.sh](../../tools/wine-runtime/validate.sh) on the **staged** directory before promoting it to `--runtime-dir`.

### 4. Pinned DLL Staging Verification (`preview-3.3.0-fex`)

When `--dll-staging-dir` is provided, `restore-runtime.sh` verifies each DLL inside the extracted archive **and** after copying to staging. Every file must be a regular file (non-symlink) matching exact size and SHA-256. Tracked `Sources/` is never modified.

| Relative Path (under `Patching/`) | Size (bytes) | SHA-256 |
|---|---:|---|
| `DllLoader/libDllLdr.dll` | `11776` | `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd` |
| `dxvk-kosmickrisp/d3d9.dll` | `20064716` | `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab` |
| `libSiliconPatch/vanilla/libSiliconPatch.dll` | `373248` | `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592` |

## Hardening Applied to `tools/wine-runtime/restore.sh`

Minimal additive hardening keeps the existing CLI (`--runtime`, `--repository`, `GITHUB_REPOSITORY`) unchanged while closing partial-extraction failure modes:

- Checks free disk space via `df -Pk` (`500000` KiB minimum) on temp and destination parent directories before extracting.
- Extracts into a sibling staging directory on the destination volume (`.wine-runtime-staging.XXXXXX`).
- Runs `validate.sh` on the staged directory **before** promoting it.
- Promotes atomically with `mv` only after validation passes, cleaning up the staging directory in the `EXIT` trap on any failure so interrupted runs do not leave a broken `.wine-runtime` blocking retries.

## Licensing & Attribution Obligations

Observed inside `Contents/Resources/Wine/share/wowsilicon/licenses/` (15 files, all listed in `requiredLicenseEntries`):

- `DXVK-LICENSE` (copyright notices observed for Philip Rebohle, Joshua Ashton, Robin Kertels, Jeffrey Ellison)
- `FEX-LICENSE` (MIT License, copyright Ryan Houdek)
- `MTLD3D-LICENSE` (copyright Alexander Theissen)
- `VulkanSDK-LICENSE.txt` (LunarG Inc. open-source notice)
- `FEX-dependencies/External/` (11 files):
  - `cephes/LICENSE`
  - `fmt/LICENSE`, `fmt/doc/LICENSE-exception`
  - `range-v3/LICENSE.txt`
  - `rpmalloc/LICENSE`
  - `tiny-json/LICENSE`
  - `unordered_dense/LICENSE`
  - `xxhash/LICENSE`, `xxhash/cli/COPYING` (**GNU GPLv2**), `xxhash/tests/bench/LICENSE`, `xxhash/tests/collisions/LICENSE`

These license files must remain intact in any packaged runtime tree.

## Known Unresolved Source-Availability Gaps

> [!WARNING]
> Do **not** publicly redistribute `preview-3.3.0-fex` binaries as a release until these source-availability gaps are resolved. Unsigned CI test artifacts for owner end-testing only.

1. **Preview3.3.0 Wine r18 modified source package not yet verified.** `arm64-runtime-lock.json` inside the Preview binary records **16** applied patches (`0001`, `0004`–`0018`), including `0014-winemac-enable-metal-layer-on-arm64.patch` through `0018-arm64-compact-pe-file-alignment.patch`. The inspected `upstream/WoWSilicon-Preview3.3.0` source tarball contains only patches `0001`–`0013`. Wine is licensed under LGPL-2.1+, so matching modified source/patches are required before public binary redistribution.
2. **FEX source not vendored.** `arm64-components.json` explicitly records `"sourceRepository": "external fex-mac checkout; not vendored"` for commit `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6`.
3. **`libDllLdr.dll` build recipe absent from Preview source.** `arm64-components.json` references `"recipe": "Packaging/DllLoader/libDllLdr-divx-entry.patch"`, which is not present in `upstream/WoWSilicon-Preview3.3.0/Packaging/`.
4. **In-game validation status (observed in `arm64-components.json`).** `arm64-components.json` lists `x87FlagForwardGameValidation: "pending user trial"` and notes macOS `26.5+` gameplay validation as pending.
5. **macOS verification pending.** All offline checks in this branch were run on Windows; `restore-runtime.sh`, `tools/wine-runtime/restore.sh`, `ditto -x -k`, and `validate.sh` remain untested on macOS until executed on a macOS runner.
