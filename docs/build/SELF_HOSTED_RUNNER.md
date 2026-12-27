# Optional Self-Hosted Apple Silicon Runner Guide

> **Important:** The owner's Mac (M4 MacBook Air) is **NOT** configured as a self-hosted runner automatically. By project policy, the owner's Mac is reserved for final DMG end testing. Use this guide **only** if you deliberately opt in to dedicate an Apple Silicon Mac (e.g., a spare Mac mini or dedicated VM/user account) to CI builds.

## When to Consider a Self-Hosted Runner

Hosted `macos-26` runners are the default and require zero local maintenance. A dedicated self-hosted Apple Silicon runner is optional and only helpful when:

- Hosted macOS runner queues stall or time out repeatedly (as observed in run `#52157615348`).
- You want faster iteration via warm local SwiftPM/Homebrew caches.

## Security Rules (Non-Negotiable)

1. **NO untrusted pull requests.** Never attach a self-hosted runner to a public repository with `pull_request` triggers from forks or unreviewed branches.
2. **Trusted branch restriction.** Run jobs on self-hosted runners only from protected/trusted branches owned by repository maintainers.
3. **Manual dispatch only.** Prefer `workflow_dispatch` triggers gated to explicit runner labels so pushes cannot execute arbitrary code unattended.
4. **Least-privilege permissions.** Keep workflow `permissions: contents: read`. Never store Apple Developer ID certificates, notarization passwords, Sparkle private keys, or release tokens on the test runner.
5. **Dedicated macOS user account.** Create a standard (non-admin) macOS user (e.g., `ci-runner`) so CI jobs cannot access personal files, live WoW installs, `~/TortoiseSiliconMod`, `~/WoWSilicon`, `~/.wine`, or `~/Library/Application Support/`.

## Prerequisites

- Apple Silicon Mac (M1–M4) running macOS compatible with your target channel (`macOS 26.5+` for `preview-3.3.0-fex` runtime testing; `macOS 14+` for `r17-rosetta` builds).
- Xcode with Swift 6 CLI tools (`xcode-select --install` and accept license via `sudo xcodebuild -license accept`).
- Homebrew with `mingw-w64` (`brew install mingw-w64`) for building `wowsilicon-audio.exe` (`i686-w64-mingw32-gcc`).
- `python3` (3.9+) and `jq`.
- At least **40 GB free disk space** for Xcode SDK caches, `.build/`, `.wine-runtime/`, and DMG staging.

## Installation & Registration

1. Create a dedicated directory owned by `ci-runner`:
   ```sh
   mkdir -p ~/actions-runner && cd ~/actions-runner
   ```
2. In GitHub, open **Repository → Settings → Actions → Runners → New self-hosted runner** (macOS / ARM64) and follow the official download, checksum verification, and `./config.sh` commands shown there. Do not commit or paste registration tokens into issues, scripts, or chat.
3. Assign explicit, restrictive labels during `./config.sh`:
   - `self-hosted`
   - `macOS`
   - `ARM64`
   - `tortoise-silicon-local` (custom label so generic jobs never land on it accidentally)
4. Start the runner interactively first to verify, or install as a user LaunchAgent:
   ```sh
   ./run.sh
   # Optional LaunchAgent (as ci-runner):
   ./svc.sh install
   ./svc.sh start
   ```

## Persistent Cache & Isolated Directories

Keep all build state inside the runner's dedicated directories:

| Purpose | Path |
|---|---|
| Runner workspace | `~/actions-runner/_work` |
| SwiftPM build/module cache | `<workspace>/.build/{spm-cache,swift-module-cache,clang-module-cache}` |
| Restored Wine runtime | `<workspace>/.wine-runtime` |
| Temp staging/mount dirs | Default `$TMPDIR` under `ci-runner` (cleaned by `package-dmg.sh` `trap`) |

Never point `WINE_RUNTIME_DIR`, `BUILD_DIR`, or any symlink at a live player's game folder or Wine bottle.

## Resource Limits & Power Settings

- Run **one job at a time** (default GitHub Actions runner behavior) to avoid memory pressure and thermal throttling during Swift release linking and `hdiutil` compression.
- On a dedicated plugged-in desktop Mac (not a laptop in a bag), disable sleep while jobs run or trigger jobs manually when awake.
- Set workflow `timeout-minutes` conservatively (e.g., `60`) so stuck `brew`/`hdiutil` processes terminate cleanly.

## Maintenance & Cleanup

Run periodically between build batches (while no job is active):

```sh
# Inspect disk usage
du -sh ~/actions-runner/_work ~/actions-runner/_diag

# Remove stale temporary DMG mounts or staging directories (confirm none are active)
hdiutil info
rm -rf ~/actions-runner/_work/_temp/*

# Optionally prune old SwiftPM release artifacts if disk runs low
find ~/actions-runner/_work -maxdepth 4 -name 'release-archives' -exec rm -rf {} +
```

Update runner software, macOS security patches, and `mingw-w64` on a planned schedule rather than mid-run.

## Removal & Rollback

To stop using the self-hosted runner and revert completely to GitHub-hosted `macos-26`:

1. Stop and uninstall the service (if installed):
   ```sh
   cd ~/actions-runner
   ./svc.sh stop
   ./svc.sh uninstall
   ```
2. Deregister from GitHub using a fresh removal token from **Settings → Actions → Runners**:
   ```sh
   ./config.sh remove --token <REMOVAL_TOKEN>
   ```
3. Delete `~/actions-runner` and (if no longer needed) remove the `ci-runner` macOS account.
4. Select `macos-26` in `workflow_dispatch` inputs (the default hosted runner).
