---
name: addon-safety
description: "Review a repository or archive install for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Review a repository or archive install

**Permission class:** `writes local files` (assigned scope and disposable fixtures only; live-client or hardware work `needs separate authorization`).

**Owner roles:** addons (cross-review with qa-security).

**Trigger:** Use when reviewing an addon repository, archive install/update/removal, backup/rollback behavior, or `AddonService`/`ZipInstaller`/`SafeFS` changes for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/SECURITY-LICENSING.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), base SHA and pinned revision.
- Synthetic archive/repository manifests with source identity, expected root and checksums.
- A disposable fixture tree; hardware/live-client work requires a separately approved disposable setup.
- Read mode produces a report only. Local mode writes only in the assigned scope.

**Ordered procedure:**

1. Check source identity and expected root against synthetic manifests; require origin, immutable revision and checksum.
2. Reject nested traversal paths escaping staging, symlink/hardlink escapes, duplicate normalized or case-colliding names, excessive expansion, overwrite of unmanaged files and partial replacement.
3. Exercise traversal, case collisions, symlinks, cancellation and full-disk/interrupted extraction in disposable fixtures.
4. Preserve a locally edited addon and favorites; prove staged-backup rollback restores them.
5. Verify original content hashes and that unmanaged edits survive rollback.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux from the fork root, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, base/branch SHA, input manifest/checksum, fixture paths, commands, exit codes, observed versus expected results, first failed step, skipped checks, risks and rollback. Cite source paths, lines and symbols for claims. Confirm no real `AddOns/` files or credentials were touched.

**Failure handling:** Stop if evidence is missing, user state/favorites are at risk, or the selected stage excludes the procedure. Preserve the original fixture and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Restore the staged backup for the fixture, verify original hashes and that unmanaged edits survive, then delete only temporary fixtures you created. For tracked edits, revert the reviewed diff; never reset a shared checkout.

**Stop conditions:** Stop on a path escaping the disposable root, symlink/hardlink escape, duplicate normalized name, missing provenance/checksum, unmanaged overwrite, credential in a fixture or any write to a live `AddOns/` directory.

**Example invocation:** "Load addon-safety and follow the SECURITY-LICENSING playbook for TS-11. Test a synthetic nested traversal archive, a symlink/case collision, cancellation and full disk; prove a locally edited addon and favorites survive a failed update via staged backup rollback. Show the evidence."
