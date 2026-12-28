# Tortoise WoW

**Tortoise WoW v1.1.0** is an Apple Silicon launcher for Turtle WoW. Built as a fork of [WoWSilicon](https://github.com/WoWSilicon/WoWSilicon), it uses a **universal on-demand runtime architecture**: both FEX and Rosetta integration providers are compiled into one lightweight **Tortoise WoW.app**, while the complete official Wine runtime archives are downloaded independently (or imported locally) outside the app bundle.

[Install or update](#install-or-update) | [Test builds](https://github.com/Ildourol/TurtleSilicon/actions/workflows/ci-macos.yml) | [Releases](https://github.com/Ildourol/TurtleSilicon/releases) | [Engineering handbook](docs/migration/README.md)

## Requirements

- **Apple Silicon Mac** (arm64).
- **FEX — Next Generation (WoWSilicon Preview 3.3.0, r18):** **macOS 26.5 or later** (~199 MB ZIP download, ~570 MB extracted). Uses ARM64 Wine 11.13, DXVK 3.1.1 / KosmicKrisp, or MTLD3D v0.13.0.
- **Rosetta 2 — Compatibility (WoWSilicon v3.2.2, r17):** **macOS 26.2 or later** for the verified v3.2.2 DMG Wine binaries (~160 MB DMG download; ~408 MB+ extracted), plus **Apple Rosetta 2** installed via Apple `softwareupdate`. KosmicKrisp inside r17 requires **macOS 26.5+**. *(Note: although the lightweight launcher binary itself targets macOS 14.0, measured Mach-O `LC_BUILD_VERSION` minimums in the v3.2.2 DMG are `bin/wine` & `bin/wineserver` **26.2**, `mtld3d.so` **15.0**, `libMoltenVK.dylib` **11.0**, and `libvulkan_kosmickrisp.dylib` **26.5**.)*
- Your own writable copy of the game. The launcher recognizes Turtle WoW 1.18.1 builds `7272` and `7979` by size and SHA-256. Recognition alone does not confirm gameplay compatibility.

## What Lightweight Means

The default lightweight DMG contains the full **Tortoise WoW** launcher. You can install FEX, Rosetta Wine, or both, then select one per game profile. Install at least one runtime before playing. Apple's Rosetta 2 is a separate system dependency for Rosetta Wine.

Keep an older bundled app available until you finish importing its runtime.

## First-Launch Runtime Setup

On first launch, if no verified runtime is installed, **Tortoise WoW** opens the runtime setup screen:

- **Download and Install** either **FEX Preview 3.3.0** (~199 MB ZIP) or **Rosetta Compatibility v3.2.2** (~160 MB DMG) from pinned official upstream GitHub releases. Both runtimes are verified by exact byte size and SHA-256 before activation.
- **Import Existing Runtime** if you already have a compatible previously bundled TurtleSilicon / Tortoise WoW installation (avoids re-downloading; keeps the source app untouched).
- **Install from Local Archive** to import an official verified `.zip` or `.dmg` offline with the exact same integrity checks.
- **Set Up Later / Open Settings** to inspect options before installing.

Installed runtimes live under `~/Library/Application Support/TortoiseSiliconMod/Runtimes/` and survive launcher updates and DMG replacements. Each engine uses its own separate Wine bottle.

## Features

- **Universal on-demand runtimes:** Download or import official **FEX Preview 3.3.0 (r18)** and **Rosetta v3.2.2 (r17)** runtimes independently, verified by byte size and SHA-256, with separate Wine bottles per engine
- **Client profiles:** Dedicated support for Turtle WoW `1.12.1` / `1.18.1` (builds `7272` & `7979`) and other 32-bit Direct3D 9 games
- **Unblocked DLL & mod manager (Root + `mods/`):** Install and toggle any DLL — both inside `mods/` and beside `WoW.exe` (labeled with a `Root` badge, including `actioncamera.dll`, `twow-voice-bridge.dll`, `nampower.dll`, `VanillaHelpers.dll`, etc.) — on both FEX and Rosetta with advisory compatibility warnings, order-preserving `dlls.txt` edits, and companion trial backup/restore
- **One-click `MTLD3D_CONFIG` controls:** Set `color.space` (`accurate` / `passthrough`) and `present.maxFps` cap directly from Graphics settings (applied only on `.mtld3d`, respecting user overrides)
- **Actionable runtime-switch diagnostics:** Clear exact-reason messages if switching between FEX and Rosetta is blocked by running Wine processes or background checks
- **`wow_turbo` status & overlap helper:** Dedicated status card in **DLL load order** with conflict warnings (`UnitXP_SP3.dll`, `libSiliconPatch.dll`, `transmogfix.dll`, `weirdperformance.dll`), one-click **Disable overlapping DLLs** (preserves `VanillaHelpers.dll`), and rollback via `Backups/WowTurbo`
- **Read-only MPQ & patch inspection:** **Inspect (RO)** tab parses `Data/*.mpq` headers (bounded 64-byte read), client fingerprint, patch status, and `dlls.txt` diagnostics with zero client writes
- **Performance profiles & upstream parity:** Selectable `upstreamReference`, `enhanced`, `safeMode`, and `experimental` profiles, shader cache isolation, cross-runtime env leak stripping, and automated `optimization-registry.json` validation
- **Addons & display tools:** Addon installation from Git URLs, updates, bulk import/export, realm audit, Retina mode (fail-closed process guard), cursor scaling, Option-as-Alt, and Metal HUD
- **Isolation & privacy:** Dedicated `~/Library/Application Support/TortoiseSiliconMod/` and `~/TortoiseSiliconMod/` paths, Sparkle auto-update and telemetry disabled, bottle-scoped Wine shutdown, symlink rejection in config/DLL paths, and redacted diagnostics

## Install or Update

1. Download the release/test DMG and its checksum from this fork. For [GitHub Actions](https://github.com/Ildourol/TurtleSilicon/actions/workflows/ci-macos.yml), sign in, select a completed packaging run and unzip the DMG artifact. Static checks do not produce an installer.
2. Open Terminal in the extracted folder containing the DMG and its matching checksum, then verify the checksum before installing. Continue only if the result is **OK** and you trust the source.

   ```sh
   shasum -a 256 -c TortoiseWoW-Lightweight-test.dmg.sha256
   ```

3. Quit the game and launcher. Open the DMG and drag **Tortoise WoW.app** into **Applications**. Choose **Replace** when updating. Updates are manual.
4. Open **Tortoise WoW** from Applications. If macOS cannot verify the developer, follow [Apple's Open Anyway instructions](https://support.apple.com/en-us/102445) under **System Settings > Privacy & Security** for a trusted build.
5. For a first test, select an isolated copy of the game folder. Back up your game files before applying patches. Keep your original client and Wine bottle separate.

### If macOS blocks a bundled Wine helper

Test builds are ad-hoc signed and unnotarized. For a trusted, verified build only, this command removes quarantine from the installed app and its contents. Keep the quotes around the path.

```sh
xattr -dr com.apple.quarantine "/Applications/Tortoise WoW.app"
```

**No such file?** Check that you copied the app out of the mounted DMG. If you installed it elsewhere, type `xattr -dr com.apple.quarantine` followed by a space, drag the installed app from Finder into Terminal and press Return.

### What to keep when updating

Replace only the application. Keep these folders and files intact.

| Data | Default location |
|---|---|
| Launcher settings, profiles and installed runtimes | `~/Library/Application Support/TortoiseSiliconMod/` |
| Wine bottle | `~/TortoiseSiliconMod/` |
| Game, addons, DLLs, INI files and `dlls.txt` | Your selected game folder |

## Legacy Standard Preview Note

Earlier builds bundled FEX inside the app (`standard-runtime`). Upgrading to the v1 lightweight universal launcher preserves existing settings and bottles and offers non-destructive import of an existing bundled runtime. See [runtime status and recovery](docs/build/STANDARD-STATUS.md) and [universal architecture](docs/architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md).

## Development

The default branch is `tortoise`. The historical `main` branch preserves upstream source. Internal build names such as `WoWSiliconSwift` remain in the code.

On macOS with Swift 6 and the macOS SDK, run the following from the repository root.

```sh
swift build
swift test
```

See the [build architecture](docs/build/BUILD_ARCHITECTURE.md) and [DMG packaging guide](docs/build/DMG_PACKAGING.md) for runtime restoration, helper compilation and mounted-image verification. Unsigned lightweight DMG builds can run on GitHub Actions ([`ci-macos.yml`](.github/workflows/ci-macos.yml)) or Codemagic ([`codemagic.yaml`](codemagic.yaml)). Production release automation is disabled.

- [Contributor instructions](AGENTS.md)
- [Current development status](docs/migration/CURRENT-STATE.md)
- [Roadmap](docs/migration/ROADMAP.md)

## Credits

Tortoise WoW preserves the SwiftUI architecture and Git history of [WoWSilicon](https://github.com/WoWSilicon/WoWSilicon). The launcher builds on these projects.

- [D9VK](https://github.com/Sikarugir-App/d9vk) — Direct3D 9 translation through Vulkan
- [rosettax87_jit](https://github.com/Lifeisawful/rosettax87_jit) — accelerated x87 translation for Rosetta 2
- [vanilla-tweaks](https://github.com/brndd/vanilla-tweaks) — quality-of-life patches for the Vanilla WoW client
- [x87sidecar](https://github.com/athei/x87sidecar) — isolated, cooperative x87 acceleration
- [MTLd3D](https://github.com/athei/mtld3d) — Direct3D 9 translation through Metal

## Disclaimer

Tortoise WoW is not affiliated with or endorsed by Blizzard Entertainment.

This project is not advocating the use of any private server. It is intended to help older client binaries run on Apple Silicon hardware in an efficient and performant way. The project maintainers are not liable for how the launcher is used.
