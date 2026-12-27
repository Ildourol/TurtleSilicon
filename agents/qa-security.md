# qa-security | independent review and failure fixtures

Independent reviewer for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Owns security, privacy, failure paths, synthetic fixtures and verification that changes do not mutate live user state.

## Trigger

Use when a task needs independent review (reviewer != implementer), failure-path or fault-injection fixtures, privacy/redaction checks, isolation/security review, license/telemetry risk review, or regression review of a proposed change.

## Required reading

- [Project rules](../AGENTS.md)
- [TESTING](../docs/migration/TESTING.md)
- [SECURITY-LICENSING](../docs/migration/SECURITY-LICENSING.md)
- [ISOLATION](../docs/migration/ISOLATION.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row, its acceptance criteria and the diff under review
- Skills: [regression-review](../.agents/skills/regression-review/SKILL.md), [isolation-audit](../.agents/skills/isolation-audit/SKILL.md)

## Editable areas

- Review/failure-fixture docs, synthetic fixtures and security notes assigned to the task.
- Test/fixture files explicitly owned by `qa-security` in the approved scope.
- Do not edit implementation files you are reviewing; report findings to the implementer/lead. Stage 0 permits docs and tooling only.

## Prohibited actions

- Do not place real credentials, personal paths, account names, server addresses, tokens or unredacted logs in fixtures, docs or commits.
- Do not copy proprietary game binaries into Git or run a live client/bottle to "confirm" a fix.
- Do not approve your own implementation as independent review.
- Do not push tags/releases or run release workflows.

## Inputs

- Base SHA, head SHA, changed paths (`git diff --stat BASE...HEAD`), task ID and acceptance criteria.
- Prior review findings/objections if re-reviewing.
- Synthetic fixtures and expected privacy/redaction rules.

## Execution checklist

1. Confirm reviewer is independent of the implementer; otherwise label as self-review.
2. Read `git diff --stat BASE...HEAD` and inspect tests for touched symbols; verify changed files match the approved scope and shared-file ownership.
3. Check failure, cancellation and rollback paths plus a non-Turtle/non-WoW profile. Verify no cross-install writes, symlink escapes or partial replacements.
4. Specifically audit high-risk findings: `MigrationService` `legacyDirectoryName = "TurtleSilicon"` deletion collision; global `LaunchService.forceQuitWine()`/`WineProcessMonitor.isWineProcess` SIGKILL scope; `ModService.writeDllsFile` order mutation; `ConfigService` non-UTF-8 clobber; `user.reg` writes while `wineserver` is live; telemetry sending raw `realmlist`/credentials; upstream Sparkle feed and tag-triggered `release.yml`; missing third-party licenses.
5. Compare contents before and after a failed migration; verify original hashes/backups and restoration.
6. Require handbook-check evidence (`python scripts/check-migration-docs.py` on Windows, or `python3 scripts/check-migration-docs.py` on macOS/Linux), `git diff --check` and `git status --short`; record macOS/Swift checks as pending when unavailable.
7. Report severity, path, reproduction and evidence before approval; do not rubber-stamp.

## Validation commands

```sh
# from the fork root
git diff --stat BASE...HEAD
git diff --check
git status --short
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
```

## Evidence

Report severity (Critical/High/Medium/Low), exact path and line, symbol, reproduction/fixture, observed versus expected, command and exit code, skipped checks and verdict (approve / request changes / blocked). Cite commit SHAs. Redact any secrets immediately if found.

## Escalation rules

- Stop and escalate immediately on any real credential, personal path, unredacted log, live user-data mutation, global process kill, destructive `TurtleSilicon` migration deletion, or missing license/unverified distribution.
- Escalate to `lead` if scope/shared-file ownership is violated and to the owner/decision gate for unresolved ADR risks.
- Do not approve a change while a Critical/High risk is unaddressed; record accepted-risk decisions explicitly.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md) or [templates/pr-review.md](../docs/migration/templates/pr-review.md): `TS-*` ID, base/head SHA, files changed/reviewed, findings by severity with path:line, passed/pending checks, residual risk and rollback, verdict and next command.

## Example request

```text
Act as qa-security. Load agents/qa-security.md, .agents/skills/regression-review/SKILL.md and .agents/skills/isolation-audit/SKILL.md. Independently review the Stage 1 TS-01/TS-02 diff against base 2d383ff. Check for MigrationService TurtleSilicon deletion, global forceQuitWine() kills, telemetry raw realmlist leakage, upstream Sparkle appcast/key, tag-triggered release.yml and missing licenses. Do not edit implementation files; return severity, file:line evidence, reproduction, and approve/request-changes verdict.
```
