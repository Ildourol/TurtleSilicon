# Upstream Sync

Safe procedure for keeping the fork [`Ildourol/TurtleSilicon`](https://github.com/Ildourol/TurtleSilicon) aligned with [`WoWSilicon/WoWSilicon`](https://github.com/WoWSilicon/WoWSilicon) without losing fork isolation or upstream compatibility. This is a documentation-only Stage 0 procedure; do not merge, rebase, tag or push anything without explicit approval ([AGENTS.md](../../AGENTS.md)).

Related documents: [BASELINES.md](BASELINES.md), [SOURCE-MAP.md](SOURCE-MAP.md), [CURRENT-STATE.md](CURRENT-STATE.md), [TASKS.md](TASKS.md), [templates/upstream-sync.md](templates/upstream-sync.md), [agents/upstream.md](../../agents/upstream.md), [.agents/skills/upstream-audit/SKILL.md](../../.agents/skills/upstream-audit/SKILL.md), [.agents/skills/migration-slice/SKILL.md](../../.agents/skills/migration-slice/SKILL.md).

## Current Baseline

| Ref | Commit | State at Stage 0 |
|---|---|---|
| Fork `origin/main` (`Ildourol/TurtleSilicon`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Branch `docs/migration-foundation` based here; zero drift from upstream `main` |
| Upstream `main` (`WoWSilicon/WoWSilicon`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Same commit as fork base |
| Upstream `v3.2.2` | `5276d92627f26334f6580270eabadf22361d3717` | Release tag behind current `main` by two telemetry commits |
| Donor `Tortoise v0.4.5-test.1` (`tortoise-mac`) | `74877eb9c0f27203c0455afdf661cfcf99658c8d` | External reference in the migration kit; not a Git remote of this repo |

Observed in source ([CURRENT-STATE.md](CURRENT-STATE.md), [BASELINES.md](BASELINES.md)): `2d383ff` is `3.2.2` plus two telemetry commits (`e941293`, `2d383ff`); it does **not** contain the advertised Preview 3.3.0 FEX/ARM64 Wine, mtld3d `0.13.0`, or DXVK `3.1.1` source. Re-check `Package.swift`, `Project.swift`, `Packaging/Info.plist`, `Packaging/WineRuntime/runtime-lock.json` and release notes before assuming any runtime change; never silently substitute a new release or preview for the recorded baseline.

## Remote Hygiene

Check remotes locally and redact credentials before sharing output:

```sh
git remote -v
git rev-parse HEAD
git status --short
```

Expected at Stage 0: `origin` points to `https://github.com/Ildourol/TurtleSilicon.git`; an `upstream` remote may not exist yet. Add it without embedded credentials:

```sh
git remote add upstream https://github.com/WoWSilicon/WoWSilicon.git
# or SSH: git remote add upstream git@github.com:WoWSilicon/WoWSilicon.git
```

Rules:

- Never put personal access tokens, passwords or credential-bearing URLs into remotes, docs or logs.
- Never push tags to `Ildourol/TurtleSilicon` or `WoWSilicon/WoWSilicon`: any `v*.*.*` tag triggers the inherited release workflow against upstream repositories ([RELEASE.md](RELEASE.md), `.github/workflows/release.yml:3-6,91-141`).
- Never force-push shared branches. Keep `main` (or the integration branch) linear and each fork feature in small, reversible commits.
- Record each synced upstream SHA and the exact fork commit in [BASELINES.md](BASELINES.md) and [CURRENT-STATE.md](CURRENT-STATE.md).

## Drift Checks

After `git fetch upstream --prune` (network; updates remote-tracking refs only, never the working tree), run:

```sh
git rev-parse HEAD upstream/main
git log --oneline --decorate HEAD..upstream/main     # upstream commits not in fork
git log --oneline --decorate upstream/main..HEAD     # fork commits not in upstream
git diff --stat HEAD...upstream/main                 # net upstream changes since merge base
git diff --stat upstream/main...HEAD                 # fork changes since merge base
git rev-list --left-right --count HEAD...upstream/main
```

For a pinned base/candidate comparison use resolved SHAs, not moving branch names:

```sh
git diff --stat BASE...CANDIDATE
git log --oneline BASE..CANDIDATE
git merge-base BASE CANDIDATE
```

Review categories separately instead of trusting one aggregate diff stat:

- Package/build manifests: `Package.swift`, `Package.resolved`, `Project.swift`, `Tuist/Config.swift`, `Makefile`.
- Release/packaging/CI: `Packaging/Info.plist`, `.github/workflows/`, `tools/release/`, `tools/wine-runtime/`, `docs/releasing.md`, `docs/releases/`.
- App code: `Sources/WoWSiliconSwift/AppSupport`, `Models`, `Services`, `Stores`, `ViewModels`, `Views`, `WoWSiliconSwiftApp.swift`.
- Tests: `Tests/WoWSiliconSwiftTests/` and `TEST-MAP.csv` route validity.
- Runtime assets and locks: `Packaging/WineRuntime/`, `Packaging/X87Sidecar/`, `Sources/WoWSiliconSwift/Resources/`.
- Licenses/notices and privacy/network endpoints.

Record the drift result (commits, files, runtime changes, license/privacy changes, no-change confirmation) in [BASELINES.md](BASELINES.md) before proposing any sync.

## Sync Policy — Small Patch Series, Never Auto-Merge

1. **Never auto-merge or fast-forward blindly** (`git merge upstream/main`, `git pull upstream main`, bot auto-merge, or `git rebase` of published history are not allowed as unattended actions).
2. Sync only after explicit owner approval and only on a dedicated branch/worktree, for example:

   ```sh
   # Disposable worktree only after approval
   git worktree add ../ts-upstream-sync -b sync/upstream-<shortsha> <fork-base>
   ```

3. Bring upstream changes in as a **small patch series** of reviewed slices (cherry-pick selected commits, or a reviewed merge restricted to named files/categories). Each slice must be independently revertible (`git revert <sha>`), compile on macOS, and keep fork invariants intact.
4. Prefer one slice per concern: (a) build/tooling, (b) upstream services/bug fixes, (c) upstream tests, (d) UI, (e) release/runtime files only after security/license review. Never bundle unrelated runtime asset bumps or release workflow changes with app fixes.
5. Upstream changes that conflict with fork decisions are **rejected or adapted**, not accepted by default:
   - No restoration of `MigrationService` `legacyDirectoryName = "TurtleSilicon"` deletion behavior.
   - No global `forceQuitWine()` termination across all Wine processes.
   - No re-enabling upstream telemetry destination/fallback or upstream Sparkle feed/key.
   - No re-enabling upstream tag-triggered publishing to `WoWSilicon/wowsilicon.github.io` or upstream `DOWNLOAD_URL_PREFIX`.
   - Keep `dlls.txt` order, `Config.wtf` encoding preservation, and copy-on-write safety.
   - Keep `VanillaHelpers.dll` disabled by default and Stage 5 graphics deferred.
6. Never change pinned runtime assets (`Wine`, `mtld3d`, DXVK, x87sidecar, winerosetta) implicitly through a merge. Treat lock/manifest/binary changes as a separate reviewed task with provenance, checksum, architecture and license audit ([RUNTIME.md](RUNTIME.md), [SECURITY-LICENSING.md](SECURITY-LICENSING.md)).
7. Never delete, rename or regress upstream profile handling for **Vanilla, TBC, WotLK and Non-WoW** clients when adapting Turtle-focused changes. Inspect `Sources/WoWSiliconSwift/Models/GameVersion.swift`, `Services/ConfigService.swift`, `Services/ModService.swift`, `Tests/WoWSiliconSwiftTests/ModelCompatibilityTests.swift`, `GenericD3D9ProfileTests.swift` and `GraphicsBackendTests.swift`; keep upstream tests passing alongside fork tests.
8. Run all applicable checks on macOS: docs check, `swift build`, `swift test` (including `TortoiseSiliconMigrationTests` after import), isolation audit, and smoke checks on a disposable account. Update [TEST-MAP.csv](TEST-MAP.csv) review notes if upstream tests/functions change; keep the checker's 105-route invariant valid or update the checker in a reviewed change.
9. Independent review by `qa-security` (reviewer != implementer) before merging the sync branch. Record command evidence, exit codes and skipped checks in the PR/handoff.
10. No release action, version bump or tag as part of a sync. `tools/release/set_version.sh` is not run in Stage 0.

## Conflict Resolution Procedure

1. **Freeze inputs**: record fork base SHA, target upstream SHA, and list of upstream commits (`git log --oneline BASE..TARGET`) in the task or sync note. Confirm clean `git status --short`.
2. **Reproduce in a disposable worktree** (never directly on `main`, never against a live game folder or real bottle).
3. **Triage each conflicted file by owner/category** (manifest, service, UI, test, release/runtime, docs). For each conflict:
   - Read both sides and the merge base (`git show :1:path`, `:2:path`, `:3:path` or `git diff BASE TARGET -- path`).
   - Preserve the fork invariant (isolation, safe lifecycle, privacy, licensing, disabled upstream endpoints) and upstream bug fixes/features that are compatible.
   - Keep the change minimal and add/adjust a regression test on synthetic fixtures.
   - For runtime/binary/manifest conflicts, stop and audit provenance/checksum/license first; do not pick a side by default.
4. **Verify**:
   - `python3 scripts/check-migration-docs.py` (or `python` on Windows) and `git diff --check`.
   - On macOS: `swift build`, `swift test` (and optional parity/Tortoise tests), targeted manual checks on a disposable account.
   - Search for reintroduced hazards: `rg -n "telemetry\\.wowsilicon|wowsilicon\\.github\\.io|PAGES_REPO_TOKEN|TurtleSilicon|forceQuitWine|user\\.reg" Sources Packaging .github tools`.
5. **Document**: record conflicts, rejected upstream changes and reasons in the sync PR and in [BASELINES.md](BASELINES.md) / [CURRENT-STATE.md](CURRENT-STATE.md). Never claim upstream parity for rejected changes.
6. **Rollback**: each slice is a separate commit that can be reverted; the disposable worktree/sync branch can be deleted without touching `main` or user data. Never force-push a branch that others may have based work on.

## Concrete Example Dry Run (Observed Stage 0, No Merge)

Goal: audit what changed between upstream release `v3.2.2` (`5276d92627f26334f6580270eabadf22361d3717`) and the fork's base `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`, and verify zero drift against `origin/main`. This dry run was executed with local objects only; no network fetch, merge, tag or push.

```sh
git log --oneline 5276d92627f26334f6580270eabadf22361d3717..2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e
# 2d383ff Restore efficient live telemetry heartbeat
# e941293 Add cached period and version telemetry reports

git diff --stat 5276d92627f26334f6580270eabadf22361d3717 2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e
#  tools/telemetry-worker/schema.sql |   2 +
#  tools/telemetry-worker/worker.js  | 132 ++++++++++++++++++++++++++++++++------
#  2 files changed, 114 insertions(+), 20 deletions(-)

git diff --stat 2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e origin/main
# (empty: zero drift between fork base and upstream main at Stage 0)

git rev-parse HEAD origin/main
# 2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e
# 2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e
```

Interpretation for the sync decision:

- Upstream delta since `v3.2.2` is limited to the telemetry worker (`tools/telemetry-worker/worker.js` and `schema.sql`); no Swift app, packaging, runtime or test changes in that range. No upstream sync action is required for the fork base, and nothing is merged automatically.
- When upstream later advances, repeat with `git fetch upstream --prune`, then `git log --oneline HEAD..upstream/main` and `git diff --stat HEAD...upstream/main`, record the result in [BASELINES.md](BASELINES.md), and propose a small reviewed patch series under "Sync Policy" above.
- If the telemetry worker is intentionally kept out of fork releases, ensure any upstream pull does not reintroduce upstream telemetry endpoints or deploy workflows; fork defaults must remain fail-closed ([SECURITY-LICENSING.md](SECURITY-LICENSING.md)).
