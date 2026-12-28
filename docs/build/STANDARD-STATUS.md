# Standard runtime implementation and recovery

> **Superseded default packaging:** The Universal On-Demand Runtime Architecture (`docs/architecture/UNIVERSAL_RUNTIME_ARCHITECTURE.md`, `docs/decisions/ADR-007-universal-on-demand-runtime.md`) supersedes bundling FEX in the default DMG. Both FEX Preview 3.3.0 r18 and Rosetta v3.2.2 r17 are now independently downloadable external runtimes; legacy `preview-3.3.0-fex` and `r17-rosetta` channels remain available only as opt-in integration modes. Note also that verified v3.2.2 DMG Mach-O `LC_BUILD_VERSION` `minos` is `26.2` for `bin/wine` & `wineserver` (`26.5` for KosmicKrisp), and Preview 3.3.0 `bin/wine` is a 240-byte bash wrapper executing `lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine`.

## Evidence and scope

This feature branch adds an optional Wine engine to one launcher. Standard still requires Apple Silicon and macOS 26.5+. The older standalone r17 build has its own minimum. Installing Wine does not install Apple's Rosetta translator. No upstream app, installer or client was executed on Windows.

The source tags Preview3.3.0 (2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e) and v3.2.2 (5276d92627f26334f6580270eabadf22361d3717) differ in telemetry tooling. The distributed runtime assets differ materially. See [source comparison](STANDARD-UPSTREAM.md) and [design and test plan](STANDARD.md). The following supersedes their pre-implementation assumptions.

| Official asset inspected | Bytes | SHA-256 |
| --- | ---: | --- |
| Preview3.3.0 ZIP | 199199827 | b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a |
| v3.2.2 DMG | 160097681 | 53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c |

## Why startup failed

The reported DXVK 1.10.3 async run could not create a Vulkan surface and threw DxvkError before exit 3. That string matches the older graphics path. Preview ships KosmicKrisp without the older MoltenVK ICD. The launcher could select the old D3D9 resource and an unavailable ICD. The log does not prove which on-disk DLL won Wine resolution or establish a custom DLL failure. See [diagnostic steps](TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).

At 6ccd9d7, Sources/WoWSiliconSwift/Services/GraphicsRuntime.swift lines 10–83 bind FEX to the Preview DLL hash 2a8f5f76… and check the ICD, native libraries and selected client. Use Repair Graphics after closing Wine. Confirm MTLD3D explicitly for a separate test. No DXVK upgrade or automatic mod removal. The r17 DMG has different D3D9 hashes for MoltenVK (033cef34…) and KosmicKrisp (61fb0493…). Actual Vulkan surface creation, Metal behavior and all nine mods together remain unverified.

## Installation and controls

At 5105794, Services/StandardRuntime.swift (under Sources/WoWSiliconSwift, lines 125–430) pins the two assets and runtime-specific files. Services/RosettaInstaller.swift lines 207–417 implement the download and staging transaction. Options > General > Runtime exposes verification, installation, repair, selection and removal. Check Apple Rosetta first. Approve its separate installation in Terminal if needed. The GitHub asset must match its size and SHA before read-only mounting. Only runtime resources are selected. Pins change through code review. No automatic runtime updates.

Services/RuntimeSession.swift lines 106–172 and 211 onward prepare an isolated client, check the original executable hash and swap saved profiles. Close Wine before switching. Reopen after selection. Use a disposable game copy for FEX. First Rosetta selection requires a recognized WoW.exe and a link-free source tree. Restore an active DLL trial first. Custom mods are copied, not sourced from the network. The managed loader and graphics resources differ. Check the copied dlls.txt and each companion before gameplay. Do not expect saves, addons or settings to synchronize between copies.

Under ~/Library/Application Support/TortoiseSiliconMod/ inspect Runtimes, Bottles, Clients and versions.json backups. Legacy bottles remain separate. Allow about 408 MB for r17 Wine and 19 MB for patch resources based on extracted regular files, plus staging, rollback, caches, bottles and up to another complete client. Windows extraction skipped symlinks. Allow at least 1.5 GB temporary space plus client and bottle capacity. Final DMG size and APFS savings are unmeasured.

## Recovery

1. Close the game and Wine. Select FEX, quit and reopen. Keep the original game and old bottle intact. If switching fails, retain the exact error and check the original volume and runtime verification.
2. With FEX selected, repair r17 by verified reinstallation or use Roll Back when a previous verified copy exists. Uninstall removes managed downloaded Wine and its rollback copy. It retains clients and bottles. Other profiles pointing to it require reinstall. Restore a bottle only with the matching engine selected.
3. For manual recovery quit the launcher, archive the current versions.json, then copy the matching pre-switch versions.json.*.backup back as versions.json. Preserve any orphaned private client for review. Avoid merging prefixes. Restore graphics backups only with the corresponding runtime.
4. For source rollback revert feature commits newest first on a working branch. 7331749 is the pre-graphics baseline. Reverting the graphics fix reopens the original startup risk.

## Verification gates

At 6172bb4 scripts/ci/package-dmg.sh lines 428, 452 and 483 check constructed, signed and mounted apps. scripts/ci/standard_payload.py rejects duplicate engines and Rosetta-only resources and rehashes the ARM inventory. The Preview common lock includes Intel overlay entries absent from the archive. Use the pinned ARM inventory for r18. Two entries resolve through relative symlinks. Any change from signing must be investigated before distribution.

Windows checks used python scripts/check-migration-docs.py, python -B scripts/ci/check-linux-static.py, python -B -m unittest discover -s scripts/ci/tests, bash -n scripts/ci/package-dmg.sh and git diff --check. Exit 0, 22 Python tests, two legacy script warnings. Swift syntax inspection does not establish type correctness. AGY1 reviewed the installer and manifest. Final UI integration still needs independent Mac review.

Pending approval for native build, all Swift tests including 27 new runtime cases, ad hoc packaging and mounted verification. Installer mocks do not establish end-to-end activation. On a disposable M4 setup test unavailable Apple Rosetta, interrupted download, low space, invalid hash, symlink rejection, failed detach, reinstall, rollback, busy launch, profile round trips and independent DLL lists. Record loaded D3D9 path and hash, backend, login, shutdown, frame pacing and disk use for each engine. No stable release or performance claim until verified.
