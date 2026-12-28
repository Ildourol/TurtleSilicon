# DMG Packaging & Staged Verification

Tortoise WoW packages unsigned (ad-hoc signed, unnotarized) test DMGs through a reusable, fail-closed 12-stage script: [package-dmg.sh](../../scripts/ci/package-dmg.sh), backed by the Python 3.9+ stdlib verifier [verify-bundle-dlls.py](../../scripts/ci/verify-bundle-dlls.py).

> **Default packaging channel (V3.0):** The default channel is **`lightweight`** ([LIGHTWEIGHT_PACKAGING.md](LIGHTWEIGHT_PACKAGING.md)) — no Wine runtime bundled, verified by `scripts/ci/lightweight_payload.py`, `scripts/ci/validate-runtime-manifests.py`, and `scripts/ci/validate-optimization-registry.py`. `preview-3.3.0-fex` and `r17-rosetta` below are opt-in integration channels only. Ad-hoc signing (`CODESIGN_IDENTITY="-"`) produces an **unnotarized** test DMG for end testing on Apple Silicon. Never treat it as a signed public release or run `make dmg`/`make release` against upstream targets.

## 12-Stage Pipeline

| # | Stage | Purpose | Fail-Closed Check |
|---|---|---|---|
| 1 | `validate-runtime` | Validate restored `.wine-runtime` | `bin/wine` & `bin/wineserver` executable; Preview requires `arm64-runtime-lock.json` + `preview-runtime-lock.json`; `r17-rosetta` runs `tools/wine-runtime/validate.sh` |
| 2 | `validate-dll-source` | Validate `--dll-source-dir` before building | `verify-bundle-dlls.py --mode source` checks every `dllResources` entry size/SHA-256 (or checks no Preview contamination for `r17-rosetta`) |
| 3 | `build-artifacts` | Build app, audio helper, and icon | `make build audio_helper app_icon`; queries matching `--show-bin-path` |
| 4 | `construct-app-bundle` | Assemble `.app` skeleton | Copies `Packaging/Info.plist`, sets `LSMinimumSystemVersion` (`14.0` lightweight launcher / `26.5` Preview / `26.2` r17 Wine Mach-O), binary, `Sparkle.framework`, resource bundle |
| 5 | `stage-resources` | Stage pinned DLLs & runtime | Calls `resolve-layout`, copies pinned DLLs into the resolved `Patching/` path (no mutation of `Sources/`), copies Wine runtime, audio helper, `turtle.icns` |
| 6 | `pre-sign-verify` | **Gate 1 (before signing & DMG)** | Verifies `Info.plist` identity/Sparkle/`LSMinimumSystemVersion`, `lipo -verify_arch arm64`, runtime locks/executables, audio helper, and `verify-bundle-dlls.py --mode pre-sign --write-manifest` |
| 7 | `codesign-app` | Strip xattrs & sign `.app` | `xattr -cr`, `codesign --force --deep --sign <identity>` (default `-`, recorded as `ad-hoc-unnotarized`) |
| 8 | `post-sign-verify` | **Gate 2 (after signing)** | `codesign --verify --deep --strict` + `verify-bundle-dlls.py --mode post-sign --manifest <pre-sign-manifest>` |
| 9 | `create-dmg` | Stage & compress DMG | Stages `Tortoise WoW.app` + `/Applications` symlink, builds HFS+ `UDZO` image via `hdiutil create` |
| 10 | `checksum-dmg` | Emit portable SHA-256 | Writes `<dmg>.sha256` with **basename-only** filename for portable `shasum -a 256 -c` |
| 11 | `verify-mounted-dmg` | **Gate 3 (independent mounted image)** | Mounts `-nobrowse -readonly` into `mktemp -d` with cleanup `trap`, re-verifies `Info.plist`, `lipo`, `codesign --verify --deep --strict`, runtime, audio helper, and `verify-bundle-dlls.py --mode mounted-dmg --manifest` |
| 12 | `emit-manifest` | Emit structured metadata | Writes `--manifest-json` with commit, branch, runner label, channel, DMG size/SHA-256, verified DLL hashes, runtime metadata, UTC timestamp |

## Why Three DLL Verification Gates Exist

SwiftPM CLI builds on macOS can emit a **flat** resource bundle (`WoWSilicon-swift_WoWSiliconSwift.bundle/Patching/...`) instead of an **Xcode-style** bundle (`.../Contents/Resources/Patching/...`). Prior to commit `93adaee`, run `52169989808` attempt 2 built and compressed the entire DMG before failing at the mounted-DMG `cmp` step because it assumed the Xcode-style layout.

Each gate catches a distinct class of failure:

1. **Pre-sign (`--mode pre-sign`):** Fails **before** signing and expensive `hdiutil` compression if a DLL is missing, empty, a symlink, wrong size/SHA-256, mismatched against `--source-dir`, or placed in the wrong/ambiguous layout.
2. **Post-sign (`--mode post-sign`):** Confirms `xattr -cr` and `codesign --force --deep` did not strip, alter, or corrupt any staged DLL relative to the pre-sign manifest.
3. **Mounted DMG (`--mode mounted-dmg`):** Independently mounts the final compressed `.dmg` read-only and verifies that `cp -R`, HFS+ imaging, and `UDZO` compression preserved the exact bundle layout, signature, and DLL bytes users will actually download.

The layout resolver (`--mode resolve-layout`) is strictly **fail-closed**:
- If **both** `Contents/Resources/Patching` and `Patching` exist → aborts (ambiguous dual layout).
- If **neither** exists → aborts and prints subdirectories inside the bundle for diagnostics.
- If **either** path component is a symlink or non-directory → aborts.
- If **exactly one** exists → prints its exact path to stdout.

## Lock Schema Support

`verify-bundle-dlls.py` reads `dllResources` from `Packaging/WineRuntime/preview-runtime-lock.json` and supports both shapes:

- **Array of objects:** `[{"relativePath": "DllLoader/libDllLdr.dll", "sizeBytes": 123, "sha256": "<64-hex>"}, ...]`
- **Object map:** `{"DllLoader/libDllLdr.dll": {"sizeBytes": 123, "sha256": "<64-hex>"}, ...}`

Path traversal (`..`), absolute paths, backslashes, symlinks, non-regular files, empty files, and duplicate entries are rejected unconditionally. Never bypass a failed DLL integrity check.

## Compression & Artifact Upload Rationale

- **DMG image format (`UDZO`):** `hdiutil create -fs HFS+ -format UDZO` already applies zlib compression to the disk image blocks.
- Use default artifact compression pending an upload benchmark on the same verified UDZO image.

## Usage

Preview the pipeline safely on any OS (no macOS tools invoked):

```sh
bash scripts/ci/package-dmg.sh \
  --channel preview-3.3.0-fex \
  --runtime-dir .wine-runtime \
  --dll-source-dir .build/preview-dlls \
  --output-dir .build/release-archives \
  --metrics-json .build/ci-metrics.json \
  --manifest-json .build/build-manifest.json \
  --dry-run
```

Run on macOS (GitHub Actions or dedicated Apple Silicon runner):

```sh
bash scripts/ci/package-dmg.sh \
  --channel preview-3.3.0-fex \
  --runtime-dir "$PWD/.wine-runtime" \
  --dll-source-dir "$DLL_SOURCE_DIR" \
  --output-dir "$PWD/.build/release-archives" \
  --codesign-identity "-" \
  --runner-label "macos-26" \
  --metrics-json "$PWD/.build/ci-metrics.json" \
  --manifest-json "$PWD/.build/build-manifest.json"
```

## Output Schemas

### Build Manifest (`--manifest-json`)

| Field | Description |
|---|---|
| `schemaVersion` | Integer (`1`) |
| `commitSha`, `branch` | Git HEAD SHA and branch name |
| `runnerLabel` | CI runner identifier (e.g., `macos-26`) |
| `channel` | `lightweight` (default), `preview-3.3.0-fex`, or `r17-rosetta` |
| `appName`, `bundleIdentifier` | `Tortoise WoW` / `com.tortoisesilicon.mod` |
| `minimumMacOSVersion` | `14.0` (lightweight launcher), `26.5` (Preview), or `26.2` (r17 Wine Mach-O; KosmicKrisp `26.5`) |
| `codesignIdentity`, `signingStatus` | Identity string and `ad-hoc-unnotarized` / `signed-unnotarized` |
| `dmgFilename`, `dmgBytes`, `dmgSha256` | Output archive metadata |
| `bundleLayout`, `patchingRelativePath` | `flat` (`Patching`) or `xcode` (`Contents/Resources/Patching`) |
| `verifiedDlls` | Map of `relativePath` → `{sizeBytes, sha256}` |
| `runtimeMetadata` | `runtimeRevision`, `wine`, `mtld3d`, `fex` extracted from the runtime lock |
| `builtAtUtc` | ISO-8601 UTC completion timestamp |

### Metrics JSON (`--metrics-json`)

Records `schemaVersion`, `channel`, `runnerLabel`, overall `status` (`passed` or `failed`), `totalDurationMs`, `recordedAtUtc`, and a `stages` array containing `{stage, status, durationMs}` for each executed stage (written from the `EXIT` trap so failed runs still report timing).
