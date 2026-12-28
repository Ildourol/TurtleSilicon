# TurtleSilicon Standard — Three-Way Upstream Comparison & Integration Ledger

> Historical audit and design at 64484cc. See [implementation and verification status](STANDARD-STATUS.md) for subsequent archive inspection, delivered changes, limitations and recovery.

**Status:** Read-only audit complete (GitHub metadata + local repository inspection only).
**Owned by:** Documentation audit (`docs/build/STANDARD-UPSTREAM.md`).
**Companion document:** [STANDARD.md](STANDARD.md) (baseline architecture map, target dual-runtime design, roadmap, testing & packaging plan).
**Scope boundary:** No upstream release archive was downloaded, mounted, extracted, or executed in this audit. Archive download and binary inspection are handled separately. No builds, commits, tags, or pushes were performed.

> **Evidence vocabulary:** Every statement separates *observed on GitHub*, *observed in local source/hash*, *inferred*, *proposed*, *tested on macOS*, *verified in game*, and *unknown*. Offline Windows/GitHub API checks never establish macOS runtime or Apple GPU behavior.

---

## 1. Immutable References (Read-Only Verified)

Verified on 2026-12-28 via read-only `gh api` queries against `WoWSilicon/WoWSilicon` and local `git` state:

| Role | Repository / Ref | Tag Type | Immutable Commit SHA | Notes |
|---|---|---|---|---|
| **Fork target (`HEAD`)** | `Ildourol/TurtleSilicon` (`feat/0.2.0-dll-manager`) | Branch | `64484ccc6368650d89174314d3de9d7538bc37fb` | 51 commits ahead of `main` (`2d383ff`); 12 commits ahead of `tortoise` (`7901e91`) |
| **Fork default branch** | `Ildourol/TurtleSilicon` (`tortoise`) | Branch | `7901e91b33338f00b83aad4a0bafc1c8c349c854` | 0 behind / 12 behind `HEAD`; docs/install merge tip |
| **Fork historic `main`** | `Ildourol/TurtleSilicon` (`main`) | Branch | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Zero drift from upstream `main` and `Preview3.3.0` |
| **Stage 0 docs base** | `docs/migration-foundation` | Branch | `fe37daa36540ca468da1c87de9c04c9bf8954ab8` | Local branch; historical Stage 0 handbook commit |
| **Upstream Rosetta tag** | `WoWSilicon/WoWSilicon` `refs/tags/v3.2.2` | Lightweight (`commit`) | `5276d92627f26334f6580270eabadf22361d3717` | Release preparation commit `prepare for 3.2.2` (2026-09-25) |
| **Upstream FEX tag** | `WoWSilicon/WoWSilicon` `refs/tags/Preview3.3.0` | Lightweight (`commit`) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | **Same commit SHA as upstream `main`**; prerelease flag `true` |
| **Upstream `main`** | `WoWSilicon/WoWSilicon` `refs/heads/main` | Branch | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | Moving branch — **do not** use as authoritative pin |
| **Upstream `3.2` branch** | `WoWSilicon/WoWSilicon` `refs/heads/3.2` | Branch | `ec4a698aa6fe01eaae999e5795c009000f69734f` | 9 commits behind `2d383ff` (`0` ahead; `v3.2.0` era) |
| **Upstream `bundled-wine` branch** | `WoWSilicon/WoWSilicon` `refs/heads/bundled-wine` | Branch | `b44f5c1b98a9013a54e6b0ecc93db7e936d07520` | Historical `v3.0.0` era branch |
| **Upstream r17 runtime tag** | `WoWSilicon/WoWSilicon` `refs/tags/wine-runtime-r17` | Lightweight (`commit`) | `4e2f96df328abfb8a3d3a2d104e203e249f9b715` | Publishes `WoWSilicon-WineRuntime-r17.tar.xz` |
| **Common merge base** | `git merge-base main HEAD` / `v3.2.2` ancestry | Commit | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (fork vs `Preview3.3.0`) / `5276d92627f26334f6580270eabadf22361d3717` (fork vs `v3.2.2`) | Linear ancestry: `v3.2.2` → `+2 commits` → `Preview3.3.0`/`main` → `+51 commits` → `HEAD` |

**Note on local tags:** `git tag -l` returned no tags in this clone; upstream tag SHAs above were resolved live from `api.github.com` and confirmed locally as existing commit objects (`git cat-file -t` returned `commit` for both `5276d92` and `2d383ff`).

---

## 2. Official Release Asset Metadata (Observed on GitHub — Not Downloaded Here)

| Tag | Published (UTC) | Prerelease | Draft | Asset Name | Size (bytes) | GitHub SHA-256 Digest | Download URL |
|---|---|---:|---:|---|---:|---|---|
| `Preview3.3.0` | `2026-10-20T01:49:27Z` | `true` | `false` | `WoWSilicon_3.3.0_Preview.zip` | `199199827` | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | `https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip` |
| `v3.2.2` | `2026-09-24T23:53:02Z` | `false` | `false` | `WoWSilicon-3.2.2.dmg` | `160097681` | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` | `https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg` |
| `wine-runtime-r17` | `2026-09-24T23:27:50Z` | — | — | `WoWSilicon-WineRuntime-r17.tar.xz` | `63744856` | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` | `https://github.com/WoWSilicon/WoWSilicon/releases/download/wine-runtime-r17/WoWSilicon-WineRuntime-r17.tar.xz` |
| `wine-runtime-r17` | `2026-09-24T23:27:50Z` | — | — | `WoWSilicon-WineRuntime-r17.tar.xz.sha256` | `100` | `7c68d9d99863c3418a07ae14acec295d5cb07c56a6355a6df5090092a34daf65` | `https://github.com/WoWSilicon/WoWSilicon/releases/download/wine-runtime-r17/WoWSilicon-WineRuntime-r17.tar.xz.sha256` |

- `Preview3.3.0` release title is empty (`""`) and matches the prerelease metadata in [preview-runtime-lock.json](../../Packaging/WineRuntime/preview-runtime-lock.json) (`sizeBytes: 199199827`, same SHA-256).
- `v3.2.2` release title is `WoWSilicon 3.2.2` and matches the spec's pinned size (`160097681` bytes) and SHA-256 (`53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c`).
- `wine-runtime-r17` matches [artifact-lock.json](../../Packaging/WineRuntime/artifact-lock.json) (`sizeBytes: 63744856`, same SHA-256).
- **Extracted size of `WoWSilicon-3.2.2.dmg` and internal file inventory of `WoWSilicon-3.2.2.dmg` are `unknown` in this audit** because the archive was not downloaded or mounted here.

### Verbatim Upstream Release Notes Summary (Observed on GitHub)

- **`v3.2.2`:** Hotfix — reverted `mtld3d` to `v0.7.0`; restored cursor scaling functionality for DXVK (MoltenVK & KosmicKrisp). Matches [docs/releases/3.2.2.md](../releases/3.2.2.md).
- **`Preview3.3.0`:** Advertises: full ARM64 Wine runtime, FEX for macOS (replaces Rosetta 2), `mtld3d 0.13.0`, DXVK `3.1.1` with KosmicKrisp and custom patches, `libSiliconPatch` for `3.3.5a` with "over 700 new hooks", macOS `26.5` or later only, **requires deleting previous WoWSilicon Wine bottle** (recommends backing up `~/Library/Application Support/WoWSilicon/versions.json`).

---

## 3. Critical Source-vs-Release-Asset Discrepancy (`Preview3.3.0`)

Both `gh api repos/WoWSilicon/WoWSilicon/compare/5276d92627f26334f6580270eabadf22361d3717...2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` and local `git diff --stat 5276d92..2d383ff` prove identically:

- **Total commits between `v3.2.2` and `Preview3.3.0`:** `2` (`ahead_by: 2, behind_by: 0`).
  1. `e941293` — `Add cached period and version telemetry reports`
  2. `2d383ff` — `Restore efficient live telemetry heartbeat`
- **Total files changed between `v3.2.2` and `Preview3.3.0`:** `2` (`tools/telemetry-worker/schema.sql` `+2/-0`, `tools/telemetry-worker/worker.js` `+112/-20`).
- **Zero Swift, `Package.swift`, `Project.swift`, `Packaging/`, `Makefile`, Wine patch, DXVK, FEX, or test differences exist between the `v3.2.2` tag and the `Preview3.3.0` tag in Git source.**

| Claimed in `Preview3.3.0` release notes | Present in tagged Git source (`2d383ff`)? | Status in prior local inspection records ([WINE_RUNTIME_INTEGRITY.md](WINE_RUNTIME_INTEGRITY.md), [preview-runtime-lock.json](../../Packaging/WineRuntime/preview-runtime-lock.json)) |
|---|---|---|
| Full ARM64 Wine runtime (`r18`) | **No** (source still pins `r17` x86_64) | Binary-only inside `WoWSilicon_3.3.0_Preview.zip`; 16 patches (`0001`, `0004`–`0018`) referenced, only `0001`–`0013` exist in source |
| FEX for macOS | **No** | External `fex-mac` commit `e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6`, not vendored |
| `mtld3d 0.13.0` | **No** (`runtime-lock.json` pins `v0.7.0`) | Binary-only in ZIP; release SHA-256 recorded in `preview-runtime-lock.json` |
| DXVK `3.1.1` + KosmicKrisp custom patches | **No** (repo holds `dxvk-3.1-*.patch`, `7.84 MB` DLL) | Binary-only in ZIP (`20,064,716` B, SHA-256 `2a8f5f76...`); no `3.1.1` source/patches in Git |
| `macOS 26.5` minimum | **No** (`Project.swift`/`Info.plist` declare `14.0`; `VulkanDriver` gates KosmicKrisp at major `26`) | Recorded in `arm64-runtime-lock.json` / `arm64-components.json` inside ZIP |
| `libSiliconPatch` for `3.3.5a` (700+ hooks) | **No** (repo holds `389,120` B `wotlk` DLL with no source) | Out of scope for Tortoise WoW `1.12.1`; separate inspection required if ever evaluated |
| `DllLoader/libDllLdr.dll` FEX loader recipe | **No** (`Packaging/DllLoader/libDllLdr-divx-entry.patch` absent) | Binary-only in ZIP (`11,776` B, SHA-256 `f7ac6193...`) |
| `bin/wowsilicon-launch` helper | **No** | Binary-only in ZIP; static mention in [TROUBLESHOOTING.md](TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface) |

**Implication:** `WoWSilicon_3.3.0_Preview.zip` is an **asset-only release** whose corresponding modified source was **never pushed** to `WoWSilicon/WoWSilicon`. Consequently, TurtleSilicon **cannot** derive dual-runtime behavior by merging `Preview3.3.0` Git source, nor can it treat `v3.2.2` as a source downgrade of launcher logic (because the launcher source of `v3.2.2` and `Preview3.3.0` is byte-identical).

---

## 4. Three-Way Source Comparison Matrix

| Dimension | Upstream `v3.2.2` (`5276d92`) | Upstream `Preview3.3.0` tag (`2d383ff`) | Current Fork `HEAD` (`64484cc`, `feat/0.2.0-dll-manager`) |
|---|---|---|---|
| **Ancestry** | Release baseline | `v3.2.2` + 2 telemetry commits | `2d383ff` + 51 fork commits |
| **App version / build** | `3.2.2` / `30202` | `3.2.2` / `30202` | `0.2.0` / `30204` (`Tortoise WoW`) |
| **Bundle ID / Support dir** | `com.wowsilicon.swift` / `WoWSilicon` | Same as `v3.2.2` | `com.tortoisesilicon.mod` / `TortoiseSiliconMod` (`AppIdentity.swift`) |
| **SwiftPM / Tuist target** | Swift `6.0`, `.macOS(.v14)` | Same as `v3.2.2` | Swift `6.0`, `.macOS(.v14)`; CI stamps `26.5` for Preview DMG only |
| **Wine runtime lock in Git** | `r17` x86_64 Wine `11.13`, `mtld3d v0.7.0` | Same as `v3.2.2` | `r17` lock retained **plus** added `preview-runtime-lock.json` (`r18` ARM64/FEX, `mtld3d v0.13.0`, DXVK `3.1.1`) |
| **Wine patches in Git** | `0001`–`0013` (13 patches) | Same as `v3.2.2` | Same `0001`–`0013` (missing `0014`–`0018` for `r18`) |
| **Wine runtime discovery** | Single root `Contents/Resources/Wine` | Same as `v3.2.2` | Single root `Contents/Resources/Wine` or `WOWSILICON_WINE_RUNTIME`, plus `usesFEX()` lock-file probe & `validateProvenance()` |
| **Bottle management** | `~/WoWSilicon` + `MigrationService` deleting legacy `TurtleSilicon` | Same as `v3.2.2` | `~/TortoiseSiliconMod`, `MigrationService` disabled no-op, **still only one bottle path** (no FEX vs Rosetta split yet) |
| **x87 translation** | `rosettax87` / `x87sidecar` `v1.7.0` / disabled | Same as `v3.2.2` | `BundledWineRuntime.effectiveX87()` overrides to `.disabled` when `usesFEX()` without changing saved prefs |
| **Graphics backend selection** | Defaults to `.d9vk` + `.moltenVK`; `mtld3d` option | Same as `v3.2.2` | `GraphicsRuntime` (at `6ccd9d7`) binds FEX `.d9vk` to `.kosmicKrisp` + SHA-256 `2a8f5f76...` and adds `repairGraphics`; Rosetta still uses `.moltenVK`/`.kosmicKrisp` `v3.2.2` hashes |
| **DXVK / D9VK binaries in repo** | `d9vk` `1.10.3` (`3,399,680` B) + `dxvk-kosmickrisp` `3.1` (`7,843,840` B), cursor patch `3beaef0` | Same as `v3.2.2` | **Unchanged** in `Sources/`; CI stages Preview `d3d9.dll` (`20,064,716` B) out-of-tree into `.app` |
| **DLL loader & mods** | `Patching/winerosetta/{winerosetta.dll,libDllLdr.dll}`; `ModService` sorts `dlls.txt` | Same as `v3.2.2` | `PatchService.loaderDirectory` switches between `DllLoader` (FEX) and `winerosetta` (Rosetta); `ModService` preserves order/comments/CRLF; `LoaderDiagnostics` + `CompanionTrial` (9-DLL trial) |
| **Game profiles** | `1.12.1`, `2.4.3`, `3.3.5a`, `generic_d3d9` | Same as `v3.2.2` | `1.12.1`-only default (`burningsilicon`/`wrathsilicon` dropped if path empty), `GameProfileKind.unknown`, `TurtleClientFingerprint` (`7272`, `7979`) |
| **Process shutdown** | Global `forceQuitWine()` `SIGKILL` | Same as `v3.2.2` | Bottle-scoped `forceQuitWine(bottle:)` via `WINEPREFIX` + `lsof` server folder (`WineProcessMonitor.swift`) |
| **Telemetry & Sparkle** | Active `telemetry.wowsilicon.workers.dev` (fail-open + raw realmlist); active Sparkle feed/key | Same (+2 worker commits) | Neutralized: `telemetryEndpointURL = nil`, fail-closed fallback, `realmlist = nil`, empty `SUFeedURL`/`SUPublicEDKey`, `SUEnableAutomaticChecks = false` |
| **Diagnostics & logging** | Raw `Config.wtf`/env/paths, write probe files | Same as `v3.2.2` | `LogRedactor`, `WineOutputClassifier` (incl. `VK_KHR_surface` & fatal exit), `TroubleshootingService.hidingAccountNames`, env values hidden, `10` rotated launch logs; *still exposes raw `Config.wtf`/paths unless redacted* |
| **GitHub Actions** | `.github/workflows/release.yml` tag-triggered → `WoWSilicon/wowsilicon.github.io` | Same as `v3.2.2` | `release.yml` neutralized (`exit 1`); new non-publishing `ci-macos.yml` + 12-stage `package-dmg.sh` + `verify-bundle-dlls.py` + `restore-runtime.sh` |
| **Automated tests** | Upstream test suite | Same as `v3.2.2` | 38 Swift test files + Python CI unit tests (`scripts/ci/tests/`) |

---

## 5. Verified Local Binary Checksums (`Sources/WoWSiliconSwift/Resources/Patching/`)

Computed locally on 2026-12-28 via `Get-FileHash -Algorithm SHA256` (read-only; no files modified):

| Repo Path | Size (B) | Observed SHA-256 | Match vs `preview-runtime-lock.json` (`r18`) | Provenance / Role |
|---|---:|---|---|---|
| `Patching/d9vk/d3d9.dll` | `3,399,680` | `033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e` | **Different** (expected Rosetta MoltenVK) | Inherited `v3.2.2` D9VK `1.10.3` w/ cursor patch (`3beaef0`) |
| `Patching/dxvk-kosmickrisp/d3d9.dll` | `7,843,840` | `61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa` | **Mismatch** (r18 expects `2a8f5f76...`, `20,064,716` B) | Inherited `v3.2.2` DXVK `3.1` w/ cursor patch (`3beaef0`); **Rosetta-only** |
| `Patching/libSiliconPatch/vanilla/libSiliconPatch.dll` | `373,248` | `1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592` | **EXACT MATCH** | Matches `preview-runtime-lock.json` entry identically |
| `Patching/libSiliconPatch/wotlk/libSiliconPatch.dll` | `389,120` | `d891a1e8e93d1826e96204237600b1326fb6434fb2053e52277cd47e573cf7c9` | Not in r18 lock | Inherited `3.3.5a` DLL; unused by `1.12.1`-only UI |
| `Patching/winerosetta/libDllLdr.dll` | `17,408` | `ff9955bdd994c27afcca4d319d6a41c6a5bac6091eacae5fd86a58148a1492c3` | **Mismatch** (r18 expects `f7ac6193...`, `11,776` B) | **Rosetta-only** loader (`winerosetta` pair) |
| `Patching/winerosetta/winerosetta.dll` | `11,264` | `6178fac1e7b00ce67b3fa9868b577789bb8d2911d97836b2bd06168cb1b6ec29` | Not in r18 lock | **Rosetta-only**; refused on FEX |
| `Patching/x87sidecar/x87sidecar` | `527,344` | `30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f` | Matches `x87sidecar-lock.json` | Rosetta-side x87 helper (`v1.7.0`) |
| `Patching/rosettax87/rosettax87` | `343,984` | `67cbdd70e2edb0866f9e8356c257eb3cad826205cbb729e59f8964b1858cd790` | **No lock file** | Rosetta-side x87 JIT; **unpinned** |
| `Patching/rosettax87/libRuntimeRosettax87` | `302,712` | `d5f065eb9c25481e060631d5681ed068db39d5365a4ad8fb1f9872839ea98cd2` | **No lock file** | Rosetta-side x87 helper lib; **unpinned** |

**Key takeaway for Standard packaging:** In a dual-runtime app, `Sources/WoWSiliconSwift/Resources/Patching/dxvk-kosmickrisp/d3d9.dll` (`61fb0493...`) **cannot** serve both runtimes at the same path. Runtime-scoped resource paths (or external Rosetta extraction) are required so FEX always resolves `2a8f5f76...` and Rosetta always resolves `61fb0493...` (or `033cef34...` for MoltenVK).

---

## 6. Classification of Upstream Differences

| Item | Classification | Rationale |
|---|---|---|
| `v3.2.2` DXVK cursor scaling (`3beaef0`) | **Already integrated** (and **Rosetta-specific** binaries) | Present in repo `Sources/.../Patching/{d9vk,dxvk-kosmickrisp}/d3d9.dll` and `GraphicsBackendTests.swift`. For FEX, `preview-runtime-lock.json` notes `cursorScalePatch: true` inside Preview `3.1.1` (binary-only; unverified in game). |
| `v3.2.2` `mtld3d v0.7.0` + `wine-runtime-r17` lock (`b3fa7e1`) | **Rosetta-specific** (already present in repo) | Keep intact for the downloadable Rosetta runtime manifest entry (`rosetta-v3.2.2-r17`). Do **not** overwrite FEX `r18` (`mtld3d v0.13.0`). |
| `v3.2.2` launcher/UI/services (`5276d92`) | **Already integrated** | Ancestor of `HEAD` (`64484cc`). No revert/merge needed; keep fork isolation & `0.2.0` features intact. |
| `v3.2.2` `WoWSilicon-3.2.2.dmg` release asset | **Requires adaptation** | External downloadable runtime source for Standard's on-demand Rosetta installer — **do not** bundle inside the Standard DMG; extract only validated runtime components on user approval (archive inspection handled separately). |
| `Preview3.3.0` `WoWSilicon_3.3.0_Preview.zip` runtime (`r18` ARM64/FEX) | **FEX-specific** (already CI-pinned, **source incomplete**) | Bundled primary runtime for Standard (`fex-preview-3.3.0-r18`). Requires separate Wine bottle from Rosetta (`v3.2.2`). Public redistribution blocked until modified Wine/FEX/DllLoader source gaps are resolved. |
| `Preview3.3.0` `libSiliconPatch` `3.3.5a` claim | **Obsolete / out of scope** | TurtleSilicon Standard targets Turtle WoW `1.12.1` (build `7272`, also read-only recognition of `7979`). Keep `wotlk` binary audited before deciding removal. |
| `4e2f96d`, `e941293`, `2d383ff` (`tools/telemetry-worker/*`) | **Conflicts with TurtleSilicon isolation — Rejected** | Upstream telemetry worker allows unauthenticated writes, `CORS: *`, and stores raw `realmlist`. Neutralized by `ADR-005` / `TS-02` (`AppIdentity.telemetryEndpointURL = nil`). |
| Upstream `MigrationService` (`legacyDirectoryName = "TurtleSilicon"`) | **Conflicts with TurtleSilicon isolation — Rejected** | Deletes colliding user folders. Permanently disabled as a no-op (`AppIdentity.legacyMigrationEnabled = false`). |
| Upstream `.github/workflows/release.yml` & Sparkle feed/key | **Conflicts with TurtleSilicon isolation — Rejected** | Tag-triggered publish to `WoWSilicon/wowsilicon.github.io` and upstream updater trust. Keep neutralized (`exit 1`, empty feed/key). |
| Upstream global `forceQuitWine()` | **Conflicts with TurtleSilicon isolation — Rejected** | Replaced by bottle-scoped `forceQuitWine(bottle:)` (`WineProcessMonitor.swift`). |
| Existing community fork adaptations on `HEAD` (`izo-WoWSilicon-silo`, `m4chin3-WoWSilicon`, `tortoise-mac`) | **Already integrated** | See [CURRENT-STATE.md](../migration/CURRENT-STATE.md) and [SOURCE-MAP.md](../migration/SOURCE-MAP.md). Do not duplicate. |

---

## 7. Upstream Integration Ledger

| Upstream Tag | Upstream Commit | Original File(s) | Target File(s) | Integration Method | Reason for Integration | Compatibility Implications | Test Coverage | Integration Status |
|---|---|---|---|---|---|---|---|---|
| `v3.2.2` | `3beaef081620edaaec35babccccbb5b61212c14b` | `Resources/Patching/{d9vk,dxvk-kosmickrisp}/d3d9.dll`, `tools/wine-runtime/dxvk-3.1-cursor-scale.patch`, `GraphicsBackendTests.swift` | Same paths | Inherited via Git ancestry | DXVK cursor scaling for MoltenVK & KosmicKrisp | **Rosetta-only DLLs** (`033cef34...`, `61fb0493...`); must NOT be deployed under FEX | `GraphicsBackendTests.swift`, `GraphicsRuntimeTests.swift` | **Integrated** (Rosetta scope; needs runtime-scoped paths in Standard) |
| `v3.2.2` | `b3fa7e1399ecf916c16d9c3be9a907aaf3b4054d` | `Packaging/WineRuntime/{artifact-lock.json,runtime-lock.json}` | Same paths | Inherited via Git ancestry | Pins Rosetta `r17` Wine `11.13` + `mtld3d v0.7.0` | Requires Apple Rosetta 2; separate Wine bottle from FEX `r18` | `test_ci_pipeline.py`, `BundledWineRuntimeTests.swift` | **Integrated** (manifest pin pending Standard schema) |
| `v3.2.2` | `5276d92627f26334f6580270eabadf22361d3717` | `Project.swift`, `Packaging/Info.plist`, `docs/releases/3.2.2.md` | `docs/releases/3.2.2.md` kept; identity/version superseded | Inherited; version/ID overridden by `TS-02` | Reference baseline for `v3.2.2` | Fork uses `0.2.0`/`30204` & `com.tortoisesilicon.mod` | `IsolationAndIdentityTests.swift` | **Integrated (adapted)** |
| `v3.2.2` | `4e2f96df328abfb8a3d3a2d104e203e249f9b715` | `tools/telemetry-worker/worker.js` | Same path (unused) | Inherited; endpoint neutralized | Historical commit also tagged `wine-runtime-r17` | Inactive (`telemetryEndpointURL = nil`) | `TelemetryServiceTests.swift`, `IsolationAndIdentityTests.swift` | **Rejected for runtime use** |
| `v3.2.2` (asset) | `5276d92627f26334f6580270eabadf22361d3717` | `WoWSilicon-3.2.2.dmg` (release asset) | Future `RuntimeManifest` + on-demand `RuntimeInstaller` | **Planned adaptation** (download/extract/verify at runtime; do not bundle) | Optional Rosetta 2 compatibility runtime | Requires Apple Rosetta 2 check, separate bottle, separate graphics/loader | None yet (download/extraction pending separate inspection & implementation) | **Proposed — not implemented** |
| `Preview3.3.0` | `e941293` / `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` | `tools/telemetry-worker/{schema.sql,worker.js}` | Same paths (unused) | Inherited via Git ancestry; endpoint neutralized | Only commits between `v3.2.2` and `Preview3.3.0` | Inactive; zero effect on Wine/FEX/Swift app | `IsolationAndIdentityTests.swift` | **Rejected for runtime use** |
| `Preview3.3.0` (asset) | `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (asset-only) | `WoWSilicon_3.3.0_Preview.zip` (`Wine/`, 3 DLLs) | `Packaging/WineRuntime/preview-runtime-lock.json`, `scripts/ci/restore-runtime.sh`, `scripts/ci/verify-bundle-dlls.py`, `GraphicsRuntime.swift` | **Pinned archive-first CI staging** (does not mutate `Sources/`) | Primary bundled ARM64/FEX runtime (`r18`, `mtld3d v0.13.0`, DXVK `3.1.1`) | Requires macOS `26.5+`, fresh bottle, KosmicKrisp `2a8f5f76...`; **Wine r18/FEX source gaps block public redistribution** | `test_ci_pipeline.py`, `test_graphics_pins.py`, `GraphicsRuntimeTests.swift`; **unverified in game** | **CI-integrated (dual-runtime architecture pending)** |

*No cherry-picks from `v3.2.2` are needed today* because `v3.2.2` is already a strict ancestor of `HEAD`. Future upstream drift should be checked against resolved SHAs per [UPSTREAM.md](../migration/UPSTREAM.md).

---

## 8. Licensing, Attribution & Redistribution Audit

Summary of obligations relevant to dual-runtime Standard packaging (extends [SECURITY-LICENSING.md](../migration/SECURITY-LICENSING.md) and [WINE_RUNTIME_INTEGRITY.md](WINE_RUNTIME_INTEGRITY.md); engineering inventory, **not legal advice**):

| Component | Runtime | Observed License / Notice | Redistribution / Source Status |
|---|---|---|---|
| Launcher (`WoWSiliconSwift`) | Shared | GPL-3.0-or-later (`LICENSE`, © 2025 tairasu) | Fork must retain notices, mark modifications, supply Corresponding Source |
| Donor ports (`tortoise-mac`) | Shared | MIT (recorded in `SECURITY-LICENSING.md`; kit external) | Must retain MIT attribution for adapted services |
| `Sparkle` `2.9.1` | Shared | MIT (`Package.resolved`) | Confirm license file bundled in `.app` |
| Wine `11.13` (`r17`) | Rosetta | LGPL-2.1+ (`WineAndAqua/wine` `37540b5d` + patches `0001`–`0013`) | Patches `0001`–`0013` in repo; verify full notice & source offer for distributed runtime |
| Wine `11.13` (`r18`) | FEX | LGPL-2.1+ (same base commit + 16 patches `0001`, `0004`–`0018`) | **BLOCKER:** patches `0014`–`0018` absent from `WoWSilicon-Preview3.3.0` source |
| FEX (`e9c10341...`) | FEX | MIT (`share/wowsilicon/licenses/FEX-LICENSE`) + 11 dep notices (incl. `xxhash/cli/COPYING` **GPLv2**) | **BLOCKER:** external `fex-mac` source not vendored; verify xxhash CLI binary inclusion |
| `mtld3d` (`v0.7.0` / `v0.13.0`) | Rosetta / FEX | zlib (© Alexander Theissen; `MTLD3D-LICENSE` in r18 ZIP) | Missing repo license file for `v0.7.0` lock; preserve notice in bundle |
| `d9vk` (`1.10.3`) | Rosetta | zlib/libpng (`Patching/d9vk/LICENSE`) | Built from `tairasu/d9vk` `7437b616`; document corresponding source |
| `dxvk-kosmickrisp` (`3.1` / `3.1.1`) | Rosetta / FEX | zlib/libpng (`DXVK-LICENSE` in r18 ZIP); **no repo license beside `3.1` DLL** | **BLOCKER:** no immutable source/commit pin for either patched DXVK binary |
| KosmicKrisp / VulkanSDK | FEX (optional Rosetta) | `VulkanSDK-LICENSE.txt` (LunarG) in r18 ZIP | Verify exact redistribution terms for extracted Rosetta DMG copy too |
| MoltenVK & external dylibs (GnuTLS, GMP, Nettle, etc.) | Rosetta (and FEX equivalents) | Apache-2.0 (MoltenVK), LGPL-2.1+ (GnuTLS), others | **BLOCKER:** transitive dylib license audit incomplete for both `r17` and `r18` |
| `libDllLdr.dll` (`r18` `DllLoader` vs `winerosetta`) | FEX / Rosetta | No license file in repo | **BLOCKER:** `libDllLdr-divx-entry.patch` recipe absent from Preview source |
| `winerosetta.dll` | Rosetta | MIT (`Gcenx/winerosetta` per donor notes); **no license file in repo** | Include MIT notice + verify exact binary revision |
| `libSiliconPatch.dll` (`vanilla`, `wotlk`) | Shared / legacy | **No license file or source in repo** | **BLOCKER:** verify origin/license/source before bundling |
| `rosettax87` & `libRuntimeRosettax87` | Rosetta | **No license file, lock, or provenance in repo** | **BLOCKER:** verify license/source/checksum pin |
| `x87sidecar` `v1.7.0` | Rosetta | MIT (`Patching/x87sidecar/LICENSE`) | Notice present; lock pinned |
| `vanilla-tweaks.exe` | Shared | MIT (`Patching/vanilla-tweaks/LICENSE`) | Notice present; verify binary matches upstream tag |
| `turtlesilicon_icon.png` | Shared | **No provenance/license record in repo** | Verify rights before public release |
| User game assets / addons / optional DLLs | User-supplied | Proprietary / third-party | **Never bundle or commit** |

**Preferred strategy for Rosetta (`v3.2.2`):** Download directly from the official pinned GitHub release URL (`https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg`) with SHA-256 verification rather than rehosting third-party binaries inside TurtleSilicon's repository or default DMG. Confirm redistribution and notice obligations before any public release.

---

## 9. Read-Only Commands Executed & Verification Limits

| Command | Exit Code | Key Output |
|---|---:|---|
| `git rev-parse HEAD; git branch -a; git status --short; git remote -v; git tag -l` | `0` | `HEAD=64484ccc...`, clean tree (untracked none), `origin=https://github.com/Ildourol/TurtleSilicon.git`, no local tags |
| `gh api repos/WoWSilicon/WoWSilicon/git/ref/tags/{v3.2.2,Preview3.3.0}` & `heads/main` | `0` | `v3.2.2=5276d926...`, `Preview3.3.0=2d383ffa...`, `main=2d383ffa...` |
| `gh api repos/WoWSilicon/WoWSilicon/releases/tags/{v3.2.2,Preview3.3.0,wine-runtime-r17}` | `0` | Verified sizes, SHA-256 digests, URLs, prerelease flags, release notes |
| `gh api repos/WoWSilicon/WoWSilicon/compare/5276d926...2d383ffa` | `0` | Exactly 2 telemetry commits, 2 files (`+114/-20`) |
| `git diff --stat 5276d926..2d383ffa` | `0` | Confirms identical 2-file telemetry diff locally |
| `git diff --stat 2d383ffa..HEAD -- Package.swift Project.swift Packaging Makefile .github Sources Tests tools` | `0` | `73 files changed, 4174 insertions(+), 507 deletions(-)` |
| `Get-FileHash -Algorithm SHA256 Sources\WoWSiliconSwift\Resources\Patching\...` | `0` | Confirmed `libSiliconPatch/vanilla` matches `r18`; `dxvk-kosmickrisp` & `winerosetta/libDllLdr` differ |

**Skipped / NOT performed here:**
- No release archive downloads (`WoWSilicon-3.2.2.dmg`, `WoWSilicon_3.3.0_Preview.zip`, `WoWSilicon-WineRuntime-r17.tar.xz`) — handled separately.
- No DMG mounting, Mach-O inspection, `otool`/`lipo`, `swift build`, `swift test`, or macOS/in-game execution (Windows host).
- No commits, branches, tags, pushes, or GitHub Actions dispatches.
