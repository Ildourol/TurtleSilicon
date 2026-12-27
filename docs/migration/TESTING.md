# Testing

Testing strategy for **Tortoise Silicon Mod** at Stage 0 (fork base `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`). No production Swift, CI, packaging or release code is changed in Stage 0. Record only what was actually executed and where; Windows/Linux offline checks never count as macOS runtime, Apple GPU or in-game evidence.

Related documents: [PERFORMANCE.md](PERFORMANCE.md), [ISOLATION.md](ISOLATION.md), [COMPATIBILITY.md](COMPATIBILITY.md), [SECURITY-LICENSING.md](SECURITY-LICENSING.md), [RELEASE.md](RELEASE.md), [TEST-MAP.csv](TEST-MAP.csv), [agents/qa-security.md](../../agents/qa-security.md), and [AGENTS.md](../../AGENTS.md).

## Test Pyramid

| Layer | Scope | Where it runs | When |
|---|---|---|---|
| 0 — Offline documentation and kit checks | Handbook links/consistency, kit checksums and self-tests, whitespace | Windows T3 Code, macOS or Linux (Python 3.9+, Git; no Swift/network) | Every documentation change and before every handoff |
| 1 — Legacy parity harness (optional, Stage 1+) | Donor behavior in `Migration/LegacyParity` with renamed module; 32 donor sources and 9 test/support files; 3 live tests disabled | GitHub Actions macOS runner (non-publishing CI) | After Stage 1 approval and explicit `--tests` import; reference only |
| 2 — Fork Swift tests & unsigned test DMG | `TortoiseSiliconMigrationTests` (optional Stage 1 scaffold, 5 cases) and existing `WoWSiliconSwiftTests` (plus Stage 1 `IsolationAndIdentityTests`) | GitHub Actions macOS runner (`ci-macos.yml`, no release/tags/secrets) | Before and after each slice; produces the test DMG for the owner's Mac |
| 3 — Manual DMG end-testing matrix | Isolation, UI/accessibility, launch/exit, mod ladder, offline behavior, restore on copied client, hardware protocol | Owner's M4 MacBook Air (disposable client copy, CI-built test DMG) | End testing of candidate DMG builds only |
| 4 — In-game verification | Modified Turtle WoW `1.18.1` build `7272` client, direct → VanillaFixes → one mod, DXVK on separate duplicate client | Owner's M4 MacBook Air (disposable client copy, never live game folder) | Stage 2+ baseline and release qualification; not yet performed in this fork |

Parity tests demonstrate donor behavior only. **Never count parity tests as target/fork tests or as evidence that a feature is ported.**

## Commands and Platform Notes

Use `python` on Windows and `python3` on macOS/Linux. All Python checks are dependency-free Python 3.9+.

### Layer 0 — from the fork root

```sh
# Windows
python scripts/check-migration-docs.py
git diff --check
git status --short
```

```sh
# macOS / Linux
python3 scripts/check-migration-docs.py
git diff --check
git status --short
```

Expected: `Handbook OK. Tasks 17 test routes 105 skills 12` (wording may evolve with the check script) and exit code 0; `git diff --check` silent; `git status --short` shows only intended files.

### Layer 0 — from the extracted kit at `<kit-root>`

Keep the kit outside the repository and unchanged. Do not extract the kit ZIP into the checkout.

```sh
# Windows (cmd/PowerShell)
cd <kit-root>
python tools\test_kit.py
```

```sh
# macOS / Linux
cd ~/Downloads/tortoisesilicon
shasum -a 256 -c SHA256SUMS
python3 tools/test_kit.py
```

The kit's `SHA256SUMS` check detects corruption only; it is **not** a publisher signature. At Stage 0, 134 checksum entries verified with 0 failures and 11/11 kit tests passed ([CURRENT-STATE.md](CURRENT-STATE.md)).

### Importing optional Stage 1 tests

From the kit root, after explicit Stage 1 approval on a review branch:

```sh
python tools/import_kit.py <FORK> --tests            # dry run; review every path
python tools/import_kit.py <FORK> --tests --apply    # only after review
```

The importer refuses to replace locally edited files. If Stage 0 docs already changed, review and copy only `overlay/Migration/LegacyParity` to `<FORK>/Migration/LegacyParity` and `optional/Tests/WoWSiliconSwiftTests/TortoiseSiliconMigrationTests.swift` to `<FORK>/Tests/WoWSiliconSwiftTests/TortoiseSiliconMigrationTests.swift`. Never overwrite existing tests. No root package manifest change is required at the audited revision; keep `Migration/LegacyParity` out of Tuist and out of the app; never ship it.

### Layer 1 — legacy parity (optional, macOS only)

Prerequisites: disposable macOS 15+ account, Swift 6, both live flags unset, package at `<FORK>/Migration/LegacyParity`.

```sh
swift test --package-path Migration/LegacyParity
```

- Dependency-free SwiftPM package adapted from Tortoise Mac `74877eb` with renamed module `TortoiseSiliconParity` and historical names/URLs retained deliberately as fixtures.
- **Three historical live tests are disabled** (converted to disabled traits) in this adaptation; do not enable them against live services.
- No CLI, SwiftUI executable, package downloads or release workflows are part of this harness; original CLI/UI remain archived and are not part of the fork.
- `TEST-MAP.csv` lists 105 donor test routes (`donor_file`, `line`, `function`, `mode`, `suggested_task`, `review_alongside`, `coverage`) generated from suite and function names. Inspect each route by hand before claiming a port. Retain source lines for traceability.
- Keep the included MIT license and notices in `Migration/LegacyParity/`.

### Layer 2 — fork Swift tests (macOS only; not runnable on Windows/Linux)

From the fork root on macOS with Swift 6 / Xcode toolchain and after reviewing SwiftPM dependencies (currently Sparkle `2.9.1`, pinned in `Package.resolved`):

```sh
swift build
swift test --filter TortoiseSiliconMigrationTests
swift test
```

- Confirm **five tests actually ran** in `TortoiseSiliconMigrationTests` and there were **no unexpected skips**. The five smoke contracts are: inspection from executable preserves both config files, changing active realm keeps the other choice, Metal edits are idempotent and keep scale, cursor change preserves other graphics options, bottle resolution does not create or migrate files.
- Capture baseline failures separately from new failures before attributing anything to a change.
- Check macOS SDK selection, Sparkle package resolution (`Package.resolved`), and Tuist test discovery when using `tuist generate`.
- Run `swift test --sanitize=address` on macOS as part of leak/memory checks ([PERFORMANCE.md](PERFORMANCE.md)). Do not run it on a machine with live user data.
- At Stage 0 none of these commands were executed (audit workstation is Windows with no Swift/macOS SDK).

## Manual Test Matrix

Run on a disposable macOS account with a disposable **copy** of the client and a fresh bottle. Never run against a live game folder or a user's existing `~/WoWSilicon` / `~/.wine` bottle. Record pass/fail, macOS build, commit SHA and evidence paths.

| Area | Checks |
|---|---|
| Isolation | Fresh app identity, App Support, bottle, logs/caches; no reads/writes to `TurtleSilicon` legacy dir or `WoWSilicon` data; offline start contacts no old host; uninstall leaves unrelated data intact |
| Launch and exit | Cold and warm start; cancel during start; Play stays idle after failure; quit twice; unrelated Wine/child process survives quit; no orphan processes; early-exit error shown |
| UI and accessibility | `650x600` fixed window, narrow width truncation, large text, keyboard-only navigation, VoiceOver labels, reduced motion/contrast where relevant |
| Mod ladder | Direct → VanillaFixes alone → one mod at a time; `VanillaHelpers.dll` off by default; `ComfyAtmosphere` deferred; DXVK only on separate duplicate client |
| Client safety | Snapshot hashes of `WoW.exe`, companion binaries, MPQs, `WTF/`, `dlls.txt`, `AddOns/` before/after inspection; inspection changes none of them |
| Server/realm | Conflicting `realmlist.wtf` and `WTF/Config.wtf` values preserved on cancel; dry-run diff before write; comments/encoding preserved |
| Restore/rollback | Restore from backup on a copied client only; interrupted write leaves last good state; restore recorded settings |
| Diagnostics | Synthetic blocked/early-exit logs retain only safe categories; redaction covers home paths, user names, server hosts, env vars and tokens |
| Network | Offline launch, DNS/connection blocked for old hosts; telemetry off sends nothing; updater disabled/configured only for fork |

For hardware, thermal, battery and soak procedures, use [PERFORMANCE.md](PERFORMANCE.md) and [templates/hardware-test.md](templates/hardware-test.md). For client fingerprints and mod compatibility, use [COMPATIBILITY.md](COMPATIBILITY.md). Never copy proprietary binaries, MPQs, real crash logs, credentials or personal paths into tests or reports.

## Fixture Design

- **Synthetic only**: temporary directories per test (UUID-named under the system temp directory) with cleanup via `defer`; synthetic `WoW.exe` placeholder files (empty or text bytes); fake realm addresses ending in `.invalid`; synthetic `WTF/Config.wtf`, `realmlist.wtf`, `dlls.txt`, `dxvk.conf`, `mtld3d.conf`, `user.reg`, `versions.json` and `Errors/*.txt`; synthetic `ps` process lists for `WineProcessMonitor` unit tests.
- **Zero proprietary binaries in Git**: no game executables, MPQs, wineserver/Wine binaries, third-party mod DLLs, fonts, crash logs, Wine prefixes, telemetry databases, signing keys or credentials. Kit fixtures likewise exclude game/third-party binaries.
- **Metadata fixtures**: exact fingerprints from [COMPATIBILITY.md](COMPATIBILITY.md) are documented identifiers, not binaries; tests must accept synthetic metadata without requiring the real file.
- **Encoding and parser edge cases** built into fixtures: UTF-8 BOM, CRLF/LF/CR, comments before/after whitespace, duplicate keys, case-variant DLL names, long lines, missing files, unreadable permissions, non-UTF-8 bytes in `Config.wtf`.
- **Filesystem safety fixtures**: symlinks and junctions inside temp staging only; relative `..` entries; hardlink attempts; duplicate normalized paths; archive entry bombs (bounded synthetic sizes); read-only directories; low-space simulation via injected filesystem errors where supported.
- **No live mutation**: every test asserts the source fixture tree is unchanged (hash manifest before/after) except the intended disposable output directory.

## Regression and Fault-Injection Matrix (Disposable Data)

| Fault / regression | Required behavior |
|---|---|
| Zip/path traversal or absolute path in addon/mod archive | Rejected before extraction; staging cleaned; existing addons/mods unchanged |
| Symlink/hardlink inside donor or archive tree | Refused during inspection/import; no target outside staging read or written |
| Duplicate normalized names or case-variant `dlls.txt` entries | Clear validation result; preserve declared order; no silent overwrite or sort |
| Expansion size/entry-count limit exceeded | Abort with bounded resource use; last good install intact |
| Interrupted extraction/copy or disk full | No partial replacement; temporary staging removed or resumable; original files unchanged |
| Runtime archive wrong size/SHA-256/root/architecture | Fail closed; previous verified runtime remains selected; offline retry works |
| Downloaded VC++ installer wrong hash/truncated/offline | Fail before executing installer; bottle state unchanged; error shown |
| Corrupt/missing `dlls.txt`, BOM, unreadable file | Visible diagnostic; no launch with silent fallback |
| Malformed/duplicate/CRLF `Config.wtf`, `realmlist.wtf`, `dxvk.conf`, `mtld3d.conf`, `user.reg` | Preserve unrelated lines/comments/encoding; idempotent second write; rollback restores exact prior bytes |
| Live `wineserver` while editing registry/config | Guard blocks direct `user.reg` rewrite or writes through Wine safely; no lost/corrupt registry |
| Cancel during start; quit twice; unrelated Wine/child alive | Cancelled launch leaves no owned orphans; unrelated process survives; UI returns idle/reset |
| Game crash/early exit; missing executable; bad game path | Preflight/exit category shown with recovery action; no stuck `isGameOperationInProgress`; no raw secrets in diagnostics |
| Legacy migration collision (`TurtleSilicon`/`WoWSilicon` dirs) | No deletion or mutation of existing directories; explicit opt-in import only |
| Telemetry disabled or offline; remote config failure | Zero requests when disabled; fail closed (no 100% fallback collection) when config fails |
| Interrupted write/backup restore on copied client | Last good files restored exactly; manifest hashes match pre-test snapshot |

## Per-Stage Evidence Requirements

| Stage | Minimum evidence before exit | Explicitly not sufficient |
|---|---|---|
| Stage 0 — docs/tooling | `check-migration-docs.py` output, `git diff --check`, `git status --short`, kit `test_kit.py`/checksum evidence, source citations (`path:line`, commit SHA), skipped-check list with reasons | "Docs look good"; Linux/Windows checks claimed as macOS tests |
| Stage 1 — isolation/identity/runtime | Dry-run import diff, snapshot before/after of existing prefixes/dirs, offline startup network check, runtime provenance (arch/license/hash/interrupted download), `--tests` parity + `TortoiseSiliconMigrationTests` + existing Swift tests on macOS, independent qa-security review | Merging upstream files wholesale; parity tests counted as fork features |
| Stage 2 — lifecycle/baseline | Cancel/double-quit/unrelated-process evidence, sanitized diagnostics tests, 3 matched M4 runs + 30-min thermal + 20 launch/exit + 2-hour soak with raw logs ([PERFORMANCE.md](PERFORMANCE.md)), leak checks | Single run, mixed resolutions, or unsupported FPS/energy claims |
| Stage 3 — selective migration | Per-feature unit/fault-injection tests (addons, realm, addon checkout, client recognition, diagnostics), UI/accessibility matrix (`650x600`, keyboard, VoiceOver), restore on copied client, live-file hash preservation | Feature claimed from donor parity alone; real credentials in fixtures |
| Stage 4 — native controls | Measured per-setting experiments with rollback and existing-setting preservation, hardware results against exact bundled mtld3d, backend-switch tests | Exposing unverified CVars or combined multi-variable changes |
| Stage 5 — atmosphere/MSAA | Authentic `depth:`/`water:` logs, Metal Validation, INTZ/D24S8/sample-zero/discard/stencil tests on real Apple GPU, performance impact vs stable baseline ([GRAPHICS.md](GRAPHICS.md)) | Linux cross-builds or unverified external binaries treated as hardware proof |
| Release | Clean-machine smoke test, checksums, signing/notarization/stapling verification, license/notice audit, prior-release update and rollback, macOS test run and hardware evidence ([RELEASE.md](RELEASE.md)) | Green build alone; untested update feed; unapproved release actions |

Record exact commands, exit codes, platform and skipped checks in the task/handoff (see [templates/handoff.md](templates/handoff.md) and [templates/PR-review.md](templates/PR-review.md)).

## Skipped-Test Policy

1. Every executed test run must report executed/passed/failed/skipped counts. A filter that matches zero tests, or a missing expected test name, is a failure of the check, not a pass.
2. The three historical live donor tests in `Migration/LegacyParity` are **unconditionally disabled** in the adapted package; keep them disabled and documented. Do not re-enable them or add credentials/network calls to make them pass.
3. Do not use silent `XCTSkip`/early `return` for required contracts. Platform-dependent skips are allowed only with an explicit, recorded reason (for example "macOS-only: not runnable on Windows audit workstation") in the handoff and [CURRENT-STATE.md](CURRENT-STATE.md); they remain **pending**, not passed.
4. `TortoiseSiliconMigrationTests` must report five tests executed with no unexpected skips when run. Existing `WoWSiliconSwiftTests` must be reviewed for unexpected skips and baseline failures separately recorded.
5. Headless/offline CI is not required in Stage 0; do not add CI workflows or execute archived workflows. Do not push commits, tags or releases without explicit approval ([AGENTS.md](../../AGENTS.md)).
6. When a check cannot run (no macOS/Swift toolchain, no M4 hardware, no in-game client), say so plainly and list it as skipped/pending rather than substituting a weaker proxy.
