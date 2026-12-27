# addons | addon state and recovery

Addon state, archive-install safety and recovery owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Protects user addon edits and favorites during install, update and removal.

## Trigger

Use when a task involves addon repository/archive installs, addon updates/removal, `AddonService`, favorites, custom repositories, `SafeFS`/`ZipInstaller` behavior, addon backup/rollback or `addon-safety`.

## Required reading

- [Project rules](../AGENTS.md)
- [SECURITY-LICENSING](../docs/migration/SECURITY-LICENSING.md)
- [FEATURE-MATRIX](../docs/migration/FEATURE-MATRIX.md) (addons row)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [addon-safety](../.agents/skills/addon-safety/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md)

## Editable areas

- Addon safety/workflow docs and approved addon-related source/tests in the task scope: `docs/migration/SECURITY-LICENSING.md` (cross-review with `qa-security`), addon fixtures.
- Stage 0 permits docs and tooling only; no production Swift changes.
- Disposable fixture directories only for archive extraction and rollback tests.

## Prohibited actions

- Do not install, update or remove addons in a live `AddOns/` directory during inspection or tests.
- Do not overwrite a locally edited addon or lose favorites; do not trust archive paths.
- Do not log credentials, account names, server addresses or tokens.
- Do not run archived CI/release scripts, push or release.

## Inputs

- Base SHA, branch, assigned `TS-*` ID, changed paths and acceptance criteria.
- Synthetic archive/repository manifests with source identity, pinned revision, checksums and expected root.
- Disposable fixture tree and a pre-test backup/hash manifest.

## Execution checklist

1. Verify source identity and expected root against synthetic manifests; require origin, immutable revision and checksum.
2. Reject nested traversal paths escaping staging, symlink/hardlink escapes, duplicate normalized/case-colliding names, excessive expansion, overwrite of unmanaged files and partial replacement.
3. Exercise traversal, case collisions, symlinks, cancellation, full disk and interrupted extraction in disposable fixtures.
4. Preserve a locally edited addon and favorites; require staged backup, dry-run/confirmation where applicable, and tested restore.
5. Verify original content hashes and that unmanaged edits survive rollback.
6. Make only approved scoped edits or docs/tooling; keep archive handling offline and synthetic.
7. Run validation commands, request `qa-security` review and hand off.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
```

## Evidence

Report task, base/branch SHA, input manifest/checksum, fixture paths, commands, exit codes, observed versus expected results, failed-step preservation, skipped checks, risks and rollback. Cite source paths/lines/symbols for claims. Confirm no real addon files or credentials were touched.

## Escalation rules

- Stop immediately if deployment escapes the disposable game root, a traversal/symlink escape is observed, or user state/favorites are at risk.
- Escalate to `qa-security` if the procedure requires a network download, a live client, or cannot guarantee rollback.
- Escalate if the stage excludes the procedure (Stage 0 only docs/tooling).

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch, files changed, fixture/archive digests, passed and pending checks, risk and rollback (restore staged backup), next command. Request independent review from `qa-security`.

## Example request

```text
Load agents/addons.md, .agents/skills/addon-safety/SKILL.md and .agents/skills/migration-slice/SKILL.md. Review TS-11 with synthetic fixtures only: test a nested traversal archive, symlink/case-collision names, cancellation and full disk, and prove a locally edited addon and favorites survive a failed update via staged backup rollback. Do not touch any real AddOns directory. Run handbook checks on Windows and return the evidence and handoff.
```
