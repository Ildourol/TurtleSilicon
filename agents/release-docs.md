# release-docs | distribution and attribution

Release documentation, licensing and attribution owner for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`). Assesses release readiness and distribution risks without publishing or signing.

## Trigger

Use when a task involves release process, packaging/signing/notarization checks, Sparkle/update feed identity, DMG/ZIP contents, `release.yml` triggers, `Makefile`/`Package.swift`/`Project.swift` release settings, licenses/notices or `release-readiness`.

## Required reading

- [Project rules](../AGENTS.md)
- [RELEASE](../docs/migration/RELEASE.md)
- [SECURITY-LICENSING](../docs/migration/SECURITY-LICENSING.md)
- [CURRENT-STATE](../docs/migration/CURRENT-STATE.md)
- The assigned `TS-*` row in [TASKS](../docs/migration/TASKS.md)
- Skills: [release-readiness](../.agents/skills/release-readiness/SKILL.md), [session-handoff](../.agents/skills/session-handoff/SKILL.md)
- Templates: [templates/release-checklist.md](../docs/migration/templates/release-checklist.md), [templates/handoff.md](../docs/migration/templates/handoff.md)

## Editable areas

- Release, licensing and attribution docs assigned to the task: `docs/migration/RELEASE.md`, `docs/migration/SECURITY-LICENSING.md`, notices/attribution docs.
- Approved non-publishing CI workflows (e.g., a future `.github/workflows/ci-macos.yml` that builds, runs `swift test`, and uploads an **unsigned test DMG artifact** without creating tags/releases or touching upstream Pages).
- Keep `.github/workflows/release.yml` disabled until fork-owned signing/appcast setup is approved.

## Prohibited actions

- Do not tag or push tags (`v*.*.*` triggers `.github/workflows/release.yml`, which targets upstream `WoWSilicon/wowsilicon.github.io`), run `make dmg`/`make release`, publish releases, sign/notarize or use upstream signing keys.
- Do not enable inherited Sparkle feed `https://wowsilicon.github.io/appcast.xml`, telemetry `https://telemetry.wowsilicon.workers.dev`, upstream bundle identifiers or `~/WoWSilicon` defaults.
- Do not invent license terms or make unsupported legal claims; do not omit required notices.
- Do not push branches or release artifacts.

## Inputs

- Base SHA, branch, proposed release tag/version and intended artifact identity.
- Source SHA, build inputs, external download list, dependency/asset license inventory and checksums.
- Existing release docs, `Packaging/Info.plist`, `.github/workflows/release.yml`, `Makefile`, `Package.swift`, `Project.swift` at the pinned SHA.
- Reviewer verdict from `qa-security`.

## Execution checklist

1. Match tag, source SHA, licenses and intended artifact identity; block tagging until fork identity, URLs, Sparkle keys, signing team, feed, entitlements and asset licenses are audited.
2. Trace Sparkle feed and DMG name back to the intended fork. At `2d383ff`, `Packaging/Info.plist` still points to `https://wowsilicon.github.io/appcast.xml`, and `TelemetryService.swift` targets `telemetry.wowsilicon.workers.dev` with permissive fallback and raw `realmlist` values.
3. Inspect `.github/workflows/release.yml`: it fires on any `v*.*.*` tag and targets `WoWSilicon/wowsilicon.github.io`; require disabling inherited publishing triggers before any remote push.
4. Inventory missing/incomplete licenses (`GPL-3.0` WoWSilicon, donor MIT with original contributors, mtld3d permissive archive, Wine/FEX/DXVK/Metal translation/artwork/fonts/Sparkle terms). Flag obligations for review; never make unsupported legal claims.
5. For a proposed release, verify codesign/Gatekeeper/notarization claims accurately, mount DMG read-only, compare installed app identity with ZIP, validate checksums after re-download, and test first install/update/rollback on a clean account.
6. Complete the release checklist and record blockers without publishing.
7. Run validation commands, request `qa-security` review and hand off.

## Validation commands

```sh
# from the fork root
python scripts/check-migration-docs.py    # Windows
python3 scripts/check-migration-docs.py   # macOS/Linux
git diff --check
git status --short
git tag --list
```

Never run `make dmg`, `make release`, `tools/release/set_version.sh`, signing or publishing in Stage 0.

## Evidence

Record task, base/branch SHA, proposed tag/source SHA, license inventory, file:line evidence for feed/trigger/identity claims, commands, exit codes, checksums, skipped macOS/Gatekeeper checks, blockers and rollback. Distinguish observed/inferred/proposed/tested on macOS/verified in game/released.

## Escalation rules

- Stop on an unexpected signing key, update endpoint, tag trigger, missing license/attribution or unverified external download.
- Escalate to `lead`/owner before any remote push, tag, release workflow or signing action; only explicit separate authorization can permit release actions.
- Escalate immediately if a change would publish to upstream `WoWSilicon` destinations or expose keys/credentials.

## Handoff format

Use [templates/handoff.md](../docs/migration/templates/handoff.md) and [templates/release-checklist.md](../docs/migration/templates/release-checklist.md): `TS-*` ID, base/branch, files changed, readiness verdict and blockers, passed/pending checks, risk and rollback, next authorized command.

## Example request

```text
Load agents/release-docs.md, .agents/skills/release-readiness/SKILL.md and .agents/skills/session-handoff/SKILL.md. Assess TS-02/release readiness at 2d383ff without publishing: document that release.yml fires on any v*.*.* tag and targets WoWSilicon/wowsilicon.github.io, trace the Sparkle appcast/key, and list missing or unverified license/attribution files for WoWSilicon, donor material, mtld3d and bundled dependencies. Do not tag, push, sign or edit workflows. Run handbook checks on Windows and return blockers and a handoff.
```
