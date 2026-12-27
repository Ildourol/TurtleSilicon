# Stage 1 Fork-Feature Plan — Tortoise WoW (1.12.1 Only)

**Date:** 2026-12-27
**Branch:** `stage1/isolation` (checkpoint commit `7a832ae`, local only — no pushes/tags/releases)
**Target Product:** **Tortoise WoW** (fork of `WoWSilicon/WoWSilicon` `2d383ff`, preserving `WoWSiliconSwift` module and bundled Wine `r17` delivery model)
**Client Focus:** **1.12.1 / Turtle WoW 1.18.1 only** — `2.4.3` (BurningSilicon) and `3.3.5a` (WrathSilicon) options removed.

## Verified Client Targets (Read-Only Inspection)

| Profile | `WoW.exe` Size | SHA-256 | PE FileVersion | Observed `dlls.txt` / Layout Notes |
|---|---:|---|---|---|
| Turtle WoW `1.18.1` build `7272` | `4,907,008` bytes | `23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577` | `1, 12, 1, 5875` | Minimal `dlls.txt` (`twdiscord.dll`); `TurtleWoW.exe`, `TWPatcher.exe`, `twloader.dll` |
| Turtle WoW `1.18.1` build `7979` | `4,907,008` bytes | `4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1` | `1, 12, 1, 5875` | Commented & ordered `dlls.txt` (`#` comments + `nampower.dll`, `SuperWoWhook.dll`, `UnitXP_SP3.dll`, `VanillaHelpers.dll`, `comfyatmos.dll`, `transmogfix.dll`, `twow-voice-bridge.dll`, `ClassicAPI.dll`); `VanillaFixes.exe`, `d3d9.dll`, `dxvk.conf`, `comfyatmos.ini` |

> **Why SHA-256 is mandatory:** Both builds (`7272` and `7979`) have the exact same `WoW.exe` byte size (`4,907,008`) and PE FileVersion (`1, 12, 1, 5875`). Client recognition **must** verify size **and** SHA-256.
>
> **Safety boundaries:** Live client files are never modified during inspection. `VanillaHelpers.dll` stays disabled by default under FEX (`ADR-002`). `ComfyAtmosphere` and advanced MSAA remain deferred to Stage 5.

## Batch 1 — Implementing Now (Low-Risk, GPL-3.0 Compatible, Offline-Testable)

1. **UI Rename → `Tortoise WoW`**
   - Update `AppIdentity.displayName` and `Packaging/Info.plist` (`CFBundleDisplayName`, `CFBundleName`) to `"Tortoise WoW"`.
   - Replace user-facing `"WoWSilicon"` copy in views/view models/service error messages with `"Tortoise WoW"` (and `~/WoWSilicon` help copy with `~/TortoiseSiliconMod`), keeping `WoWSiliconSwift` module name and internal Wine env vars intact.
2. **1.12.1-Only Scope (Remove 2.4.3 & 3.3.5a)**
   - Remove `burningsilicon` (2.4.3) and `wrathsilicon` (3.3.5a) from `VersionManager.defaultOrder`, `VersionManager.defaultVersions`, `AddVersionSheet`, and `GameVersion.libSiliconPatchSubdirectory`.
   - Rename default profile `vanillasilicon` display name to `"Tortoise WoW (1.12.1)"` and subtitle to `"Launch Turtle WoW 1.12.1 on Apple Silicon Macs"`.
   - Clean `ensureDefaults()` to drop legacy `burningsilicon`/`wrathsilicon` entries only when unused — wait: remove them from `defaultVersions` and add them to migration cleanup? No: keep custom user profiles intact via `orderedVersions()` and remove `burningsilicon`/`wrathsilicon` from defaults/picker (`ensureDefaults()` strips unconfigured legacy defaults `epochsilicon`/`turtlesilicon`; we also migrate `currentVersionID` back to `vanillasilicon` if pointing at a removed ID).
   - Removed the TBC+ `Projected Textures` toggle in `GraphicsSectionView` (1.12.1-only UI; JSON field retained for Codable compatibility) and removed `3.3.5a` description from `ModService`.
3. **Corrupt JSON Protection (`izo-WoWSilicon-silo` `51e35ab`)**
   - Add `Stores/CorruptFileBackup.swift`.
   - Update `VersionStore` & `UserPrefsStore` to back up unreadable `versions.json` / `prefs.json` to `.corrupt-<timestamp>` and set `persistenceBlocked = true` if backup fails (never silently overwriting user config with defaults).
   - Make `GameProfileKind` decode unknown raw values into `.unknown(String)` and round-trip unchanged; block launching `.unknown` profiles in `LaunchService`.
4. **Debug Log Privacy (`m4chin3-WoWSilicon` `6b6550b`)**
   - Redact `account*` lines in `Config.wtf` via `TroubleshootingService.hidingAccountNames(in:)`.
   - Log only custom environment variable **names** (values hidden).
   - Replace Discord-copy note in `TroubleshootingView` with a clear review-before-sharing notice.
5. **Encoding-Safe & Symlink-Safe `Config.wtf` (`izo-WoWSilicon-silo` `3526d8c`/`bcf6dc1` + `m4chin3-WoWSilicon` `b34668d`)**
   - Update `ConfigService.configFileURL(for:)` to use `.resolvingSymlinksInPath()` so symlinked `WTF/` or `Config.wtf` survive atomic writes.
   - Preserve UTF-8 or lossless ISO Latin-1 encoding in `ConfigService.applyGraphicsSettings(for:)`; throw typed `ConfigServiceError.readFailed` instead of clobbering an unreadable `Config.wtf`.
   - Match `SET` lines with tabs/repeated spaces while preserving CRLF line endings.
6. **Bottle-Scoped `forceQuitWine()` (`m4chin3-WoWSilicon` `b34668d`)** — fixes Critical `TS-05` risk
   - Add `WineProcessMonitor.processIDs(inBottle:running:)` and `processIDs(inOpenFiles:serverFolder:)` using Wine's per-bottle server folder (`dev`/`ino`).
   - Replace global `SIGKILL` in `LaunchService.forceQuitWine()` with bottle-scoped `wineserver -k` + scoped PID termination so unrelated Wine apps (`CrossOver`, `Whisky`, other bottles) are never killed.
7. **Wine Output Capture & 32-bit Crash Classification (`izo-WoWSilicon-silo` `d9812ee`/`249bc6d`/`3cf0405`/`51fb6b5`, adapted)**
   - Add `Services/WineOutputClassifier.swift` (`BoundedOutputTail`, `WineOutputCapture`, `WineOutputClassifier`) logging under `<AppSupport>/TortoiseSiliconMod/logs/`.
   - Classify startup failure, missing executable, Vulkan unavailable, unhandled exception, signal death, and `ERROR #132` (omitting x64/GnuTLS checks irrelevant to 1.12.1).
   - Wire capture into `LaunchService.launchIntegrated`.
8. **`ModService` `dlls.txt` Comment & Load-Order Preservation (inspired by `m4chin3-WoWSilicon` `f44054e`, required by `tw11817979`)**
   - Stop parsing `#` comment lines as enabled DLLs.
   - Preserve `#` comments, blank lines, and existing DLL load order when toggling/removing mods (replacing `enabledMods.sorted()`).
9. **Read-Only Turtle WoW `1.18.1` Client Recognition (`TS-08` foundation)**
   - Add `Services/TurtleClientFingerprint.swift` identifying build `7272`, build `7979`, or `.unknown` using **both** byte size and SHA-256 without modifying any client files.

## Explicitly Deferred (Do NOT Pull into Batch 1)

| Item | Reason / Target |
|---|---|
| `.github/workflows/ci-macos.yml` (non-publishing build, `swift test`, unsigned test DMG) | Next immediate step after Batch 1 review (Stage 1b CI) |
| `m4chin3` `9e6f4ae` (reset preserves backups), `7f6f6a3` (FPS cap), `a2659f6` (UUID shortcuts) | Stage 3 UX & polish |
| `TS-04` runtime provenance, `TS-05` remaining `isAudioBusy()` timeout & `baseEnv` precedence | Stage 2 lifecycle hardening |
| `mybaixinyu-arm64` clean-room `KERN_PROCARGS2`, `ECOClock`, `Info.plist` category drop | Stage 2/4 evaluation |
| `m4chin3-patches` `rosettax87/` MIT patches, `dkbutxlo-METAL` `restore.sh` overlay & `WineNotices` | Packaging / Stage 2–4 |
| `ComfyAtmosphere`, INTZ MSAA, `VanillaHelpers.dll` default-on, FEX/ARM64 Wine | Stage 4/5 after M4 Air baseline |
| `AlvinZhu` binary-only `libSiliconPatch.dll`, `m4chin3-patches` Whitemane DLL, upstream updater/Sparkle | **Hard SKIP** (license/security/isolation) |

## Verification Strategy

- **Windows (now):** `python scripts/check-migration-docs.py`, `git diff --check`, `plistlib` parse of `Packaging/Info.plist`, static scan for leftover `burningsilicon`/`wrathsilicon`/`wowsilicon.github.io`/`telemetry.wowsilicon.workers.dev`, and independent `qa-security` review.
- **GitHub Actions macOS CI (next step):** `swift build` + `swift test` + unsigned test DMG artifact.
- **Owner's M4 MacBook Air:** Final DMG end testing only (launch/shutdown, Metal/DXVK, input/cursor, battery, thermals).
