# Source map

Each row links exact Swift inputs. The integration decision describes the desired delta. Existing symbols provide a starting point, not proof of behavior.

**Fork vs upstream URL note:** Every link labelled **Upstream (WoWSilicon @ 2d383ff)** points to `https://github.com/WoWSilicon/WoWSilicon` at commit `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e`. That is the imported upstream tree the fork starts from; the actual fork repository is `https://github.com/Ildourol/TurtleSilicon` and currently shares the same SHA `2d383ff` with **zero drift**. Do not read upstream-only paths as fork-specific work. **Donor (tortoise-mac @ 74877eb)** links point to the MIT-licensed donor `Ildourol/tortoise-mac` at `74877eb9c0f27203c0455afdf661cfcf99658c8d` (v0.4.5-test.1).

Symbol names below were re-checked against the pinned files; note in particular `BundledX87Runtime` lives in `BundledRosettaRuntime.swift` (not `BundledWineRuntime.swift`), donor `NetworkDownloader.swift` defines `HTTPDownloader` (no `NetworkDownloader` type), donor `DiagnosticsReport.swift` defines `DiagnosticsSnapshot`, and donor `AddonCheckout.swift` defines `GitCheckout`.

## TS-01 | Baseline

- Donor (tortoise-mac @ 74877eb) — [LauncherIdentity](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/LauncherIdentity.swift)
- Upstream (WoWSilicon @ 2d383ff) — [VersionStore](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Stores/VersionStore.swift)
- Symbols — `LauncherIdentity`, `LauncherPaths` (donor) · `VersionStore` (upstream)
- Decision — keep. Resolve source and runtime versions before rebuilding.
- Check — Compare package target, plist and preview notes. Undo — Keep original tag checkout.

## TS-02 | Identity and update isolation

- Donor (tortoise-mac @ 74877eb) — [SelfUpdatePolicy](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/SelfUpdatePolicy.swift) · [OctoIsolation](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/OctoIsolation.swift)
- Upstream (WoWSilicon @ 2d383ff) — [UpdaterService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/UpdaterService.swift) · [TelemetryService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/TelemetryService.swift)
- Symbols — `SelfUpdatePolicy`, `LauncherReleaseInfo`, `GHAsset` (donor) · `OctoIsolation`, `HTTPSRedirectGuard` (donor) · `UpdaterService`, `TelemetryService`, `TelemetryEventContext`, `TelemetryPayload` (upstream)
- Decision — extend. Disable external appcast and telemetry in the development identity.
- Check — Offline startup contacts no old host. Undo — Remove experimental identity in disposable account.

## TS-03 | Side-by-side bottles

- Donor (tortoise-mac @ 74877eb) — [SafeFS](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/SafeFS.swift) · [RuntimeConfig](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/RuntimeConfig.swift)
- Upstream (WoWSilicon @ 2d383ff) — [WineBottleService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/WineBottleService.swift) · [MigrationService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/MigrationService.swift)
- Symbols — `SafeFS`, `SafeFileInfo` (donor) · `RuntimeConfig`, `HostPlatform`, `WineRuntime`, `PinnedDownload`, `KitFile` (donor) · `WineBottleService`, `MigrationService` (upstream)
- Decision — extend. Allocate a fresh home and prefix without moving old data.
- Check — Snapshot both existing prefixes before and after a failed migration. Undo — Discard new fixture root.

## TS-04 | Runtime provenance

- Donor (tortoise-mac @ 74877eb) — [RuntimeInstaller](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/RuntimeInstaller.swift) · [NetworkDownloader](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/NetworkDownloader.swift)
- Upstream (WoWSilicon @ 2d383ff) — [BundledWineRuntime](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift) · [DependencyService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/DependencyService.swift)
- Symbols — `RuntimeInstaller`, `RuntimeProgress` (donor) · `HTTPDownloader`, `TortoiseNetworkError` in `NetworkDownloader.swift` (donor) · `BundledWineRuntime`, `BundledX87Runtime` in `BundledRosettaRuntime.swift`, `DependencyService`, `DependencyInstallStatus` (upstream)
- Decision — extend. Validate arch, license, checksum and interrupted download.
- Check — Bad archive leaves working runtime intact. Undo — Restore last verified runtime pointer.

## TS-05 | Process lifecycle

- Donor (tortoise-mac @ 74877eb) — [GameLauncher](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/GameLauncher.swift) · [ToolRunner](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ToolRunner.swift) · [ModSession](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ModSession.swift)
- Upstream (WoWSilicon @ 2d383ff) — [GameLaunchCoordinator](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift) · [LaunchService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/LaunchService.swift) · [WineProcessMonitor](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift) · [ProcessRunner](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ProcessRunner.swift)
- Symbols — `GameLauncher`, `LaunchPlan`, `LaunchOptions`, `PreparedClient` (donor) · `ToolRunner`, `ToolResult` (donor) · `ModSession`, `ModHistory`, `Outcome` (donor) · `GameLaunchCoordinator`, `GameLaunchPreflight`, `GameLaunchOutcome` (upstream) · `LaunchService`, `WineProcessMonitor`, `ProcessRunner`, `ProcessRunResult` (upstream)
- Decision — extend. Scope child ownership and show preflight failures.
- Check — Cancel during start and quit twice with an unrelated child alive. Undo — Revert coordinator slice.

## TS-06 | Private diagnostics

- Donor (tortoise-mac @ 74877eb) — [DiagnosticsReport](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DiagnosticsReport.swift) · [LogRedactor](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/LogRedactor.swift) · [MacCrashReport](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/MacCrashReport.swift)
- Upstream (WoWSilicon @ 2d383ff) — [TroubleshootingService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/TroubleshootingService.swift)
- Symbols — `DiagnosticsSnapshot` in `DiagnosticsReport.swift`, `LogRedactor`, `MacCrashReport` (donor) · `TroubleshootingService`, `TroubleshootingContext`, `PermissionAccessCheck` (upstream)
- Decision — port. Redact user names, hosts, arguments and tokens from export.
- Check — Synthetic blocked and early exits retain error category only. Undo — Disable export.

## TS-07 | Sustained baseline

- Donor (tortoise-mac @ 74877eb) — [DisplayMatch](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DisplayMatch.swift)
- Upstream (WoWSilicon @ 2d383ff) — [ConfigService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ConfigService.swift) · [RetinaModeService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/RetinaModeService.swift)
- Symbols — `PowerSource`, `DisplayInfo`, `DisplayOptions` (donor) · `ConfigService`, `RetinaModeService` (upstream)
- Decision — keep. Hold scale and current graphics constant across variants.
- Check — Three matched runs and a thermal soak. Undo — Restore recorded display settings.

## TS-08 | Client recognition

- Donor (tortoise-mac @ 74877eb) — [ClientImporter](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ClientImporter.swift) · [ClientInspector](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ClientInspector.swift) · [ExeSignatureGate](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ExeSignatureGate.swift) · [IntegrityManifest](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/IntegrityManifest.swift) · [PEInspector](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/PEInspector.swift)
- Upstream (WoWSilicon @ 2d383ff) — [BinaryVersionReader](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/BinaryVersionReader.swift) · [PatchService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/PatchService.swift)
- Symbols — `ClientImporter`, `ImportResult` (donor) · `ClientInspector`, `ClientInspectionReport` (donor) · `ExeSignatureGate`, `KnownClientProfile`, `Decision` (donor) · `IntegrityManifest`, `PEInspector`, `PEInfo` (donor) · `BinaryVersionReader`, `PatchService`, `CandidateBundles` (upstream)
- Decision — port. Add read-only profile with exact size and hash, no automatic patching.
- Check — Wrong size or hash gives unknown and leaves client unchanged. Undo — Remove custom profile mapping.

## TS-09 | Loader diagnostics

- Donor (tortoise-mac @ 74877eb) — [DLLCompatibility](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DLLCompatibility.swift) · [DllsTxt](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DllsTxt.swift) · [Community](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/Community.swift)
- Upstream (WoWSilicon @ 2d383ff) — [ModService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ModService.swift) · [PatchingStatusChecker](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/PatchingStatusChecker.swift)
- Symbols — `DLLCompatibility`, `DllsTxt`, `CommunityError`, `CommunityMod`, `StarterAddon`, `ClientTweak` (donor) · `ModService`, `ModInfo`, `PatchingStatusChecker`, `PatchStatusDescriptor` (upstream)
- Decision — extend. Separate listed, loaded and verified states.
- Check — Reject BOM and unsafe paths with visible explanation. Undo — Direct launch for one session.

## TS-10 | Realm audit

- Donor (tortoise-mac @ 74877eb) — [ConfigWtf](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ConfigWtf.swift) · [ServerProfile](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ServerProfile.swift) · [RealmlistManager](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/RealmlistManager.swift)
- Upstream (WoWSilicon @ 2d383ff) — [RealmlistService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/RealmlistService.swift) · [ConfigService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ConfigService.swift)
- Symbols — `ConfigWtf`, `ServerProfile`, `ServerProfileStore`, `RealmSnapshot`, `RealmlistManager`, `AuditReport`, `ApplyResult` (donor) · `RealmlistService`, `RealmlistServer`, `RealmlistResult`, `ConfigService` (upstream)
- Decision — extend. Compare both sources and show dry-run diff before writes.
- Check — Conflicting realm and patchlist preserved on cancel. Undo — Restore explicit backups.

## TS-11 | Safe addon checkout

- Donor (tortoise-mac @ 74877eb) — [AddonCheckout](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/AddonCheckout.swift) · [AddonInfo](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/AddonInfo.swift) · [Addons](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/Addons.swift) · [FavoriteAddons](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/FavoriteAddons.swift) · [ZipInstaller](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ZipInstaller.swift)
- Upstream (WoWSilicon @ 2d383ff) — [AddonService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/AddonService.swift) · [AddonManagerViewModel](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/ViewModels/AddonManagerViewModel.swift)
- Symbols — `GitCheckout`, `GitIndex`, `LocalChanges` in `AddonCheckout.swift` (donor) · `AddonRepository`, `AddonMetadata`, `AddonReadme` (donor) · `InstalledAddon`, `AddonUpdate`, `CatalogAddon`, `AddonCatalogProvider` (donor) · `FavoriteAddon`, `ZipInstaller`, `PreflightReport`, `HTTPDownloader` (donor) · `AddonService`, `AddonInfo`, `AddonManagerViewModel` (upstream)
- Decision — extend. Protect edits and validate archives before swapping.
- Check — Traversal or failed update preserves favorites and files. Undo — Restore staged backup.

## TS-12 | Accessible launch UI

- Donor (tortoise-mac @ 74877eb) — [ClientInspector](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ClientInspector.swift)
- Upstream (WoWSilicon @ 2d383ff) — [MainDashboardViewModel](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift) · [GameLaunchCoordinator](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift)
- Symbols — `ClientInspector`, `ClientInspectionReport` (donor) · `MainDashboardViewModel`, `GameLaunchCoordinator`, `GameLaunchPreflight` (upstream)
- Decision — extend. Adaptive actions, clear path and status on Play.
- Check — Narrow window, large text, keyboard and VoiceOver. Undo — Revert view only.

## TS-13 | Native controls

- Donor (tortoise-mac @ 74877eb) — [DisplayMatch](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DisplayMatch.swift) · [GameLauncher](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/GameLauncher.swift)
- Upstream (WoWSilicon @ 2d383ff) — [ConfigService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ConfigService.swift) · [DXVKConfigService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/DXVKConfigService.swift) · [RetinaModeService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/RetinaModeService.swift)
- Symbols — `DisplayMatch`, `DisplayOptions`, `PowerSource` (donor) · `GameLauncher`, `LaunchOptions`, `LaunchPlan`, `Renderer`, `D9VKPolicy` (donor) · `ConfigService`, `DXVKConfigService`, `RetinaModeService` (upstream)
- Decision — extend. One writer per backend and preserved user settings.
- Check — Repeated saves, backend switch, clean restoration. Undo — Reset profile override.

## TS-14 | Power and input

- Donor (tortoise-mac @ 74877eb) — [DisplayMatch](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DisplayMatch.swift)
- Upstream (WoWSilicon @ 2d383ff) — [UserPrefsStore](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Stores/UserPrefsStore.swift) · [OptionAsAltService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/OptionAsAltService.swift)
- Symbols — `PowerSource`, `DisplayOptions` (donor) · `UserPrefsStore`, `OptionAsAltService`, `RetinaModeService` (upstream)
- Decision — extend. Opt-in recommendations for power and interaction.
- Check — Compare energy and frame time on battery against TS-07. Undo — Restore previous preferences.

## TS-15 | Atmosphere and MSAA

- Donor (tortoise-mac @ 74877eb) — [DLLCompatibility](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/DLLCompatibility.swift)
- Upstream (WoWSilicon @ 2d383ff) — [ConfigService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ConfigService.swift) · [ModService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ModService.swift)
- Symbols — `DLLCompatibility`, `Row` (donor) · `ConfigService`, `ModService` (upstream) · external optional `ComfyAtmosphere v0.21.0-test.8` and external INTZ `mtld3d` `7992d01317b3c5c1edb1e61132b049fe0d20234f` (v0.13.0)
- Decision — defer. Separate experimental renderer qualification from platform changes.
- Check — M4 validation and genuine depth and water logs. Undo — Stock renderer and MSAA 1x.

## TS-16 | MPQ and patch review

- Donor (tortoise-mac @ 74877eb) — [MPQ](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/MPQ.swift) · [PatchManager](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/PatchManager.swift)
- Upstream (WoWSilicon @ 2d383ff) — [PatchService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/PatchService.swift) · [VanillaTweaksService](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/VanillaTweaksService.swift)
- Symbols — `MPQArchive`, `MPQError`, `GameFonts`, `PatchManager`, `PatchRecord`, `ManagedPatch`, `PatchBackup` (donor) · `PatchService`, `CandidateBundles`, `VanillaTweaksService` (upstream)
- Decision — defer. Inspect formats only, exclude automatic binary edits.
- Check — Unknown build never triggers a patch. Undo — Keep custom patch controls disabled.

## TS-17 | Developer CLI

- Donor (tortoise-mac @ 74877eb) — [ToolRunner](https://github.com/Ildourol/tortoise-mac/blob/74877eb9c0f27203c0455afdf661cfcf99658c8d/Sources/TortoiseCore/ToolRunner.swift)
- Upstream (WoWSilicon @ 2d383ff) — [ProcessRunner](https://github.com/WoWSilicon/WoWSilicon/blob/2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e/Sources/WoWSiliconSwift/Services/ProcessRunner.swift)
- Symbols — `ToolRunner`, `ToolResult` (donor) · `ProcessRunner`, `ProcessRunResult` (upstream)
- Decision — defer. Keep donor CLI in archive until a user workflow requires it.
- Check — App launches without a CLI dependency. Undo — Remove proposed CLI integration.
