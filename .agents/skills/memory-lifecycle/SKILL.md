---
name: memory-lifecycle
description: "Investigate growth over repeated sessions for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Investigate growth over repeated sessions

**Permission class:** `needs separate authorization` (hardware/Instruments/ASAN runs require an approved disposable Mac account; report preparation is read-only).

**Owner roles:** performance (cross-review with qa-security).

**Trigger:** Use when investigating memory growth, leaks, retained objects or outstanding child processes across repeated launch/quit sessions for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`), or planning the preserved `leaks`/AddressSanitizer recipe.

**Prerequisites:**

- Read [the playbook](../../../docs/migration/PERFORMANCE.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), pinned revision and recorded build/hardware configuration.
- Separately approved disposable macOS account (macOS 15+ / Swift 6 for Swift tests) and Instruments/`leaks`/ASAN tooling.
- Read mode produces a report only. Local mode writes only in the assigned scope.

**Ordered procedure:**

1. Measure idle launcher and process tree separately after warmup; record hardware, OS, build SHA, scene, renderer, power and thermal state.
2. Compare Instruments allocation generations after repeated launch and quit on a disposable account; distinguish caches from persistent growth.
3. Identify retained object paths and outstanding child processes before classifying a leak. Record post-warm-up trend and any unavailable metrics as unavailable.
4. Preserve and, only on an approved disposable setup, adapt the legacy `tortoise-mac` branch `origin/audit-display-memory` (`f2b2fb8`, `f2b2fb81c5cd5eafe83cf99f064153e339ff2ced`) recipe from `Project Mac client` `.github/workflows/release.yml` (`workflow_dispatch`, `contents: read`, `macos-15-intel`). The archived workflow is reference only; never execute archived CI. Its relevant steps were:
   - `swift build --product TortoiseApp`
   - create `$RUNNER_TEMP/Client/Data`
   - launch `TORTOISE_SECTION=settings TORTOISE_ART="$PWD/assets/art" .build/debug/TortoiseApp -clientFolder "$RUNNER_TEMP/Client" &`, capture `pid`, and set `trap 'kill "$pid" || true' EXIT`
   - sample `ps -p "$pid" -o pid,rss,etime,comm` three times at 8-second intervals
   - `screencapture -x settings.png`
   - `leaks "$pid" > leaks.txt 2>&1 || tail -30 leaks.txt` and `head -26 leaks.txt`
   - upload `settings.png`/`leaks.txt` as artifacts, then run `swift test --sanitize=address`
   Adapt the app/binary targets to the current fork and keep all runs on the disposable account; never run this against a live client or bottle.
5. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, SHA, hardware/macOS/build, tool versions, sampling cadence, run IDs, raw output/artifact paths (sanitized/outside repo), leak trace excerpts, owned-process counts, commands, exit codes, missing metrics, observed versus inferred classification and risks.

**Failure handling:** Stop if evidence is missing, user state is at risk, hardware authorization is absent, or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Terminate only processes you started (tracked `pid`) and delete only your own temporary account artifacts/fixtures. Restore tracked docs from the reviewed pre-edit diff; never reset a shared checkout or touch a live account/bottle.

**Stop conditions:** Stop on unauthorized hardware use, missing disposable account, any process outside the test tree, live bucket/client access, incomplete leak evidence, or a proposed fix/claim without measured regeneration evidence.

**Example invocation:** "Load memory-lifecycle and follow the PERFORMANCE playbook for TS-07. Prepare the leak investigation procedure and include the preserved leaks + swift test --sanitize=address recipe from f2b2fb8; do not run hardware checks without separate authorization. Show the evidence format and metrics to capture."
