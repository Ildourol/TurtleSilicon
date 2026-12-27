# CI/CD Audit — Tortoise WoW (`feat/ci-pipeline`)

**Base commit audited:** `93adaeeadd7ad1c9f46fc51c773a5b6d9033f371` (`tortoise` / `feat/ci-pipeline`)  
**Scope:** Non-publishing GitHub Actions CI workflow (`.github/workflows/ci-macos.yml`), runner compatibility gating, caching strategy, runtime provenance, and artifact packaging contracts.  
**Unchanged boundary:** `.github/workflows/release.yml` remains disabled (`on: workflow_dispatch`, immediate `exit 1`, `permissions: contents: read`; never pushes tags, never creates releases, never touches upstream `WoWSilicon/wowsilicon.github.io`).

---

## 1. Verified Run History (`tortoise`)

| Run ID | Commit | Runner | Outcome | Queue Wait | Execution Breakdown (observed) |
|---|---|---|---|---:|---|
| `52160792279` | `67e6a8e` | `macos-26` | Attempt 1 cancelled; Attempt 2 failed tests | Attempt 1: 15m01s timeout | Attempt 2 built Swift, failed 194/195 unit tests (`TroubleshootingServiceTests.swift:84`; fixed in `4c29c0c`). |
| `52169989808` | `4c29c0c` | `macos-26` | Attempt 1 cancelled; Attempt 2 failed DMG verify | Attempt 1: 15m01s timeout; Attempt 2: 5s | Total **5m28s**: `swift build` 1m12s, `swift test` 43s (196/196 passed), `mingw-w64` 58s, runtime restore 10s, DMG build 1m57s, DMG verify 8s — failed on `cmp` missing `Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/DllLoader/libDllLdr.dll`. |
| `52170014295` | `4c29c0c` | `macos-15` | Cancelled | 15m01s timeout | Did not start. |
| `52170019404` | `4c29c0c` | `macos-15-intel` | Cancelled | 15m00s timeout | Did not start. |
| `52176350147` | `93adaee` | `macos-15-intel` | In progress (read-only) | 10m05s | Finished `Build package` (`2m06s`) and `Run unit tests` (`56s`) on `x86_64`; moved to `mingw-w64` (cannot package `arm64` DMG). |
| `52174515160` | `93adaee` | `macos-15` | Cancelled (read-only) | 15m00s timeout | Cancelled at `22:02:05Z` without starting. |
| `52172634340` | `93adaee` | `macos-26` | Cancelled (read-only) | 15m01s timeout | Cancelled at `22:02:05Z` without starting. |

*Note:* Queue wait and execution times above are observed from the orchestrator's GitHub Actions audit. Runs `52176350147`, `52174515160`, and `52172634340` were observed read-only and were not cancelled, rerun, or modified.

---

## 2. Issues Identified in Prior Workflow (`93adaee`)

1. **No pre-flight runner compatibility check:** Dispatches on `macos-15-intel` (`x86_64`) or `macos-15` (`arm64`, macOS 15) entered cache restore and Swift compilation before discovering incompatibility with `Makefile`'s `--arch arm64` build or Preview 3.3.0's `LSMinimumSystemVersion: 26.5`.
2. **Unnecessary macOS runs on ordinary pushes/PRs:** `swift-build-and-test` had no event/label gate, so every branch push to `tortoise`, `main`, `stage*/**`, or `feat/**` could queue a macOS runner even for docs-only edits.
3. **Single `cancel-in-progress: true` concurrency policy:** `ci-macos-${ref}-${runner}` allowed newer dev pushes or manual retries to cancel in-flight packaging/compatibility dispatches, and did not separate packaging, compatibility, and dev queues.
4. **Weak SwiftPM cache key:** `spm-${{ runner.os }}-${{ runner.arch }}-${{ hashFiles('Package.swift', 'Package.resolved') }}` omitted Xcode and Swift versions, risking stale dependency artifacts across image updates.
5. **No Wine runtime archive cache:** Every DMG build re-downloaded and extracted the `199,199,827`-byte Preview ZIP (`569,826,716` bytes extracted) or the `63,744,856`-byte r17 tarball without caching the verified original archive.
6. **In-tree DLL staging:** Preview DLLs were copied directly into `Sources/WoWSiliconSwift/Resources/Patching/` inside the checkout instead of an isolated staging directory (`.build/runtime-dlls`), mutating tracked/source paths during packaging.
7. **Missing SwiftPM bundle layout handling prior to `93adaee`:** Run `52169989808` failed on `cmp` because the workflow assumed `Contents/Resources/Patching/` inside `WoWSilicon-swift_WoWSiliconSwift.bundle`. Commit `93adaee` addressed both layouts; Worker 4's `scripts/ci/package-dmg.sh` centralizes staging and verification.
8. **Unconditional Homebrew metadata update:** `brew install mingw-w64` took 58s on run `52169989808`, largely due to Homebrew auto-updating formula metadata on fresh runners.
9. **Inline static checks and shell logic:** Static checks, runtime restoration, and DMG packaging lived inline in YAML, making them untestable offline on Linux/Windows.
10. **Default `build_unsigned_dmg: true`:** Accidental `workflow_dispatch` runs triggered full DMG packaging and runtime download by default.
11. **Double-compressed artifact upload & missing manifest/report:** `actions/upload-artifact@v4` defaulted to gzip compression on an already UDZO-compressed `.dmg`, and did not attach structured build manifests or timing reports.

---

## 3. Changes Applied on `feat/ci-pipeline` (Worker 1 Scope)

| Area | Change | File(s) |
|---|---|---|
| Pre-flight gating | Validate runner arch, macOS version, channel, and mode via `check-runner-compat.sh` **before** cache restore or compile. | `.github/workflows/ci-macos.yml`, `scripts/ci/check-runner-compat.sh` |
| Event gating | Fast Linux `docs-and-static` runs on `push`/`pull_request`; macOS job runs only on `workflow_dispatch` or PRs labeled `run-macos-ci`. | `.github/workflows/ci-macos.yml` |
| Concurrency isolation | Job-level dynamic groups: `ci-package-...` (`cancel-in-progress: false`), `ci-compat-...` (`cancel-in-progress: false`), `ci-dev-...` (`cancel-in-progress: true`); `docs-and-static` protects `workflow_dispatch` runs from cancellation by pushes. | `.github/workflows/ci-macos.yml` |
| Safe defaults | `mode` defaults to `test-only`, `build_unsigned_dmg` defaults to `false`, `runtime_channel` defaults to `preview-3.3.0-fex`. | `.github/workflows/ci-macos.yml` |
| SwiftPM cache | Split `actions/cache/restore@v4` + `actions/cache/save@v4` (saved when `swift build` succeeds and key was not an exact hit); key includes `runner.os`, `runner.arch`, Xcode version, Swift version, `Package.swift`, and `Package.resolved`. Only `.build/repositories`, `.build/checkouts`, and `.build/artifacts` are cached. | `.github/workflows/ci-macos.yml` |
| Runtime cache | Key computed via `scripts/ci/runtime-cache-key.py`; only `.cache/wine-runtime` (original verified archive) is cached using exact-match restore (no loose `restore-keys`). Corrupt cache handling is performed by `scripts/ci/restore-runtime.sh`. | `.github/workflows/ci-macos.yml` |
| Clean DLL staging | DLLs are staged to `.build/runtime-dlls` and consumed by `scripts/ci/package-dmg.sh` without modifying `Sources/`. | `.github/workflows/ci-macos.yml` |
| `mingw-w64` install | Skipped if preinstalled; uses `HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1` with one fallback retry without auto-update suppression if metadata is missing. | `.github/workflows/ci-macos.yml` |
| Structured reporting | `write-build-report.py` generates `build-report.md` (appended to `$GITHUB_STEP_SUMMARY`) and `build-report.json`, separating queue wait from execution stages and marking unmeasured metrics explicitly. | `scripts/ci/write-build-report.py`, `.github/workflows/ci-macos.yml` |
| Artifact upload | `compression-level: 0`, `retention-days: 14`, `if-no-files-found: error`; uploads only `*.dmg`, `*.dmg.sha256`, `build-manifest.json`, `build-report.json`, and `build-report.md`. | `.github/workflows/ci-macos.yml` |
| Third-party actions | Zero new third-party actions; uses only official `actions/checkout@v4`, `actions/setup-python@v5`, `actions/cache/{restore,save}@v4`, and `actions/upload-artifact@v4`. | `.github/workflows/ci-macos.yml` |
| Modular Linux checks | `docs-and-static` invokes `scripts/check-migration-docs.py`, `scripts/ci/check-linux-static.py`, and `python3 -m unittest discover -s scripts/ci/tests -v`. | `.github/workflows/ci-macos.yml` |

---

## 4. Known Operational Caveats

- **Immutable cache keys on corruption:** GitHub Actions caches are immutable per key. If `scripts/ci/restore-runtime.sh` reports `corrupt-fallback` on a cache hit, it safely falls back to a verified clean download, but `actions/cache/save@v4` cannot overwrite the corrupt entry under the same key. Deleting the bad cache entry via GitHub Actions cache UI/API (or bumping the key schema version in `runtime-cache-key.py`) clears it permanently.
- **Queue wait inside the runner:** With `permissions: contents: read`, the runner cannot query the GitHub Actions API for job `created_at` vs `started_at`. Inside CI, `queue_wait` is therefore honestly reported as `not measured / unavailable` unless supplied externally via `--queue-seconds`.
- **Release & source provenance:** `.github/workflows/release.yml` remains disabled. Public DMG distribution still requires resolving Preview Wine r18 source availability, donor notices, signing identity, notarization, and fork Sparkle keys (tracked outside this CI task).
- **Offline verification boundary:** Scripts and YAML are verified offline on Windows/Python/Git Bash; actual macOS runner execution (`swift build`, `swift test`, `restore-runtime.sh`, `package-dmg.sh`) and M4 MacBook Air end testing remain pending.
