# Build Performance & Baseline Metrics — Tortoise WoW CI

All timings strictly distinguish **queue wait** (waiting for an available GitHub-hosted runner) from **execution time** (commands running inside the runner). Unmeasured values are explicitly marked `not measured / unavailable` — no timings are estimated or fabricated as measurements.

---

## 1. Observed Baseline: Run `52169989808` Attempt 2 (`4c29c0c`, `macos-26`)

Run `52169989808` is the most complete measured `macos-26` execution prior to `feat/ci-pipeline`:

| Phase / Stage | Duration | Notes |
|---|---:|---|
| Queue wait — Attempt 1 | 15m01s (cancelled) | Timed out waiting for a `macos-26` runner. |
| Queue wait — Attempt 2 | 5s | Fast pickup on retry. |
| Swift compile (`swift build`, debug) | 1m12s | Cold/prior cache key without Xcode/Swift version. |
| Unit tests (`swift test`) | 43s | 196/196 tests passed. |
| Audio helper toolchain (`mingw-w64`) | 58s | Unconditional `brew install mingw-w64` (included Homebrew auto-update). |
| Wine runtime restore (`preview-3.3.0-fex`) | 10s | Uncached download + SHA-256 check + extraction (`199,199,827` B ZIP). |
| App bundle & DMG packaging | 1m57s | Included release build, audio helper, icon, signing, and UDZO DMG creation. |
| DMG mount & content verification | 8s | Failed on `cmp` due to SwiftPM bundle layout (`Patching/` vs `Contents/Resources/Patching/`); addressed in `93adaee` and centralized in `package-dmg.sh`. |
| Artifact upload | not measured / unavailable | Skipped because verification failed. |
| **Total runner execution (observed)** | **5m28s** | Excludes Attempt 1 queue timeout and Attempt 2's 5s queue wait. |

---

## 2. Pinned Runtime Archive Sizes (Verified)

| Channel | Archive Asset | Archive Size (B) | Archive SHA-256 | Extracted Size |
|---|---|---:|---|---|
| `preview-3.3.0-fex` | `WoWSilicon_3.3.0_Preview.zip` | `199,199,827` | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `Wine/`: `569,826,716` B (1,836 regular files, 14 symlinks) |
| `r17-rosetta` | `WoWSilicon-WineRuntime-r17.tar.xz` | `63,744,856` | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` | not measured / unavailable |

---

## 3. Optimizations Applied on `feat/ci-pipeline`

| Optimization | Expected Effect (qualitative; **not yet measured on macOS CI**) |
|---|---|
| Label/dispatch gating for macOS job | Prevents ordinary dev pushes from consuming macOS runner minutes or creating queue contention. |
| Pre-flight `check-runner-compat.sh` | Fails fast in seconds on incompatible runner/channel combinations before cache restore or compilation. |
| Stronger SwiftPM cache key + split restore/save | Caches `.build/repositories`, `.build/checkouts`, and `.build/artifacts` keyed on OS, arch, Xcode, Swift, `Package.swift`, and `Package.resolved`. Saves even if a later test/DMG verify step fails (gated on `swift build` success). |
| Verified original runtime archive cache (`.cache/wine-runtime`) | Avoids repeated downloads of the `199.2 MB` (`190.0 MiB`) Preview ZIP / `63.7 MB` (`60.8 MiB`) r17 tarball while keeping SHA-256 validation on every run. Caches only the compact original archive, never the `569.8 MB` (`543.4 MiB`) extracted `Wine/` tree. |
| `HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1` for `mingw-w64` | Avoids spending most of the 58s install step refreshing Homebrew metadata; keeps one fallback retry if formula metadata is absent. |
| Artifact upload | Keep default compression until a controlled comparison of level 0 and default on identical DMG bytes measures duration and size. |
| Separate concurrency groups | Stops dev pushes from cancelling active `package` or `compat` jobs (and vice versa). |

---

## 4. Planned Post-Merge Measurement Checklist

Once `feat/ci-pipeline` runs on `macos-26`, compare `build-report.json` against the `52169989808` baseline:

1. **Cold `package` run (`preview-3.3.0-fex`):** record SwiftPM cache `miss`, runtime cache `miss`, `mingw-w64` install time, compile/test/packaging/verification/upload times, and DMG size/SHA-256.
2. **Warm `package` run (`preview-3.3.0-fex`):** record SwiftPM cache `hit`, runtime cache `hit`, and delta in total execution time.
3. **Queue wait tracking:** record GitHub Actions API `created_at` → `started_at` separately from execution time; do not fold queue wait into build duration regressions.
4. **Corrupt cache drill:** verify `restore-runtime.sh` reports `corrupt-fallback` and produces a verified DMG without failing silently.

---

## 5. Pending / Unmeasured Metrics

- Post-change `feat/ci-pipeline` macOS compile, test, runtime restore (cache hit & miss), `mingw-w64` (no-auto-update), packaging, verification, and upload timings: **pending first macOS CI dispatch**.
- `r17-rosetta` extracted `Wine/` directory size and full CI packaging time: **not measured / unavailable**.
- End-to-end M4 MacBook Air launch, rendering, input, battery, and thermal soak measurements: **not measured / unavailable** (owner hardware end testing only).
