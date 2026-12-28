---
name: release-readiness
description: "Assess a proposed release without publishing for Tortoise Silicon Mod (Ildourol/TurtleSilicon)."
---

# Assess a proposed release without publishing

**Permission class:** `read-only` (no tagging, signing, publishing or workflow execution).

**Owner roles:** release-docs (cross-review with qa-security).

**Trigger:** Use when assessing whether a proposed Tortoise Silicon Mod (`Ildourol/TurtleSilicon`) release is ready, auditing release workflow triggers, Sparkle/update trust, signing/notarization evidence, artifact identity or licenses without publishing.

**Prerequisites:**

- Read [the playbook](../../../docs/migration/RELEASE.md), [SECURITY-LICENSING.md](../../../docs/migration/SECURITY-LICENSING.md) and [AGENTS.md](../../../AGENTS.md).
- A task ID (`TS-*`), proposed tag/version, source SHA/branch and intended artifact identity.
- Distinguish **non-publishing test DMG CI builds** (GitHub Actions macOS runner artifact for owner's Mac end testing) from **public releases** (require fork-owned signing, notarization, Sparkle feed, and license clearance).
- License/notice inventory, external download list and existing checklist [templates/release-checklist.md](../../../docs/migration/templates/release-checklist.md).
- Hardware work requires a separately approved disposable setup. Read mode produces a report only.

**Ordered procedure:**

1. Match tag, source SHA, licenses and intended artifact identity. Check `.github/workflows/release.yml`, `Makefile`, `Package.swift`, `Project.swift` and `Packaging/Info.plist` at the pinned SHA.
2. Confirm neutralized release hazards remain disabled (regression checks): `.github/workflows/release.yml` must have NO `v*.*.*` tag trigger, `permissions: contents: read`, and unconditional `exit 1`; `Packaging/Info.plist` must keep `SUFeedURL`/`SUPublicEDKey` cleared and `SUEnableAutomaticChecks = false`; `Makefile` `appcast` must abort with `exit 1`. Audit missing/incomplete third-party licenses (Wine, FEX, mtld3d, DXVK, Metal translation, artwork, fonts, Sparkle, external dylibs, `xxhash` GPLv2 cli/tests notices) and donor/WoWSilicon attribution obligations.
3. Compare hashes and review code signing, notarization, updater trust and archive contents; verify checksums after re-download. Do not claim signing/notarization that was not observed.
4. Mount DMG read-only, compare installed app identity with ZIP, and verify first install, update and rollback evidence on a clean account. Record all external downloads.
5. Check installation and rollback evidence and record blockers without publishing; keep release/telemetry disabled until configured for this project. Do not make unsupported legal claims.
6. Validate docs with `python scripts/check-migration-docs.py` on Windows (not the `python3` Store alias) or `python3 scripts/check-migration-docs.py` on macOS/Linux, plus `git diff --check` and `git status --short`.

**Evidence format:** Report task ID, proposed tag/source SHA, checksum table, license/attribution inventory with file:line evidence, workflow trigger/feed findings, signing/notarization evidence or unavailability, install/rollback results, commands/exit codes, blockers and verdict (`ready` / `blocked`). Separate observed, inferred, proposed, tested on macOS, verified in game and unknown.

**Failure handling:** Stop if evidence is missing, user state is at risk, or the selected stage excludes the procedure. Preserve the original and report the first failed step. For local work, discard only your own temporary fixtures or restore tracked changes from the reviewed pre-edit diff. Never reset a shared checkout.

**Rollback:** Assessment is read-only; do not create tags, artifacts or published releases. Delete only temporary download fixtures you created in an approved location. If a release was published, stop and escalate to lead/owner; never attempt unapproved deletion or overwrite.

**Stop conditions:** Stop on an unexpected signing key, update endpoint, tag trigger, missing license/attribution, unverified external download, unapproved remote push/tag/release action, or any request to run `make dmg`, `make release`, `tools/release/set_version.sh`, signing or notarization in Stage 0.

**Example invocation:** "Load release-readiness and follow the RELEASE playbook for TS-02. Match tag, source SHA, licenses and intended artifact identity; flag release.yml's v*.*.* trigger targeting WoWSilicon/wowsilicon.github.io and missing licenses; review Sparkle trust and archive contents; record blockers without publishing. Show the evidence."
