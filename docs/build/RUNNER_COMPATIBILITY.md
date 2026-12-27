# Runner Compatibility Matrix — Tortoise WoW CI

This document defines which GitHub Actions macOS runners can build, test, and package each Tortoise WoW runtime channel. Enforcement lives in `scripts/ci/check-runner-compat.sh` and executes in `.github/workflows/ci-macos.yml` before any cache restore or compilation step.

---

## 1. Official GitHub Actions macOS Runners

| Runner Label | Architecture | Notes |
|---|---|---|
| `macos-latest` (`macos-26`) | `arm64` | Current recommended Apple Silicon runner for builds, tests, and DMG packaging. |
| `macos-26` | `arm64` | Explicit pin to macOS 26 ARM64 (matches `preview-3.3.0-fex` packaging target). |
| `macos-15` | `arm64` | ARM64 runner; **deprecating August 2027**. Observed 15m01s queue timeout on run `52170014295`. |
| `macos-15-intel` | `x86_64` | Intel runner; **compat-only** (native SwiftPM tests only; cannot package `arm64` app/DMG). |
| `macos-26-intel` | `x86_64` | Intel macOS 26 runner (not exposed in dispatch dropdown; if selected externally, treated as `x86_64` compat-only). |

---

## 2. Hard Target Requirements (Unchanged)

- **App binary architecture:** `arm64` (`Makefile` invokes `swift build --arch arm64`; DMG verification enforces `lipo -verify_arch arm64`).
- **Minimum macOS version (`preview-3.3.0-fex`):** `LSMinimumSystemVersion: 26.5` (ARM64 Wine 11.13 r18 + FEX `e9c1034`).
- **Minimum macOS version (`r17-rosetta`):** `LSMinimumSystemVersion: 14.0` (matching `Package.swift` `.macOS(.v14)` and `Packaging/Info.plist`).

---

## 3. Compatibility Matrix (`scripts/ci/check-runner-compat.sh`)

| Runner Arch & macOS | Channel | Mode | `build_dmg` | Result | Behavior |
|---|---|---|---|---|---|
| `arm64`, macOS `>= 26.5` | `preview-3.3.0-fex` | `package` / `test-only` / `compat` | `true` or `false` | **Allowed** | Full native support. |
| `arm64`, macOS `26.0`–`26.4.x` | `preview-3.3.0-fex` | `package` | `true` | **Allowed (warning)** | Packaging allowed on `macos-26` hosts `< 26.5`; warns that **runtime execution requires macOS 26.5+**. |
| `arm64`, macOS `14.x`–`25.x` (`macos-15`) | `preview-3.3.0-fex` | `package` | `true` | **Rejected (exit 1)** | Cross-deployment-target packaging blocked unless `--mode compat` is explicitly passed. |
| `arm64`, macOS `14.x`–`25.x` (`macos-15`) | `preview-3.3.0-fex` | `compat` | `true` | **Allowed (warning)** | Explicit cross-deployment-target packaging; target runtime still requires macOS 26.5+. |
| `arm64`, macOS `>= 14.0` | `preview-3.3.0-fex` | `test-only` / `compat` | `false` | **Allowed (note if < 26)** | Native SwiftPM tests target macOS 14.0+, not FEX runtime launch. |
| `arm64`, macOS `>= 14.0` | `r17-rosetta` | `package` / `test-only` / `compat` | `true` or `false` | **Allowed** | Full native support for `arm64` binary & `r17` Rosetta bundle. |
| `x86_64` (`macos-15-intel`, `macos-26-intel`) | either | `package` or `build_dmg=true` | `true` | **Rejected (exit 1)** | Cannot satisfy `Makefile`'s `--arch arm64` build or DMG `arm64` verification. |
| `x86_64` (`macos-15-intel`, `macos-26-intel`) | either | `test-only` | `false` | **Rejected (exit 1)** | Standard runs require Apple Silicon (`macos-26`); pass `--mode compat` explicitly for Intel tests. |
| `x86_64` (`macos-15-intel`, `macos-26-intel`) | either | `compat` | `false` | **Allowed (warning)** | Native `x86_64` SwiftPM tests only; **not** arm64 DMG packaging, Rosetta, or FEX verification. |
| any | either | any | any | macOS `< 14.0` | **Rejected (exit 1)** | Below `Package.swift` minimum platform `.macOS(.v14)`. |
| unknown arch | either | any | any | **Rejected (exit 1)** | Unsupported host architecture. |

---

## 4. Test Overrides

For offline unit testing on Windows/Linux/other macOS versions, `scripts/ci/check-runner-compat.sh` honors two explicit environment overrides:

- `TORTOISE_FAKE_ARCH` — overrides `uname -m`
- `TORTOISE_FAKE_MACOS_VERSION` — overrides `sw_vers -productVersion`

When either override is set, the JSON report sets `"env_override_used": true` and skips local `xcodebuild`/`swift`/`i686-w64-mingw32-gcc` probes. These variables must never be set in production CI jobs.
