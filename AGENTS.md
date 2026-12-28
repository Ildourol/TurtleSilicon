# Tortoise Silicon Mod — Agent & Contributor Instructions

Repository: `https://github.com/Ildourol/TurtleSilicon` (fork of `https://github.com/WoWSilicon/WoWSilicon`).
Product name: **Tortoise Silicon Mod**.
Current stage: **Stage 1 — Baseline, Identity & Isolation (`stage1/isolation`)** (TS-01 documented; TS-02 and TS-03 implemented locally, pending macOS `swift build`/`swift test`; no pushes, tags, or releases).

Start with [docs/migration/README.md](docs/migration/README.md), [docs/migration/CURRENT-STATE.md](docs/migration/CURRENT-STATE.md), and [docs/migration/TASKS.md](docs/migration/TASKS.md).

## Hard Boundaries

1. **Preserve WoWSilicon ancestry and architecture.** Keep the `WoWSiliconSwift` module name initially. Extend existing services additively instead of replacing the app or creating duplicate launchers/trackers/indexes.
2. **Isolation before launch.** Never launch an unisolated build against a user's live game folder, Wine bottle (`~/WoWSilicon` / `~/.wine`), or `~/Library/Application Support/WoWSilicon`. **Critical collision:** `MigrationService.swift` uses `legacyDirectoryName = "TurtleSilicon"` and deletes colliding legacy files on launch.
3. **Immutable upstream references & private kit.** Keep the extracted migration kit (including `archive/`) outside this repository and unchanged. Do not execute archived CI workflows, release scripts, or superseded prompts.
4. **No unauthorized actions.** Do not modify production Swift code during Stage 0. Never push tags (`v*.*.*` triggers `.github/workflows/release.yml`, which targets upstream `WoWSilicon/wowsilicon.github.io`), publish releases, run signing/notarization, or push commits without explicit approval.
5. **No unverified claims.** Separate *observed in source*, *inferred*, *proposed*, *tested on macOS*, *verified in game*, and *unknown*. Never treat Linux/Windows offline checks as macOS runtime or Apple GPU verification.
6. **Protect live client files.** Never overwrite `WoW.exe`, companion binaries, MPQs, `WTF/`, `dlls.txt`, or `AddOns/` as a side effect of inspection. Keep `VanillaHelpers.dll` disabled by default (reported FEX blocker). Defer `ComfyAtmosphere` and advanced MSAA until Stage 5.

## Build, CI & Mac End-Testing Workflow

1. **Author, audit, port, and run offline checks here (T3 Code / Windows)** — or in Codex Cloud only if async PR editing is desired (neither Windows nor Linux Codex Cloud has the macOS SDK).
2. **Compile, run `swift test`, and build unsigned test DMGs via GitHub Actions macOS runners** using a dedicated, non-publishing CI workflow (while `.github/workflows/release.yml` remains disabled and never pushes tags or touches upstream `WoWSilicon/wowsilicon.github.io`).
3. **Owner's Mac (M4 MacBook Air) is used ONLY for final DMG end testing** — launch/shutdown, Metal/DXVK rendering, input/cursor, battery, thermal soak, and in-game compatibility. Never ask the owner to develop or maintain local Xcode/build toolchains just to verify CI builds.

## Verified Commands

Documentation checks (dependency-free Python 3.9+; use `python` on Windows, `python3` on macOS/Linux):

```sh
python scripts/check-migration-docs.py
git diff --check
git status --short
```

macOS build/test commands (verified in repo manifests; **not runnable on Windows/Linux**):

```sh
swift build
swift test
make bundle   # Requires macOS, Xcode/Swift 6, i686-w64-mingw32-gcc, and .wine-runtime
```

> Do **not** run `make dmg`, `make release`, or `tools/release/set_version.sh` in Stage 0.

## File Ownership & Roles

Role cards live in [agents/README.md](agents/README.md) (10 portable Markdown cards) and project skills live in `.agents/skills/<slug>/SKILL.md` (12 skills). **Portable fallback:** do not assume every T3 provider auto-discovers `agents/` or `.agents/skills/`; load the relevant Markdown file explicitly when acting in a role.

| Area | Primary Role | Shared File Rule |
|---|---|---|
| Shared indexes, `AGENTS.md`, `TASKS.md`, `CURRENT-STATE.md`, ADRs | `agents/lead.md` | Single writer at a time |
| `BASELINES.md`, `UPSTREAM.md`, `SOURCE-MAP.md` | `agents/upstream.md` | Read-only upstream refs |
| `RUNTIME.md`, `ISOLATION.md`, launch/bottle lifecycle | `agents/runtime.md` | Cross-review with `qa-security` |
| `GRAPHICS.md`, display/cursor/renderer config | `agents/graphics.md` | Separate from Stage 1–3 core |
| `PERFORMANCE.md`, profiling/leaks | `agents/performance.md` | No fabricated numbers |
| `COMPATIBILITY.md`, client profiles/DLL lists | `agents/compatibility.md` | Never commit game binaries |
| Addon safety & workflows | `agents/addons.md` | Synthetic fixtures only |
| SwiftUI, accessibility, compact layout | `agents/macos-ui.md` | Watch `650x600` fixed window |
| Security, privacy, failure paths, independent review | `agents/qa-security.md` | Reviewer != implementer |
| `RELEASE.md`, `SECURITY-LICENSING.md`, notices | `agents/release-docs.md` | No release actions unapproved |

## Evidence & Definition of Done

Before closing any task or stage:

1. Cite exact file paths, line numbers, symbols, and commit SHAs for source claims.
2. Record exact commands run, exit codes, and skipped platform-dependent checks with reasons.
3. Run `python scripts/check-migration-docs.py` (or `python3`) and `git diff --check`.
4. Confirm `git status --short` contains only intended files — no credentials, personal paths, binaries, or unrequested edits.
5. Refresh [docs/migration/CURRENT-STATE.md](docs/migration/CURRENT-STATE.md) with risks, open decisions, and the next copy-paste T3 prompt.

## Standard runtime checks

Follow docs/build/STANDARD-STATUS.md. Record engine, bottle, loaded D3D9 path and hash. Verify the pinned ARM inventory before and after signing and on the mounted image. Keep r17 outside Standard, preserve private client copies and require approval for native builds.
