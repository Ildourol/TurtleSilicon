---
name: regression-review
description: "Review a single change for regressions for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Review a single change for regressions

**Permission class:** `read-only` (review/report only; no source edits).

**Owner roles:** macos-ui, qa-security (reviewer must differ from implementer).

**Trigger:** Use when independently reviewing one change or diff for regressions, failure paths, privacy issues and missing tests in Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/TESTING.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base and head SHAs, and the reviewed diff.
- Existing tests mapped to touched symbols; synthetic fixtures only.
- Hardware work requires a separately approved disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. Read `git diff --stat BASE...HEAD` and inspect existing tests for touched symbols; confirm changed files match approved scope and shared-file ownership.
2. Cover failure, cancellation and rollback paths plus a non-Turtle/non-Turtle-WoW profile (preserve upstream WoWSilicon profiles). Check stale scans/completions, busy state recovery and file preservation on interruption.
3. Check known high-risk areas when touched: `MigrationService` `TurtleSilicon` deletion, global `forceQuitWine()`/`WineProcessMonitor` scope, `ModService.writeDllsFile` order mutation, `ConfigService` encoding clobber, `user.reg` writes while `wineserver` is live, telemetry raw `realmlist` leakage, Sparkle feed and release workflow triggers.
4. Report severity, path:line, reproduction and evidence before approval; do not approve with unresolved Critical/High findings.
5. Verify handbook checks were run: `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, base/head SHA, files reviewed, findings by severity with path:line/symbol, reproduction/fixture, observed versus expected, commands and exit codes, skipped platform checks, residual risks and verdict (`approve` / `request changes` / `blocked`). State if the review was self-reviewed.

**Failure handling:** Stop if evidence is missing, user state is at risk, or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Read-only review makes no source changes. Remove only your own temporary review fixtures; if a reviewed change must be reverted, the implementer reverts the reviewed diff. Never reset a shared checkout.

**Stop conditions:** Stop on missing test evidence for a failure path, a Critical/High regression, live-user-data mutation, credential/personal-path leakage, scope/shared-file violation, or when the reviewer implemented the change (must be labelled self-review, not independent approval).

**Example invocation:** "Load regression-review and follow the TESTING playbook for the current TS task. Read git diff --stat and inspect existing tests for touched symbols; cover failure, cancellation and rollback plus a non-Turtle profile; report severity, path, reproduction and evidence before approval."
