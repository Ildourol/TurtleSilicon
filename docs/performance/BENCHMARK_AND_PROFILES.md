# Performance Profiles & Five-Way M4 Benchmark Framework

## Named Performance Profiles

Implemented in [`Sources/WoWSiliconSwift/Services/PerformanceProfile.swift`](../../Sources/WoWSiliconSwift/Services/PerformanceProfile.swift), persisted per profile via `MainDashboardViewModel.performanceProfileBinding()`, and selectable in **Options → General → Performance Profile** ([`OptionsView.swift`](../../Sources/WoWSiliconSwift/Views/OptionsView.swift)) without mutating user DLLs or saved preferences.

For **Upstream Reference** and **Safe Mode**, `TemporaryOptionalDLLExclusion` temporarily comments out optional third-party entries in `dlls.txt` (prefix `# [profile-excluded] `) **only inside isolated managed client copies** under `TortoiseSiliconMod/`, saves an exact verified backup (`dlls.txt.tortoise-profile-backup`), omits custom user environment variables for that session, refuses non-isolated client folders / symlinks / active `CompanionTrial` / `Show Terminal`, and restores the exact original bytes after exit (and recovers stale backups on next launch).

| Profile | Purpose | Optional User DLLs | Vanilla Tweaks | Rosetta x87 | Experimental |
|---|---|---|---|---|---|
| **Upstream Reference** (`upstream_reference`) | Reproduces WoWSilicon v3.2.2 (Rosetta r17) or Preview 3.3.0 (FEX r18) launch behavior for parity diagnosis | Temporarily excluded | Allowed if configured | Saved profile backend | Off |
| **TurtleSilicon Enhanced** (`enhanced`, default) | Full verified upstream optimizations plus configured DLLs, graphics settings, and launcher improvements | Allowed | Allowed if configured | Saved profile backend | Off |
| **Safe Mode** (`safe_mode`) | Minimal verified runtime launch for triage | Temporarily excluded | Temporarily disabled | Disabled (stock Rosetta) | Off |
| **Experimental** (`experimental`) | Explicit opt-in only for candidate M4 tests | Allowed | Allowed if configured | Saved profile backend | Allowed (opt-in) |

> Security, checksum verification, client isolation, and `VanillaHelpers.dll` default-disabled guardrails remain active in **all four profiles**.

## Matched Five-Way M4 MacBook Air Benchmark

Template: [`docs/migration/templates/five-way-benchmark.csv`](../migration/templates/five-way-benchmark.csv) (all hardware result cells `TBD` — no fabricated numbers).

| Variant | Commit / Runtime | Purpose |
|---|---|---|
| `original_v3.2.2` | `5276d926` / `rosetta-v3.2.2-r17` / `mtld3d v0.7.0` | Known working Rosetta baseline |
| `rosetta_reference` | `HEAD` / `rosetta-v3.2.2-r17` / `upstream_reference` | Rosetta parity vs original v3.2.2 |
| `rosetta_enhanced` | `HEAD` / `rosetta-v3.2.2-r17` / `enhanced` | Overhead/gain of TurtleSilicon features on Rosetta |
| `fex_reference` | `HEAD` / `fex-preview-3.3.0-r18` / `upstream_reference` | FEX parity vs Preview 3.3.0 |
| `fex_enhanced` | `HEAD` / `fex-preview-3.3.0-r18` / `enhanced` | Overhead/gain of TurtleSilicon features on FEX |

### Required Controlled Conditions
- Identical Turtle WoW 1.18.1 build 7272 copy (exact SHA-256 recorded), character, location, camera path, addons, graphics settings, **physical pixel resolution** (not logical window points), window mode, VSync, FPS cap, power source, brightness, and thermal starting state.
- Separate **cold** vs **warm** starts and **cold** vs **warm** shader caches.
- Collect at least **3 matched runs** per variant (plus 30-min fanless thermal soak, 20 launch/exit cycles, and 2-hour soak per [`PERFORMANCE.md`](../migration/PERFORMANCE.md)).
- Scenarios: character select, world load, indoor, outdoor, dense city, crowded NPC/playerbots (note server latency separately!), combat, camera rotation, long view distance, addon-heavy, DLL-heavy, extended session.

### Preliminary Investigation Thresholds (Not Guarantees)
| Metric | Investigation Threshold |
|---|---|
| Average FPS | > 3% reduction |
| 1% low FPS | > 5% reduction |
| p99 frame time | > 5% increase |
| Game memory footprint | > 10% increase |
| Startup time | > 10% increase |
| Launcher idle/game CPU overhead | Persistent measurable increase |

### Comparing recorded runs

Use a separate copy of the five-way CSV for each scene and cache state. Replace HEAD and TBD metadata with the tested values. Match run indices across variants and keep at least three pairs. Keep the same DLL set for a direct comparison. Record missing measurements as unavailable.

```sh
python -B scripts/ci/compare_benchmark.py runs.csv original_v3.2.2 rosetta_reference
```

The report compares medians across the matched runs. A null metric means incomplete data. A null percentage means the baseline was zero. A flag calls for further investigation using the thresholds above. Inspect individual runs and thermal drift before drawing conclusions.
