# Client Isolation

**Evidence status:** Isolation rules are **observed in source** and documented policy; **offline-checked on Windows** statically only. End-to-end switching, overlay creation, DLL behavior, and rendering are **pending macOS CI compilation/tests** and **pending M4 hardware/in-game verification**.

## 1. Protected live client files

Never make inspection or launch preparation a side effect on a live game folder. Never overwrite:

- `WoW.exe` and companion binaries (except explicitly patched copies in an isolated overlay)
- MPQ archives
- `WTF/` (user settings and saved variables)
- `dlls.txt`
- `AddOns/`

Use a **disposable client copy** for FEX testing and a **private per-profile overlay** for Rosetta. Never point a launcher profile at the live game folder for destructive testing. Windows offline inspection never touches live client files.

## 2. Engine/client ownership model

| Aspect | FEX (Preview 3.3.0 r18) | Rosetta (v3.2.2 r17) |
|---|---|---|
| Bottle | `~/Library/Application Support/TortoiseSiliconMod/Bottles/fex-preview-3.3.0-r18` | `.../Bottles/rosetta-v3.2.2-r17` |
| Client folder | Disposable copy chosen by user; launcher applies managed patches there | Private overlay at `.../Clients/rosetta-v3.2.2-r17/<sha256(profileID)>/` |
| Source requirement | Disposable copy with regular files | Recognized original `WoW.exe`: Turtle WoW `1.12.1` builds **7272** or **7979**; exact size `4,907,008` B and SHA-256 verified by `TurtleClientFingerprint`; source tree must be link-free |
| Managed loader | `Patching/DllLoader/libDllLdr.dll` (11,776 B, `f7ac6193…`) | `Patching/winerosetta/libDllLdr.dll` (17,408 B, `ff9955bd…`) + `winerosetta.dll` (11,264 B, `6178fac1…`) |
| x87 helpers | Disabled only; FEX handles x87 | `disabled`, `rosettax87`, or `x87sidecar` (Apple Rosetta 2 required) |
| Shared writable state | **None** — separate bottles, clients, caches | **None** — separate bottles, clients, caches |

Source: `RuntimeProvider.swift`, `RuntimeSession.swift`, `StandardRuntime.swift`, `TurtleClientFingerprint.swift`, and both runtime manifests.

## 3. Rosetta private client transaction (observed)

`RuntimeSession.prepareRosettaClient(from:)`:

1. Requires a profile with `isWorldOfWarcraft`, `wowVersion == "1.12.1"`, a resolvable source directory, an executable named `wow.exe`, and `TurtleClientFingerprint.identify(...) != .unknown`.
2. Rejects an occupied target and a source nested inside the target.
3. Runs `rejectLinkedFiles(_:)` over the source, rejecting any symlink or special file (Accept only regular files and directories; refuses links before copying).
4. Copies into a sibling UUID staging directory, re-validates no links/special files, then cleans up staging on failure.
5. Moves patch-managed artifacts from the staging copy into `.original-<UUID>/` (`WoW_tweaked.exe`, `mtld3d.conf`, `dxvk.conf`, `WoW.dxvk-cache`) and copies `dlls.txt` there as a backup.
6. Applies the managed game patch (and optional VanillaTweaks if enabled), runs graphics validation, verifies `PatchingStatusChecker.evaluateGamePatch(...).applied`, and confirms the original `WoW.exe` SHA-256 is unchanged in the clone.
7. Writes `.original-<UUID>/source.txt` containing the runtime ID and original executable hash, then atomically moves staging into the overlay path.
8. Failure leaves the original profile/client untouched; the original hash check fails closed.

The global profile then records `rosettaProfiles`/`alternateProfiles` so switching engines swaps saved profile state back and forth without mutating the original FEX profile unexpectedly. Close Wine and the game before switching; reopen after selection. Selections do not sync saves, addons, or settings between copies.

## 4. Graphics DLL isolation

| Runtime / driver | Required `d3d9.dll` | Bytes | SHA-256 |
|---|---|---:|---|
| FEX `.d9vk` (KosmicKrisp only) | `Patching/dxvk-kosmickrisp/d3d9.dll` | 20,064,716 | `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab` |
| Rosetta `.d9vk` + MoltenVK | `Patching/d9vk/d3d9.dll` | 3,399,680 | `033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e` |
| Rosetta `.d9vk` + KosmicKrisp | `Patching/dxvk-kosmickrisp/d3d9.dll` | 7,843,840 | `61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa` |

Rules:

- Never select or stage Rosetta D3D9 hashes under FEX, nor the FEX Preview hash under Rosetta. `RuntimeLaunchContext.validate()` rejects cross-runtime DLLs; `GraphicsRuntime` pins and validates the Preview hash and requested ICD/native libraries.
- `Repair Graphics` (at `6ccd9d7`) targets **only the graphics DLL**. A differing original is preserved beside it as `d3d9.dll.backup-UUID`; a backup may be restored only with the matching runtime. No automatic DXVK upgrade and no automatic mod removal.
- **DXVK 1.10.3 `VK_KHR_surface` failure:** reported on macOS 26.6 with FEX r18 after an older graphics path/DLL and unavailable ICD. At `6ccd9d7`, FEX is bound to Preview D3VK 3.1.1 hash `2a8f5f76…` and checks the KosmicKrisp ICD, native libraries, and selected client DLL. The log does not prove which on-disk DLL Wine loaded or establish a custom DLL failure. Actual Vulkan surface creation, Metal behavior, and all nine mods together remain **pending M4 hardware/in-game verification**. Use Repair Graphics after closing Wine; if Vulkan still fails, test MTLD3D separately with `d3d9=b` and explicit confirmation. No automatic retry. See [Troubleshooting](../build/TROUBLESHOOTING.md#fex-startup-failure-with-vk_khr_surface).
- The Windows-extracted `lib/wine/aarch64-unix/libvulkan.1.dylib` is 0 bytes vs the real `lib/external/libvulkan.1.dylib` (1,555,360 B, `2f2bacd1…`); verify the resolved loader symlink on the packaged Mac before launch.

## 5. Custom DLL compatibility and loader boundaries

- `dlls.txt` is the single loader list. Existing `ModService` behavior preserves comments, blank lines, order, encoding/BOM, and CRLF; root and `mods/` entries are distinguished. A listing is never proof that a DLL actually loaded.
- Managed loader pair differs by engine (`Patching/DllLoader` vs `Patching/winerosetta`). Do not mix loaders between runtimes.
- Custom mods are copied locally, never fetched from the network. The launcher never edits `TortoiseCamera`'s INI or provides a camera settings editor.
- **FEX activation guards:**
  - Reject active Rosetta-only runtime helpers (`WineRosetta`), `rosettax87`, and `x87sidecar` entries.
  - Reject `VanillaHelpers.dll` by default as a reported FEX launch blocker. Unknown builds and unprepared FEX launches remain blocked.
  - Reject an unprepared FEX loader state; the explicit nine-DLL trial must be reviewed and prepared first.
- **Nine-DLL trial:** closed, isolated, already patched `1.12.1` client; use Mod Manager → DLL load order; review the relative order in [dlls-nine.example.txt](../migration/dlls-nine.example.txt); snapshot under `Application Support/TortoiseSiliconMod/Backups/Companions` stores loader text only (not binaries). Manager mutations and patch changes are locked while active. Restore only on explicit request; never silently drop a mod or crash-restore the list. Validate `libSiliconPatch` conflicts, the actual loader, FEX startup, and UnitXP/Camera offset overlap on disposable copies. Failure of any one of the nine DLLs fails the trial.
- **VanillaHelpers default:** disabled by default. Only an explicit, pinned companion trial may approve it; otherwise block FEX launch with a clear diagnostic.

## 6. Switching and cleanup rules

1. Quit the game and Wine before switching runtimes; `RuntimeSession.ensureIdle()` checks both bottles and refuses with an error if any process is present. It never stops user processes.
2. FEX → Rosetta first selection creates the private client overlay after verifying the source fingerprint and no links. Reopening after selection is required.
3. Rosetta → FEX switches saved profiles back; the original FEX client remains intact. Bottles stay separate; never merge prefixes.
4. Restoring a bottle requires the matching engine selected.
5. Uninstall removes managed downloaded Wine and rollback runtime only; clients and bottles are retained for inspection/review. Orphaned private clients are preserved.
6. Graphics backups are restored only with the matching runtime.

## 7. Verification checklist (pending)

- [ ] Rosetta overlay refuses symlink/special-file source and leaves original untouched
- [ ] Original `WoW.exe` SHA-256 unchanged after patch/overlay creation
- [ ] FEX refuses Rosetta loader helpers, `VanillaHelpers`, and unprepared loader state
- [ ] Switch FEX↔Rosetta round-trip preserves profiles and separate bottles/clients
- [ ] Repair Graphics creates `d3d9.dll.backup-UUID`, installs pinned Preview hash, and restores only with matching runtime
- [ ] Both renderers tested separately on disposable 7272 copies without changing the nine-DLL list
- [ ] Actual loaded D3D9 path/hash, Vulkan ICD, module trace, world entry, and shutdown recorded per engine on M4 hardware

Related: [Universal Runtime Architecture](UNIVERSAL_RUNTIME_ARCHITECTURE.md) · [Runtime Storage](RUNTIME_STORAGE.md) · [Runtime Provider Contract](RUNTIME_PROVIDER_CONTRACT.md) · [Runtime Lifecycle](../runtime/RUNTIME_LIFECYCLE.md) · [Hardware Validation](../testing/HARDWARE_VALIDATION.md)
