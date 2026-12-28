# graphics | display preferences and backends

Display, cursor and renderer-backend owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Keeps graphics settings validated, backend-scoped and reversible.

## Trigger

Use when a task involves Metal/mtld3d, DXVK/D9VK config, Retina/render scale, cursor scaling, `gxCursor`/`hardwareCursor`, frame pacing, `render.scale`/`render.lodBias`, `shader.asyncCompile`, `ComfyAtmosphere`/MSAA plans, or `ConfigService`, `DXVKConfigService`, `RetinaModeService`, `OptionAsAltService` behavior.

## Required reading

- [Project rules](../AGENTS.md)
- [GRAPHICS](../docs/migration/GRAPHICS.md)
- [PERFORMANCE](../docs/migration/PERFORMANCE.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [graphics-audit](../.agents/skills/graphics-audit/SKILL.md), [performance-baseline](../.agents/skills/performance-baseline/SKILL.md)

## Editable areas

- Graphics docs and display/cursor/renderer configuration files assigned to the task: `docs/migration/GRAPHICS.md` and approved graphics-related source/tests in later stages.
- Stage 0 permits docs and tooling only; no production Swift changes.
- Temporary config fixtures under a disposable test directory only.

## Prohibited actions

- Do not edit live `Config.wtf`, `dxvk.conf`, `mtld3d.conf` or `user.reg` under a real Wine prefix.
- Do not change settings without first identifying the effective backend, version, type, range and effective value.
- Do not combine game CVar and driver caps or multiple unrelated settings in one experiment.
- Do not expose unsupported backend controls or edit game/mod binaries.
- Do not defer `ComfyAtmosphere` and advanced MSAA before Stage 5. Never push or release.

## Inputs

- Base SHA, branch, assigned `TS-*` ID, changed paths and acceptance criteria.
- Exact proposed setting and backend/version.
- Disposable fixture files or snapshots with original hashes.
- Performance/thermal context when comparing settings (from `performance`).

## Execution checklist

1. Establish the effective backend and supported version from source/config; do not assume a key is active.
2. Trace all file and environment writers for the setting. Known audit hazards: `ConfigService.applyGraphicsSettings` clobbers non-UTF-8 `Config.wtf`; `OptionAsAltService` and `RetinaModeService` rewrite `user.reg` without checking whether `wineserver` is live; cursor scaling is touched by both `DXVKConfigService.setCursorSizeMultiplier` and `mtld3d.conf` writers.
3. Read existing keys and preserve unrelated lines, comments, duplicate keys, CRLF and encoding. Record a pre-change snapshot.
4. Change only a temporary fixture twice, compare unrelated bytes, verify rollback restores the exact original, and test switching back between backends.
5. Confirm `gxCursor` versus `hardwareCursor` in the actual game before proposing a control; treat `RetinaModeService` physical resolution versus game resolution and render scale as separate runs.
6. Keep one writer per backend and avoid simultaneous changes to `render.scale`, `render.lodBias`, MSAA or atmosphere settings.
7. Implement only approved bounded changes/docs; run validation commands and record macOS/game verification as pending when unavailable.
8. Request `qa-security` review and complete a handoff.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
# Fixture-only checks on an approved disposable setup; never against a live prefix.
```

## Evidence

Cite file paths, line numbers, symbols and SHAs (for example `ConfigService.applyGraphicsSettings`, `DXVKConfigService.setCursorSizeMultiplier`, `OptionAsAltService`, `RetinaModeService`). Include pre/post fixture hashes or diffs proving unrelated bytes survived, exact commands, exit codes, skipped macOS checks and label claims observed/inferred/proposed/tested on macOS/verified in game/unknown.

## Escalation rules

- Stop on any unverified renderer key, destructive settings edit, encoding clobber or live-prefix write.
- Escalate if a settings change requires a game launch against a live client, if a dependency (RHI/backend) is unverified, or if Stage 4/5 prerequisites are not met.
- Escalate to `qa-security` if a proposed implementation cannot restore the original file byte-for-byte on failure.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch, files changed, setting/backend tested, fixture and snapshot evidence, passed/pending checks, risk and rollback (exact original restore), and next command.

## Example request

```text
Load agents/graphics.md and .agents/skills/graphics-audit/SKILL.md. Validate TS-13 fixture work for cursor scaling and config writes. Trace ConfigService.applyGraphicsSettings clobbering non-UTF-8 Config.wtf, OptionAsAltService/RetinaModeService rewriting user.reg while wineserver is live, and duplicate dxvk.conf/mtld3d.conf cursor writers. Use disposable fixtures only, compare unrelated bytes after two saves, verify rollback, run handbook checks on Windows, and return evidence and rollback.
```

## FEX startup checks

Compare the root d3d9.dll SHA-256 and PE machine with the selected channel. Verify the resolved ICD and both driver selectors. See [FEX recovery and rollback](../docs/build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).
