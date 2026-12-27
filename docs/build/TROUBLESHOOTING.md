# Build & CI Troubleshooting

Known failures, root causes, and recovery procedures for Tortoise WoW macOS CI builds and DMG packaging.

## Quick Triage Matrix

| Symptom | Likely Cause | Action |
|---|---|---|
| Job waits in `Queued` and fails without running steps | Hosted macOS runner capacity/acquisition timeout | Retry later or verify runner label; not a code failure |
| `cmp: .../WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/...: No such file or directory` | SwiftPM CLI flat bundle layout (`<bundle>/Patching`) vs Xcode layout | Ensure `verify-bundle-dlls.py` layout resolution + staging is active |
| `Ambiguous dual Patching layout detected` | Both `Contents/Resources/Patching` and `Patching` exist | Clean `.build/` and rebuild; never bypass |
| `TroubleshootingServiceTests` fails expecting selected x87 translation | Unconditional rename hiding saved preference | Verify commit `4c29c0c` or newer |
| `swift build --arch arm64` fails on `macos-15-intel` | Intel runner cannot satisfy arm64-only build/lipo assumptions | Use `macos-26` (native Apple Silicon) |
| `mingw-w64` step hangs or times out | Slow Homebrew auto-update / bottle fetch | Check network/mirror, set `HOMEBREW_NO_AUTO_UPDATE=1`, or re-run |
| `Info.plist` / upstream endpoint check fails | Reintroduced `WoWSilicon` identity, active Sparkle, or upstream URL | Fix in `Packaging/Info.plist` / `Sources/`; never weaken CI gates |

---

## 1. Runner Queue Timeouts vs Build Failures

- **Observed event:** Run `#52157615348` failed to acquire a hosted macOS runner.
- **How to distinguish:** Check whether the `swift-build-and-test` job ever executed `Check out repository` and `Show toolchain versions`. If zero steps ran, the failure is runner availability — not a compiler, test, or packaging regression.
- **Recovery:** Re-dispatch manually when capacity frees up, or switch temporarily only to another **Apple Silicon** runner label. Do not change code to work around queue delays.

## 2. Run `52169989808` Attempt 2 — DLL Layout Failure

- **Observed error (commit `4c29c0c`, `macos-26`):**
  - All 196 Swift unit tests passed.
  - DMG was built and mounted, then `Verify DMG contents, identity, and SHA-256` failed with:
    ```text
    cmp: .../tortoise-dmg-check.eg4mP0/Tortoise WoW.app/Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/DllLoader/libDllLdr.dll: No such file or directory
    ```
- **Root cause:** SwiftPM CLI builds on macOS can emit a **flat** resource bundle (`<bundle>/Patching/...`) rather than an Xcode-style `<bundle>/Contents/Resources/Patching/...`. Before `93adaee`, the workflow hardcoded `Contents/Resources/Patching` and did not explicitly stage the pinned DLLs into the `.app` resource bundle before signing and DMG creation.
- **Hardened fix:**
  - `scripts/ci/verify-bundle-dlls.py --mode resolve-layout` detects either layout, fails closed if **both** or **neither** exist, and rejects symlinks.
  - `scripts/ci/package-dmg.sh` stages pinned DLLs into the resolved `Patching/` path (without mutating `Sources/`), then runs `--mode pre-sign`, `--mode post-sign`, and `--mode mounted-dmg` verification gates so layout or hash errors fail **before** signing and `hdiutil` compression.

## 3. Run `#52160792279` Attempt 2 — x87 Diagnostic Test Mismatch

- **Observed event (commit `67e6a8e`):** Built successfully and passed `194/195` tests. `Tests/WoWSiliconSwiftTests/TroubleshootingServiceTests.swift:84` expected the saved x87 translation, while `Sources/WoWSiliconSwift/Services/TroubleshootingService.swift:370` had unconditionally replaced it with FEX wording.
- **Resolution:** Fixed in commit `4c29c0c` via `TroubleshootingService.x87Summary(saved:usesFEX:)`, reporting active FEX alongside the ignored saved preference. All 196 tests passed on `macos-26` in run `52169989808` attempt 2.

## 4. Intel Runner (`macos-15-intel`) `--arch arm64` Errors

- Tortoise WoW targets Apple Silicon (`arm64` native launcher, `lipo -verify_arch arm64`, `preview-3.3.0-fex` ARM64/FEX runtime with `LSMinimumSystemVersion: 26.5`).
- Running the Preview DMG pipeline on `macos-15-intel` can fail during `swift build --arch arm64` linking, `lipo`, or runtime validation. Always prefer `macos-26` (native Apple Silicon) for builds and DMG packaging.

## 5. Corrupt Cache Recovery

Symptoms: unexpected SwiftPM checkout errors, stale binary products, missing `Sparkle.framework`, or SHA-256 mismatch in restored runtime files.

Recovery steps:
1. In GitHub Actions, delete the affected `spm-macOS-...` cache entry in **Actions → Caches** (or bump the cache key if caused by a dependency layout change).
2. On a self-hosted runner or local macOS environment, remove only workspace build/cache directories:
   ```sh
   rm -rf .build .wine-runtime
   ```
3. Never delete a live user's `~/TortoiseSiliconMod`, `~/WoWSilicon`, `~/.wine`, or `~/Library/Application Support/`.
4. Re-run runtime restoration and verify SHA-256 against the pinned lock file.

## 6. `mingw-w64` Slow `brew update` / Audio Helper Failure

- `make audio_helper` requires `i686-w64-mingw32-gcc` to compile `tools/wine-audio-helper/wowsilicon-audio.c`.
- On fresh macOS runners, `brew install mingw-w64` can trigger a slow Homebrew metadata update or large dependency fetch.
- Checks & mitigation:
  - Verify availability first: `command -v i686-w64-mingw32-gcc && i686-w64-mingw32-gcc --version | head -n 1`.
  - Use `HOMEBREW_NO_AUTO_UPDATE=1 brew install mingw-w64` when Homebrew already has a recent index.
  - Do **not** skip `wowsilicon-audio.exe`: both pre-sign and mounted-DMG gates require `Contents/Resources/Audio/wowsilicon-audio.exe`.

## 7. Sparkle, Identity, and Isolation Check Failures

Both `docs-and-static` and `package-dmg.sh` enforce:
- `CFBundleDisplayName` = `Tortoise WoW`
- `CFBundleName` = `Tortoise WoW`
- `CFBundleIdentifier` = `com.tortoisesilicon.mod`
- `SUEnableAutomaticChecks` = `false`
- `SUFeedURL` = `""` (empty)
- `SUPublicEDKey` = `""` (empty)
- `LSMinimumSystemVersion` = `26.5` (`preview-3.3.0-fex`) or `14.0` (`r17-rosetta`)
- Zero active references to `wowsilicon.github.io` or `telemetry.wowsilicon.workers.dev` in `Sources/`, `Packaging/`, or `Project.swift`.

If any check fails, fix the source/plist regression. Do not relax or bypass the assertions.

## 8. Post-Sign / Mounted-DMG Integrity Failures

- **`codesign --verify --deep --strict` failed:** Inspect `codesign -dvvv` and confirm no unsigned nested helper or modified resource was written after `codesign-app`.
- **`verify-bundle-dlls.py` failed in `post-sign` or `mounted-dmg`:** Compare the failing DLL's path, size, and SHA-256 reported on `stderr` against `Packaging/WineRuntime/preview-runtime-lock.json`. Never weaken the lock or skip verification.
- **Preview contamination in `r17-rosetta`:** Remove `DllLoader/libDllLdr.dll` from the staging source/bundle and rebuild from a clean `.build/` directory.

## 9. Rollback Pointers

- **Historic baseline:** `main` remains untouched at `2d383ff` (matches upstream `WoWSilicon/WoWSilicon` `main` / `Preview3.3.0` tag).
- **Last known test-passing candidate prior to DMG layout fix:** `4c29c0c` (196/196 tests passed on `macos-26`; DMG verification fixed starting at `93adaee`).
- **Publishing safety:** Keep `.github/workflows/release.yml` disabled. Never push `v*.*.*` tags or publish to `WoWSilicon/wowsilicon.github.io`.
- **Reverting a bad DMG artifact:** Do not distribute failed/unverified artifacts; re-run `workflow_dispatch` from the last clean commit SHA and compare `.dmg.sha256` + `build-manifest.json` before M4 end testing.
