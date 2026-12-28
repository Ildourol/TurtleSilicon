---
name: upstream-sync
description: "Run the upstream optimization synchronization gate before integrating changes from WoWSilicon, WineAndAqua, FEX, Tortoise-Mac, or OctoMac."
---

# Upstream Synchronization Gate

**Permission class:** `read-only` for diff/inventory; `writes local files` only after approval.

## Purpose
Ensure every upstream update reviews added, removed, modified, and bypassed optimizations before integration and records the decision in the synchronization ledger.

## Prerequisites
- Read [`AGENTS.md`](../../../AGENTS.md), [`INTEGRATION_LEDGER.md`](../../../docs/upstream/INTEGRATION_LEDGER.md), and [`OPTIMIZATION_CHANGE_HISTORY.md`](../../../docs/upstream/OPTIMIZATION_CHANGE_HISTORY.md).
- Compare **both Git source and actual binary release assets** (e.g., `v3.2.2` vs `Preview3.3.0` differ only in 2 telemetry files in Git while payloads are completely different).

## Procedure
1. Record immutable upstream tag, commit SHA, asset byte size, and SHA-256.
2. Diff runtime locks, Wine patches (`0001`–`0018`), `d3d9.dll` / `mtld3d` / Vulkan ICD pins, `wowsilicon-launch` env vars, registry keys, `dlls.txt` handling, and executable patch preconditions.
3. Classify every changed optimization in `config/performance/optimization-registry.json`.
4. Append a dated entry to `docs/upstream/OPTIMIZATION_CHANGE_HISTORY.md` and update `docs/upstream/INTEGRATION_LEDGER.md`.
5. Run `python scripts/ci/validate-optimization-registry.py`, `python scripts/ci/validate-runtime-manifests.py`, `python scripts/ci/check-linux-static.py`, and `python scripts/check-migration-docs.py`.

## Safety Restrictions
- Never auto-merge upstream branches or execute archived CI/release workflows.
- Never replace existing runtime bottles, user DLLs, or client files.
- Never omit source-availability or licensing gaps from the ledger.

## Output & Rollback
Deliver a table of added/removed/modified/unverified items, updated ledger links, and exact rollback commit/manifest references.
