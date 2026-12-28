---
name: runtime-triage
description: "Investigate a failed launch or hang for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Investigate a failed launch or hang

**Permission class:** `read-only` (sanitized log/report inspection; reproduction against real bottles or hardware `needs separate authorization`).

**Owner roles:** runtime, macos-ui (cross-review with qa-security).

**Trigger:** Use when investigating a failed launch, hang, stuck busy state, silent exit, login timeout or leftover process in Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/RUNTIME.md), [ARCHITECTURE.md](../../../docs/migration/ARCHITECTURE.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA/pinned revision, sanitized repro steps and fake-runner fixtures where possible.
- No live client or bottle access without separate authorization on a disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. Capture sanitized timestamps from preflight to exit and record the effective runtime (at `2d383ff`: x86_64 Wine `11.13` r17, `mtld3d v0.7.0`, Rosetta; not Preview 3.3.0 FEX/ARM64). Redact home names, account names, server addresses and tokens.
2. Separate no-spawn from early exit and from login timeout. Check `launchIntegrated` (currently discards exit status and stdout/stderr) and preflight blocking reasons.
3. Check lifecycle hazards: `handleExistingWineBeforeLaunch(cleanUp: true)` can permanently leave `isGameOperationInProgress = true` if `isForceQuittingWine` is already true; `prepareLaunch` polls `isAudioBusy()` without a timeout; `WineProcessMonitor.isWineProcess` matches system-wide and `LaunchService.forceQuitWine()` sends `SIGKILL` to all matched PIDs.
4. Reproduce with a fake runner and ensure `Play` returns with an actionable message and idle state. Verify no `MigrationService` `legacyDirectoryName = "TurtleSilicon"` deletion occurs.
5. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, SHA, sanitized timeline (timestamps, states, exit categories), effective runtime/version evidence, fake-runner fixture/output, commands, exit codes, observed versus expected, skipped macOS/live checks, suspected root cause and rollback. Never include raw user paths, credentials or server values.

**Failure handling:** Stop if evidence is missing, user state is at risk or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Terminate only fake/test processes you started and delete only your own temporary fixtures. Restore any tracked docs from the reviewed pre-edit diff; never reset a shared checkout or touch a live bottle/process.

**Stop conditions:** Stop on any process outside the test prefix, any global Wine termination request, live bottle/client access, unredacted logs, missing sanitized timeline, or unlimited retry/hang reproduction risk.

**Example invocation:** "Load runtime-triage and follow the RUNTIME playbook for TS-05. Capture sanitized timestamps from preflight to exit, separate no-spawn from early exit and login timeout, check the isGameOperationInProgress deadlock, isAudioBusy poll and global forceQuitWine() kill, and reproduce with a fake runner so Play returns an actionable message. Show the evidence."

## FEX startup checks

Capture the first graphics error, actual module path, bottle origin and runtime lock. Distinguish built-in Metal from native DXVK. Never infer the cause from exit 3 alone. See [FEX recovery and rollback](../../../docs/build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).

## Standard runtime checks

Follow docs/build/STANDARD-STATUS.md. Record engine, bottle, loaded D3D9 path and hash. Verify the pinned ARM inventory before and after signing and on the mounted image. Keep r17 outside Standard, preserve private client copies and require approval for native builds.
