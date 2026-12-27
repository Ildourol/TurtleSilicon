# performance | thermal and energy evidence

Performance, thermal, energy and memory-lifecycle owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Produces measured, matched evidence and never fabricated numbers.

## Trigger

Use when a task involves sustained performance on a fanless M4 MacBook Air, CPU/GPU/memory/frame-time measurement, power/thermal controls, leak investigation, benchmarks, or the `performance-baseline` and `memory-lifecycle` skills.

## Required reading

- [Project rules](../AGENTS.md)
- [PERFORMANCE](../docs/migration/PERFORMANCE.md)
- [GRAPHICS](../docs/migration/GRAPHICS.md) (setting eligibility and Stage 5 limits)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [performance-baseline](../.agents/skills/performance-baseline/SKILL.md), [memory-lifecycle](../.agents/skills/memory-lifecycle/SKILL.md)
- Template: [templates/benchmark.csv](../docs/migration/templates/benchmark.csv)

## Editable areas

- `docs/migration/PERFORMANCE.md` and benchmark/hardware evidence tables assigned to the task.
- Approved profiling/leak tooling or tests in the task scope.
- Stage 0 permits docs and tooling only; no production Swift changes.

## Prohibited actions

- Do not fabricate, extrapolate or cherry-pick measurements; no performance claims from version strings, binaries or builds.
- Do not run benchmarks on a live user account/client or without the separately approved disposable setup. The owner's Mac is reserved for **final DMG end testing** — prepare test plans and CI-built unsigned DMGs here/on GitHub Actions first.
- Do not make multi-variable changes (for example FEX/Rosetta plus resolution plus addons) and attribute the result to one variable.
- Do not run hardware-heavy tests on unsupported hardware or pretend Linux/Windows checks are macOS/Apple GPU verification.
- Do not push or release.

## Inputs

- Base SHA, build commit, branch and assigned `TS-*` ID.
- Hardware, macOS version, power source, display/scaling, renderer, client profile, addon set, FPS cap/VSync, camera path and scene.
- Matched comparison variants (stock `WoWSilicon` at selected base, Tortoise `v0.4.5-test.1`, new fork) and acceptance criteria.
- Disposable Mac account authorization and thermal baseline.

## Execution checklist

1. Define the experiment table before measuring: hardware, build SHA, physical resolution, scale, renderer, settings, scene/path, power, brightness, starting thermal state and matched controls. Record deviations.
2. Separate launcher idle cost from runtime/game cost. Use at least three comparable runs, a sustained 30-minute fanless thermal test, 20 launch/exit cycles and a two-hour soak before stable promotion.
3. Capture launch time to usable game, median and p95/p99 frame times where supported, spikes, process-tree CPU, memory footprint/post-warmup trend, GPU load, thermal pressure, battery drain/hour, input symptoms, exit time and leftover processes.
4. Document macOS tools, sampling cadence, units, measurement overhead and permissions. Treat Activity Monitor Energy Impact as a relative indicator, not watts; record unavailable metrics as unavailable.
5. For leak investigations, compare idle launcher and process tree separately after warmup, use Instruments allocation generations across repeated launch/quit cycles, and identify retained object paths and outstanding child processes before classifying a leak.
6. Keep graphics experiments one variable at a time; use [GRAPHICS.md](../docs/migration/GRAPHICS.md) eligibility rules and defer ComfyAtmosphere/advanced MSAA to Stage 5.
7. Run validation commands, record pending hardware checks and complete a handoff with raw evidence paths.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
# On an approved disposable macOS setup only: record the exact run commands and tool versions.
```

## Evidence

Record template path, run IDs, build/hardware SHAs, raw logs or Instruments exports location (outside the repo unless sanitized), commands, exit codes and missing metrics. Report median and tail latency alongside energy and thermal context. Separate observed, inferred, proposed, tested on macOS and unknown. Never round or omit unfavorable runs without recording why.

## Escalation rules

- Stop on unequal resolution/conditions, missing thermal/power controls, missing authorization for hardware work, or unreliable measurements.
- Escalate if a proposed optimization needs production Swift changes during Stage 0, live-client writes, or a multi-variable experiment.
- Escalate to the owner if hardware is unavailable; mark evidence as pending rather than substituting another machine's numbers.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md): `TS-*` ID, base/branch/commit, files changed, benchmark table/run IDs, passed and pending checks, risk and rollback (restore recorded display settings), and next command. Explicitly list unavailable metrics.

## Example request

```text
Load agents/performance.md, .agents/skills/performance-baseline/SKILL.md and .agents/skills/memory-lifecycle/SKILL.md. Prepare TS-07: fill the experiment plan for a fanless M4 MacBook Air comparing stock WoWSilicon at 2d383ff with the new fork, matching physical resolution, renderer, power, thermals and addons. Do not invent numbers; mark hardware runs pending. Also include the preserved leaks/ASAN memory-recipe checks and return a handoff with the exact commands.
```
