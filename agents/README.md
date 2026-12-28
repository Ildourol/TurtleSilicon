# Role and skill routing

[Tortoise WoW installation and update instructions](../README.md#install-or-update)

Paths are relative to the repository root. Read only the role card and skills required for the task. Role cards and skills are portable Markdown instructions; treat them as explicit checklists, not as guarantees that a provider auto-discovers or executes them.

For **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`), load the relevant role card and its primary skills explicitly at the start of a task. Use an independent review pass (`qa-security`) when more than one agent is available; otherwise do the second pass yourself and mark it as self-review.

> **Workflow rule:** Authoring, audits, porting, and offline Python checks happen here in T3 Code (Windows). `swift build`, `swift test`, and unsigned test DMG packaging run on **GitHub Actions macOS runners** (never via the disabled upstream `release.yml`). The owner's **Mac is used only for final DMG end testing** (runtime, Metal/DXVK, thermals, battery, in-game verification).

## Role-to-skill routing

| Role card | Owns / focus | Primary skills | Cross-review with |
|---|---|---|---|
| [lead](lead.md) | Integration, shared indexes, `AGENTS.md`, `TASKS.md`, `CURRENT-STATE.md`, ADRs | [upstream-audit](../.agents/skills/upstream-audit/SKILL.md), [session-handoff](../.agents/skills/session-handoff/SKILL.md) | `qa-security` |
| [upstream](upstream.md) | Baselines, source drift, `BASELINES.md`, `UPSTREAM.md`, `SOURCE-MAP.md` | [upstream-audit](../.agents/skills/upstream-audit/SKILL.md), [upstream-sync](../.agents/skills/upstream-sync/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md) | `qa-security` |
| [runtime](runtime.md) | Bottle and process ownership, launch lifecycle, `RUNTIME.md`, `ISOLATION.md` | [isolation-audit](../.agents/skills/isolation-audit/SKILL.md), [runtime-triage](../.agents/skills/runtime-triage/SKILL.md), [universal-runtime](../.agents/skills/universal-runtime/SKILL.md) | `qa-security` |
| [graphics](graphics.md) | Display preferences, cursor and renderer backends, `GRAPHICS.md` | [graphics-audit](../.agents/skills/graphics-audit/SKILL.md), [performance-baseline](../.agents/skills/performance-baseline/SKILL.md) | `qa-security` |
| [performance](performance.md) | Thermal, energy, frame time and memory evidence, `PERFORMANCE.md`, optimization registry | [optimization-audit](../.agents/skills/optimization-audit/SKILL.md), [performance-baseline](../.agents/skills/performance-baseline/SKILL.md), [memory-lifecycle](../.agents/skills/memory-lifecycle/SKILL.md) | `qa-security` |
| [compatibility](compatibility.md) | Client profiles, DLL lists, server state, `COMPATIBILITY.md` | [client-preflight](../.agents/skills/client-preflight/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md) | `qa-security` |
| [addons](addons.md) | Addon state, archive safety, addon recovery | [addon-safety](../.agents/skills/addon-safety/SKILL.md), [migration-slice](../.agents/skills/migration-slice/SKILL.md) | `qa-security` |
| [macos-ui](macos-ui.md) | SwiftUI state, compact layout, accessibility, `650x600` window | [regression-review](../.agents/skills/regression-review/SKILL.md), [runtime-triage](../.agents/skills/runtime-triage/SKILL.md) | `qa-security` |
| [qa-security](qa-security.md) | Independent review, privacy, failure paths, synthetic fixtures | [regression-review](../.agents/skills/regression-review/SKILL.md), [isolation-audit](../.agents/skills/isolation-audit/SKILL.md), [ci-pipeline-audit](../.agents/skills/ci-pipeline-audit/SKILL.md) | `lead` |
| [release-docs](release-docs.md) | Release process, attribution, `RELEASE.md`, `SECURITY-LICENSING.md`, notices | [release-readiness](../.agents/skills/release-readiness/SKILL.md), [universal-runtime](../.agents/skills/universal-runtime/SKILL.md), [session-handoff](../.agents/skills/session-handoff/SKILL.md) | `qa-security` |

## Skill index and permissions

| Skill | Permission class | Typical use |
|---|---|---|
| [addon-safety](../.agents/skills/addon-safety/SKILL.md) | `writes local files` (assigned scope and disposable fixtures only) | Review addon repository/archive install and rollback |
| [ci-pipeline-audit](../.agents/skills/ci-pipeline-audit/SKILL.md) | `read-only` | Audit GitHub Actions macOS CI, caching, runtime pins, DMG staging, and rollback readiness |
| [client-preflight](../.agents/skills/client-preflight/SKILL.md) | `read-only` | Classify local client and loader metadata without executing it |
| [graphics-audit](../.agents/skills/graphics-audit/SKILL.md) | `writes local files` (temporary fixtures only) | Validate one proposed graphics setting and its writers |
| [isolation-audit](../.agents/skills/isolation-audit/SKILL.md) | `read-only` | Check for cross-install writes and identity collisions |
| [memory-lifecycle](../.agents/skills/memory-lifecycle/SKILL.md) | `needs separate authorization` | Investigate growth over repeated sessions, including leak/ASAN runs |
| [migration-slice](../.agents/skills/migration-slice/SKILL.md) | `writes local files` (after scope approval) | Prepare one donor feature for a native service |
| [optimization-audit](../.agents/skills/optimization-audit/SKILL.md) | `read-only` / `writes local files` (scoped) | Audit upstream Rosetta/FEX optimizations, update `optimization-registry.json`, verify env/DXVK/DLL parity |
| [performance-baseline](../.agents/skills/performance-baseline/SKILL.md) | `needs separate authorization` | Compare candidates on Apple Silicon with matched conditions |
| [regression-review](../.agents/skills/regression-review/SKILL.md) | `read-only` | Review one change for regressions and failure paths |
| [release-readiness](../.agents/skills/release-readiness/SKILL.md) | `read-only` | Assess a proposed release without publishing |
| [runtime-triage](../.agents/skills/runtime-triage/SKILL.md) | `read-only` | Investigate a failed launch or hang from sanitized evidence |
| [session-handoff](../.agents/skills/session-handoff/SKILL.md) | `writes local files` (handoff/state docs only) | Prepare the next T3 session with evidence and a bounded next step |
| [universal-runtime](../.agents/skills/universal-runtime/SKILL.md) | `read-only` / `writes local files` (scoped) | Audit or maintain on-demand FEX/Rosetta providers, manifests, downloader, extractors, import, and lightweight DMG |
| [upstream-audit](../.agents/skills/upstream-audit/SKILL.md) | `read-only` | Compare pinned and current source without changing branches |
| [upstream-sync](../.agents/skills/upstream-sync/SKILL.md) | `read-only` / `writes local files` (after approval) | Upstream synchronization gate updating `OPTIMIZATION_CHANGE_HISTORY.md` and `optimization-registry.json` |

## Sequential manual workflow for single-agent or non-auto-discovery providers

1. Read [AGENTS.md](../AGENTS.md), then [CURRENT-STATE.md](../docs/migration/CURRENT-STATE.md). Pick one ready `TS-*` row from [TASKS.md](../docs/migration/TASKS.md) and note its dependencies, owner and reviewer.
2. Load the matching role card from this directory. If the provider does not auto-discover role cards or skills, open the Markdown files directly and paste their paths into the task request.
3. Load only the primary skills listed for that role. Read each skill's permission class, stop conditions and rollback before acting.
4. Record the base SHA, working branch, changed paths from the approved scope and acceptance criteria. Do not infer missing inputs.
5. Inspect the pinned source and docs. Separate **observed in source**, **inferred**, **proposed**, **tested on macOS**, **verified in game** and **unknown**.
6. Make the smallest change in the owned files. Stage 0 allows documentation and tooling only; no production Swift, CI, packaging, pushes, tags or releases.
7. Run validation: `python scripts/check-migration-docs.py` on Windows (use `python`, not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, then `git diff --check` and `git status --short`. Run Swift/macOS checks only where available; record them as pending otherwise.
8. Ask `qa-security` for independent review, or perform a labelled self-review of the diff, failure paths and rollback if working alone.
9. Complete the handoff using [templates/handoff.md](../docs/migration/templates/handoff.md) and update state only when you own the shared index.

## Historical Stage 1 examples

Check [current status](../docs/migration/CURRENT-STATE.md) before using these examples. Their branch names and commits refer to earlier work.

Use these as bounded starting points. Adjust the base SHA only after confirming it with `git rev-parse HEAD`. Never include live game folders, Wine bottles, `~/Library/Application Support/WoWSilicon` or credentials in scope.

1. **Stage 1 kickoff / `TS-01` baseline**

```text
We are approved to start Stage 1 on Tortoise Silicon Mod (Ildourol/TurtleSilicon), branch docs/migration-foundation at 2d383ff. Load AGENTS.md, agents/upstream.md, agents/qa-security.md, .agents/skills/upstream-audit/SKILL.md and .agents/skills/session-handoff/SKILL.md. Execute TS-01 only: compare Package.swift target, Project.swift, Packaging/Info.plist, Makefile and .github/workflows/release.yml against the 2d383ff source and the Preview 3.3.0 notes, documenting the 3.2.2 x86_64 Wine 11.13 / mtld3d 0.7.0 mismatch. Do not modify production code, push, tag or touch live files. Run the handbook checks and return a handoff with evidence.
```

2. **`TS-02` identity and update isolation**

```text
Load AGENTS.md, agents/release-docs.md, agents/qa-security.md, .agents/skills/isolation-audit/SKILL.md and .agents/skills/regression-review/SKILL.md. Work on TS-02 only on a Stage 1 branch based on docs/migration-foundation @ 2d383ff. Inventory the inherited Sparkle appcast/key, telemetry.wowsilicon.workers.dev fallback and tag-triggered release.yml publishing target. Propose and implement only the approved development-identity isolation changes and unit tests, keeping MigrationService behavior read-only unless separately authorized. Do not touch live user files, push tags or run release workflows. Show commands, exit codes and rollback.
```

3. **`TS-03` side-by-side bottles and `TurtleSilicon` collision**

```text
Load AGENTS.md, agents/runtime.md, agents/qa-security.md, .agents/skills/isolation-audit/SKILL.md and .agents/skills/runtime-triage/SKILL.md. Execute TS-03 only: before changing anything, document the MigrationService legacyDirectoryName = "TurtleSilicon" deletion risk and prove with synthetic fixtures how a fresh TortoiseSiliconMod home/prefix avoids both WoWSilicon and TurtleSilicon paths. Do not launch against a live client or bottle. Scope any Wine termination to the test process tree. Return snapshots, commands and a reversible handoff.
```

4. **`TS-04` runtime provenance**

```text
Load AGENTS.md, agents/runtime.md, agents/qa-security.md, .agents/skills/upstream-audit/SKILL.md and .agents/skills/isolation-audit/SKILL.md. Execute TS-04 only: audit BundledWineRuntime and DependencyService against runtime-lock.json at 2d383ff (x86_64 Wine 11.13 r17, mtld3d 0.7.0, no FEX/ARM64 source in 2d383ff). Define and test offline failure cases for mismatched architecture, missing license, bad checksum and interrupted download without mutating any real runtime or bottle. Do not push or release. Record pending macOS checks explicitly.
```

5. **Independent review of a Stage 1 diff**

```text
Act as qa-security. Load AGENTS.md, agents/qa-security.md, agents/runtime.md, .agents/skills/regression-review/SKILL.md and .agents/skills/isolation-audit/SKILL.md. Review the current Stage 1 branch diff against base 2d383ff for regressions, cross-install writes, global forceQuitWine() kills, MigrationService TurtleSilicon deletion, telemetry/appcast leaks and missing licenses. Do not edit files; return severity, file:line evidence, reproduction and approval or rejection.
```
