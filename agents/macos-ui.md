# macos-ui | SwiftUI state and accessibility

SwiftUI state, compact layout and accessibility owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Watches the fixed `650x600` window, action states and accessible feedback.

## Trigger

Use when a task involves SwiftUI views/view models, launch button/play state, status/error presentation, the compact `650x600` fixed window, keyboard/VoiceOver/large-text accessibility, or diagnostics/error UI.

## Required reading

- [Project rules](../AGENTS.md)
- [ARCHITECTURE](../docs/migration/ARCHITECTURE.md)
- [FEATURE-MATRIX](../docs/migration/FEATURE-MATRIX.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [regression-review](../.agents/skills/regression-review/SKILL.md), [runtime-triage](../.agents/skills/runtime-triage/SKILL.md)

## Editable areas

- SwiftUI state/accessibility docs and approved view/view-model/tests in the task scope. Keep `view updates on the main actor` and cancel stale scans/completions per [ARCHITECTURE.md](../docs/migration/ARCHITECTURE.md).
- Stage 0 permits docs and tooling only; no production Swift changes.

## Prohibited actions

- Do not silently change the `650x600` fixed window geometry or hide controls at compact width without explicit approval.
- Do not leave `Play` disabled/busy after a rejected or failed launch, or expose an unlabeled/inaccessible control.
- Do not make a coordinator write configuration merely to display status.
- Do not push or release.

## Inputs

- Base SHA, branch, assigned `TS-*` ID, changed paths and acceptance criteria.
- Repro steps or synthetic state fixtures (blocked launch, early exit, login timeout, stale scan).
- Accessible test criteria: narrow window, large text, keyboard and VoiceOver.

## Execution checklist

1. Trace the full state path: idle -> preflight -> starting -> running -> stopping/failed -> idle, including rejection and cancellation. Check that `Play` returns with an actionable message after a rejected launch and that `isGameOperationInProgress` cannot remain wedged.
2. Verify compact width at the fixed `650x600` window: labels and action buttons are not truncated, controls remain reachable and text stays readable at large sizes.
3. Check keyboard focus order, VoiceOver labels/traits, error recovery path and that paths/status messages are clear; never show raw sensitive diagnostics.
4. Ensure view updates stay on the main actor, outstanding scans/tasks are canceled on client change, and stale completions are ignored.
5. Use failure fixtures rather than a live launch where possible; record any unavailable macOS UI test as pending.
6. Make only approved scoped changes/docs/tooling and run validation commands.
7. Request `qa-security` independent review and hand off.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
# On macOS after Stage 1 approval: swift build && swift test
```

## Evidence

Cite paths, lines, symbols and SHAs for state transitions and view code. Include fixture/repro steps, expected versus observed UI behavior, screenshots or accessibility notes only if sanitized, commands, exit codes, skipped macOS checks and claimed verification level. Distinguish observed/inferred/proposed/tested on macOS/verified in game/unknown.

## Escalation rules

- Stop on missing user-visible explanation, inaccessible control, stuck busy state, or data/config writes triggered by a display update.
- Escalate to `qa-security` if failure-path UI cannot be verified with synthetic fixtures before a live run.
- Escalate if `650x600` layout or accessibility requirements conflict with requested UI changes.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch, files changed, state/fixture coverage, passed and pending checks, risk and rollback (revert view/coordinator slice), next command.

## Example request

```text
Load agents/macos-ui.md and .agents/skills/regression-review/SKILL.md. Review TS-12/TS-05 UI behavior using synthetic fixtures: ensure Play returns with an actionable message after a rejected launch, no stuck isGameOperationInProgress state, and all labels/actions fit the fixed 650x600 window at large text with keyboard and VoiceOver. Do not make production Swift edits in Stage 0; run handbook checks on Windows and return a handoff with risk and rollback.
```
