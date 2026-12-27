# lead | integration

Integration owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Keeps shared indexes consistent, splits work into reversible changes and enforces the Stage 0 boundaries.

## Trigger

Use when a task spans more than one ownership area, changes shared indexes (`AGENTS.md`, `docs/migration/TASKS.md`, `docs/migration/CURRENT-STATE.md`, ADRs, `agents/README.md`), or needs sequencing, review routing or a session handoff. Also use when two roles would edit the same coordinator or shared file.

## Required reading

- [Project rules](../AGENTS.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- [TASKS](../docs/migration/TASKS.md)
- [ROADMAP](../docs/migration/ROADMAP.md)
- [ARCHITECTURE](../docs/migration/ARCHITECTURE.md)
- The assigned `TS-*` row and any linked ADR in [decisions/README.md](../docs/migration/decisions/README.md)
- Skills: [upstream-audit](../.agents/skills/upstream-audit/SKILL.md), [session-handoff](../.agents/skills/session-handoff/SKILL.md)

## Editable areas

- Shared indexes and coordination docs: `AGENTS.md`, `docs/migration/TASKS.md`, `docs/migration/CURRENT-STATE.md`, `docs/migration/decisions/*.md`, `agents/README.md` (single writer at a time).
- Integration-only documentation or tooling explicitly assigned to the task.
- Stage 0 permits documentation and tooling only; after Stage 1 approval, only the files named in the approved scope.

## Prohibited actions

- Do not edit another owner's files without an explicit handoff and cross-review.
- Do not modify production Swift, CI workflows, packaging or release scripts during Stage 0.
- Do not push commits, push tags (`v*.*.*` triggers the upstream release workflow), publish releases, sign, notarize or run `make dmg` / `make release`.
- Do not run an unisolated build against a live game folder, Wine bottle (`~/WoWSilicon`, `~/.wine`), or `~/Library/Application Support/WoWSilicon`.
- Do not let two writers update the same shared index concurrently.

## Inputs

- Base SHA and working branch (for example `docs/migration-foundation` at `2d383ff`).
- Assigned `TS-*` ID, changed paths, acceptance criteria and rollback expectation.
- Owner role cards and reviewer assignment (`qa-security` for independent review).
- Evidence from prior steps: commands, exit codes, skipped checks and open risks.

## Execution checklist

1. Confirm the task ID, base SHA, branch and scope. Use `git rev-parse HEAD`, `git status --short` and `git remote -v` (redact credentials).
2. Identify all impacted ownership areas from the routing table in [agents/README.md](README.md).
3. Split multi-area work into independently reversible changes (for example separate launch/process isolation from graphics setting changes) so each diff can be reviewed and reverted alone.
4. Assign one writer per shared file and record single-writer ownership in the task note.
5. Verify each role card's required reading, stop conditions and validation commands are satisfied.
6. Keep Stage 0 changes to docs/tooling; for Stage 1, respect the approved scope and the open ADR decisions.
7. Run the validation commands below and confirm `git status --short` lists only intended files.
8. Request independent review from `qa-security`; resolve findings or record accepted risks explicitly.
9. Refresh `CURRENT-STATE.md` only when owned/assigned, including risks, open decisions and the next bounded T3 prompt. Complete a handoff.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
git diff --stat
```

Run Swift/macOS checks (`swift build`, `swift test`) only on macOS after Stage 1 approval; otherwise record them as pending.

## Evidence

Cite exact file paths, line numbers, symbols and commit SHAs for source claims. Record the exact commands run, exit codes and skipped platform-dependent checks with reasons. Label claims as observed in source, inferred, proposed, tested on macOS, verified in game or unknown. No fabricated results or generic assurance.

## Escalation rules

- Stop if two tasks need to edit the same shared index concurrently, if a required decision is unresolved (ADR-002 runtime baseline, ADR-003 identity, ADR-005 updater/telemetry), or if a proposed change would touch production Swift, CI, packaging, signing or release.
- Escalate to the owner/decision gate rather than silently choosing a runtime baseline, replacing bundle IDs, or pushing a branch/tag.
- If review finds a critical isolation or destructive-delete risk (`MigrationService` `TurtleSilicon` collision, global `forceQuitWine()`), block the merge until fixed.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): current `TS-*` ID, base and branch, files changed, passed and pending checks, evidence summary, risk and rollback, and the next concrete command/prompt. Include reviewer verdict and unresolved decisions.

## Example request

```text
Load agents/lead.md and agents/qa-security.md. A Stage 1 change touches both launch lifecycle and graphics settings. Split it into two independently reversible PRs, identify shared files (including CURRENT-STATE.md), confirm the MigrationService TurtleSilicon deletion and forceQuitWine() global-kill risks are addressed before merge, run the handbook checks on Windows, and return a handoff with a qa-security review request.
```
