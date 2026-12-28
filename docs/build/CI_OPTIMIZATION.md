# CI Optimization — Universal On-Demand Runtime

## Validation Levels

1. **Docs, static & manifest checks (`docs-and-static`, `ubuntu-latest`, automatic on push/PR):**
   - `python3 scripts/check-migration-docs.py`
   - `python3 scripts/ci/check-linux-static.py` (includes declarative runtime manifest checks)
   - `python3 scripts/ci/validate-runtime-manifests.py`
   - `python3 -m unittest discover -s scripts/ci/tests -v`
2. **Lightweight launcher build & DMG (`workflow_dispatch`, default `runtime_channel: lightweight`):**
   - Runs `swift build`, `swift test`, and `scripts/ci/package-dmg.sh --channel lightweight`.
   - **Skips** `runtime-key`, `runtime-cache`, and `runtime-restore` completely — zero Wine runtime archives downloaded or cached!
   - Uses `actions/cache/restore@v4` + `save@v4` for SwiftPM dependencies keyed on OS, arch, Xcode, Swift, `Package.swift`, and `Package.resolved`.
3. **Opt-in runtime integration channels (`preview-3.3.0-fex`, `r17-rosetta`):**
   - Download pinned upstream runtime archives ONLY when explicitly selected via `workflow_dispatch`.
   - Channel-separated cache keys include runtime identifier, version, archive SHA-256, arch, and schema version so FEX and Rosetta caches never mix.
4. **Hardware validation (owner's M4 MacBook Air, manual DMG testing only):**
   - Launch/shutdown, Metal/DXVK rendering, input/cursor, battery, thermal soak, and in-game compatibility.

## Guardrails

- `.github/workflows/release.yml` remains strictly disabled (`workflow_dispatch` only, `contents: read`, immediate `exit 1`).
- No automatic dispatch of expensive macOS workflows.
- No fabricated build-time or queue-time improvement claims; actual CI timings must be recorded from macOS runs.
