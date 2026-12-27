---
name: migration-slice
description: "Prepare one donor feature for a native service for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Prepare one donor feature for a native service

**Permission class:** `writes local files` (assigned scope only after explicit scope approval; production Swift changes `needs separate authorization` outside Stage 0).

**Owner roles:** upstream, compatibility, addons (cross-review with qa-security).

**Trigger:** Use when selecting one donor capability from the feature matrix and preparing a bounded, reversible port/slice into the existing SwiftUI/WoWSiliconSwift services for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/FEATURE-MATRIX.md), [ARCHITECTURE.md](../../../docs/migration/ARCHITECTURE.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA, pinned donor revision (`74877eb` for v0.4.5-test.1) and approved file scope.
- A disposable fixture or synthetic client state; no live client access.
- Hardware work requires a separately approved disposable setup. Read mode produces a report only. Local mode writes only in the assigned scope.

**Ordered procedure:**

1. Select one `TS-*` ID and reproduce the donor behavior in a fixture; record donor path/symbol and target path/symbol.
2. Map its call site against existing upstream services first (`RealmlistService`, `ConfigService`, `DXVKConfigService`, `RetinaModeService`, `OptionAsAltService`, `ModService`, `AddonService`, `TroubleshootingService`, `WineBottleService`, `ProcessRunner`, etc.) and record existing coverage and gap.
3. Add a failing native regression test only after scope approval, keeping `Migration/LegacyParity` out of the app and never shipping donor CLI/UI.
4. Make one small edit and compare behavior with the isolated donor suite; re-run relevant isolation/regression checks.
5. Keep the change reversible and do not bundle unrelated features (preserve upstream profiles, no binary patches or silent server replacement).
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, base/branch SHA, donor and target path/symbol, fixture/commands, exit codes, test before/after results, observed versus inferred behavior, gaps, skipped macOS checks and rollback. Cite exact file:line and pinned SHAs.

**Failure handling:** Stop if evidence is missing, user state is at risk, or the selected stage/scope excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Revert the reviewed pre-edit diff for the single slice (or restore the recorded file state), remove only your own temporary fixtures, and confirm unrelated profiles/settings remain intact. Never reset a shared checkout.

**Stop conditions:** Stop on missing scope approval, Stage 0 production-code restriction, proprietary binaries, a hash match being treated as patch authorization, multi-feature scope creep, or an unverified donor behavior.

**Example invocation:** "Load migration-slice and follow the FEATURE-MATRIX playbook for TS-10. Select one donor feature, reproduce its behavior in a synthetic fixture, map donor and target call sites, record the failing native regression plan, and stop before production edits unless scope is approved. Show the evidence."
