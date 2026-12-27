---
name: performance-baseline
description: "Compare a candidate on Apple Silicon for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Compare a candidate on Apple Silicon

**Permission class:** `needs separate authorization` (hardware runs require an approved disposable Mac account; filling benchmark docs/templates in the assigned scope is local writes).

**Owner roles:** graphics, performance (cross-review with qa-security).

**Trigger:** Use when planning or running a matched performance comparison on Apple Silicon (target fanless M4 MacBook Air) for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/PERFORMANCE.md), [GRAPHICS.md](../../../docs/migration/GRAPHICS.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), pinned build SHAs for each variant, and a **CI-built unsigned test DMG** ready for the owner's Mac (M4 MacBook Air is used **only for final DMG end testing**, not local builds).
- Fillable template [templates/benchmark.csv](../../../docs/migration/templates/benchmark.csv) or approved copy.
- Hardware work requires a separately approved disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. Fill [templates/benchmark.csv](../../../docs/migration/templates/benchmark.csv) (or the approved table) with hardware, build SHA, macOS, matched physical resolution, renderer, addons, FPS cap/VSync, camera path/scene, power, brightness and thermal starting state.
2. Collect at least three comparable runs per variant after matching conditions; record deviations instead of hiding them. Use a sustained 30-minute fanless thermal test, 20 launch/exit cycles and a two-hour soak before stable promotion.
3. Separate launcher idle cost from runtime/game cost; report median and p95/p99 frame times and tail latency alongside energy and thermal context, including missing metrics.
4. Use documented macOS tools, sampling cadence, units, measurement overhead and permissions. Treat Activity Monitor Energy Impact as relative, not watts; record unavailable metrics as unavailable.
5. Keep one variable per experiment; do not attribute multi-variable changes solely to FEX/Rosetta. Defer ComfyAtmosphere/advanced MSAA to Stage 5.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, build/hardware/macOS, variant table with run IDs and raw evidence paths (sanitized/outside repo), median/p95/p99 values, thermal/energy/battery context, commands and exit codes, missing metrics, observed versus inferred results and risks. No invented numbers.

**Failure handling:** Stop if evidence is missing, conditions are unmatched, user state is at risk, hardware authorization is absent or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Restore recorded display/graphics settings and any preferences changed for the experiment, delete only your own temporary fixtures/artifacts and revert tracked docs from the reviewed pre-edit diff. Never reset a shared checkout.

**Stop conditions:** Stop on unequal resolution/conditions, missing power/thermal controls, abnormal/unrecorded deviations, unauthorized hardware use, or a request to present unmeasured claims.

**Example invocation:** "Load performance-baseline and follow the PERFORMANCE playbook for TS-07. Fill templates/benchmark.csv with hardware, build and matched physical resolution for the fanless M4 Air comparison, outline three matched runs and thermal soak, and mark hardware results pending authorization. Show the evidence."
