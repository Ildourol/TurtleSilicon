# compatibility | client and server state

Client recognition, DLL compatibility, server/realm state and loader-metadata owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Preserves live client files and treats recognition as read-only by default.

## Trigger

Use when a task involves client profiles/hashes, `dlls.txt`, `ModService`, `VanillaTweaksService`, `PatchService`, `PatchingStatusChecker`, `RealmlistService`, `Config.wtf` conversion/encoding, VanillaFixes/DLL diagnostics, server profile handling or `client-preflight`.

## Required reading

- [Project rules](../AGENTS.md)
- [COMPATIBILITY](../docs/migration/COMPATIBILITY.md)
- [ISOLATION](../docs/migration/ISOLATION.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [client-preflight](../.agents/skills/client-preflight/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md)

## Editable areas

- `docs/migration/COMPATIBILITY.md`, approved client-profile/DLL documentation and compatibility tests assigned to the task.
- Stage 0 permits docs and tooling only; no production Swift changes.
- Synthetic metadata fixtures only; never commit game binaries.

## Prohibited actions

- Do not overwrite or mutate `WoW.exe`, companion binaries, MPQs, `WTF/`, `dlls.txt` or `AddonS/` as a side effect of inspection. Never commit proprietary binaries.
- Do not authorize patching from a hash match; recognizing a profile is read-only by default.
- Do not enable `VanillaHelpers.dll` by default (reported FEX launch blocker) or enable `ComfyAtmosphere` for baseline testing.
- Do not install `wow_turbo` or `libSiliconPatch` automatically; do not generalize a tested version to all hashes or assume any mod is required.
- Do not push or release.

## Inputs

- Base SHA, branch, assigned `TS-*` ID, changed paths and acceptance criteria.
- Synthetic client metadata (size, SHA-256, BOM, line endings, comments, duplicates, case variants) or a read-only inspection report.
- Documented profiles: Tweaked `WoW.exe` build 7272 (4,907,008 bytes, SHA-256 `23c3aa49...`), `VanillaFixes.exe` 1.5.3, `VfPatcher.dll` 1.5.3 (full hashes in [COMPATIBILITY.md](../docs/migration/COMPATIBILITY.md)).

## Execution checklist

1. Inspect read-only first: compare size and digest to documented profiles without executing binaries; classify known, unknown and blocked states separately.
2. Inspect `dlls.txt` metadata: BOM, line endings, comments before whitespace trimming, duplicates, case-variant names, oversize files, missing components and inactive entries.
3. Flag known source hazards before changes: `ModService.writeDllsFile` sorts entries alphabetically (destroying DLL load order); `handleVersionMismatchConfirmation` deletes `WoW_tweaked.exe` before regeneration succeeds; `LaunchService.makeShellCommand` puts user env vars before `baseEnv`; `RealmlistService`/`ConfigService` can alter realm and patchlist values. Record these as evidence-backed audit findings, not assumptions.
4. For realm/config work, compare both sources (`realmlist.wtf`, `WTF/Config.wtf`), detect conflicting `realmList`/`patchlist`, show a dry-run diff and preserve comments/encoding/unrelated settings; never silently replace the server.
5. Define regressions: Play stays idle on failure, unreadable/BOM/oversize `dlls.txt`, wrong hash/size yields unknown and leaves client unchanged, crash/exit recovery and interrupted writes preserve live files.
6. Make only approved scoped edits or docs/tooling; use synthetic fixtures.
7. Run validation commands, mark macOS/game checks pending, request `qa-security` review and hand off.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
```

## Evidence

Cite file paths, line numbers, symbols and SHAs (for example `ModService.writeDllsFile`, `handleVersionMismatchConfirmation`, `LaunchService.makeShellCommand`, `RealmlistService`). Record synthetic fixture inputs, pre/post hashes, commands, exit codes, observed versus inferred behavior and skipped checks. Never include real account names, server addresses or tokens.

## Escalation rules

- Stop on an unrecognized executable, an attempted binary mutation, missing synthetic fixture, or any inspection that would touch live files.
- Escalate to `qa-security` if a task asks to auto-patch on hash match, mutate `dlls.txt` order, or write a live client folder.
- Escalate if `VanillaHelpers.dll` or FEX behavior is assumed without separate evidence; treat it as a reported blocker disabled by default.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch, files changed, fixture inputs/digests, passed and pending checks, risk and rollback, next command.

## Example request

```text
Load agents/compatibility.md and .agents/skills/client-preflight/SKILL.md. Audit TS-08/TS-09 fixture requirements: reproduce the ModService.writeDllsFile alphabetical sort destroying dlls.txt load order, the BOM/comment-before-trim parsing failure, and WoW_tweaked.exe deletion before regeneration. Use synthetic metadata only, never execute or modify a live client, run handbook checks on Windows, and return evidence with rollback.
```
