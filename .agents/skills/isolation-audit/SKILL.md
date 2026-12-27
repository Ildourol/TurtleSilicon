---
name: isolation-audit
description: "Check for cross-install writes for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Check for cross-install writes

**Permission class:** `read-only` (synthetic fixture inspection only; hardware/live-system work `needs separate authorization`).

**Owner roles:** runtime, qa-security.

**Trigger:** Use when checking bundle/display/defaults/App Support/bottle/log/updater identity isolation, cross-install writes, symlink escapes or failed-import preservation for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/ISOLATION.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA and pinned revision.
- Synthetic home and distinct fake game roots; never a live home, bottle or client.
- Hardware/live-system work requires a separately approved disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. List defaults suites, bundle/display identifiers, URL schemes, updater keys/feeds, caches, saved state, Wine bottles, shader caches, logs, runtime directories and version files. Inspect implicit paths derived from app name as well as hardcoded ones (for example `WineBottleService.defaultBottleURL` resolving `WoWSilicon` under injected home and `legacyBottleURL` using `.wine`).
2. Flag the critical `MigrationService` collision: `legacyDirectoryName = "TurtleSilicon"` deletes colliding legacy files on launch. Ensure any proposed identity (`com.tortoisesilicon.mod`, `~/Library/Application Support/TortoiseSiliconMod`, `~/TortoiseSiliconMod` bottle as ADR recommendation) avoids both `WoWSilicon` and `TurtleSilicon`.
3. Flag process-scope risk: `WineProcessMonitor.isWineProcess` matches any Wine/`.exe` command line system-wide and `LaunchService.forceQuitWine()` sends `SIGKILL` to every matched PID. Require ownership scoped to the test prefix/process tree.
4. Inject a synthetic home and two distinct fake game roots, snapshot both trees, and compare before/after for cross-install writes; reject symlink escapes and verify a failed import/migration leaves both trees intact.
5. Check inherited network/update defaults: Sparkle feed `https://wowsilicon.github.io/appcast.xml`, telemetry `telemetry.wowsilicon.workers.dev` (raw `realmlist` values), and tag-triggered `release.yml` targeting upstream.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, SHA, inventory table (path/identifier/owner/risk), synthetic home and fake-root paths, before/after snapshots or hashes, commands, exit codes, observed versus expected, skipped hardware checks, risks and rollback. Never include real user paths, credentials or server addresses.

**Failure handling:** Stop if evidence is missing, user state is at risk or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Read-only inspection does not modify installs. Remove only your own synthetic fixtures and restore any tracked docs from the reviewed pre-edit diff; never reset a shared checkout.

**Stop conditions:** Stop on any cross-install write, symlink escape, shared prefix with an existing app, `TurtleSilicon` deletion path, global process kill, missing synthetic isolation, or any inspection requiring a live home/bottle/game root.

**Example invocation:** "Load isolation-audit and follow the ISOLATION playbook for TS-03. List defaults, URL schemes, updater, caches and bottle paths; flag the MigrationService TurtleSilicon deletion and forceQuitWine() global kill; inject a synthetic home and two fake game roots, compare snapshots and verify a failed import leaves both trees intact. Show the evidence."
