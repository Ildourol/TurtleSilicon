---
name: upstream-audit
description: "Compare pinned and current source for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Compare pinned and current source

**Permission class:** `read-only` (no branch changes, merges, pushes or release actions).

**Owner roles:** lead, upstream (cross-review with qa-security).

**Trigger:** Use when comparing pinned vs current source, checking drift or provenance, verifying release/preview notes against actual code, or auditing `WoWSilicon` upstream sync for Tortoise Silicon Mod (`Ildourol/TurtleSilicon`).

**Prerequisites:**

- Read [the playbook](../../../docs/migration/BASELINES.md), [UPSTREAM.md](../../../docs/migration/UPSTREAM.md), [SOURCE-MAP.md](../../../docs/migration/SOURCE-MAP.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), pinned base SHA and candidate/tag SHA; resolved local refs.
- Clean working tree or recorded `git status --short`; no network fetch without approval if remotes are unverified.

**Ordered procedure:**

1. Record `git rev-parse HEAD`, `git status --short` and `git remote -v` (redact credentials). Confirm origin is the fork and upstream is `WoWSilicon`.
2. Compare `Package.swift`, `Project.swift`, `Packaging`, `Info.plist`, `Makefile`, `.github/workflows/release.yml`, bundled runtime locks and source directories using `git diff --stat BASE...CANDIDATE` and `git log --oneline BASE..CANDIDATE` with resolved SHAs.
3. Verify source vs notes: at `2d383ff`, the tree is `3.2.2` + two telemetry commits with x86_64 Wine `11.13` (`r17`), `mtld3d v0.7.0`, DXVK `3.1`; it does not contain the advertised Preview 3.3.0 ARM64 Wine, FEX, `mtld3d 0.13.0`, DXVK `3.1.1` or macOS 26.5+ source.
4. List asset-only components separately and block any unverified distribution; distinguish tag, main, release notes, packaged assets and actual code. Never silently substitute a new release.
5. If a sync rehearsal is requested, do it only in a disposable worktree after approval, never auto-merge and never force-push.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, base/candidate SHAs, explicit comparison commands and exit codes, file:line citations, drift table, asset-only list, observed versus inferred findings, skipped checks, risks and rollback. Never claim a feature exists from a release note alone.

**Failure handling:** Stop if evidence is missing, user state is at risk or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Read-only audit does not change branches or remotes. Delete only your own temporary disposable worktree if one was approved, and restore tracked docs from the reviewed pre-edit diff. Never reset a shared checkout, auto-merge or force-push.

**Stop conditions:** Stop on unresolved SHAs, unexpected remotes, credentials in remote URLs, missing provenance for release-only files, an unverified distribution target, a conflict between Preview notes and source that a task assumes exists, or a request to merge/force-push/substitute a release.

**Example invocation:** "Load upstream-audit and follow the BASELINES playbook for TS-01. Record git rev-parse HEAD and git status --short; compare Package.swift, Project.swift, Packaging, Makefile and release workflow between 2d383ff and v3.2.2; document the Preview 3.3.0 mismatch, list asset-only components and block unverified distribution. Show the evidence."
