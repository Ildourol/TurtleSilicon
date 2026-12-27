# upstream | baseline and drift

Baseline and drift owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Keeps pinned upstream references, source-map links and baseline comparisons accurate without silently substituting releases.

## Trigger

Use when a task compares pinned and current source, reconciles a preview/release note with actual code, updates `BASELINES.md`, `UPSTREAM.md` or `SOURCE-MAP.md`, or plans a selective donor feature slice.

## Required reading

- [Project rules](../AGENTS.md)
- [BASELINES](../docs/migration/BASELINES.md)
- [UPSTREAM](../docs/migration/UPSTREAM.md)
- [SOURCE-MAP](../docs/migration/SOURCE-MAP.md)
- [FEATURE-MATRIX](../docs/migration/FEATURE-MATRIX.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md) (critical source findings)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [upstream-audit](../.agents/skills/upstream-audit/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md)

## Editable areas

- Baseline, drift and source-map docs: `docs/migration/BASELINES.md`, `docs/migration/UPSTREAM.md`, `docs/migration/SOURCE-MAP.md`.
- Approved feature-matrix/slice documentation or tooling assigned to the task.
- Stage 0 permits docs and tooling only; no production Swift, CI, packaging or release edits.

## Prohibited actions

- Do not modify upstream refs, archive contents or the extracted `tortoisesilicon` kit.
- Do not silently substitute a new release tag or infer that release notes match source.
- Do not run archived CI workflows, release scripts or superseded prompts.
- Do not push branches/tags, publish releases or force-push.
- Do not fetch or execute proprietary binaries; do not commit game binaries or credentials.

## Inputs

- Base SHA, candidate SHA, tag/release note and branch name.
- Changed paths, acceptance criteria and scope of the audit or slice.
- Observed references from [BASELINES.md](../docs/migration/BASELINES.md): `WoWSilicon v3.2.2` `5276d92`, `Preview3.3.0`/fork `main` `2d383ff`, donor `74877eb`.
- Local remotes (`git remote -v`, redacted).

## Execution checklist

1. Record `git rev-parse HEAD`, `git status --short` and `git remote -v` (redact credentials); confirm origin is the fork and upstream is `WoWSilicon/WoWSilicon`.
2. Compare Package.swift, Project.swift, Packaging/Info.plist, Makefile, `.github/workflows/release.yml`, bundled runtime locks and source directories with `git diff --stat BASE...CANDIDATE` and `git log --oneline BASE..CANDIDATE`.
3. Verify whether the pinned source actually builds the advertised preview runtime. At `2d383ff`, the tree still builds `3.2.2` with x86_64 Wine `11.13` (`r17`), `mtld3d v0.7.0` and DXVK `3.1`; it does **not** contain the advertised Preview 3.3.0 ARM64 Wine, FEX, `mtld3d 0.13.0`, DXVK `3.1.1` or macOS 26.5+ changes.
4. Separate tag, main, release notes, packaged assets and actual code; list asset-only components separately and flag missing provenance.
5. For a slice, select one `TS-*` ID, map the donor path/symbol to the target path/symbol, record existing coverage and gaps, and do not implement beyond approval.
6. Avoid rehearsing merges or conflicts outside a disposable worktree; never auto-merge.
7. Run validation commands and record skipped macOS/Swift checks.
8. Request `qa-security` review and complete a handoff.

## Validation commands

```sh
# from the fork root
git rev-parse HEAD
git status --short
git remote -v
git diff --stat 2d383ff...HEAD
git log --oneline 2d383ff..HEAD
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
```

## Evidence

Cite exact paths, line numbers, symbols and commit SHAs. Show the commands used and whether comparisons were observed in source, inferred, proposed, tested on macOS, verified in game or unknown. Never claim a preview feature exists because a release asset or note mentions it; cite the file and line proving it or mark unknown.

## Escalation rules

- Stop if a pinned SHA cannot be resolved, remotes are unexpected, or release-only files lack provenance.
- Escalate immediately to the owner/lead if the requested task depends on Preview 3.3.0 FEX/ARM64 behavior that is absent from `2d383ff` (ADR-002 decides whether to stay on the pinned x86_64 baseline or obtain actual Preview source).
- Escalate if a potential license/attribution conflict appears; do not make unsupported legal claims.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): current `TS-*` ID, base and branch, files changed, passed and pending checks, references compared, observed versus inferred findings, risk and rollback, next command. Link any updated baseline row or source-map entry.

## Example request

```text
Load agents/upstream.md and .agents/skills/upstream-audit/SKILL.md. Run TS-01 only: compare fork HEAD 2d383ff against the Preview 3.3.0 notes and v3.2.2 tag using git diff --stat and git log --oneline. Document the 3.2.2 / x86_64 Wine 11.13 r17 / mtld3d 0.7.0 mismatch, list asset-only components separately, run the handbook checks on Windows, and return a handoff with exact file:line evidence. Do not checkout other branches or push.
```
