---
name: optimization-audit
description: "Audit and preserve upstream WoWSilicon Rosetta v3.2.2 and FEX Preview 3.3.0 optimizations, registry entries, DXVK/MTLd3D pins, Wine env/registry parity, and performance profiles."
---

# Optimization Preservation & Parity Audit

**Permission class:** `read-only` for audits; `writes local files` only inside approved scope.

## Purpose
Prevent accidental removal or drift of upstream performance optimizations across Rosetta (`rosetta-v3.2.2-r17`) and FEX (`fex-preview-3.3.0-r18`), and keep `config/performance/optimization-registry.json` authoritative.

## Prerequisites
- Read [`AGENTS.md`](../../../AGENTS.md), [`OPTIMIZATION_REGISTRY.md`](../../../docs/performance/OPTIMIZATION_REGISTRY.md), and [`ROSETTA_AND_UPSTREAM_PARITY.md`](../../../docs/performance/ROSETTA_AND_UPSTREAM_PARITY.md).
- Pin exact commit SHAs: `5276d926` (v3.2.2), `2d383ffa` (Preview 3.3.0), `74877eb` (Tortoise-Mac), `248bb41` (OctoMac).

## Procedure
1. Trace the **effective launch path** (`LaunchService`, `BundledWineRuntime`, `RuntimeProvider`, `RuntimeSession`, `PatchService`, `GraphicsRuntime`), not just textual diffs.
2. Verify FEX/Rosetta env isolation (`PerformanceProfile.stripCrossRuntimeEnvironment`), DXVK/D9VK/MTLd3D pins (`validate-runtime-manifests.py`), `dlls.txt` load order & byte preservation, and `OptimizationDiagnostics` log parsing.
3. Update `config/performance/optimization-registry.json` for every affected `OPT-*` entry with immutable SHA, dependencies, conflicts, verification status, tests, and rollback.
4. Run offline checks:
   ```sh
   python scripts/ci/validate-optimization-registry.py
   python scripts/ci/validate-runtime-manifests.py
   python scripts/ci/check-linux-static.py
   python -B -m unittest discover -s scripts/ci/tests -v
   python scripts/check-migration-docs.py
   git diff --check
   ```

## Safety Restrictions
- Never enable unverified binary offsets, `VanillaHelpers.dll`, or experimental FEX tuning by default.
- Never claim performance parity without matched M4 MacBook Air benchmark measurements.
- Never compile Swift, dispatch macOS CI, push, or modify live client files without approval.

## Output & Rollback
Report exact `OPT-*` IDs, file:line evidence, verification labels (`source_verified` / `archive_verified` / `unverified`), failed checks, and rollback steps. Revert only scoped edits on failure.
