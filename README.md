<p align="center">
  <img src="Sources/WoWSiliconSwift/Resources/Icons/turtlesilicon_icon.png" alt="WoWSilicon icon" width="96" height="96">
</p>

<h1 align="center">WoWSilicon</h1>

<p align="center">
  <a href="https://github.com/WoWSilicon/WoWSilicon/actions/workflows/release.yml">
    <img src="https://github.com/WoWSilicon/WoWSilicon/actions/workflows/release.yml/badge.svg" alt="Release workflow status">
  </a>
  <a href="https://github.com/WoWSilicon/WoWSilicon/stargazers">
    <img src="https://img.shields.io/github/stars/WoWSilicon/WoWSilicon?style=flat&label=stars" alt="GitHub stars">
  </a>
  <a href="https://github.com/WoWSilicon/WoWSilicon/releases">
    <img src="https://img.shields.io/github/downloads/WoWSilicon/WoWSilicon/total?style=flat&label=downloads" alt="GitHub release downloads">
  </a>
  <a href="https://github.com/WoWSilicon/WoWSilicon/releases">
    <img src="https://img.shields.io/github/v/release/WoWSilicon/WoWSilicon?style=flat&label=latest" alt="Latest release">
  </a>
  <a href="https://discord.gg/pwZD5zBwfD">
    <img src="https://img.shields.io/badge/discord-join-5865F2?style=flat&logo=discord&logoColor=white" alt="Join the Discord">
  </a>
</p>

WoWSilicon is a macOS launcher for older World of Warcraft clients on Apple Silicon Macs.

It bundles a customized Wine runtime alongside RosettaX87, DX9 translation, and game patching so clients from the 2006-2010 era can run efficiently on modern macOS hardware.

<p align="center">
  <img src="docs/assets/launcher-preview.png" alt="WoWSilicon launcher preview" width="760">
</p>

## Supported Clients (Tortoise WoW Fork)

- **Turtle WoW 1.18.1 (1.12.1-based)** — both build **7272** and build **7979** (verified read-only by size + SHA-256)
- Custom 1.12.1 profiles
- Other 32-bit Direct3D 9 games through Non-WoW profiles

*(2.4.3 and 3.3.5a profiles have been removed on this fork.)*

## Features

- Version profiles for separate client folders
- Bundled Wine runtime for game, launcher, installer, and registry operations
- Game-folder patching for required runtime files
- libSiliconPatch mod (reducing x87-heavy runtime paths)
- Addon manager with Git URL installs, updates, bulk import, and bulk export
- Mod manager for DLL-style mods
- Realmlist editor
- Graphics options, Retina mode, cursor scaling, Option-as-Alt, environment variables, and Metal HUD support
- Built-in update checks through the macOS app menu and Options window

## Requirements

- Apple Silicon Mac
- macOS 14 or newer
- A legally acquired local World of Warcraft client folder
- Permission to modify the selected game folder

## Installation & Updating (Test Builds)

This fork (`Ildourol/TurtleSilicon`) currently distributes **unsigned, unnotarized test DMGs** via GitHub Actions (`ci-macos.yml`), not through the upstream `wowsilicon.github.io` site. Sparkle auto-update is disabled.

1. Open **Actions → macOS CI (Build, Test & Unsigned DMG)** on [`Ildourol/TurtleSilicon`](https://github.com/Ildourol/TurtleSilicon/actions) and download the unsigned test DMG artifact (unzip it to get the `.dmg` and `.sha256`).
2. Verify the DMG against its `.sha256` file. Quit the game and launcher, open the DMG and drag **Tortoise WoW.app** into **Applications**. Choose **Replace** when updating.
3. Open **Tortoise WoW** from Applications. If macOS cannot verify the developer and you trust this test build, follow [Apple's Open Anyway instructions](https://support.apple.com/en-us/102445) under **System Settings → Privacy & Security**.

If macOS still blocks a bundled Wine helper, the following command removes quarantine from the installed app and its contents. Use it only for a trusted, verified build. Keep the quotes around the path because the name contains a space.

```sh
xattr -dr com.apple.quarantine "/Applications/Tortoise WoW.app"
```

**No such file?** Check that you copied the app out of the mounted DMG. If you installed it elsewhere, type `xattr -dr com.apple.quarantine` followed by a space, drag the installed app from Finder into Terminal and press Return.

Replacing the `.app` does **not** delete your settings (`~/Library/Application Support/TortoiseSiliconMod/`), your Wine bottle (`~/TortoiseSiliconMod/`), or your game folders.

Then open **Tortoise WoW**, select your 1.12.1 / Turtle WoW `1.18.1` (`7272` or `7979`) game folder, apply the game patch, and launch.

## Development

Build and test:

```sh
swift build
swift test
```

Build the app bundle:

```sh
make bundle
```

Build a DMG:

```sh
make dmg
```

Run the bundled app:

```sh
make run
```

## Releases

Automated publishing is **disabled** on this fork (`.github/workflows/release.yml` is neutralized; see `ADR-005`). Unsigned test DMGs are produced only as downloadable workflow artifacts by `.github/workflows/ci-macos.yml`. Do not push `v*.*.*` tags or publish to upstream `WoWSilicon/wowsilicon.github.io`.

## Credits

WoWSilicon builds on the work of these open-source projects:

- [D9VK](https://github.com/Sikarugir-App/d9vk) — Direct3D 9 translation through Vulkan
- [rosettax87_jit](https://github.com/Lifeisawful/rosettax87_jit) — accelerated x87 translation for Rosetta 2
- [vanilla-tweaks](https://github.com/brndd/vanilla-tweaks) — quality-of-life patches for the Vanilla WoW client
- [x87sidecar](https://github.com/athei/x87sidecar) — isolated, cooperative x87 acceleration
- [MTLd3D](https://github.com/athei/mtld3d) — Direct3D 9 translation through Metal

## Tortoise WoW (Fork Notice)

This repository (`Ildourol/TurtleSilicon`) is a fork of [WoWSilicon](https://github.com/WoWSilicon/WoWSilicon) developing **Tortoise WoW** while preserving upstream WoWSilicon ancestry, SwiftUI architecture, and attribution above.

- Engineering handbook: [docs/migration/README.md](docs/migration/README.md)
- Roadmap & fork-feature plan: [docs/migration/TORTOISE-WOW-ROADMAP-AND-PLAN.md](docs/migration/TORTOISE-WOW-ROADMAP-AND-PLAN.md)
- Agent & contributor rules: [AGENTS.md](AGENTS.md)
- Current stage and next task: [docs/migration/CURRENT-STATE.md](docs/migration/CURRENT-STATE.md)

## Disclaimer

WoWSilicon is not affiliated with or endorsed by Blizzard Entertainment.

This project is not advocating the use of any private server. It is intended to help older client binaries run on Apple Silicon hardware in an efficient and performant way. The project maintainers are not liable for how the launcher is used.
