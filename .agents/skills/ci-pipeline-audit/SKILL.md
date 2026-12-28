---
name: ci-pipeline-audit
description: "Audit GitHub Actions macOS CI, caching, runtime pins, DMG staging, and rollback readiness for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Audit CI/CD pipeline, caching, and DMG packaging

**Permission class:** `read-only` (no git pushes, tags, workflow dispatches, cancellations, reruns, or production code edits).

**Owner roles:** qa-security (cross-review with lead and release-docs).

**Trigger:** Use when auditing `.github/workflows/ci-macos.yml`, `.github/workflows/release.yml`, Wine runtime archive/DLL pins, SwiftPM/runtime cache keys, concurrency groups, arch/OS gates, DMG staging/verification scripts, or CI rollback readiness on `Ildourol/TurtleSilicon`.

**Prerequisites:**

- Read [AGENTS.md](../../../AGENTS.md), [CI_CD_OPTIMIZATION_ADR.md](../../../docs/decisions/CI_CD_OPTIMIZATION_ADR.md), [ROLLBACK.md](../../../docs/build/ROLLBACK.md), and [BUILD_BASELINE.md](../../../docs/reports/BUILD_BASELINE.md).
- Identify the target branch, base commit SHA, and whether you are auditing offline (Windows/Linux) or reviewing completed GitHub Actions macOS run logs.
- Never assume offline static checks verify macOS runtime behavior, Metal/DXVK rendering, or Apple Silicon performance.

**Ordered procedure:**

1. **Check repository & safety invariants.** Verify `git status --short`, current branch, and base SHA. Confirm `.github/workflows/release.yml` has **no** `v*.*.*` tag trigger, uses `permissions: contents: read`, and exits `1` unconditionally (see [release.yml](../../../.github/workflows/release.yml)). Confirm no active `wowsilicon.github.io` or `telemetry.wowsilicon.workers.dev` endpoint exists in `Sources/`, `Packaging/`, or `Project.swift`.
2. **Audit triggers, permissions, and concurrency.** In [ci-macos.yml](../../../.github/workflows/ci-macos.yml), verify permissions are minimal (`contents: read`), expensive macOS jobs are protected against queue starvation (on-demand dispatch or approved triggers), and fast docs checks, macOS tests, and manual DMG builds do not share an auto-cancelling concurrency group.
3. **Audit early architecture/OS gating.** Verify that `preview-3.3.0-fex` requires `arm64` and `macOS >= 26.5`, while `r17-rosetta` targets `macOS 14.0+`. Confirm incompatible runner/channel combinations fail before downloading archives, installing `mingw-w64`, or compiling Swift.
4. **Audit archive-first cache and checksum pins.** Confirm caches store compressed single-file archives (not the extracted `569,826,716`-byte `Wine/` tree with `1,836` files and `14` symlinks) and enforce **both** exact byte size and SHA-256 verification on download and cache restore:
   - `WoWSilicon_3.3.0_Preview.zip`: `199,199,827` B, `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a`
   - `WoWSilicon-WineRuntime-r17.tar.xz`: `63,744,856` B, `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882`
5. **Audit non-mutating DLL staging & dual SwiftPM bundle layout.** Confirm CI does not silently mutate tracked `Sources/WoWSiliconSwift/Resources/Patching/` files. Confirm staging and read-only mounted DMG verification (`hdiutil attach ... -readonly`) handle both `$bundle/Contents/Resources/Patching` and `$bundle/Patching` and verify all three pinned Preview DLLs (`DllLoader/libDllLdr.dll`, `dxvk-kosmickrisp/d3d9.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll`).
6. **Audit observed run timings without fabricating claims.** Record queue wait time separately from runner execution time. Flag skipped post-cache steps and any unmeasured metrics explicitly. Compare regressions against [REGRESSION_REPORT.md](../../../docs/reports/REGRESSION_REPORT.md) and [BUILD_OPTIMIZATION_REPORT.md](../../../docs/reports/BUILD_OPTIMIZATION_REPORT.md).
7. **Audit rollback & self-hosted runner boundaries.** Verify rollback steps exist in [ROLLBACK.md](../../../docs/build/ROLLBACK.md) and confirm no PR-triggered job targets self-hosted macOS runners without explicit approval and strict isolation.
8. **Run offline checks.** Run `python scripts/check-migration-docs.py` (Windows) or `python3 scripts/check-migration-docs.py` (macOS/Linux), `git diff --check`, and `git status --short`.

**Evidence format:** Report branch/SHA, file:line citations, workflow permissions/triggers/concurrency findings, checksum verification matrix, queue vs execution table (separating *observed*, *inferred*, *proposed*, *pending macOS CI*, and *unmeasured*), rollback gaps, commands/exit codes, and verdict (`pass` / `request-changes` / `blocked`).

**Failure handling:** Stop if `release.yml` has an active tag/publish trigger, a checksum check is bypassed, an unapproved self-hosted PR runner is detected, or tracked game/bottle paths are touched. Preserve evidence and report the first failing check.

**Rollback:** Read-only audit; do not edit code or dispatch runs. For CI changes under review, follow [ROLLBACK.md](../../../docs/build/ROLLBACK.md).

**Stop conditions:** Stop on any request to push tags, dispatch/cancel/rerun remote workflows without approval, run `make release` / signing / notarization, disable SHA-256 verification, skip mounted-DMG verification, or weaken `LSMinimumSystemVersion` for Preview 3.3.0 FEX.

**Example invocation:** "Load ci-pipeline-audit and review `feat/ci-pipeline` against `93adaee`. Verify `release.yml` stays disabled, check archive-first SHA-256 pins and non-mutating DLL staging across both SwiftPM bundle layouts, separate queue wait from execution time, and report offline check exit codes with verdict."

## Standard runtime checks

Follow docs/build/STANDARD-STATUS.md. Record engine, bottle, loaded D3D9 path and hash. Verify the pinned ARM inventory before and after signing and on the mounted image. Keep r17 outside Standard, preserve private client copies and require approval for native builds.
