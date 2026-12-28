---
name: graphics-audit
description: "Validate a proposed graphics setting for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Validate a proposed graphics setting

**Permission class:** `writes local files` (temporary fixtures only; live-prefix or hardware settings changes `needs separate authorization`).

**Owner roles:** graphics (cross-review with qa-security).

**Trigger:** Use when validating a proposed Metal/mtld3d, DXVK, Retina, cursor, input, pacing, scaling or shader setting or its config writers for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/GRAPHICS.md), [PERFORMANCE.md](../../../docs/migration/PERFORMANCE.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA and pinned revision.
- The exact proposed setting, backend and version; disposable fixture files and pre-change hashes.
- Hardware/live-prefix work requires a separately approved disposable setup. Read mode produces a report only. Local mode writes only in the assigned scope.

**Ordered procedure:**

1. Identify the effective backend and supported version from source/config; establish version, type, range and effective value before considering a setting eligible.
2. Trace all file and environment writers and find duplicate keys. Specifically check `ConfigService.applyGraphicsSettings` (clobbers non-UTF-8 `Config.wtf`), `OptionAsAltService`/`RetinaModeService` rewriting `user.reg` without checking whether `wineserver` is live, and cursor writers in both `dxvk.conf` and `mtld3d.conf` (`DXVKConfigService.setCursorSizeMultiplier`).
3. Change only a temporary fixture twice, then compare unrelated bytes (comments, duplicate keys, CRLF, encoding) and verify rollback restores the exact original.
4. Test per-backend conflicts and switching back; keep one writer per backend and separate render scale from physical resolution changes. Keep `ComfyAtmosphere`/advanced MSAA deferred to Stage 5.
5. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, SHA, setting/backend tested, pre/post fixture hashes or diff showing unrelated bytes preserved, commands, exit codes, observed versus expected, skipped macOS/game checks, risks and rollback. Cite file:line and symbols for every writer claim.

**Failure handling:** Stop if evidence is missing, user state is at risk or the selected stage excludes the procedure. Preserve the original fixture and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Restore the exact original fixture content from the recorded snapshot/hash (including encoding and line endings) and remove only your own temporary fixtures. For tracked edits, revert the reviewed diff; never reset a shared checkout.

**Stop conditions:** Stop on an unverified renderer key, destructive settings edit, non-UTF-8 or encoding clobber, a write to a live `Config.wtf`/`dxvk.conf`/`mtld3d.conf`/`user.reg`, a `user.reg` write while `wineserver` is live, missing fixture snapshot, or Stage 4/5 prerequisites not met.

**Example invocation:** "Load graphics-audit and follow the GRAPHICS playbook for TS-13. Identify the effective backend and supported version, trace ConfigService.applyGraphicsSettings, OptionAsAltService, RetinaModeService and both cursor config writers, then change a temporary fixture twice and compare unrelated bytes and rollback. Show the evidence."

## FEX startup checks

Compare the root d3d9.dll SHA-256 and PE machine with the selected channel. Verify the resolved ICD and both driver selectors. See [FEX recovery and rollback](../../../docs/build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).
