# Tortoise WoW — Master Feature, Optimization & Repo-Quality Plan

**Date:** 2026-12-27
**Repository:** `Ildourol/TurtleSilicon` (fork of `WoWSilicon/WoWSilicon` `2d383ff`, **GPL-3.0**)
**Product Name:** **Tortoise WoW** (`com.tortoisesilicon.mod`, isolated `TortoiseSiliconMod/` data & bottle)
**Client Focus:** **1.12.1 / Turtle WoW `1.18.1` ONLY** — **both** builds are first-class targets (`2.4.3` & `3.3.5a` removed):
- Build **`7272`** (`1.18.1-7272-Hotfix-2026-04-12`): `WoW.exe` `4,907,008` B · SHA-256 `23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577`
- Build **`7979`** (`tw11817979`): `WoW.exe` `4,907,008` B · SHA-256 `4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1`
- *(Observed in `tortoise-mac` `0.4.5` changelog: another stock `7272` hash `6c511221...` — do **not** add until independently re-verified.)*

**Delivery Model:** Keep WoWSilicon's **bundled Wine `r17` runtime** inside the `.app`/DMG (offline drag-to-Applications, version-locked, zero runtime-download 404 failures).
**Dev/Build Split:** Windows T3 Code (code, audits, static checks) → GitHub Actions `ci-macos.yml` (`swift build`, `swift test`, unsigned test DMG artifact) → Owner's **M4 MacBook Air** (final DMG end testing only).

---

## Licensing & Compatibility Wall

- **Our repo (`Ildourol/TurtleSilicon`) is GPL-3.0.**
- **MIT → GPL-3.0 (`tortoise-mac`, `m4chin3-patches/rosettax87`):** Permitted! Retain original MIT copyright notices (`noinstances`, `Project Contributors`) in `THIRD_PARTY_NOTICES.md`.
- **GPL-3.0 → GPL-3.0 (`m4chin3-WoWSilicon`, `izo-WoWSilicon-silo`):** Permitted! Attribute source repo & commit SHA.
- **No license / binary-only (`mybaixinyu-arm64`, `AlvinZhu` `libSiliconPatch.dll`, `m4chin3-patches` Whitemane DLL):** **Clean-room ideas only or hard SKIP.** Never copy unlicensed binaries or source.

---

## Already Completed (Stage 1 Checkpoint `7a832ae` + Batch 1)

- Identity, Sparkle neutralization, telemetry off, legacy `TurtleSilicon` migration disabled, isolated `TortoiseSiliconMod/` app support & bottle, audio control env vars, neutralized `release.yml` (`TS-02`, `TS-03`).
- UI renamed to **Tortoise WoW**; `2.4.3` & `3.3.5a` removed; `Projected Textures` toggle hidden for `1.12.1`.
- Ported from **`izo-WoWSilicon-silo`**: `CorruptFileBackup.swift` + `persistenceBlocked` + `.unknown(String)` (`51e35ab`), encoding-safe `Config.wtf` (`3526d8c`/`bcf6dc1`), `WineOutputClassifier.swift` (`d9812ee`/`249bc6d`/`3cf0405`/`51fb6b5`).
- Ported from **`m4chin3-WoWSilicon`**: debug log `account*` & env-var value redaction (`6b6550b`), symlink-safe `Config.wtf` & bottle-scoped `forceQuitWine(bottle:)` (`b34668d`), `ModService` `#` comment & load-order preservation (`f44054e` concept).
- Added read-only **`TurtleClientFingerprint.swift`** supporting **both** build `7272` and build `7979` (size + SHA-256).
- Added non-publishing **`.github/workflows/ci-macos.yml`** (`docs-and-static` → `swift build`/`swift test` → optional unsigned test DMG artifact).

---

## Phased Feature, Optimization & Quality Roadmap

### Phase A — CI Verification & Core Lifecycle Hardening (Stage 1b → Stage 2)

| # | Feature / Fix | Source Repo & Module | User / Technical Benefit | Priority |
|---|---|---|---|---|
| A1 | **Run `ci-macos.yml` (`swift build`, `swift test`, unsigned test DMG)** | New `.github/workflows/ci-macos.yml` | First real macOS compile & unit-test gate + downloadable test DMG for M4 Air | **P0** |
| A2 | **Runtime provenance & fail-closed validation (`TS-04`)** | `tortoise-mac` `RuntimeInstaller.swift` (concept) + `BundledWineRuntime.swift` | Verify layout, arch, SHA-256, and notices before trusting runtime | **P0** |
| A3 | **Launch-loop & env-precedence hardening (`TS-05`)** | `LaunchService.swift`, `MainDashboardViewModel.swift` | Add finite timeout to `isAudioBusy()`, fix `handleExistingWineBeforeLaunch` busy deadlock, put `baseEnv` above user env overrides in `makeShellCommand` | **P0** |
| A4 | **Complete zero-network redacted diagnostics (`TS-06`)** | `tortoise-mac` `LogRedactor.swift`, `DiagnosticsReport.swift`, `MacCrashReport.swift` | Strip emails, IPv4 addresses, tokens, home paths, and Wine crash headers automatically (extends `m4chin3` `6b6550b`) | **P0** |
| A5 | **Replace `/bin/ps` polling with native `proc_listallpids` + `KERN_PROCARGS2`** | `mybaixinyu-arm64` clean-room pattern (`0001`–`0005`) | Lower idle CPU & battery drain on fanless M4 Air; zero subprocess spawns every poll tick | **P1** |
| A6 | **Safe `user.reg` guard** | `OptionAsAltService.swift`, `RetinaModeService.swift` | Detect live `wineserver` before editing `user.reg` so running Wine never races registry writes | **P1** |
| A7 | **Packaging hygiene & LGPL notices** | `m4chin3-WoWSilicon` `415c993`/`4d964a8` + `dkbutxlo-METAL` `22505ac` + `tortoise-mac` `THIRD_PARTY_NOTICES.md` | Bundle `LICENSE`, `README.md`, `THIRD_PARTY_NOTICES.md`, `Packaging/WineNotices/` (LGPL-2.1+); run `strip -S` + `$HOME/` leak check in DMG build; drop `LSApplicationCategoryType = public.app-category.games` if macOS Game Mode causes throttling | **P1** |

### Phase B — First-Class Turtle WoW `7272` & `7979` Client Safety (Stage 3)

| # | Feature / Fix | Source Repo & Module | User / Technical Benefit | Priority |
|---|---|---|---|---|
| B1 | **Wire `TurtleClientFingerprint` into Play UI & Diagnostics (`TS-08`)** | New `TurtleClientFingerprint.swift` + `tortoise-mac` `ClientInspector.swift`, `PEInspector.swift`, `ExeSignatureGate.swift` | Show exact recognized badge (`7272`, `7979`, or `Unknown`) without copying the full 4.9 MB exe or writing to client | **P0** |
| B2 | **Loader diagnostics & `VanillaFixes` conflict guard (`TS-09`)** | `tortoise-mac` `DLLCompatibility.swift`, `DllsTxt.swift`, `ModSession.swift` | Separate *listed* vs *loaded* vs *verified* DLLs; handle BOM/duplicate/unsafe paths in `dlls.txt`; detect `VanillaFixes.exe` + `VfPatcher.dll` (present in `tw11817979`!); keep `VanillaHelpers.dll` disabled by default under FEX | **P1** |
| B3 | **Safe client import / copy & ZIP installer** | `tortoise-mac` `SafeFS.swift`, `ClientImporter.swift`, `ZipInstaller.swift` | Strict `lstat` symlink containment, Zip Slip / zip-bomb / ZIP64 overflow protection, Copy Client outside game folder, Register in Place baseline | **P1** |
| B4 | **Server profiles, dry-run realm diff & `patchlist` protection (`TS-10`)** | `tortoise-mac` `ServerProfile.swift`, `RealmlistManager.swift` | Show read-only diff comparing `realmlist.wtf` vs `WTF/Config.wtf` before writes; backup & validate original files; preserve `patchlist` | **P1** |
| B5 | **Turtle WoW starter addons & safe Git/ZIP checkout (`TS-11`)** | `tortoise-mac` `Community.swift`, `AddonCheckout.swift`, `AddonInfo.swift`, `FavoriteAddons.swift` | Built-in catalog (`pfUI`, `pfQuest`, `ShaguTweaks`, `ShaguPlates`, `ShaguDPS`) with pinned snapshot fallback when Git is absent; data-only `.git` reader; multi-interface `.toc` bounded read; favorites; zero `WKWebView` anti-bot scraping | **P1** |
| B6 | **Optional custom MPQ manager (read-only inspection first, `TS-16`)** | `tortoise-mac` `MPQ.swift`, `PatchManager.swift` | Read-only MPQ header/table validation (`sectorShift` bounds, 64 MiB cap), SHA-256 checks, conflict detection, Trash backup & rollback; protects base archives | **P2** |
| B7 | **Reset preserves backups & privacy-safe shortcuts** | `m4chin3-WoWSilicon` `9e6f4ae`, `a2659f6` | Never delete user `Backups/` on reset; UUID-named launch shortcuts avoid leaking profile/realm names in filenames | **P2** |

### Phase C — Apple Silicon Performance, Thermals & Display Polish (Stage 4)

| # | Feature / Fix | Source Repo & Module | User / Technical Benefit | Priority |
|---|---|---|---|---|
| C1 | **Matched M4 MacBook Air baseline (`TS-07`)** | `docs/migration/PERFORMANCE.md` | Measure launch time, median/p95/p99 frame time, CPU, memory trend, GPU load, thermal pressure, battery/hr, 30-min fanless soak, 20 launch/exit cycles on `7272` and `7979` | **P0** |
| C2 | **Chip-aware Display Presets & Battery Cap (`TS-13`/`TS-14`)** | `tortoise-mac` `DisplayMatch.swift` | Add `Battery` / `Balanced` / `Performance` / `Ultra` presets, target frame-budget display, IOKit battery-only FPS cap, typed/stepped FPS limits (`m4chin3` `7f6f6a3`) | **P1** |
| C3 | **Raw mouse input & cursor scaling consistency** | `tortoise-mac` `DisplayMatch.swift` + `DXVKConfigService.swift` | Consistent 1×/2×/4× cursor scaling across `dxvk.conf` and `mtld3d.conf`; validate `hardwareCursor`/`gxCursor` in-game before enabling | **P2** |
| C4 | **Low-overhead idle timers & `ECOClock` evaluation** | `mybaixinyu-arm64` clean-room concept | Eliminate unnecessary background wakeups while launcher is idle or game is running | **P2** |
| C5 | **x87 JIT improvements (`rosettax87` MIT source patches)** | `m4chin3-patches/rosettax87/` | Evaluate `emit_f64_bits` constant recovery + AppleClang 21 `bzero` fix on macOS CI; benchmark vs `x87sidecar` `v1.9.1` (from upstream source only) | **P2** |
| C6 | **Optional ARM64 Wine + FEX + newer `mtld3d` (`v0.15.5`) experiment** | `AlvinZhu` lock pins + `tortoise-mac` FEX notes + `mybaixinyu-arm64` Wine 12 notes | Opt-in separate bottle only after a new ADR, pinned reproducible source, LGPL compliance, and measured M4 Air wins over `r17` Rosetta | **Defer** |

### Phase D — Optional Experimental Rendering (Stage 5 — Deferred)

| # | Feature | Notes |
|---|---|---|
| D1 | **ComfyAtmosphere (`comfyatmos.dll` present in `tw11817979`) & advanced MSAA / INTZ `mtld3d`** | Deferred until Phases A–C pass M4 Air baseline (`ADR-002`); stock renderer + MSAA 1× remain default; exact rollback required |
| D2 | **Developer CLI (`TS-17`)** | Keep `tortoise-mac`'s `TortoiseCLI` archived/separate until a real workflow needs it; app never depends on CLI |
| D3 | **Optional fork-owned self-update / appcast** | Only after signing, notarization, Ed25519 key ownership, and fork repo hosting are approved (`ADR-005`) |

---

## Hard SKIP List (Security / License / Isolation Blockers)

- **`AlvinZhu-WoWSilicon` `83cb3d6`/`97a266b`:** binary-only `libSiliconPatch.dll` swaps (no source, no lock, no license).
- **`m4chin3-patches` `libSiliconPatch_Whitemane_SkinLevels.dll` & `install.py`:** unlicensed DLL + mutates `/Applications/WoWSilicon.app`.
- **`tortoise-mac` `RuntimeInstaller.swift` Preview 3.3.0 download flow:** owner chose bundled Wine `r17` delivery model (no external runtime download dependency).
- **`tortoise-mac` `OctoMac` / `WoWSilicon` upstream `TelemetryService`, Sparkle feed `wowsilicon.github.io`, `m4chin3` hardcoded update check `dccf652`.**
- **`izo-WoWSilicon-silo` SiloWow rebrand/Sparkle (`9d0deea`, `2ddb228`, `0721b86`)** and **`m4chin3` legacy migration re-enablement (`66475ae`/`39a4faf`).**
- **`mybaixinyu-arm64` wholesale adoption:** no `LICENSE`, floating refs, `macOS 27.0` floor, pulls 4 `Preview3.3.0` binaries.
- **`codesign --deep` for final signed releases** (use proper inside-out signing when Developer ID signing is introduced).
