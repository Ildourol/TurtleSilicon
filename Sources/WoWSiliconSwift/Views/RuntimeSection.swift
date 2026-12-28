import SwiftUI

struct RuntimeSection: View {
    @ObservedObject var model: MainDashboardViewModel
    @State private var action: Action?
    @State private var apple: Bool?
    @State private var disk: Int64?
    @State private var status = ""
    @State private var progress: Double = 0
    @State private var running: Task<Void, Never>?
    @State private var downloading = false

    enum Action: String, Identifiable {
        case download = "Download and install Wine 11.13 r17"
        case apple = "Open Apple Rosetta installation"
        case remove = "Remove downloaded Wine and rollback copy"
        case rollback = "Restore previous Wine installation"
        case select = "Switch this profile and quit"
        case reset = "Archive this bottle and start fresh"
        case restore = "Restore the previous bottle"
        var id: String { rawValue }
    }

    private var rosetta: Bool { RuntimeSession.bootRosetta }
    private var busy: Bool { running != nil || !model.runtimeChangesAllowed }

    var body: some View {
        GroupBox("Runtime") {
            VStack(alignment: .leading, spacing: 9) {
                Text("Selected for this profile: " + (rosetta ? "Rosetta 2" : "FEX")).bold()
                Text(model.wineProcessCount > 0 ? "Wine applications running" : "No active game detected")
                    .font(.caption)
                Text("FEX - Next Generation (bundled, recommended)")
                Text("Preview 3.3.0 / Wine 11.13 r18 / macOS 26.5+ / KosmicKrisp or MTLD3D")
                    .font(.caption)
                HStack {
                    Button("Verify FEX") { verify(false) }
                    if rosetta { Button("Select FEX") { action = .select } }
                }.disabled(busy)
                Divider()
                Text("Rosetta 2 - Compatibility")
                Text("WoWSilicon v3.2.2 / Wine 11.13 r17 / MoltenVK, KosmicKrisp or MTLD3D")
                    .font(.caption)
                Text(StandardRuntime.installed
                     ? "Installed" + (disk.map { " - " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
                     : "160 MB download. Allow 1.5 GB temporary space plus a private game copy and bottle.")
                    .font(.caption)
                if apple == false {
                    Button("Install Apple Rosetta 2...") { action = .apple }.disabled(busy)
                }
                HStack {
                    Button("Check Apple Rosetta") { Task { await refresh() } }
                    if StandardRuntime.installed {
                        Button("Verify Wine") { verify(true) }
                        if !rosetta { Button("Select Rosetta") { action = .select } }
                    }
                }.disabled(busy)
                if !rosetta {
                    HStack {
                        Button(StandardRuntime.installed ? "Repair..." : "Download and Install...") { action = .download }
                        if StandardRuntime.hasRollback { Button("Roll Back...") { action = .rollback } }
                        if StandardRuntime.installed { Button("Uninstall...") { action = .remove } }
                    }.disabled(busy)
                }
                if downloading {
                    ProgressView(value: progress).accessibilityLabel("Rosetta Wine installation")
                    Button("Cancel download") { running?.cancel() }
                } else if running != nil { ProgressView().controlSize(.small) }
                if let apple { Text(apple ? "Apple Rosetta available" : "Apple Rosetta required").font(.caption) }
                if !status.isEmpty { Text(status).textSelection(.enabled).font(.caption) }
                DisclosureGroup("Diagnostics and recovery") {
                    VStack(alignment: .leading) {
                        Text(model.wineBottlePath).textSelection(.enabled)
                        Text("Legacy bottles are preserved. Each engine has a separate bottle. Gameplay has not been verified.")
                        HStack {
                            Button("New bottle...") { action = .reset }
                            Button("Restore bottle...") { action = .restore }
                        }.disabled(busy)
                    }.font(.caption)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog(action?.rawValue ?? "Runtime", isPresented: Binding(
            get: { action != nil }, set: { if !$0 { action = nil } }
        ), titleVisibility: .visible, presenting: action) { choice in
            Button(choice.rawValue) { run(choice) }
            Button("Cancel", role: .cancel) {}
        } message: { choice in
            switch choice {
            case .select:
                Text("Close every Wine app. First Rosetta use copies the selected client, including addons and settings. Changes stay separate. Reopen Tortoise WoW after the switch.")
            case .download:
                Text("Download the pinned 160 MB DMG from WoWSilicon on GitHub. Extract Wine and patch resources only. Apple Rosetta is a separate prerequisite.")
            case .apple: Text("Review Apple's softwareupdate prompt in Terminal, then check availability again.")
            case .remove: Text("Your game files, bottles and settings are kept. Other profiles using Rosetta will require a reinstall.")
            case .rollback: Text("Replace the downloaded runtime with its verified previous version.")
            case .reset, .restore: Text("Only the selected bottle changes. The previous directory is preserved.")
            }
        }
    }

    private func refresh() async {
        apple = await RosettaInstaller.appleAvailable()
        disk = await Task.detached { RuntimeSession.installedSize() }.value
    }

    private func verify(_ useRosetta: Bool) {
        status = "Verifying..."
        running = Task {
            defer { running = nil }
            do {
                try await Task.detached { try RuntimeSession.verify(useRosetta) }.value
                status = (useRosetta ? "Rosetta" : "FEX") + " files verified. Gameplay still requires testing."
            } catch { status = error.localizedDescription }
            disk = await Task.detached { RuntimeSession.installedSize() }.value
        }
    }

    private func run(_ choice: Action) {
        guard !busy else { return }
        status = ""
        progress = 0
        model.managingRuntime = true
        downloading = choice == .download
        running = Task {
            defer { running = nil; downloading = false; model.managingRuntime = false }
            do {
                try await Task.detached { try RuntimeSession.ensureIdle() }.value
                guard model.runtimeChangesAllowed else { throw RuntimeSession.fail("Close all active sessions first.") }
                switch choice {
                case .apple:
                    try await RosettaInstaller.installApple()
                    status = "Finish in Terminal and check Apple Rosetta again."
                case .download:
                    let update: @MainActor @Sendable (Double) -> Void = { progress = $0 }
                    try await RosettaInstaller.install { value in Task { @MainActor in update(value) } }
                    status = "Installed. Select Rosetta when ready."
                    await refresh()
                case .select:
                    try await model.switchRuntime()
                case .remove, .rollback, .reset, .restore:
                    try await Task.detached {
                        try RuntimeSession.ensureIdle()
                        try RuntimeSession.validateManaged(StandardRuntime.installedRoot)
                        switch choice {
                        case .remove: try StandardRuntime.uninstall()
                        case .rollback: try StandardRuntime.rollback()
                        default: try RuntimeSession.changeBottle(restore: choice == .restore)
                        }
                    }.value
                    status = "Completed."
                    disk = await Task.detached { RuntimeSession.installedSize() }.value
                }
            } catch is CancellationError {
                status = "Installation cancelled."
            } catch { status = error.localizedDescription }
        }
    }
}
