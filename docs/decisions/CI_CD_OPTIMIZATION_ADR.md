# ADR: CI/CD Optimization for Tortoise Silicon Mod (`feat/ci-pipeline`)

- **Status:** Proposed (documentation & design record for `feat/ci-pipeline`; runtime savings **unmeasured / pending macOS CI**)
- **Date:** 2026-12-27
- **Repository:** `Ildourol/TurtleSilicon`
- **Branch / Base SHA:** `feat/ci-pipeline` created from `tortoise` @ `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`
- **Template reference:** [decision.md](../migration/templates/decision.md)
- **Related:** [ADR-005](../migration/decisions/ADR-005.md), [BUILD_BASELINE.md](../reports/BUILD_BASELINE.md), [BUILD_OPTIMIZATION_REPORT.md](../reports/BUILD_OPTIMIZATION_REPORT.md), [REGRESSION_REPORT.md](../reports/REGRESSION_REPORT.md), [ROLLBACK.md](../build/ROLLBACK.md)

## Context

Tortoise Silicon Mod (product UI: **Tortoise WoW**) is developed and audited on Windows/Linux in T3 Code, compiled and packaged on GitHub Actions macOS runners, and end-tested by the owner on an M4 MacBook Air.

Baseline observations from GitHub Actions runs on `67e6a8e`, `4c29c0c`, and `93adaee` (full table in [BUILD_BASELINE.md](../reports/BUILD_BASELINE.md)) exposed five structural problems in `.github/workflows/ci-macos.yml`:

1. **Severe macOS runner queue contention:** Multiple runs triggered on every `push` to `feat/**` / `stage*/**` / `tortoise` / `main` and every `pull_request` hit 15-minute queue timeouts before starting (`52160792279` attempt 1, `52169989808` attempt 1, `52170014295`, `52170019404`, `52174515160`, `52172634340`). Run `52176350147` queued `10m05s` on `macos-15-intel` before completing debug Swift build and unit tests and moving to `mingw-w64`.
2. **Repeated uncached runtime downloads & fragile in-tree mutation:** In `ci-macos.yml:149-167`, every Preview DMG dispatch downloads `WoWSilicon_3.3.0_Preview.zip` (`199,199,827` bytes), unpacks it, copies the `569,826,716`-byte `Wine/` directory (`1,836` files, `14` symlinks), and **overwrites tracked files** under `Sources/WoWSiliconSwift/Resources/Patching/` (`DllLoader/libDllLdr.dll`, `dxvk-kosmickrisp/d3d9.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll`).
3. **Single concurrency group mixes tests and DMG builds:** `ci-macos.yml:51-53` uses `ci-macos-${{ github.ref }}-${{ inputs.runner || 'macos-26' }}` with `cancel-in-progress: true`, allowing a quick build/test run to cancel an in-flight manual DMG build (or vice versa).
4. **Late failure on incompatible runner/OS or bundle layout:** `Package.swift:8` declares `.macOS(.v14)` and `Packaging/Info.plist:30` sets `LSMinimumSystemVersion = 14.0`, while the Preview 3.3.0 ARM64/FEX runtime requires `macOS 26.5` (`arm64`, `ci-macos.yml:189,245`). Without an early architecture/OS gate, mismatched dispatches wait in macOS queues and compile before failing. Run `52169989808` attempt 2 spent `5m28s` executing before failing at `Verify DMG contents` (`8s`) because the SwiftPM resource bundle layout omitted `Contents/Resources/` (fixed in `93adaee`).
5. **Post-job cache skipped on failure:** In `52169989808` attempt 2, `Post Cache SwiftPM build artifacts` was skipped when `Verify DMG contents` failed, losing SwiftPM caches after a successful build and 196/196 test pass.

Meanwhile, `.github/workflows/release.yml:1-27` is already neutralized on the fork (`workflow_dispatch` only, `contents: read`, unconditional `exit 1`) per [ADR-005](../migration/decisions/ADR-005.md).

## Options Considered

1. **Adopt the seven-part optimization architecture on `feat/ci-pipeline` (selected).**
   - On-demand macOS CI triggers (keep fast `ubuntu-latest` docs/isolation checks automatic; gate expensive macOS builds/DMGs behind explicit dispatch or approved trigger policy).
   - Archive-first SHA-256-verified Wine runtime cache (cache the compressed archive, not the extracted `569,826,716`-byte tree).
   - Non-mutating DLL staging into a dedicated build staging directory (never mutate tracked `Sources/WoWSiliconSwift/Resources/Patching/`), verified against pinned byte sizes and SHA-256 hashes.
   - Structured 12-stage DMG pipeline with explicit checkpoints and mounted read-only verification supporting both SwiftPM bundle layouts (`$bundle/Contents/Resources/Patching` and `$bundle/Patching`).
   - Separated concurrency groups for fast docs checks, macOS build/test, and manual DMG packaging (do not auto-cancel active DMG builds due to unrelated pushes).
   - Early architecture/OS compatibility gate before expensive compilation/Homebrew/download steps.
   - Keep `.github/workflows/release.yml` disabled indefinitely.
2. **Cache the extracted `569,826,716`-byte `Wine/` directory directly.** *Rejected:* `1,836` regular files and `14` symlinks inflate archive/restore overhead, risk symlink/permission drift, require roughly 2.9× more storage than `WoWSilicon_3.3.0_Preview.zip` (`199,199,827` B) and 8.9× more than `WoWSilicon-WineRuntime-r17.tar.xz` (`63,744,856` B), and weaken single-file SHA-256 provenance verification.
3. **Skip mounted-DMG verification (`hdiutil attach ... -readonly` + `cmp`).** *Rejected:* Would have hidden the `52169989808` attempt 2 missing `libDllLdr.dll` packaging bug and could ship a broken test DMG to the owner's M4 MacBook Air. Verification only took `8s` in baseline.
4. **Lower `LSMinimumSystemVersion` for Intel / macOS 15 to run Preview 3.3.0 FEX.** *Rejected:* Preview 3.3.0 (`r18`, `arm64`, FEX `e9c1034`) explicitly declares `macOSMinimumVersion: 26.5` in its runtime metadata (`CURRENT-STATE.md`). Lowering the plist floor would mask an unsupported ABI/OS combination and cause runtime crashes. (`r17-rosetta` remains the separate `macOS 14.0+` channel.)
5. **Auto-cancel in-progress DMG builds on new commits (`cancel-in-progress: true`).** *Rejected:* Given 10–15 minute macOS queue waits, cancelling a nearly finished DMG build wastes runner capacity and delays M4 end testing.
6. **Execute untrusted or PR-triggered builds on a self-hosted macOS runner.** *Rejected:* Severe security hazard (arbitrary code execution on a persistent host, secret/keychain exposure, risk to local user bottles/game folders). Self-hosted runners require separate owner approval and strict repository/environment isolation, never automatic PR triggers.

## Decision

Implement the following design on `feat/ci-pipeline` (keeping `main`, `tortoise`, and `release.yml` untouched until explicit owner approval):

1. **On-demand macOS CI:** Automatic `ubuntu-latest` checks (`check-migration-docs.py`, `Packaging/Info.plist` identity/Sparkle check, upstream endpoint scan, 1.12.1-only check) stay fast and automatic. Expensive macOS `swift build` / `swift test` and unsigned DMG packaging run on explicit dispatch or narrowed, approved triggers to stop saturating GitHub's macOS queues.
2. **Archive-first verified cache:** Cache compressed runtime archives (`WoWSilicon_3.3.0_Preview.zip` at `199,199,827` B and `WoWSilicon-WineRuntime-r17.tar.xz` at `63,744,856` B) keyed by pinned SHA-256 and extract cleanly into `.wine-runtime/` only after verifying byte size and SHA-256. Never skip hash checks on cache hit.
3. **Non-mutating DLL staging:** Stage the three pinned Preview DLLs (`DllLoader/libDllLdr.dll`, `dxvk-kosmickrisp/d3d9.dll`, `libSiliconPatch/vanilla/libSiliconPatch.dll`) from the verified archive into a build-scoped staging path rather than overwriting `Sources/WoWSiliconSwift/Resources/Patching/`. Verify exact byte counts and SHA-256 digests:
   - `DllLoader/libDllLdr.dll`: `11,776` B, `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd`
   - `dxvk-kosmickrisp/d3d9.dll`: `20,064,716` B, `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`
   - `libSiliconPatch/vanilla/libSiliconPatch.dll`: `373,248` B, `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592`
4. **12-stage DMG pipeline:** Separate DMG creation into explicit, auditable stages (preflight/arch gate, source checkout, toolchain probe, dependency/cache restore, release binary build, audio helper build, icon build, runtime & non-mutating DLL staging, ad-hoc code signing, DMG creation, mounted read-only verification across both SwiftPM bundle layouts + SHA-256 manifest, artifact upload).
5. **Separated concurrency groups:** Split docs, macOS unit-test builds, and DMG packaging into distinct concurrency groups so quick pushes cannot cancel an active DMG build.
6. **Early architecture/OS gate:** Fail fast before downloading archives, installing `mingw-w64`, or compiling Swift if the runner architecture/OS is incompatible with the chosen `runtime_channel` (e.g., `preview-3.3.0-fex` requires `arm64` and `macOS >= 26.5`).
7. **Keep `.github/workflows/release.yml` disabled:** Retain `workflow_dispatch`-only, `contents: read`, unconditional `exit 1`. No tags, publishing, signing, notarization, or Sparkle appcast generation.

## Consequences & Tradeoffs

- **Positive (expected; *unmeasured until macOS CI executes*):**
  - Fewer wasted macOS runner minutes and lower queue pressure.
  - Clean git working trees after packaging (no accidental in-tree DLL mutation).
  - Deterministic provenance checks on every cache hit and restore.
  - Faster feedback on runner/OS mismatch and guaranteed SwiftPM cache preservation even if a later packaging step fails (subject to separate save semantics or split jobs).
- **Tradeoffs / Costs:**
  - Manual/on-demand macOS triggers mean contributors must explicitly dispatch macOS verification before merging Swift changes.
  - More workflow/script surface area to maintain and keep synchronized with upstream `WoWSilicon/WoWSilicon` CI changes.
  - Cache storage quota usage for storing compressed runtime archives (~`190.0` MiB Preview ZIP, ~`60.8` MiB `r17` tar.xz) alongside SwiftPM artifacts.
  - Re-extracting the compressed archive on every DMG job takes CPU/disk I/O (*unmeasured*; expected to trade a few seconds of extraction for strict integrity and smaller caches).
- **Open Risks:**
  - Preview 3.3.0 ZIP comes from an upstream release without a corresponding modified Wine `r18` source archive verified in-repo (see `CURRENT-STATE.md` license/provenance note).
  - Cold-runner `brew install mingw-w64` took `58s` in `52169989808` attempt 2; caching or avoiding redundant installs needs macOS CI measurement.
  - **No runtime speedup is claimed** until post-change GitHub Actions macOS runs are executed and recorded.

## Approval Gates & Revisit Triggers

| Gate | Requirement | Approver |
|---|---|---|
| **Merge `feat/ci-pipeline` → `tortoise`** | Offline checks pass (`check-migration-docs.py`, `git diff --check`, static/shell checks); `qa-security` review complete; `release.yml` diff empty; owner approves | Owner + `qa-security` |
| **First macOS CI verification run** | Dispatch `ci-macos.yml` on `macos-26` (`preview-3.3.0-fex`) after merge/approval; record actual cold and warm timings vs [BUILD_BASELINE.md](../reports/BUILD_BASELINE.md) | Owner |
| **Any self-hosted runner proposal** | Dedicated non-PR workflow, ephemeral/isolated macOS VM, zero access to live user clients/bottles, security review | Owner + `qa-security` |
| **Re-enabling `release.yml` or public distribution** | Separate fork signing identity, notarization, Sparkle keypair/feed, third-party license/source clearance per [ADR-005](../migration/decisions/ADR-005.md) | Owner + `release-docs` |

Revisit this ADR once at least one cold run and one warm-cache run of the optimized `feat/ci-pipeline` workflow complete on `macos-26` (and, if needed, `macos-15` / `macos-15-intel` for `r17-rosetta`).
