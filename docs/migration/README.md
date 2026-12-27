# Tortoise Silicon Mod Handbook

Start here to onboard in under 10 minutes. This handbook governs **Tortoise Silicon Mod**, built in the fork [`Ildourol/TurtleSilicon`](https://github.com/Ildourol/TurtleSilicon) on top of [`WoWSilicon/WoWSilicon`](https://github.com/WoWSilicon/WoWSilicon) at commit `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`.

## 10-Minute Onboarding

1. Read [AGENTS.md](../../AGENTS.md) for hard boundaries, verified commands, and role ownership.
2. Check [CURRENT-STATE.md](CURRENT-STATE.md) for what is verified today, open blockers, and the next T3 task.
3. Read [BASELINES.md](BASELINES.md) — **note the critical finding:** `2d383ff` is `3.2.2` + two telemetry commits (x86_64 Wine 11.13, mtld3d v0.7.0), **not** the advertised Preview 3.3.0 FEX/ARM64 runtime.
4. Review [ISOLATION.md](ISOLATION.md) before ever launching a build — `MigrationService.swift` collides with the directory name `TurtleSilicon`.
5. Pick the next ready task from [TASKS.md](TASKS.md) and load the matching role card from [agents/README.md](../../agents/README.md) and skill from `.agents/skills/<slug>/SKILL.md`.

## Priorities (In Order)

1. Reliable launch and shutdown (no orphaned Wine, no global `SIGKILL`, no stuck busy UI)
2. Safe side-by-side installation and identity/data isolation
3. Stable current graphics (Metal/mtld3d baseline, MSAA 1x, no atmosphere mods)
4. Sustained performance, CPU and energy efficiency, and thermal behavior on Apple Silicon M4 Air
5. Responsive input and compact native macOS UI
6. Selective feature migration (VanillaFixes, DLL compatibility, server preview, safe addons, diagnostics)
7. Deferred Stage 5: ComfyAtmosphere and advanced MSAA/INTZ depth rendering

## Supported Environments (Distinguish Compile vs Runtime)

| Layer | Observed at `2d383ff` | Notes |
|---|---|---|
| SwiftPM / Tuist deployment target | macOS `14.0`, Swift `6.0` | Compile target only; does **not** prove runtime support |
| Bundled Wine runtime lock (`runtime-lock.json`) | x86_64 Wine `11.13`, `mtld3d v0.7.0` | Requires Rosetta 2; r17 tarball fetched externally (`artifact-lock.json`) |
| Target user hardware | Apple Silicon M4 MacBook Air (fanless) | **Final DMG end testing only** (runtime, Metal/DXVK, thermals, battery, in-game checks) |
| Build & unit-test CI | GitHub Actions macOS runners (non-publishing CI) | `swift build`, `swift test`, and unsigned test DMG artifacts; `release.yml` stays disabled |
| Authoring workstation | Windows T3 Code (Python 3.12.10, Git 2.55) | Code, fork audits, porting, docs, and offline checks; no local Swift/macOS SDK |

## Current Stage & Next Task

- **Stage:** Stage 0 — Documentation & Tooling Foundation (complete once final checks pass; **no production code modified**).
- **Key Blockers Before Stage 1 Launch:**
  - Confirm actual runtime baseline decision (stay on x86_64 Wine 11.13 r17 / mtld3d v0.7.0 vs wait for/obtain Preview 3.3.0 FEX/ARM64 source — see [ADR-002](decisions/ADR-002.md)).
  - Neutralize `MigrationService` (`legacyDirectoryName = "TurtleSilicon"`), upstream Sparkle feed/key, `telemetry.wowsilicon.workers.dev`, and `.github/workflows/release.yml` upstream publishing targets.
  - Scope `forceQuitWine()` strictly to this app's bottle/process tree before any live test launch.
- **Next Task:** `TS-01` — Establish isolated identity, defaults, App Support, bottle, and log paths (see [CURRENT-STATE.md](CURRENT-STATE.md) for the copy-paste T3 prompt).

## Document Map

| Document | Purpose |
|---|---|
| [CURRENT-STATE.md](CURRENT-STATE.md) | Live session snapshot, risks, open decisions, next prompt |
| [BASELINES.md](BASELINES.md) | Pinned refs, source vs Preview 3.3.0 discrepancy, reproducibility |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Launch sequence, concurrency/actor hazards, additive seams |
| [FEATURE-MATRIX.md](FEATURE-MATRIX.md) | Donor (`74877eb`) vs fork (`2d383ff`) feature decisions |
| [SOURCE-MAP.md](SOURCE-MAP.md) | Pinned file links across upstream, fork, and donor |
| [ISOLATION.md](ISOLATION.md) | Full path/identity collision inventory & safe import protocol |
| [RUNTIME.md](RUNTIME.md) | Wine/x87/FEX matrix, bottle lifecycle, offline/recovery rules |
| [GRAPHICS.md](GRAPHICS.md) | Metal/DXVK/D9VK controls, conflicts, deferred INTZ plan |
| [PERFORMANCE.md](PERFORMANCE.md) | M4 Air benchmark protocol, leak/ASAN checks, decision gates |
| [COMPATIBILITY.md](COMPATIBILITY.md) | Build 7272 & DLL fingerprints, load-list bugs, regressions |
| [SECURITY-LICENSING.md](SECURITY-LICENSING.md) | Threat model, telemetry/privacy, GPL-3.0/MIT & missing licenses |
| [TESTING.md](TESTING.md) | Test pyramid, offline vs macOS checks, fault injection |
| [UPSTREAM.md](UPSTREAM.md) | Syncing `WoWSilicon/WoWSilicon` safely without auto-merge |
| [RELEASE.md](RELEASE.md) | Packaging, signing, Sparkle isolation, CI hazards (docs only) |
| [ROADMAP.md](ROADMAP.md) | Stage 0–5 milestones and entry/exit gates |
| [TASKS.md](TASKS.md) | Canonical dependency-ordered task backlog (`TS-01`–`TS-17`) |
| [TEST-MAP.csv](TEST-MAP.csv) | 105 donor test routes mapped to tasks and target test files |
| [DONOR-HISTORY.txt](DONOR-HISTORY.txt) | Historical donor commit log through `74877eb` |
| [decisions/README.md](decisions/README.md) | Architecture Decision Records (`ADR-001`–`ADR-006`) |
| [agents/README.md](../../agents/README.md) | 10 role cards and 12 project skill routes |
| [templates/handoff.md](templates/handoff.md) | Templates for issues, PRs, benchmarks, hardware tests, releases |
