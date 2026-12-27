# Build & CI Optimization Report — `feat/ci-pipeline`

**Repository:** `Ildourol/TurtleSilicon` (Tortoise Silicon Mod / Tortoise WoW)  
**Branch:** `feat/ci-pipeline` (based on `tortoise` @ `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`)  
**Last updated:** 2026-12-27

> [!WARNING]
> **No benchmark speedups are claimed.** Because this workspace runs on Windows without the macOS SDK and without authorized GitHub Actions dispatches, **all post-optimization timings, cache hit rates, and runner wait reductions are estimates pending macOS CI measurement.** Baseline figures come strictly from [BUILD_BASELINE.md](BUILD_BASELINE.md).

## 1. Executive Summary

Baseline CI on `tortoise` (`67e6a8e`, `4c29c0c`, `93adaee`) suffered from four core problems:
1. Frequent **15-minute macOS queue timeouts** triggered by automatic pushes/PRs across `macos-26`, `macos-15`, and `macos-15-intel`.
2. **Repeated downloads and fragile in-tree mutation** of Preview 3.3.0 DLLs inside `Sources/WoWSiliconSwift/Resources/Patching/`.
3. A **single concurrency group** that risked cancelling manual DMG builds on unrelated pushes.
4. **Late failures** on runner/OS mismatch and bundle layout (`52169989808` attempt 2 failed after `5m28s` at `Verify DMG contents`), causing `Post Cache SwiftPM build artifacts` to be skipped.

The `feat/ci-pipeline` branch addresses these structurally through on-demand macOS execution, archive-first SHA-256-verified caching, non-mutating DLL staging, a 12-stage DMG pipeline, separated concurrency groups, and an early arch/OS compatibility gate, while keeping `.github/workflows/release.yml` completely disabled.

## 2. Before vs After Architecture Comparison

| Dimension | Baseline (`93adaee`, *observed*) | Target Design (`feat/ci-pipeline`, *proposed / in-branch*) | Status |
|---|---|---|---|
| **Triggers** | `push` (`tortoise`, `main`, `stage*/**`, `feat/**`), `pull_request` (`tortoise`, `main`, `stage*/**`), `workflow_dispatch` (`ci-macos.yml:11-44`) | Automatic `ubuntu-latest` docs & isolation checks; macOS build/test and DMG packaging gated on explicit dispatch / narrowed triggers | Pending macOS CI |
| **Concurrency** | Single group `ci-macos-${{ github.ref }}-${{ inputs.runner \|\| 'macos-26' }}` with `cancel-in-progress: true` (`ci-macos.yml:51-53`) | Separated concurrency groups per job class; manual DMG builds not auto-cancelled by unrelated pushes | Pending macOS CI |
| **Arch / OS gate** | None before Swift build / `brew install` / archive download; `LSMinimumSystemVersion` patched to `26.5` late (`ci-macos.yml:189`) | Early arch/OS compatibility check before expensive steps (`preview-3.3.0-fex` requires `arm64` + `macOS >= 26.5`) | Pending macOS CI |
| **Wine runtime handling** | Fresh `curl` download of `WoWSilicon_3.3.0_Preview.zip` (`199,199,827` B) or `r17` tar.xz (`63,744,856` B) on every DMG dispatch (`ci-macos.yml:149-174`) | Archive-first verified cache of compressed archive (`190.0` MiB / `60.8` MiB); never cache extracted `569,826,716` B `Wine/` tree; verify size + SHA-256 on every hit | Pending macOS CI |
| **Preview DLL staging** | Copies 3 DLLs from unpacked ZIP into tracked `Sources/WoWSiliconSwift/Resources/Patching/` (`ci-macos.yml:162-167`), then into `.app` (`ci-macos.yml:201-205`) | Non-mutating staging into build-scoped directory with pinned byte-size & SHA-256 verification; leaves git source tree clean | Pending macOS CI |
| **DMG pipeline** | Single monolithic shell script (`ci-macos.yml:176-214`) | 12 explicit, auditable stages with dual SwiftPM bundle-layout probing (`$bundle/Contents/Resources/Patching` and `$bundle/Patching`) and read-only `hdiutil` verification | Pending macOS CI |
| **Cache persistence** | `Post Cache SwiftPM build artifacts` skipped when `Verify DMG contents` failed (`52169989808` attempt 2) | Separated concerns & deterministic keys reduce wasted cache churn after packaging failures | Pending macOS CI |
| **Release safety** | `release.yml` neutralized (`workflow_dispatch` only, `contents: read`, `exit 1`) | Unchanged — `release.yml` remains strictly disabled | Observed unchanged |

## 3. Concrete Improvements & Expected Impact (*Estimates Pending Measurement*)

| Improvement Area | Baseline Cost (*observed*) | Expected Directional Impact (*estimate pending macOS CI — NOT measured*) |
|---|---|---|
| **On-demand macOS CI triggers** | 4 × `15m00s–15m01s` queue timeouts on automatic push/PR runs | Eliminates unrequested queue consumption on doc-only/WIP pushes; actual wait time on manual dispatch still depends on GitHub macOS runner pool availability |
| **Archive-first verified cache** | Preview ZIP download + unpack inside `10s` (`52169989808` attempt 2, fast runner link) | Protects against upstream download flakiness and avoids storing a `569.8 MB` extracted tree (`2.86×` larger than the ZIP, `1,836` files, `14` symlinks). Wall-clock delta vs fresh download is **unmeasured** |
| **Non-mutating DLL staging** | Mutated tracked `Sources/WoWSiliconSwift/Resources/Patching/` in CI runner checkout | Zero tracked-file dirtiness; prevents accidental cross-contamination between `preview-3.3.0-fex` and `r17-rosetta` builds in a workspace |
| **12-stage DMG pipeline + dual-layout check** | `52169989808` attempt 2 failed at `Verify DMG contents` after `5m28s` | Earlier, clearer stage-level failure attribution and consistent handling of both SwiftPM resource bundle layouts (`93adaee`+) |
| **Early arch/OS gate** | Mismatched runner/channel waited through queue + build + `mingw-w64` (`58s`) | Fails in seconds once a runner starts on an unsupported OS/arch combination |
| **Separated concurrency groups** | Auto-cancellation could kill an active `5m+` DMG build | Preserves in-flight manual DMG builds while allowing redundant docs/lint runs to cancel |
| **Observability & rollback docs** | No dedicated CI baseline, rollback runbook, ADR, or audit skill | Repeatable audit via `.agents/skills/ci-pipeline-audit/SKILL.md` and documented rollback in [ROLLBACK.md](../build/ROLLBACK.md) |

> [!NOTE]
> `Ensure mingw-w64` (`58s` observed) and the dual debug+release Swift compilation (`1m12s` debug build plus release build inside `1m57s` DMG step) remain prime targets for empirical measurement once the first post-change `macos-26` run finishes.

## 4. Cache & Supply-Chain Security Guarantees

1. **SHA-256 verification is mandatory on both download and cache hit:**
   - `WoWSilicon_3.3.0_Preview.zip`: `199,199,827` B, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a`
   - `WoWSilicon-WineRuntime-r17.tar.xz`: `63,744,856` B, SHA-256 `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882`
2. **Pinned Preview DLL verification (byte size + SHA-256):**
   - `DllLoader/libDllLdr.dll`: `11,776` B, `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd`
   - `dxvk-kosmickrisp/d3d9.dll`: `20,064,716` B, `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`
   - `libSiliconPatch/vanilla/libSiliconPatch.dll`: `373,248` B, `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592`
3. **No extracted-tree caching:** Caching compressed single-file archives eliminates symlink tampering, partial-file staleness across `1,836` files, and unnecessary cache bloat.
4. **Read-only permissions & neutralized release workflow:** `ci-macos.yml` keeps `permissions: contents: read` (`ci-macos.yml:48-49`); `release.yml` remains disabled (`release.yml:1-27`) with no tag trigger and no `WoWSilicon/wowsilicon.github.io` reference.
5. **No untrusted self-hosted runner execution:** PRs never execute on self-hosted macOS hardware.

## 5. Coordination Note on Sibling Deliverables

This report documents the Worker 5 scope (ADR, baseline, optimization summary, regression forensics, rollback runbook, and `ci-pipeline-audit` skill) anchored to base commit `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`. Detailed implementation specs produced by parallel tracks (`docs/build/BUILD_ARCHITECTURE.md`, `CI_CD_AUDIT.md`, `RUNNER_COMPATIBILITY.md`, `CACHE_STRATEGY.md`, `WINE_RUNTIME_INTEGRITY.md`, `DMG_PACKAGING.md`, `BUILD_PERFORMANCE.md`, `TROUBLESHOOTING.md`, `SELF_HOSTED_RUNNER.md`) must be cross-checked by the orchestrator during final branch review before any commit or macOS dispatch.

## 6. Outstanding Approval Gates

1. **Orchestrator integration & diff audit:** Verify all `feat/ci-pipeline` edits stay within approved scope, zero production Swift regressions, and zero edits to `.github/workflows/release.yml` or `docs/migration/*` outside orchestrator ownership.
2. **Offline verification gate:** `python scripts/check-migration-docs.py`, `git diff --check`, and `git status --short` (plus shell/YAML validation where available).
3. **Independent `qa-security` review:** Confirm cache keys, non-mutating staging, read-only DMG verification, and `release.yml` invariants.
4. **Owner approval for commit, push, and first macOS CI dispatch:** Run one cold dispatch and one warm-cache dispatch on `macos-26` (`preview-3.3.0-fex`) to replace every *unmeasured* estimate in this report with real timing data.
5. **Owner M4 MacBook Air end testing:** Only after CI produces a verified unsigned test DMG + `.sha256` artifact.
6. **Public release / signing / license clearance:** Remains **blocked** pending separate fork signing identity, notarization, Sparkle keys/appcast, and verified Wine `r18` source archive availability.
