# Optimization Registry & Preservation Policy

**Machine-readable source of truth:** [`config/performance/optimization-registry.json`](../../config/performance/optimization-registry.json)
**Validator:** [`scripts/ci/validate-optimization-registry.py`](../../scripts/ci/validate-optimization-registry.py) (enforced in `check-linux-static.py` and `.github/workflows/ci-macos.yml` `docs-and-static`)
**Unit tests:** [`scripts/ci/tests/test_optimization_registry.py`](../../scripts/ci/tests/test_optimization_registry.py)

## Preservation Policy

1. **All applicable upstream optimizations must remain preserved** unless there is a documented technical, security, licensing, compatibility, or performance reason to modify or disable them.
2. **Preservation does not mean always enabled.** Optimizations may be active, runtime-specific, client-specific, profile-gated, optional, experimental, or intentionally disabled with documented rationale.
3. **Never silently remove an optimization or silently enable an unverified one.**
4. **Never mix incompatible runtime components.** Rosetta (`rosetta-v3.2.2-r17`) and FEX (`fex-preview-3.3.0-r18`) maintain independent bottles, graphics DLLs, Vulkan ICDs, shader caches, x87 settings, and env vars.
5. **Every upstream sync, runtime bump, and DLL manager change** must review `optimization-registry.json` and log changes in [`docs/upstream/OPTIMIZATION_CHANGE_HISTORY.md`](../upstream/OPTIMIZATION_CHANGE_HISTORY.md).

## Regression Approval Gate

Before accepting any performance-sensitive change, verify:
1. Affected `OPT-*` IDs, runtime(s), and client signatures.
2. Whether upstream v3.2.2 (Rosetta) or Preview 3.3.0 (FEX) behavior is preserved.
3. Whether graphics DLLs, Wine env vars, registry keys, executable patches, and required DLL load order are preserved.
4. Whether matched M4 MacBook Air benchmarking is required before promoting claims.
5. Whether rollback steps exist and are tested.

## Active Registry Summary (2026-12-28)

Observed totals from `config/performance/optimization-registry.json` (**32 entries**):

| ID | Name | Runtime | Default | Classification | Verification |
|---|---|---|---|---|---|
| `OPT-CPU-001` | Rosetta `x87sidecar` cooperative attach | Rosetta | Optional | `preserved_and_active` | `archive_verified` |
| `OPT-CPU-002` | Rosetta `rosettax87` JIT helper | Rosetta | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-CPU-003` | FEX `disableafp` + split-lock relaxation (`wowsilicon-launch`) | FEX | Enabled | `accidentally_removed` → **Restored** | `archive_verified` |
| `OPT-CPU-004` | ARM64 Wine native wrapper + `xtajit.dll` FEX core | FEX | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-CPU-005` | `WINE_LARGE_ADDRESS_AWARE=1` (4 GB VA space) | Both | Enabled | `preserved_and_active` | `source_verified` |
| `OPT-CPU-006` | FEX `xtajit` disk cache / TSO / multiblock tuning | FEX | Disabled | `requires_hardware_benchmarking` | `unverified` |
| `OPT-CPU-007` | Generation-keyed runtime trust & verification cache | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-GFX-001` | FEX DXVK 3.1.1 (`2a8f5f76…`) + KosmicKrisp pin | FEX | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-GFX-002` | Rosetta D9VK 1.10.3 (`033cef34…`) + MoltenVK / optional KosmicKrisp (`61fb0493…`) | Rosetta | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-GFX-003` | Rosetta `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1` + `DXVK_ASYNC=1` | Rosetta | Enabled | `preserved_and_active` | `source_verified` |
| `OPT-GFX-004` | MTLd3D matched versions (`v0.7.0` Rosetta / `v0.13.0` FEX) | Both | Enabled | `runtime_specific` | `archive_verified` |
| `OPT-GFX-005` | Per-bottle DXVK & Metal shader cache isolation | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-GFX-006` | Cursor scaling parity (`dxvk.conf` + `mtld3d.conf`) | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-WINE-001` | `winemac` ignore unchanged screen parameters (`0009`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-WINE-002` | `winemac` avoid cursor hide/show present stalls (`0010`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-WINE-003` | `winemac` ignore momentum scroll events (`0011`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-WINE-004` | `winemac` GCMouse raw mouse input (`0012`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-WINE-005` | `winemac` client surface conversion & origin (`0001`, `0004`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-WINE-006` | Wine audio patches (`0006`, `0007`) + isolated control paths | Both | Enabled | `preserved_with_modifications` | `archive_verified` |
| `OPT-WINE-007` | Legacy wininet skip (`0008`), HKL (`0005`), profile isolation (`0013`) | Both | Enabled | `preserved_and_active` | `archive_verified` |
| `OPT-EXE-001` | Vanilla Tweaks isolated `WoW_tweaked.exe` generation | Both | Disabled | `preserved_with_modifications` | `source_verified` |
| `OPT-EXE-002` | Turtle WoW 1.18.1 exact size + SHA-256 fingerprint gate | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-EXE-003` | OctoMac/Tortoise-Mac `ExeTweaks`/`OctoExe`/`wow_turbo` patches | None | Disabled | `incompatible` | `source_verified` |
| `OPT-DLL-001` | `LibSiliconPatch` (x87-to-SSE2 optimization DLL) | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-DLL-002` | `winerosetta.dll` managed Rosetta shim & ordering | Rosetta | Enabled | `preserved_with_modifications` | `archive_verified` |
| `OPT-DLL-003` | Byte-preserving `dlls.txt` & FEX loader safety guard | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-DLL-004` | `VanillaHelpers.dll` v1.1.2 (disabled by default; pinned trial) | Rosetta | Disabled | `intentionally_disabled` | `unverified` |
| `OPT-DLL-005` | `wow_turbo.dll` (fail-closed pending FMOD/M4 tests) | Both | Disabled | `requires_hardware_benchmarking` | `archive_verified` |
| `OPT-DISPLAY-001` | `RetinaMode` live-`wineserver` guard & UUID temp batch | Both | Disabled | `preserved_with_modifications` | `source_verified` |
| `OPT-DISPLAY-002` | Effective resolution/VSync/refresh diagnostics | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-POWER-001` | Adaptive launcher polling (15 s idle / 5 s game) & animation pause | Both | Enabled | `preserved_with_modifications` | `source_verified` |
| `OPT-POWER-002` | Named Performance Profiles (Reference / Enhanced / Safe / Exp.) | Both | Enabled | `preserved_and_active` | `source_verified` |

> Exact entry count is validated automatically by `python scripts/ci/validate-optimization-registry.py`. Every entry in the table above must match `config/performance/optimization-registry.json`.

## Classification Definitions

- `preserved_and_active` — Matches upstream intent and executes on target launch paths.
- `preserved_but_inactive` — Source retained, gated off pending condition.
- `preserved_with_modifications` — Preserved with documented safety, isolation, or reliability improvements.
- `runtime_specific` — Applies strictly to FEX or Rosetta.
- `client_specific` — Applies only to matched client signatures.
- `accidentally_removed` — Lost during prior refactor (must be restored or formally justified).
- `intentionally_disabled` — Off by default with documented reason (e.g., `VanillaHelpers.dll`).
- `superseded` — Replaced with verified equivalent.
- `incompatible` — Verified unsafe or unsupported for Turtle WoW 1.18.1 build 7272.
- `unverified` / `requires_additional_research` / `requires_hardware_benchmarking` — Requires further source or M4 hardware evidence before enabling.

## Safety Restrictions

Never disable checksum verification, archive integrity checks, executable signature gates, client isolation, or quarantine protections in pursuit of performance. Never apply stock Vanilla 1.12.1 binary offsets to Turtle WoW 1.18.1 build 7272 without exact signature verification.
