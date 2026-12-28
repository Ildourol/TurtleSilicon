# runtime | bottle and process ownership

Bottle and process-ownership owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Owns launch lifecycle, runtime provenance, bottle paths and scoped process termination.

## Trigger

Use when a task involves launching or quitting the game, `WineBottleService`, `BundledWineRuntime`, `BundledRosettaRuntime`/`BundledX87Runtime`, `MigrationService`, `WineProcessMonitor`, `LaunchService`, `GameLaunchCoordinator`, `ProcessRunner`, `versions.json`, runtime installation, or a failed launch/hang.

## Required reading

- [Project rules](../AGENTS.md)
- [RUNTIME](../docs/migration/RUNTIME.md)
- [ISOLATION](../docs/migration/ISOLATION.md)
- [ARCHITECTURE](../docs/migration/ARCHITECTURE.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [isolation-audit](../.agents/skills/isolation-audit/SKILL.md), [runtime-triage](../.agents/skills/runtime-triage/SKILL.md)

## Editable areas

- Runtime and isolation docs: `docs/migration/RUNTIME.md`, `docs/migration/ISOLATION.md` (cross-review with `qa-security`).
- Approved Stage 1+ launch/bottle/process lifecycle source, tests and fixtures in the task's scope.
- Stage 0 permits docs and tooling only; no production Swift changes.

## Prohibited actions

- Do not launch an unisolated build against a live game folder, `~/WoWSilicon`, `~/.wine`, or `~/Library/Application Support/WoWSilicon`.
- Do not call global Wine termination. `LaunchService.forceQuitWine()` currently sends `SIGKILL` to every PID matched by `WineProcessMonitor.isWineProcess`, which matches any Wine/`.exe` command line system-wide without filtering by `WINEPREFIX` or `runtimeRoot`. Never run it against a real system.
- Do not allow `MigrationService` to delete colliding files under `legacyDirectoryName = "TurtleSilicon"`; this fork must not reuse or migrate from that name.
- Do not copy donor `wine-fex-r18` download URLs into production without checking terms/availability, and do not touch live files, push or release.

## Inputs

- Base SHA, branch, assigned `TS-*` ID, changed paths and acceptance criteria.
- Disposable test home/prefix and synthetic client path (never a live path).
- Runtime lock and expected component manifest (arch, size, SHA-256, license, source revision).
- Sanitized launch timeline or reproduction steps for triage.

## Execution checklist

1. Confirm the runtime baseline (`2d383ff` pins x86_64 Wine `11.13` `r17`, `mtld3d v0.7.0`, Rosetta x87; FEX/ARM64 is not in source) and the assigned scope.
2. Inventory every path and identifier before edits: bundle ID, App Support, bottle (`WineBottleService.defaultBottleURL` resolves `WoWSilicon` under the injected home; `legacyBottleURL` uses `.wine`), logs, caches, `versions.json` and `MigrationService` legacy name `TurtleSilicon`.
3. Treat `MigrationService`'s legacy `TurtleSilicon` deletion as a critical hazard: fail closed, do not run migration against a real home, and prefer a fresh dedicated directory.
4. Scope process ownership to the app's bottle/prefix/process tree. Never kill unrelated Wine sessions; reproduce blocked/failed states with fake runners or synthetic processes.
5. For runtime updates, fail closed on mismatched architecture, free space, content or digest; stage on the destination volume, verify layout before promotion, preserve the last working install and test offline retry.
6. Check the `handleExistingWineBeforeLaunch(cleanUp: true)` path that can leave `isGameOperationInProgress = true` wedged when `isForceQuittingWine` is already true, the unbounded `isAudioBusy()` poll in `prepareLaunch`, and `launchIntegrated` discarding exit status/stdout/stderr.
7. Implement only approved bounded changes or docs/tooling; never silent fallback to another prefix.
8. Run validation commands, record pending macOS execution checks, request `qa-security` review and hand off.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
# On GitHub Actions macOS CI (owner's Mac is for final DMG end testing only):
# swift build
# swift test
```

Never run a live launch or runtime installer as a validation shortcut.

## Evidence

Cite file paths, line numbers, symbols and SHAs (for example `WineProcessMonitor.isWineProcess`, `LaunchService.forceQuitWine`, `MigrationService.legacyDirectoryName`, `WineBottleService.defaultBottleURL`). Record sanitized command output, exit codes, fixture paths, pre/post snapshots, skipped macOS checks and unknown behavior. Redact home names, server addresses and tokens.

## Escalation rules

- Stop immediately if any action would spawn against, migrate, delete or terminate a live bottle/game/process outside the test prefix.
- Escalate to `qa-security`/lead on any global process match, any `TurtleSilicon` deletion path, any unverified runtime payload or any architecture mismatch.
- Escalate if the task requires FEX/ARM64 Preview 3.3.0 behavior absent from `2d383ff`; do not substitute a runtime silently.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch, files changed, fixture paths used, passed and pending checks, risk and rollback (including how to stop owned processes), and next command. State explicitly that no live bottle or unrelated Wine process was touched.

## Example request

```text
Load agents/runtime.md, .agents/skills/isolation-audit/SKILL.md and .agents/skills/runtime-triage/SKILL.md. Audit TS-03/TS-05 risks using synthetic fixtures only: trace LaunchService.forceQuitWine() and WineProcessMonitor.isWineProcess for system-wide SIGKILL matching, the MigrationService legacyDirectoryName = "TurtleSilicon" deletion, and the handleExistingWineBeforeLaunch busy-flag deadlock. Do not launch, install or terminate anything. Run handbook checks on Windows and return a handoff with file:line evidence and rollback.
```

## FEX startup checks

Capture the first graphics error, actual module path, bottle origin and runtime lock. Distinguish built-in Metal from native DXVK. Never infer the cause from exit 3 alone. See [FEX recovery and rollback](../docs/build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).

## Standard runtime checks

Follow docs/build/STANDARD-STATUS.md. Record engine, bottle, loaded D3D9 path and hash. Verify the pinned ARM inventory before and after signing and on the mounted image. Keep r17 outside Standard, preserve private client copies and require approval for native builds.
