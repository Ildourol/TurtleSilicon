import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RuntimeSection: View {
    @ObservedObject var model: MainDashboardViewModel
    @State private var confirmation: ConfirmationAction?
    @State private var appleRosetta: Bool?
    @State private var fexBytes: Int64?
    @State private var rosettaBytes: Int64?
    @State private var storageSummary: RuntimeStorageSummary?
    @State private var registry: RuntimeRegistry = .makeDefault()
    @State private var statusMessage = ""
    @State private var activeProgress: UniversalRuntimeManager.InstallProgress?
    @State private var runningTask: Task<Void, Never>?

    private enum ConfirmationAction: Identifiable {
        case download(StandardRuntime.RuntimeDescriptor)
        case uninstall(StandardRuntime.RuntimeDescriptor)
        case rollback(StandardRuntime.RuntimeDescriptor)
        case installAppleRosetta
        case switchProfile
        case resetBottle
        case restoreBottle

        var id: String {
            switch self {
            case .download(let d): return "download-\(d.id)"
            case .uninstall(let d): return "uninstall-\(d.id)"
            case .rollback(let d): return "rollback-\(d.id)"
            case .installAppleRosetta: return "apple-rosetta"
            case .switchProfile: return "switch"
            case .resetBottle: return "reset-bottle"
            case .restoreBottle: return "restore-bottle"
            }
        }

        var title: String {
            switch self {
            case .download(let d): return "Download and install \(d.releaseTag)"
            case .uninstall(let d): return "Remove \(d.releaseTag) runtime"
            case .rollback(let d): return "Roll back \(d.releaseTag)"
            case .installAppleRosetta: return "Open Apple Rosetta 2 installer"
            case .switchProfile: return "Switch runtime for this profile and quit"
            case .resetBottle: return "Archive current bottle and start fresh"
            case .restoreBottle: return "Restore previous bottle"
            }
        }
    }

    private var activeIsRosetta: Bool { RuntimeSession.bootRosetta }
    private var busy: Bool { runningTask != nil || !model.runtimeChangesAllowed }

    var body: some View {
        GroupBox("Runtime") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Active for this profile: \(activeIsRosetta ? "Rosetta 2 (v3.2.2)" : "FEX (Preview 3.3.0)")")
                        .bold()
                    Spacer()
                    Text(model.wineProcessCount > 0 ? "Wine running" : "Idle")
                        .font(.caption)
                        .foregroundStyle(model.wineProcessCount > 0 ? .orange : .secondary)
                }

                if RuntimeSession.universal {
                    Text("Both runtimes are independently downloadable external packages. Neither is bundled inside the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                runtimeCard(
                    descriptor: .fex,
                    provider: RuntimeProviders.fex,
                    installedBytes: fexBytes,
                    isActive: !activeIsRosetta,
                    sizeNote: "~199 MB ZIP download · macOS 26.5+ · DXVK 3.1.1 / KosmicKrisp or MTLD3D v0.13.0",
                    extraNote: "Preview release status. Native ARM64 Wine 11.13 r18."
                )

                Divider()

                runtimeCard(
                    descriptor: .rosetta,
                    provider: RuntimeProviders.rosetta,
                    installedBytes: rosettaBytes,
                    isActive: activeIsRosetta,
                    sizeNote: "~160 MB DMG download · macOS 26.2+ (KosmicKrisp 26.5+) · MoltenVK, KosmicKrisp or MTLD3D v0.7.0",
                    extraNote: appleRosetta.map {
                        $0 ? "Apple Rosetta 2: Available" : "Apple Rosetta 2: Not installed (required)"
                    } ?? "Check Apple Rosetta 2 before installing."
                )

                if appleRosetta == false {
                    Button("Install Apple Rosetta 2...") {
                        confirmation = .installAppleRosetta
                    }
                    .disabled(busy)
                }

                if let activeProgress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: activeProgress.fraction)
                            .accessibilityLabel("Runtime installation progress")
                        HStack {
                            Text(activeProgress.detail).font(.caption)
                            Spacer()
                            if let bps = activeProgress.bytesPerSecond, bps > 0 {
                                Text("\(ByteCountFormatter.string(fromByteCount: Int64(bps), countStyle: .file))/s")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let eta = activeProgress.estimatedRemainingSeconds, eta.isFinite, eta > 0 {
                                Text("\(Int(eta.rounded()))s left")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Button("Cancel") { runningTask?.cancel() }
                                .controlSize(.small)
                        }
                    }
                } else if runningTask != nil {
                    ProgressView().controlSize(.small)
                }

                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .textSelection(.enabled)
                }

                DisclosureGroup("Storage, import & diagnostics") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Active bottle: \(model.wineBottlePath)")
                            .textSelection(.enabled)
                        if let storageSummary {
                            Text("Managed storage: \(formatBytes(storageSummary.totalBytes)) (Downloads: \(formatBytes(storageSummary.downloadCacheBytes)), Staging: \(formatBytes(storageSummary.stagingBytes)), Backups: \(formatBytes(storageSummary.backupBytes)))")
                        }
                        HStack {
                            Button("Import Existing App...") { pickExistingAppForImport() }
                            Button("Clean Downloads") { cleanDownloads() }
                            Button("Clean Staging") { cleanStaging() }
                            Button("Open Runtimes Folder") {
                                NSWorkspace.shared.open(RuntimeSession.home.appendingPathComponent("Runtimes", isDirectory: true))
                            }
                        }
                        .disabled(busy)
                        Text("Uninstalling a runtime never deletes your game files or Wine bottles.")
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("New bottle...") { confirmation = .resetBottle }
                            Button("Restore bottle...") { confirmation = .restoreBottle }
                        }
                        .disabled(busy)
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await refresh() }
        .confirmationDialog(
            confirmation?.title ?? "Runtime",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible,
            presenting: confirmation
        ) { action in
            Button(action.title) { execute(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            switch action {
            case .download(let d):
                Text("Download pinned \(d.releaseTag) directly from WoWSilicon on GitHub and verify exact size and SHA-256 before activation.")
            case .uninstall(let d):
                Text("Remove the managed \(d.releaseTag) runtime files. Your game assets, Wine bottles, and settings remain intact.")
            case .rollback(let d):
                Text("Restore the previously verified \(d.releaseTag) snapshot. Wine bottles are kept separate.")
            case .installAppleRosetta:
                Text("Review Apple's softwareupdate prompt in Terminal, then re-check Apple Rosetta 2 availability.")
            case .switchProfile:
                Text("Close every Wine app. First Rosetta use copies the selected client so changes stay isolated. Reopen Tortoise WoW after switching.")
            case .resetBottle, .restoreBottle:
                Text("Only the active engine's Wine bottle changes. The previous bottle is preserved.")
            }
        }
    }

    @ViewBuilder
    private func runtimeCard(
        descriptor: StandardRuntime.RuntimeDescriptor,
        provider: any RuntimeProvider,
        installedBytes: Int64?,
        isActive: Bool,
        sizeNote: String,
        extraNote: String
    ) -> some View {
        let isInstalled = descriptor.engine == .fex
            ? (StandardRuntime.isInstalled(descriptor: .fex, storageBase: RuntimeSession.home) || RuntimeSession.legacyStandard)
            : StandardRuntime.isInstalled(descriptor: .rosetta, storageBase: RuntimeSession.home)
        let hasRollback = StandardRuntime.hasRollback(descriptor: descriptor, storageBase: RuntimeSession.home)
        let compat = provider.checkHostCompatibility(
            currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
            isARM64Host: RuntimeHostProbe.isARM64Host(),
            isAppleRosettaInstalled: appleRosetta ?? false
        )
        let stateLabel = registry.records[descriptor.id]?.state.displayName
            ?? (isActive && isInstalled ? "Active" : (isInstalled ? "Installed" : "Not installed"))
        let isLastKnown = registry.lastKnownWorkingRuntimeID == descriptor.id

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(descriptor.displayName).fontWeight(.semibold)
                if isActive {
                    badge("Active", color: .accentColor)
                } else if compat.isRecommended {
                    badge("Recommended", color: .green)
                }
                if isLastKnown {
                    badge("Last working", color: .blue)
                }
                Spacer()
                Text(stateLabel).font(.caption).foregroundStyle(.secondary)
            }
            Text(sizeNote).font(.caption)
            Text(extraNote).font(.caption).foregroundStyle(.secondary)
            Text("Host check: \(compat.summary)")
                .font(.caption)
                .foregroundStyle(compat.isSupported ? .green : .orange)
            if let installedBytes {
                Text("Installed size: \(formatBytes(installedBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                if isInstalled {
                    Button("Verify") { verify(descriptor) }
                    if !isActive {
                        Button("Select") { confirmation = .switchProfile }
                    }
                    if !isActive || stateLabel == RuntimeLifecycleState.repairRequired.displayName {
                        Button("Repair...") { confirmation = .download(descriptor) }
                    }
                    if !isActive {
                        if hasRollback { Button("Roll Back...") { confirmation = .rollback(descriptor) } }
                        Button("Uninstall...") { confirmation = .uninstall(descriptor) }
                    }
                } else {
                    Button("Download and Install...") { confirmation = .download(descriptor) }
                        .disabled(!compat.isSupported)
                }
                Button("Local Archive...") { pickLocalArchive(for: descriptor) }
                if descriptor.engine == .rosetta {
                    Button("Check Apple Rosetta") { Task { await refresh() } }
                }
            }
            .disabled(busy)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func refresh() async {
        appleRosetta = await RosettaInstaller.appleAvailable()
        let home = RuntimeSession.home
        let snapshot = await Task.detached { () -> (Int64?, Int64?, RuntimeStorageSummary, RuntimeRegistry) in
            var loaded = RuntimeRegistry.load(storageBase: home).registry
            loaded.discoverOffline(storageBase: home)
            return (
                RuntimeSession.installedSize(for: .fex),
                RuntimeSession.installedSize(for: .rosetta),
                RuntimeRegistry.storageSummary(storageBase: home, launcherAppURL: Bundle.main.bundleURL),
                loaded
            )
        }.value
        fexBytes = snapshot.0
        rosettaBytes = snapshot.1
        storageSummary = snapshot.2
        registry = snapshot.3
    }

    private func verify(_ descriptor: StandardRuntime.RuntimeDescriptor) {
        statusMessage = "Verifying \(descriptor.releaseTag)…"
        runningTask = Task {
            defer { runningTask = nil }
            do {
                try await Task.detached {
                    try RuntimeSession.verify(descriptor.engine == .rosetta)
                }.value
                statusMessage = "\(descriptor.releaseTag) files verified. Gameplay still requires M4 testing."
            } catch {
                statusMessage = error.localizedDescription
            }
            await refresh()
        }
    }

    private func execute(_ action: ConfirmationAction) {
        guard !busy else { return }
        statusMessage = ""
        activeProgress = nil
        model.managingRuntime = true
        runningTask = Task {
            defer { runningTask = nil; activeProgress = nil; model.managingRuntime = false }
            do {
                try await Task.detached { try RuntimeSession.ensureIdle() }.value
                guard model.runtimeChangesAllowed else {
                    throw RuntimeSession.fail("Close all active sessions first.")
                }
                switch action {
                case .installAppleRosetta:
                    try await RosettaInstaller.installApple()
                    statusMessage = "Finish in Terminal, then click Check Apple Rosetta."
                case .download(let descriptor):
                    let sink: @MainActor @Sendable (UniversalRuntimeManager.InstallProgress) -> Void = { p in
                        activeProgress = p
                    }
                    _ = try await UniversalRuntimeManager.install(
                        descriptor: descriptor,
                        forceRedownload: StandardRuntime.isInstalled(descriptor: descriptor, storageBase: RuntimeSession.home)
                    ) { progress in
                        Task { @MainActor in sink(progress) }
                    }
                    statusMessage = "\(descriptor.releaseTag) installed and verified."
                case .uninstall(let descriptor):
                    try await UniversalRuntimeManager.uninstall(descriptor: descriptor)
                    statusMessage = "\(descriptor.releaseTag) removed. Game files and bottles were kept."
                case .rollback(let descriptor):
                    try await UniversalRuntimeManager.rollback(descriptor: descriptor)
                    statusMessage = "\(descriptor.releaseTag) rolled back to previous verified snapshot."
                case .switchProfile:
                    try await model.switchRuntime()
                case .resetBottle, .restoreBottle:
                    let restore = if case .restoreBottle = action { true } else { false }
                    try await Task.detached {
                        try RuntimeSession.ensureIdle()
                        try RuntimeSession.changeBottle(restore: restore)
                    }.value
                    statusMessage = restore ? "Previous bottle restored." : "Current bottle archived; clean bottle ready."
                }
            } catch is CancellationError {
                statusMessage = "Operation cancelled. Resumable partial downloads are preserved if safe."
            } catch {
                let category = UniversalRuntimeManager.classifyFailure(error)
                statusMessage = "\(error.localizedDescription) (Recovery: \(category.recommendedActions.first ?? "Open diagnostic log"))"
            }
            await refresh()
        }
    }

    private func pickLocalArchive(for descriptor: StandardRuntime.RuntimeDescriptor) {
        let panel = NSOpenPanel()
        panel.title = "Select Official \(descriptor.releaseTag) Archive"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let extType = UTType(filenameExtension: descriptor.archiveFormat.rawValue) {
            panel.allowedContentTypes = [extType]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        statusMessage = "Verifying \(url.lastPathComponent)…"
        model.managingRuntime = true
        runningTask = Task {
            defer { runningTask = nil; activeProgress = nil; model.managingRuntime = false }
            do {
                let sink: @MainActor @Sendable (UniversalRuntimeManager.InstallProgress) -> Void = { p in
                    activeProgress = p
                }
                _ = try await UniversalRuntimeManager.installFromLocalArchive(at: url, descriptor: descriptor) { progress in
                    Task { @MainActor in sink(progress) }
                }
                statusMessage = "Local archive verified and installed for \(descriptor.releaseTag)."
            } catch {
                statusMessage = error.localizedDescription
            }
            await refresh()
        }
    }

    private func pickExistingAppForImport() {
        let panel = NSOpenPanel()
        panel.title = "Select Existing Tortoise WoW or TurtleSilicon Application"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        guard let candidate = RuntimeImportService.inspectUserSelectedAppBundle(at: appURL) else {
            statusMessage = "No compatible Wine runtime found inside \(appURL.lastPathComponent)."
            return
        }
        model.managingRuntime = true
        runningTask = Task {
            defer { runningTask = nil; model.managingRuntime = false }
            do {
                _ = try await UniversalRuntimeManager.importExisting(candidate)
                statusMessage = "Imported \(candidate.displayLabel). Source app was kept untouched."
            } catch {
                statusMessage = error.localizedDescription
            }
            await refresh()
        }
    }

    private func cleanDownloads() {
        let freed = RuntimeRegistry.cleanCompletedDownloads(storageBase: RuntimeSession.home)
        statusMessage = "Cleared \(formatBytes(freed)) of completed downloads."
        Task { await refresh() }
    }

    private func cleanStaging() {
        let freed = RuntimeRegistry.cleanAbandonedStaging(storageBase: RuntimeSession.home)
        statusMessage = "Cleared \(formatBytes(freed)) of abandoned staging files."
        Task { await refresh() }
    }
}
