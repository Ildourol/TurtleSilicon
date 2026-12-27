# CI/CD Regression Report

**Repository:** `Ildourol/TurtleSilicon` (Tortoise Silicon Mod / Tortoise WoW)  
**Branch / Base SHA:** `feat/ci-pipeline` from `tortoise` @ `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`  
**Last updated:** 2026-12-27

> [!NOTE]
> **Evidence discipline:** Source diffs and line numbers are **observed** directly in git history (`67e6a8e`, `4c29c0c`, `93adaee`). Run outcomes, timings, and failure logs are **observed** from GitHub Actions runs via `gh` API. Runtime launch/in-game behavior on macOS 26.5+ remains **unverified / pending M4 end testing**.

## 1. Incident Summary Table

| Run ID | Commit | Runner | Attempt | Failure Stage | Root Cause | Fix Commit | Status After Fix |
|---|---|---|---|---|---|---|---|
| `52160792279` | `67e6a8e` | `macos-26` | 1 | Queue | `15m01s` GitHub macOS queue timeout (`19:36:57` → `19:51:58`) | Workflow trigger optimization on `feat/ci-pipeline` | Pending macOS CI |
| `52160792279` | `67e6a8e` | `macos-26` | 2 | `Run unit tests` (`194/195`) | Unconditional FEX label rename in `TroubleshootingService.swift:370` broke `TroubleshootingServiceTests.testDebugLogReportsSelectedX87Translation()` | `4c29c0c` | **Resolved** (`196/196` in `52169989808` attempt 2) |
| `52169989808` | `4c29c0c` | `macos-26` | 1 | Queue | `15m01s` GitHub macOS queue timeout (`20:54:07` → `21:09:08`) | Workflow trigger optimization on `feat/ci-pipeline` | Pending macOS CI |
| `52169989808` | `4c29c0c` | `macos-26` | 2 | `Verify DMG contents` (`8s`) | Missing `.../WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/DllLoader/libDllLdr.dll` (`cmp` failed) | `93adaee` (+ non-mutating 12-stage pipeline proposed on `feat/ci-pipeline`) | **Pending macOS CI** (`93adaee` runs queued/in progress) |
| `52170014295` | `4c29c0c` | `macos-15` | 1 | Queue | `15m01s` GitHub macOS queue timeout (`20:54:19` → `21:09:20`) | Workflow trigger optimization on `feat/ci-pipeline` | Pending macOS CI |
| `52170019404` | `4c29c0c` | `macos-15-intel` | 1 | Queue | `15m00s` GitHub macOS queue timeout (`20:54:38` → `21:09:38`) | Workflow trigger optimization on `feat/ci-pipeline` | Pending macOS CI |

---

## 2. Regression 1 — Run `52160792279` Attempt 2 (`67e6a8e`): x87 Diagnostic Label (`194/195`)

### Observed Failure
- Commit `67e6a8e` built cleanly on `macos-26` (`46s`).
- `Run unit tests` reported **`194/195` passed** (1 failure).
- Failing test: `Tests/WoWSiliconSwiftTests/TroubleshootingServiceTests.swift:75-92` (`testDebugLogReportsSelectedX87Translation`), asserting:
  ```swift
  XCTAssertTrue(result.full.contains("x87 Translation: x87sidecar (x87sidecar)"))
  ```

### Root Cause (*Observed in source*)
- `Sources/WoWSiliconSwift/Services/TroubleshootingService.swift:370` (prior to `4c29c0c`) unconditionally formatted the diagnostic line as:
  ```swift
  "  Saved x87 preference (ignored on FEX): \(settings.x87Backend.displayName) (\(settings.x87Backend.rawValue))\n"
  ```
- Under `swift test` (no bundled FEX runtime), `BundledWineRuntime.usesFEX()` is `false`, so reporting the saved Rosetta x87 preference as *"ignored on FEX"* was semantically wrong as well as breaking the existing unit test expectation.

### Fix (`4c29c0c`)
- Added `TroubleshootingService.x87Summary(saved:usesFEX:)` in `Sources/WoWSiliconSwift/Services/TroubleshootingService.swift:41-46`:
  ```swift
  static func x87Summary(saved: X87Backend, usesFEX: Bool) -> String {
      let preference = "\(saved.displayName) (\(saved.rawValue))"
      return usesFEX
          ? "x87 Translation: FEX (saved preference ignored: \(preference))"
          : "x87 Translation: \(preference)"
  }
  ```
- Wired line `377` to call `x87Summary(saved: settings.x87Backend, usesFEX: BundledWineRuntime.usesFEX())`.
- Added unit test `testFEXReportsActiveTranslationAndIgnoredPreference()` in `Tests/WoWSiliconSwiftTests/TroubleshootingServiceTests.swift:68-73`.

### Verification (*Observed*)
- Run `52169989808` attempt 2 (`4c29c0c`, `macos-26`) passed **`196/196`** unit tests in `43s` (195 existing + 1 new FEX diagnostic test).

---

## 3. Regression 2 — Run `52169989808` Attempt 2 (`4c29c0c`): Missing `libDllLdr.dll` in Mounted DMG

### Observed Failure
- Run `52169989808` attempt 2 acquired `macos-26` in `5s`, built Swift debug (`1m12s`), passed `196/196` tests (`43s`), ensured `mingw-w64` (`58s`), restored the pinned Preview runtime (`10s`), and built the ad-hoc signed DMG (`1m57s`).
- `Verify DMG contents` (`8s`) **failed** with:
  ```text
  cmp: .../Tortoise WoW.app/Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/DllLoader/libDllLdr.dll: No such file or directory
  ```
- `Post Cache SwiftPM build artifacts` was **skipped** due to the step failure.

### Root Cause (*Observed in git diff `93adaee`*)
1. Before `93adaee`, `.github/workflows/ci-macos.yml` copied the three Preview DLLs (`DllLoader/libDllLdr.dll`, `dxvk-kosmickrisp/d3d9.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll`) into `Sources/WoWSiliconSwift/Resources/Patching/` (`ci-macos.yml:162-167`), and then relied on `cp -R "$release_dir/WoWSilicon-swift_WoWSiliconSwift.bundle" ...` (`ci-macos.yml:196`) to contain them at `Contents/Resources/Patching/`.
2. Two gaps compounded:
   - `Build ad-hoc signed test DMG` did **not** explicitly stage the three Preview DLLs into the copied `.app` resource bundle after copying `WoWSilicon-swift_WoWSiliconSwift.bundle` (e.g., if SwiftPM cached/reused the bundle or laid out resources directly under `$bundle/Patching/` rather than `$bundle/Contents/Resources/Patching/`).
   - `Verify DMG contents` hardcoded `$app_path/Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching` instead of checking both SwiftPM bundle layouts.

### Fix (`93adaee`) & Hardening (`feat/ci-pipeline`)
- **Immediate fix (`93adaee`, `.github/workflows/ci-macos.yml:197-205, 247-253`):**
  - Resolves `$patches` as `$bundle/Contents/Resources/Patching`, falling back to `$bundle/Patching` if the nested directory is absent.
  - Explicitly creates parent directories and copies all three pinned Preview files into `$patches/` inside `.build/WoWSilicon.app` before ad-hoc signing and `hdiutil create`.
  - Applies the same dual-layout resolution in `Verify DMG contents` before running `cmp` on all three files.
- **Hardened design on `feat/ci-pipeline` (*proposed / pending macOS CI*):**
  - Replaces in-tree mutation of `Sources/WoWSiliconSwift/Resources/Patching/` with non-mutating build-time staging.
  - Verifies exact pinned sizes and SHA-256 digests (not just `test -s`):
    - `DllLoader/libDllLdr.dll`: `11,776` B, `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd`
    - `dxvk-kosmickrisp/d3d9.dll`: `20,064,716` B, `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`
    - `libSiliconPatch/vanilla/libSiliconPatch.dll`: `373,248` B, `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592`
  - Structures packaging as a 12-stage DMG pipeline with explicit early arch/OS gating.

### Verification Status
- **Not yet verified on macOS.** Final status snapshot of read-only runs on `93adaee`:
  - `52176350147` (`macos-15-intel`): queued `10m05s`, passed `Build package` (`2m06s`) and `Run unit tests` (`56s`) on Intel `x86_64`, moved to `mingw-w64`.
  - `52174515160` (`macos-15`): cancelled at `22:02:05Z` after `15m00s` queue timeout.
  - `52172634340` (`macos-26`): cancelled at `22:02:05Z` after `15m01s` queue timeout.
- Next required verification: one completed `macos-26` `preview-3.3.0-fex` DMG build + read-only mount check confirming all three DLLs match pinned hashes inside the mounted `.app`.

---

## 4. Synthetic Regression Test Coverage

### Existing Swift Unit Tests (*Observed in repo*)
- `Tests/WoWSiliconSwiftTests/TroubleshootingServiceTests.swift:68-73` — `testFEXReportsActiveTranslationAndIgnoredPreference()` (verifies FEX active label reports ignored saved preference).
- `Tests/WoWSiliconSwiftTests/TroubleshootingServiceTests.swift:75-92` — `testDebugLogReportsSelectedX87Translation()` (verifies non-FEX mode reports selected x87 translation verbatim).
- `Tests/WoWSiliconSwiftTests/PatchServiceTests.swift:5-16` — `testFEXListPreservesUnrelatedBytesAndNeverAddsRosetta()` (synthetic temp-dir test verifying `dlls.txt` byte preservation and CRLF handling).
- `Tests/WoWSiliconSwiftTests/PatchServiceTests.swift:18-30` — `testFEXGuardRefusesActiveLegacyDLLsWithoutEditing()` (verifies active `winerosetta.dll` and `VanillaHelpers.dll` are refused without mutating `dlls.txt`, while commented lines pass).

### Offline / Synthetic Checks on CI & Packaging
- **Observed at base `93adaee`:**
  - `python scripts/check-migration-docs.py` (handbook links, task graph, role/skill routes, `TEST-MAP.csv` integrity).
  - `Packaging/Info.plist` assertion in `ci-macos.yml:71-85` (`CFBundleDisplayName`, `CFBundleName`, `CFBundleIdentifier`, `SUEnableAutomaticChecks is False`, empty `SUFeedURL`, empty `SUPublicEDKey`).
  - Regex endpoint scan blocking `wowsilicon.github.io` and `telemetry.wowsilicon.workers.dev` in `Sources/`, `Packaging/`, `Project.swift` (`ci-macos.yml:87-94`).
  - Regex version scan blocking `BurningSilicon`, `WrathSilicon`, `2.4.3`, `3.3.5` in `Sources/` (`ci-macos.yml:96-103`).
- **Remaining gap / recommended synthetic tests (*proposed*):**
  - Mocked bundle-layout fixture covering both `Contents/Resources/Patching/` and flat `Patching/` paths without requiring macOS.
  - Negative fixture tests for wrong DLL byte size, wrong SHA-256 hash, missing `libDllLdr.dll`, and mismatched archive checksum.
  - Verification that `.github/workflows/release.yml` retains `workflow_dispatch`-only, `contents: read`, and `exit 1`.
  - These remain **pending** execution/verification on macOS CI for the full DMG path.
