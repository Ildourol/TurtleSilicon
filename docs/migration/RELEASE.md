# Release

**Documentation only — no release actions are authorized in Stage 0.** Do not push tags, publish releases, run signing/notarization, execute `make dmg`, `make release`, or `tools/release/set_version.sh`, or publish appcasts. Block tagging until fork identity, URLs, Sparkle keys, signing identity, feed, entitlements and asset licenses have been audited and the blockers below are closed. A green build or test run does **not** verify game performance, licenses or release readiness.

Related documents: [SECURITY-LICENSING.md](SECURITY-LICENSING.md), [PERFORMANCE.md](PERFORMANCE.md), [TESTING.md](TESTING.md), [ISOLATION.md](ISOLATION.md), [BASELINES.md](BASELINES.md), [CURRENT-STATE.md](CURRENT-STATE.md), [ADR-003](decisions/ADR-003.md), [ADR-005](decisions/ADR-005.md), [templates/release-checklist.md](templates/release-checklist.md), [agents/release-docs.md](../../agents/release-docs.md), [.agents/skills/release-readiness/SKILL.md](../../.agents/skills/release-readiness/SKILL.md).

## Inherited Release Surface (Observed in Source)

| Area | Observed at `2d383ff` | Gap / required change before fork release |
|---|---|---|
| Bundle identity | `Makefile:1-2` names app/binary `WoWSilicon`; `Packaging/Info.plist:5-8,15-16,21-26` has `WoWSilicon`, `com.wowsilicon.swift`, version `3.2.2` (`30202`); `Makefile:102` bundles `turtle.icns` | Use approved fork identity (recommended default in [ADR-003](decisions/ADR-003.md): `com.tortoisesilicon.mod`, `~/Library/Application Support/TortoiseSiliconMod`, `~/TortoiseSiliconMod` bottle — never `TurtleSilicon`). Keep `WoWSiliconSwift` module name initially per [AGENTS.md](../../AGENTS.md) |
| Code signing | `Makefile:11` `CODESIGN_IDENTITY ?= -`; `Makefile:104-107` runs `codesign --force --deep --sign "$(CODESIGN_IDENTITY)"` | Currently **ad-hoc signing** by default. No hardened runtime (`--options runtime`), no entitlements file, no timestamp, no Developer ID team, `--deep` instead of inside-out signing. Audit nested Wine binaries, dylibs, Sparkle.framework, audio helper (`wowsilicon-audio.exe`) and helper executables |
| Notarization / Gatekeeper | No notarization, stapling or `spctl` verification in `Makefile` or CI | Add notarization submission/stapling and documented verification results; never claim "notarized" until `xcrun stapler validate` passes on the distributed artifact |
| Sparkle feed/key | `Packaging/Info.plist:31-36`: `SUEnableAutomaticChecks = true`, `SUFeedURL = https://wowsilicon.github.io/appcast.xml`, upstream `SUPublicEDKey`; `UpdaterService.swift:38-43` activates Sparkle when both are non-empty | Clear upstream feed/key and disable automatic checks for development/prerelease builds; create fork-owned EdDSA keypair, fork feed URL, fork public key; rotate separately from upstream |
| Appcast generation | `Makefile:8` `SPARKLE_ACCOUNT ?= com.wowsilicon.updates`; `Makefile:10` default `DOWNLOAD_URL_PREFIX` is upstream `WoWSilicon/WoWSilicon` releases; `Makefile:135-149` signs with `SPARKLE_PRIVATE_KEY` if present and hardcodes `--link "https://wowsilicon.github.io/"` (`:140,:147`) | Own account name, link, download URL prefix, signing key and appcast destination; reject missing fork configuration instead of silently falling back to upstream values |
| CI workflow | `.github/workflows/release.yml:3-6` triggers on any `v*.*.*` tag (and `workflow_dispatch`); `:19` runs on `macos-26`; `:30-34` installs mingw-w64 and restores Wine runtime; `:67-68` runs `swift test`; `:91-96` checks out `WoWSilicon/wowsilicon.github.io` with `PAGES_REPO_TOKEN`; `:98-108` calls `make appcast` with upstream `DOWNLOAD_URL_PREFIX`; `:110-124` creates/updates a GitHub release titled `WoWSilicon`; `:126-141` commits and pushes appcast to upstream Pages repo; `:14-15` grants `contents: write` | **Toxic inherited trigger**: pushing a fork `v*.*.*` tag can attempt publication to upstream repositories. Disable inherited publishing triggers before any remote push. Never add `PAGES_REPO_TOKEN` or Sparkle private keys to the fork while the workflow still targets upstream |
| Release docs | `docs/releasing.md:61-69` instructs committing a version bump and `git push origin main --tags`; `:71-75` fallback notes when release notes missing | Do not follow until workflow is rewritten for the fork and approved; tag pushes are prohibited in Stage 0 |
| Runtime restore dependency | `tools/wine-runtime/restore.sh:13` defaults repository to `WoWSilicon/WoWSilicon`; `:45-71` downloads `WoWSilicon-WineRuntime-r17.tar.xz` and verifies pinned size/SHA-256 from `Packaging/WineRuntime/artifact-lock.json` | Fork builds must use a fork-owned or verified mirror/artifact with recorded provenance and license/source audit ([SECURITY-LICENSING.md](SECURITY-LICENSING.md)) |
| Versioning scripts | `tools/release/version_to_build_number.sh`, `tools/release/set_version.sh`; `docs/releasing.md:19-30` describes semantic version + numeric build number (`2.5.0 -> 20500`) | Verify scripts against fork identity/plist before use; do not run in Stage 0 |

## Signing, Packaging and Notarization Plan (Future Implementation)

1. **Identity first**: change bundle ID, display name, executable/app name, App Support and bottle paths, DMG volume name and release asset names together; keep data paths distinct from `WoWSilicon` and `TurtleSilicon`.
2. **Signing**: replace ad-hoc `-` with a Developer ID Application identity; add hardened runtime and a minimal reviewed entitlements file only if Wine/Sparkle requirements are proven on macOS; sign nested code inside-out (frameworks, dylibs, helper binaries, then app bundle) with secure timestamps; verify with `codesign --verify --deep --strict --verbose=2` and `codesign -dvvv`.
3. **Packaging**: produce the DMG (and a ZIP if distributed) deterministically from the signed app; mount DMG read-only for verification; compare the installed app identity (bundle identifier, version/build, executable, Sparkle framework, Wine runtime, audio helper) between DMG and any alternate archive. Record every external download and its hash in release notes/evidence.
4. **Notarization**: submit with `xcrun notarytool submit ... --wait`, staple the ticket to the app/DMG distribution artifact (`xcrun stapler staple`, `xcrun stapler validate`), and run `spctl --assess --type execute` on a clean machine. If any step is skipped, state that accurately in release notes; do not market it as notarized.
5. **Checksums**: SHA-256 is mandatory for every published artifact. `Makefile` currently creates the DMG (`Makefile:110-119`) but does not emit checksum files. Generate and publish `SHA256SUMS`/`.sha256` alongside the DMG (and ZIP), re-download from the public URL and verify the hash before announcing, and include the same hashes in release notes.
6. **Sparkle isolation**: `Package.swift:18` and `Package.resolved` pin Sparkle `2.9.1` (MIT). Generate a fork-only EdDSA keypair (`generate_keys`), store the private key only in the approved secret store/keychain (never in the repo or docs), set fork `SUPublicEDKey` and `SUFeedURL`, set `SUEnableAutomaticChecks` intentionally (off for prerelease/dev), and ensure `make appcast` signs only with the fork key and fork download URL prefix. Test on a local feed first (fixing the script below under approval).
7. **Documentation/CI follow-up (requires approval, not done in Stage 0)**: reconcile `docs/releasing.md:12-15` with `.github/workflows/release.yml:74-89`, and update the workflow to fork-owned repositories/secrets or make it manual/disabled so a fork tag cannot touch upstream.

### Known Script/Doc Defects to Fix Before Any Release

- **`SPARKLE_PRIVATE_KEY` contradiction**: `docs/releasing.md:12-15` says optional surrounding quotes or a `SPARKLE_PRIVATE_KEY=` prefix are tolerated, while `.github/workflows/release.yml:74-89` strips whitespace, rejects any value containing `SPARKLE_PRIVATE_KEY`, `PRIVATE_KEY`, `SUPublicEDKey`, `<key>` or `<string>` (`:78`), and requires strict base64 decoding to exactly 32 bytes (`:81-88`). Until fixed, supply only the raw exported 32-byte-seed base64 string without quotes, prefix, labels or XML; do not rely on the doc's tolerance claim.
- **Malformed shebang**: `tools/release/local_sparkle_update_test.sh:1` is `#!usr/bin/env bash` (missing leading `/`). Direct execution fails; run explicitly with `bash tools/release/local_sparkle_update_test.sh` only after approval and only in a disposable environment. The script also ad-hoc signs the test app with `codesign --force --deep --sign -` (`:38`) and uses upstream `WoWSilicon` names — update for the fork before using as evidence.
- **Upstream-scoped workflow**: `.github/workflows/release.yml` pushes to `WoWSilicon/wowsilicon.github.io` and uses upstream `DOWNLOAD_URL_PREFIX` (`:94,:108,:131-140`). Do not run it, do not push tags in this fork, and never configure upstream-scoped secrets while it exists.

## Future Release Flow (Gate Sequence)

1. **Preflight**: close all blockers in [SECURITY-LICENSING.md](SECURITY-LICENSING.md) and this document; update [templates/release-checklist.md](templates/release-checklist.md); confirm fork identity, feed/key ownership, signing team, license notices and source-offer package.
2. **Evidence**: macOS `swift test` results with executed/skipped counts ([TESTING.md](TESTING.md)); release-qualification hardware evidence ([PERFORMANCE.md](PERFORMANCE.md): 3 comparable runs, 30-minute fanless thermal test, 20 launch/exit cycles, 2-hour soak); independent `qa-security` review (reviewer != implementer); clean-machine checks.
3. **Version**: choose semantic version and build number via reviewed `tools/release/set_version.sh` workflow outside Stage 0; update plist/`Project.swift`/release notes in a normal reviewed commit; never reuse a tag or reuse a build number. Record release notes in `docs/releases/<version>.md`.
4. **Build**: on a clean reviewed macOS builder with pinned toolchain; restore verified runtime from fork-owned artifact; verify license files/notices inside the bundle; no live user data on the build host.
5. **Package/sign/notarize**: per plan above; produce DMG/ZIP + SHA-256; mount DMG read-only and verify app identity and hashes.
6. **Prerelease**: publish on the fork's prerelease channel with accurate notes; run clean-machine install/update/rollback smoke tests; collect evidence before any stable promotion.
7. **Stable promotion**: only after prerelease soak, hardware evidence, security/license sign-off and an explicit approval to publish. Keep channels distinct (separate tag/feed rules or GitHub prerelease flag plus separate appcast channel where supported).

## Prerelease Policy

- Pre-releases (for example the donor's `v0.4.5-test.1` naming style) are **not** stable; they must not be auto-promoted, must not share the stable feed unless explicitly intended, and must carry `SUEnableAutomaticChecks = false` unless a dedicated prerelease feed is configured.
- Use fork-owned tags only after the inherited workflow is neutralized; remember the current workflow matches any `v*.*.*` tag, including pre-release names without a different pattern. Until rewritten, no `v*.*.*` tag may be pushed at all.
- Build numbers must strictly increase for Sparkle ordering; never re-tag, never move an existing tag, never replace an already-published artifact with different bytes under the same name/hash.
- Prerelease notes must list known regressions, unverified areas, unavailable metrics, external downloads and skipped checks ([TESTING.md](TESTING.md)).

## Rollback Procedure

- Keep the previous signed/notarized DMG/ZIP, its SHA-256 and its release notes available; never delete the last-good release.
- **Bad appcast/update**: stop publishing, restore the last-good `appcast.xml` from Pages history (fork-owned pages repo only), revoke/publish an advisory, and fix forward with a higher build number. Sparkle normally only offers newer build numbers, so rolling users back may require an explicit rollback feed or manual reinstall of the last-good DMG.
- **Manual rollback**: quit the app, replace the app bundle with the previous verified build (verify SHA-256/signature), keep the game folder and user data untouched, relaunch and verify identity/feed ownership. Test rollback on a clean account before relying on it.
- **Data safety**: never delete or migrate a user's game client, `WTF/`, `AddOns/`, `dlls.txt`, Wine bottle or preferences during uninstall/rollback. If a release touched a new fork-specific path, document its removal separately.
- **Fork repo rollback**: revert the release commit locally; never force-push published history and never move/delete upstream tags.

## Clean-Machine Smoke Test (Before Announcing Any Release)

Run on a fresh macOS account or VM with no dev tools, no prior Wine/launcher state, and no access to build directories. Record macOS build, machine model and every command result.

- [ ] Download the public artifact from the fork release URL; recompute SHA-256 and match published checksum.
- [ ] Mount DMG read-only (`hdiutil attach -readonly -nobrowse`), copy app to Applications, verify `codesign --verify --deep --strict`, `spctl --assess`, and `xcrun stapler validate`; report notarization status accurately.
- [ ] Launch offline first: no contact to `telemetry.wowsilicon.workers.dev`, `wowsilicon.github.io`, or upstream release URLs; no write to `~/WoWSilicon`, `~/TurtleSilicon`, `~/.wine` or upstream App Support paths.
- [ ] Confirm fork bundle ID, version/build, App Support/bottle paths, icon and About/notices with full license texts.
- [ ] Complete one direct-launch smoke test on a disposable client copy; confirm exit leaves no orphan processes; inspect diagnostics for redaction.
- [ ] Verify Sparkle feed/key point to the fork, update from previous release N-1 succeeds (or is cleanly unavailable for a prerelease), and rollback to N-1 works.
- [ ] Confirm uninstall leaves game data and unrelated Wine apps untouched.
- [ ] Compare installed app identity/hashes with the DMG and any ZIP; record any unavailable check as unavailable, never as passed.
