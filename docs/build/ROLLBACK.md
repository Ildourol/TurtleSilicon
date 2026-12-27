# CI/CD Rollback Guide — `feat/ci-pipeline`

**Repository:** `Ildourol/TurtleSilicon` (Tortoise Silicon Mod / Tortoise WoW)  
**Target branch:** `feat/ci-pipeline`  
**Clean base commit:** `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371` (`tortoise`)  
**Protected branches:** `main` (`2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`), `tortoise` (`93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`)  
**Last updated:** 2026-12-27

> [!IMPORTANT]
> **Evidence status:** This document describes rollback procedures against the observed repository state at `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371`. Rollback commands targeting GitHub Actions or macOS runners are **proposed / pending macOS CI verification** and have **not** been executed against remote branches, live user clients, or live Wine bottles.

## Non-Negotiable Safety Invariants

Before and after any rollback, confirm all four invariants:

1. **`.github/workflows/release.yml` remains disabled.** It must have no `v*.*.*` tag trigger, `permissions: contents: read`, and an unconditional `exit 1` abort job (`release.yml:1-27`). Never restore upstream `WoWSilicon/wowsilicon.github.io` publishing logic.
2. **`main` and `tortoise` remain untouched** until explicit owner approval to merge or cherry-pick.
3. **Never push tags, force-push protected branches, or publish releases.**
4. **Never touch live game folders, Wine bottles (`~/WoWSilicon`, `~/.wine`, `~/TortoiseSiliconMod`), or `~/Library/Application Support/WoWSilicon`** when testing or rolling back CI scripts.

## 1. Quick Rollback Matrix

| Scope | Trigger | Preferred Rollback Action | Risk |
|---|---|---|---|
| Entire `feat/ci-pipeline` branch (not yet merged) | Design rejected or broad regression | Abandon branch; stay on `tortoise` @ `93adaee` | Low |
| Entire `feat/ci-pipeline` branch (after merge) | Severe CI or packaging regression on `tortoise` | `git revert -m 1 <merge-sha>` on a new fix branch | Low |
| Single CI script or lock file | Script bug, bad pin, or checksum false negative | Revert only that file from `93adaee` (or prior commit) | Low |
| Workflow triggers or concurrency groups | Queue starvation or accidental auto-cancellation | Restore `.github/workflows/ci-macos.yml` trigger/concurrency block | Low |
| Wine runtime or SwiftPM cache corruption | Hash mismatch, truncated archive, stale `.build` | Bump cache key suffix/version and purge via `gh cache` (owner-approved) | Medium |
| DMG staging or DLL patch layout change | Mounted DMG missing DLLs or wrong bundle layout | Revert DMG staging block to `93adaee` dual-layout staging + `cmp` check | Low |

## 2. Full Branch Rollback (`feat/ci-pipeline`)

### Case A — Branch is unmerged (local or draft PR)

Do not rewrite `tortoise` or `main`.

```sh
git status --short
git checkout tortoise
git rev-parse HEAD
# Expected: 93adaeeadd7ad1c9f46fc51c773a5b6d9033f371
```

If an uncommitted working-tree change on `feat/ci-pipeline` must be discarded, inspect first and avoid destructive resets on shared checkouts:

```sh
git diff --stat
# Discard only specific reviewed paths after backing up any needed notes:
git restore -- <path>
```

Keep `feat/ci-pipeline` intact for forensic reference until the owner explicitly asks to delete the local or remote branch.

### Case B — Branch was already merged into `tortoise`

Never `git reset --hard` a shared branch. Create a revert branch and submit a PR:

```sh
git checkout -b fix/revert-ci-pipeline tortoise
git revert -m 1 <merge-commit-sha>
python3 scripts/check-migration-docs.py   # use `python` on Windows
git diff --check
git status --short
```

*(Push, PR creation, and merge require explicit owner approval.)*

## 3. Targeted Rollback of Scripts, Locks, and Workflow Config

### 3.1 Individual CI scripts or lock files

If `feat/ci-pipeline` adds or changes helper scripts under `scripts/ci/` or lock manifests under `Packaging/` (present on `feat/ci-pipeline`, absent at base `93adaee`):

1. Identify the offending commit:
   ```sh
   git log --oneline 93adaee..feat/ci-pipeline -- scripts/ci/ Packaging/
   ```
2. Revert only the offending commit or restore the prior file:
   ```sh
   git revert --no-commit <bad-commit-sha>
   # Or, to remove a newly added script while leaving unrelated docs intact:
   git rm <path-to-new-script>
   ```
3. Verify offline checks before committing:
   ```sh
   python3 scripts/check-migration-docs.py   # use `python` on Windows
   git diff --check
   ```

For Wine runtime lock files (`Packaging/WineRuntime/artifact-lock.json` for `r17`, SHA-256 `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882`, `63,744,856` bytes), verify the lock matches `tools/wine-runtime/restore.sh:87-96` before restoring.

### 3.2 Workflow triggers and concurrency groups

In base `93adaee`, `.github/workflows/ci-macos.yml:11-53`:
- Triggers on `push` (`tortoise`, `main`, `stage*/**`, `feat/**`), `pull_request` (`tortoise`, `main`, `stage*/**`), and `workflow_dispatch` (`runner`, `build_unsigned_dmg`, `runtime_channel`).
- Uses a single concurrency group: `ci-macos-${{ github.ref }}-${{ inputs.runner || 'macos-26' }}` with `cancel-in-progress: true`.

If separated concurrency groups or narrowed triggers on `feat/ci-pipeline` behave unexpectedly (e.g., blocking quick docs checks or failing to match dispatch inputs):

1. Restore `.github/workflows/ci-macos.yml` to base `93adaee`:
   ```sh
   git checkout 93adaeeadd7ad1c9f46fc51c773a5b6d9033f371 -- .github/workflows/ci-macos.yml
   ```
2. Note the trade-off: reverting to `93adaee` restores automatic `push` / `pull_request` macOS runs (which experienced 15-minute queue timeouts on `macos-26`, `macos-15`, and `macos-15-intel` — see [BUILD_BASELINE.md](../reports/BUILD_BASELINE.md)) and re-enables `cancel-in-progress: true` for manual DMG builds sharing a ref and runner.
3. Confirm `.github/workflows/release.yml` was not modified by comparing against `93adaee`:
   ```sh
   git diff 93adaeeadd7ad1c9f46fc51c773a5b6d9033f371 -- .github/workflows/release.yml
   ```

## 4. Runtime Cache & SwiftPM Cache Corruption Recovery

If a cached archive (`WoWSilicon_3.3.0_Preview.zip` or `WoWSilicon-WineRuntime-r17.tar.xz`) or `.build/` cache becomes corrupted or mismatched:

1. **Never disable SHA-256 verification** to work around a cache mismatch.
2. **Never restore from an unpinned extracted `Wine/` directory cache.** Base `93adaee` downloads the archive fresh and verifies SHA-256 (`ci-macos.yml:149-170`, `tools/wine-runtime/restore.sh:57-70`).
3. **Invalidate the cache safely:**
   - Bump the cache key version prefix (e.g., `spm-v2-...` or `wine-archive-v2-...`) in `.github/workflows/ci-macos.yml` so stale entries are never restored.
   - Only with explicit owner approval, delete the corrupted entry using GitHub CLI:
     ```sh
     gh cache list --repo Ildourol/TurtleSilicon
     gh cache delete <cache-id> --repo Ildourol/TurtleSilicon
     ```
4. **Re-verify pinned checksums on a clean run:**
   - `WoWSilicon_3.3.0_Preview.zip`: `199,199,827` bytes, SHA-256 `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a`
   - `WoWSilicon-WineRuntime-r17.tar.xz`: `63,744,856` bytes, SHA-256 `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882`
   - Preview DLL pins:
     - `DllLoader/libDllLdr.dll`: `11,776` B, `f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd`
     - `dxvk-kosmickrisp/d3d9.dll`: `20,064,716` B, `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`
     - `libSiliconPatch/vanilla/libSiliconPatch.dll`: `373,248` B, `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592`
5. **Local `.wine-runtime/` cleanup (if testing locally on macOS):** remove only the repository-local `.wine-runtime` directory inside the checkout, never `~/TortoiseSiliconMod` or `~/WoWSilicon`.

## 5. DMG Staging & DLL Bundle Layout Rollback

In run `52169989808` attempt 2 (`4c29c0c`), DMG verification failed because the SwiftPM resource bundle layout differed from `Contents/Resources/Patching` (see [REGRESSION_REPORT.md](../reports/REGRESSION_REPORT.md)). Commit `93adaee` fixed this in `.github/workflows/ci-macos.yml:197-205` and `:247-253` by probing both:
- `$bundle/Contents/Resources/Patching`
- `$bundle/Patching`

If a new staging helper on `feat/ci-pipeline` breaks DMG creation or mounted-DMG verification:

1. **Do not skip mounted-DMG verification (`hdiutil attach ... -readonly`) or `cmp` checks.**
2. **Do not revert below `93adaee`** — reverting to `4c29c0c` reintroduces the missing `libDllLdr.dll` failure.
3. Restore only the staging and verification steps from `93adaee`:
   - Inspect `git show 93adaeeadd7ad1c9f46fc51c773a5b6d9033f371 -- .github/workflows/ci-macos.yml`.
   - Confirm that the `Preview` channel does **not** mutate tracked files in `Sources/WoWSiliconSwift/Resources/Patching/` if keeping the non-mutating staging fix, or document explicitly if reverting to `93adaee`'s in-tree copy behavior (lines `162-167`).
4. Confirm `Tortoise WoW.app`, `CFBundleIdentifier = com.tortoisesilicon.mod`, `SUEnableAutomaticChecks = false`, empty `SUFeedURL`, and `LSMinimumSystemVersion = 26.5` (Preview) or `14.0` (`r17-rosetta`) are still enforced in the verification step.

## 6. Post-Rollback Verification Checklist

Run these checks before declaring rollback complete:

- [ ] `git status --short` shows only intended files (no stray binaries, `.dmg`, `.wine-runtime/`, or credentials).
- [ ] `git rev-parse main` equals `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (unchanged).
- [ ] `git rev-parse tortoise` equals `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371` (unless rollback was performed via PR after an approved merge).
- [ ] `.github/workflows/release.yml` still triggers only on `workflow_dispatch`, uses `contents: read`, and exits `1`.
- [ ] `python scripts/check-migration-docs.py` (Windows) or `python3 scripts/check-migration-docs.py` (macOS/Linux) exits `0`.
- [ ] `git diff --check` exits `0`.
- [ ] `Packaging/Info.plist` retains `CFBundleDisplayName = Tortoise WoW`, `CFBundleIdentifier = com.tortoisesilicon.mod`, `SUEnableAutomaticChecks = false`, empty `SUFeedURL`, and empty `SUPublicEDKey`.
- [ ] Record any macOS CI checks that remain **pending** rather than claiming runtime verification.

## Related Documents

- [CI_CD_OPTIMIZATION_ADR.md](../decisions/CI_CD_OPTIMIZATION_ADR.md)
- [BUILD_BASELINE.md](../reports/BUILD_BASELINE.md)
- [BUILD_OPTIMIZATION_REPORT.md](../reports/BUILD_OPTIMIZATION_REPORT.md)
- [REGRESSION_REPORT.md](../reports/REGRESSION_REPORT.md)
- [ADR-005 (Updater)](../migration/decisions/ADR-005.md)
