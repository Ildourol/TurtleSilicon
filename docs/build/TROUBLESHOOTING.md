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

## FEX startup failure with VK_KHR_surface

Turtle 1.18.1 build 7272, macOS 26.6, Wine 11.13 r18 FEX, MTLd3D 0.13.0. Reported DXVK 1.10.3-20230507-async followed by missing VK_KHR_surface, DxvkError and exit 3. Other DLLs reached initialization. No evidence identifies a custom DLL as the cause. Exit 3 alone is nonspecific.

### Evidence and limits

At 73317497afd4ef94129456a9d83cd95916f71484 the supplied tag source and fork defaulted to MoltenVK (Models/GameVersion.swift:159,228). PatchService.swift:227-248 selected Patching/d9vk for that preference. LaunchService.swift:214-221,764-771 allowed an absent MoltenVK manifest and omitted the driver assignment. Direct DXVK launches request native d3d9=n. An existing DLL next to the executable can supply the renderer, and the launcher itself could install that same older binary. Neither the log nor a filename identifies the loaded path. Compare the client hash and Wine module load trace before assigning provenance.

The supplied Preview app has only KosmicKrisp_icd.json. Static inspection of Wine/bin/wowsilicon-launch found VK_DRIVER_FILES and VK_ICD_FILENAMES. This establishes available components, not execution order. The fork still launches Wine directly. Preview helper FEX tuning was not copied without verified values. The extracted Windows tree has a zero-byte lib/wine/aarch64-unix/libvulkan.1.dylib entry. The lock expects the hash of lib/external/libvulkan.1.dylib. Verify the resolved link on the packaged Mac, never substitute the Windows extraction.

| Native client DLL, all PE i386 | SHA-256 |
|---|---|
| Inherited D9VK with the reported version string | 033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e |
| Repository KosmicKrisp resource | 61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa |
| Preview r18 KosmicKrisp resource required for FEX | 2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab |

At 6ccd9d7b5c1913a50c6124d1a199b415283eac2c see Services/GraphicsRuntime.swift:19,69,86 (validateRuntime, check, install), Services/BundledWineRuntime.swift:75 (driverAssignments), Services/WineOutputClassifier.swift:64 and ViewModels/MainDashboardViewModel.swift:1104 (repairGraphics). Paths relative to Sources/WoWSiliconSwift. FEX resolves a saved MoltenVK selection to KosmicKrisp without modifying the saved Rosetta preference. Both selectors point to the same bundled ICD. The launcher checks the runtime lock hash, component availability and native DLL pins. CI still verifies the runtime archive and staged DLLs independently. Source-only builds with the inherited KosmicKrisp resource must fail FEX validation.

### Recovery and verification

1. Close the game and Wine. Keep the original bottle and client. Use a disposable client copy and a separate fresh FEX bottle. Do not migrate a Rosetta registry, copy system DLLs or change dlls.txt. Record the original client hash with shasum -a 256 d3d9.dll in the game folder.
2. In the corrected build select Graphics > DXVK > Repair Graphics and confirm. Only the graphics DLL is targeted. A differing original is preserved beside it as d3d9.dll.backup-UUID. Check the installed hash against the Preview row. Re-export shortcuts. Avoid a full client repatch for this error.
3. On Apple Silicon verify the manifest target, Vulkan loader link, actual module paths, world entry, rendering, restart and all nine mods. If Vulkan still fails, select MTLD3D and confirm. This requests Wine built-in d3d9=b and checks the Metal components. Existing patch integrity gates still apply. No automatic retry. Test this path separately. Neither renderer is gameplay-verified yet.
4. To roll back, quit Wine, move the replacement aside and copy the matching backup back as d3d9.dll. Verify its original hash. If absent originally, move the new file aside. Restore the earlier app and its matching isolated bottle and re-export shortcuts. To undo the source change revert 6ccd9d7 on a clean branch.
