---
name: client-preflight
description: "Classify local client and loader metadata for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Classify local client and loader metadata

**Permission class:** `read-only` (no writes; hardware or live-client work `needs separate authorization`).

**Owner roles:** compatibility (cross-review with qa-security).

**Trigger:** Use when inspecting a client folder, executable/DLL fingerprints, `dlls.txt` loader metadata, server/patchlist state or client profiles for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/COMPATIBILITY.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA and pinned revision.
- Read-only access to synthetic metadata; never execute client binaries or touch live files.
- Hardware/live-client work requires a separately approved disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. Compare size and SHA-256 digest to the documented profiles without executing anything (for example Tweaked `WoW.exe` build 7272, 4,907,008 bytes; `VanillaFixes.exe` 1.5.3; `VfPatcher.dll` 1.5.3; full hashes in [COMPATIBILITY.md](../../../docs/migration/COMPATIBILITY.md)).
2. Inspect BOM, line endings, paths, comments before whitespace trimming, duplicates, case-variant names, oversize files, missing components and inactive DLL entries in `dlls.txt`.
3. Check server state: compare `realmlist.wtf` and `WTF/Config.wtf` sources for conflicting `realmList`/`patchlist` and record a dry-run diff without writing.
4. Report known, unknown and blocked states separately with a reversible next step. Keep `VanillaHelpers.dll` disabled by default (reported FEX blocker), `ComfyAtmosphere` off for baseline, and do not auto-install `wow_turbo`/`libSiliconPatch`.
5. Flag audit hazards found in source: `ModService.writeDllsFile` alphabetical sort destroying DLL load order; `handleVersionMismatchConfirmation` deleting `WoW_tweaked.exe` before regeneration; `LaunchService.makeShellCommand` env ordering; `ConfigService` non-UTF-8 clobber.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, SHA, file paths and digests (never account names, server addresses or tokens), synthetic inputs, commands, exit codes, observed versus expected classification, skipped checks, risks and rollback. Include file:line/symbol citations for source claims.

**Failure handling:** Stop if evidence is missing, user state is at risk, or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** This skill is read-only; make no client changes. If a local fixture was created, delete only your own temporary fixture or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Stop conditions:** Stop on an unrecognized executable, an attempted binary mutation, an unreadable/BOM/oversize file without a fixture, any request to overwrite `WoW.exe`, companion binaries, MPQs, `WTF/`, `dlls.txt` or `AddOns/`, or missing synthetic fixture evidence.

**Example invocation:** "Load client-preflight and follow the COMPATIBILITY playbook for TS-08/TS-09. Compare synthetic metadata size and digest to the documented profiles without executing anything; inspect BOM, CRLF, comment-before-trim, duplicate/case-variant and inactive DLL entries; report known/unknown/blocked states with the next reversible step. Show the evidence."
