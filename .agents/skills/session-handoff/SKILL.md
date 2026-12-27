---
name: session-handoff
description: "Prepare the next T3 session for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Prepare the next T3 session

**Permission class:** `writes local files` (handoff and assigned state docs only; no product/source edits).

**Owner roles:** lead, release-docs (cross-review with qa-security).

**Trigger:** Use when ending or pausing a work session for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`), updating handoff/current-state notes, or preparing the next bounded T3 prompt.

**Prerequisites:**

- Read [the playbook](../../../docs/migration/CURRENT-STATE.md) and [AGENTS.md](../../../AGENTS.md).
- Current task ID (`TS-*`), base/branch/SHA, changed paths, test results and pending checks.
- [templates/handoff.md](../../../docs/migration/templates/handoff.md) and, only if owned/assigned, shared index write permission.

**Ordered procedure:**

1. Capture status, task ID, base/branch/SHA, edits and exact test results (commands, exit codes, skipped platform-dependent checks and reasons).
2. Record blocked work, rollback, open decisions, risks and unknowns in the [handoff template](../../../docs/migration/templates/handoff.md), separating observed/inferred/proposed/tested on macOS/verified in game/unknown.
3. Refresh `docs/migration/CURRENT-STATE.md` only when owned/assigned: current risks, open decisions and next bounded task prompt.
4. Update task status in `TASKS.md` only when owned/assigned; suggest one bounded next action and the role/skills to load.
5. Confirm `git status --short` contains only intended files and no credentials, personal paths or binaries.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check`.

**Evidence format:** Handoff checklist with task ID, base/branch, files changed, passed/pending commands and exit codes, blocked items, rollback steps, open decisions, residual risks and one copy-paste next prompt. Link paths and cite SHAs/line evidence.

**Failure handling:** Stop if evidence is missing, user state is at risk or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Revert handoff/state edits from the reviewed pre-edit diff if incorrect; never reset a shared checkout. Do not overwrite another writer's concurrent edits—escalate to lead.

**Stop conditions:** Stop if the task status or test results are unknown/unverified, if shared-file ownership conflicts, if a writer lacks permission to edit state docs, or if the handoff would include secrets, personal paths or fabricated results.

**Example invocation:** "Load session-handoff and follow the CURRENT-STATE playbook for the current TS task. Capture status, task ID, base/branch, edits and test results; record blocked work, rollback and unknowns in the handoff template; suggest one bounded next action and the role/skills for the next T3 session. Show the evidence."
