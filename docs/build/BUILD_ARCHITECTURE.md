# Build Architecture — Tortoise WoW (`Ildourol/TurtleSilicon`)

This document describes how Tortoise WoW is built, tested, packaged, and verified across Windows/Linux authoring environments and GitHub Actions macOS runners.

> **Important:** Offline checks on Windows or Linux never substitute for macOS compilation, `swift test`, or Apple Silicon runtime verification on the owner's M4 MacBook Air.

---

## End-to-End Architecture

```mermaid
flowchart LR
    A["Author & Static Checks\n(Windows / Linux / macOS)"] --> B["python scripts/check-migration-docs.py\npython scripts/ci/check-linux-static.py\npython -m unittest discover -s scripts/ci/tests"]
    B --> C["GitHub Actions: macos-26\n(arm64 Apple Silicon)"]
    C --> D["SwiftPM Debug\nswift build + swift test\n(36 test files)"]
    C --> E["SwiftPM Release\nmake build (-c release, arm64)\n+ make bin-path-release"]
    C --> F["mingw-w64 Audio Helper\nmake audio_helper\n(i686-w64-mingw32-gcc)"]
    C --> G["App Icon\nmake app_icon\n(sips + icns packer)"]
    C --> H["Wine Runtime\npreview-3.3.0-fex OR r17-rosetta\n(SHA-256 verified)"]
    E --> I["App Bundle Staging\n(.app + Sparkle.framework + Resources)"]
    F --> I
    G --> I
    H --> I
    I --> J["Bundle & DLL Verification\nmake verify_bundle\n(scripts/ci/verify-bundle-dlls.py)"]
    J --> K["Ad-hoc Sign & DMG\nCODESIGN_IDENTITY=-\n(hdiutil UDZO)"]
    K --> L["Owner's M4 MacBook Air\nEnd Testing Only"]
```

---

## SwiftPM Debug vs Release Build Duality

Tortoise WoW intentionally keeps **debug** and **release** SwiftPM builds separate under `.build/`:

| Purpose | Command | Configuration | Output / Notes |
|---|---|---|---|
| Unit tests & fast checks | `swift build` / `make test` (`swift test --build-path "$(BUILD_DIR)"`) | Debug (`-Onone`, `DEBUG`) | Enables `@testable import WoWSiliconSwift` and keeps assertions active |
| Shipped test binary | `make build` (`$(SWIFT_BUILD) -c release`) | Release (`-O`) | Used to stage `Contents/MacOS/WoWSilicon` and `Sparkle.framework` |
| Resolving release bin dir | `make bin-path-release` | Release (`-O`) | Guarantees `bundle` and CI resolve the exact same triple/path |

**Why `Makefile` uses deferred variables (`=` / `?=`):**
- `VERSION`, `BUILD_NUMBER`, `MACOS_SDK_PATH`, `MACOS_SDK_VERSION`, and `DMG_PATH` are evaluated lazily and guarded against missing `/usr/libexec/PlistBuddy` or `/usr/bin/xcrun`.
- Running `make -n`, `make build-info`, or inspecting the `Makefile` on Windows/Linux no longer invokes macOS-only tools unnecessarily.

**Why `make test` never disables tests:**
- All 36 test files under `Tests/WoWSiliconSwiftTests/` are preserved and executed on macOS runners in the debug configuration.
- Release packaging (`make bundle` / `make dmg`) consumes the release binary built with explicit `--arch arm64`, `--sdk`, and `-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker <sdk-version>` (base `r17` target).

---

## Why Incompatible Objects Cannot Be Shared Across Builds

SwiftPM object files, `.swiftmodule` files, and Clang module caches encode ABI- and compiler-specific metadata. Compiled artifacts **cannot** be reused when any of the following differ:

1. **Architecture:** `arm64` (native Apple Silicon) vs `x86_64` (Intel / Rosetta).
2. **Xcode / Swift toolchain version:** Swift module interfaces and stdlib overlays are tied to the compiler build; switching Xcode images invalidates `.build/` caches.
3. **macOS SDK version:** `--sdk` and `-platform_version` determine linked frameworks and availability checks (`LSMinimumSystemVersion` is `14.0` in base `Makefile`/`Packaging/Info.plist`, and `26.5` in the Preview 3.3.0 FEX DMG).
4. **Configuration:** Debug (`-Onone`, `@testable`, debug symbols) vs Release (`-O`, whole-module optimizations).

CI caches should therefore isolate dependency downloads (`.build/repositories`, `.build/checkouts`, `.build/artifacts`) separately from compiled build products, and key Wine runtime caches on channel + lockfile + schema version rather than sharing a single mutable cache across `r17-rosetta` and `preview-3.3.0-fex`.

---

## Why Linux / Windows Checks Cannot Run SwiftUI / AppKit Tests

The target `WoWSiliconSwift` in `Package.swift` declares:

- `platforms: [.macOS(.v14)]`
- `linkedFramework("AppKit")` and `linkedFramework("SwiftUI")`
- Binary dependency `Sparkle` (`2.9.1`, pinned in `Package.resolved`)

Because AppKit, SwiftUI, Sparkle, `PlistBuddy`, `xcrun`, `sips`, `codesign`, and `hdiutil` only exist on macOS:

- **Windows/Linux** run `scripts/check-migration-docs.py`, `scripts/ci/check-linux-static.py`, and `python -m unittest discover -s scripts/ci/tests -v`.
- **GitHub Actions macOS runners** run `swift build`, `swift test`, `mingw-w64` audio helper compilation, bundle/DLL verification, and unsigned DMG assembly.
- **Owner's M4 MacBook Air** is reserved solely for final end testing (rendering, input, cursor, audio, battery, thermals, and in-game compatibility).

---

## `mingw-w64` Audio Helper Provisioning

The Windows-side Wine audio bridge helper (`tools/wine-audio-helper/wowsilicon-audio.c`) is cross-compiled to a 32-bit PE executable (`wowsilicon-audio.exe`) and bundled at `Contents/Resources/Audio/wowsilicon-audio.exe`:

- Compiler: `AUDIO_HELPER_CC ?= i686-w64-mingw32-gcc`
- Flags: `AUDIO_HELPER_CFLAGS ?= -std=c11 -Os -s -municode` (overridable without editing `Makefile`)
- Libraries: `-lole32 -luuid -ldsound -ldxguid -lwinmm`
- On macOS CI runners, install via Homebrew if absent (`brew install mingw-w64`).

---

## Icon Generation

`make app_icon` converts `Sources/WoWSiliconSwift/Resources/Icons/turtlesilicon_icon.png` into `.build/turtle.icns`:

1. Uses macOS `sips` to resize the source PNG into 1x/2x sizes from `16x16` through `512x512@2x` (`1024x1024`).
2. Writes `Contents.json` inside `.build/turtle.iconset`.
3. Runs a temporary Python 3 script to pack the `icp4`..`ic14` chunks into the `icns` container format and removes the intermediate iconset directory.

---

## Release & Verification Boundaries

- **Base `r17-rosetta` channel:** Uses `make bundle` / `make dmg` with `validate_wine_runtime` (`tools/wine-runtime/validate.sh`) and `LSMinimumSystemVersion = 14.0`.
- **Preview `preview-3.3.0-fex` channel:** Opt-in bundle verification via `make verify_bundle RUNTIME_CHANNEL=preview-3.3.0-fex`, which delegates to `scripts/ci/verify-bundle-dlls.py` without changing the `r17` path.
- **Signing & publishing (ADR-005 / TS-02):** `CODESIGN_IDENTITY ?= -` (ad-hoc, unnotarized test DMGs only). `.github/workflows/release.yml` remains disabled, Sparkle checks/URL/key remain empty in `Packaging/Info.plist`, and `make appcast` is kept solely to preserve the inherited Makefile contract — never run it against upstream `WoWSilicon/wowsilicon.github.io`.
