import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ModManagerView: View {
    @ObservedObject var viewModel: ModManagerViewModel
    let onClose: () -> Void
    enum ManagerTab: Int {
        case mods = 0
        case loader = 1
        case inspect = 2
    }

    @State private var confirmTrial = false
    @State private var selectedTab: ManagerTab = .mods
    @State private var modPendingDeletion: ModInfo?

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mod Manager").font(.title2).bold()
                    switch viewModel.status {
                    case .ready:
                        Text("Found \(viewModel.mods.count) mods, \(viewModel.mods.filter { $0.enabled }.count) enabled")
                            .italic()
                    case .loading(let message):
                        Text(message).italic()
                    case .error(let message):
                        Text(message).foregroundColor(.red)
                    case .idle:
                        EmptyView()
                    }
                }
                Spacer()
                Button("Install DLL...") { installDLL() }
                    .disabled(viewModel.isPerformingAction || viewModel.trialActive)
                Button(action: viewModel.openModsDirectory) {
                    Image(systemName: "folder")
                }
                    .buttonStyle(.bordered)
                    .disabled(!viewModel.canOpenModsDirectory)
                    .help("Open mods folder in Finder")
                    .accessibilityLabel("Open mods folder in Finder")
                Button(action: viewModel.refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isPerformingAction)
                    .help("Refresh mods")
                    .accessibilityLabel("Refresh mods")
                Button("Close", action: onClose)
            }

            Picker("DLL manager", selection: $selectedTab) {
                Text("Installed mods").tag(ManagerTab.mods)
                Text("DLL load order").tag(ManagerTab.loader)
                Text("Inspect (RO)").tag(ManagerTab.inspect)
            }
            .pickerStyle(.segmented)
            Divider()

            if case .loading = viewModel.status {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if case .error(let message) = viewModel.status {
                Text(message).foregroundColor(.red).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if selectedTab == .inspect {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Read-Only MPQ & Patch Inspection").font(.headline)
                        Spacer()
                        Button("Scan now") {
                            viewModel.inspectMPQAndPatch()
                        }
                        .disabled(viewModel.isPerformingAction)
                    }
                    Text("Strictly read-only. Never modifies WoW.exe, MPQs, or dlls.txt.").font(.caption).foregroundStyle(.secondary)
                    if let report = viewModel.mpqPatchReport {
                        let lines = report.formattedLines()
                        List(lines.indices, id: \.self) { index in
                            Text(lines[index]).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    } else {
                        Text("Click 'Scan now' to inspect client fingerprint, patch state, dlls.txt, and Data/*.mpq headers.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .onAppear {
                    if viewModel.mpqPatchReport == nil {
                        viewModel.inspectMPQAndPatch()
                    }
                }
            } else if selectedTab == .loader {
                VStack(alignment: .leading, spacing: 8) {
                    if let turbo = viewModel.wowTurboReport {
                        GroupBox("wow_turbo status") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(turbo.formattedSummary())
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                HStack(spacing: 8) {
                                    Button("Disable overlapping DLLs") {
                                        viewModel.disableOverlappingDLLsForWowTurbo()
                                    }
                                    .disabled(viewModel.trialActive || viewModel.isPerformingAction)
                                    .help("Removes UnitXP_SP3.dll, libSiliconPatch.dll, transmogfix.dll, and weirdperformance.dll from dlls.txt while preserving VanillaHelpers.dll.")
                                    if turbo.hasPendingBackup {
                                        Button("Rollback wow_turbo") {
                                            viewModel.rollbackWowTurbo()
                                        }
                                        .disabled(viewModel.trialActive || viewModel.isPerformingAction)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Text(viewModel.usesFEX ? "FEX - dlls.txt" : "Rosetta - dlls.txt").font(.headline)
                    Text("Listed order only. A present file may still fail to load.").font(.caption)
                    Button(viewModel.trialActive ? "Restore pre-trial DLL list" : "Prepare required DLL trial") {
                        confirmTrial = true
                    }
                    .disabled(viewModel.isPerformingAction)
                    .confirmationDialog("Close the game first", isPresented: $confirmTrial, titleVisibility: .visible) {
                        if viewModel.supportsNineDLLs && !viewModel.trialActive {
                            Button("Back up and prepare all nine in trial order") {
                                viewModel.changeTrial(fullSet: true)
                            }
                        }
                        Button(viewModel.trialActive ? "Restore saved list" : "Keep existing order and add only Helpers + Camera") {
                            viewModel.changeTrial()
                        }
                    } message: {
                        Text(viewModel.trialActive
                             ? "Restore dlls.txt to its pre-trial state. DLLs and camera settings are untouched."
                             : "Use a patched, isolated client. Other entries stay active. Edits lock until restored. FEX may crash. libSiliconPatch may conflict with nampower." + (viewModel.supportsNineDLLs ? " Nine-DLL order (files required beside WoW.exe):\n" + CompanionTrial.required.joined(separator: "\n") : ""))
                    }
                    List(viewModel.loaderLines.indices, id: \.self) { index in
                        Text(viewModel.loaderLines[index]).textSelection(.enabled)
                    }
                }
            } else {
                List(viewModel.mods) { mod in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(mod.name).font(.headline)
                            if mod.description.hasPrefix("Client root.") {
                                Text("Root").font(.caption2).padding(4).background(Color.blue.opacity(0.2)).cornerRadius(4)
                            }
                            if mod.required { Text("Required").font(.caption2).padding(4).background(Color.orange.opacity(0.2)).cornerRadius(4) }
                            if mod.enabled && !mod.required {
                                Text("Enabled").font(.caption2).padding(4).background(Color.green.opacity(0.2)).cornerRadius(4)
                            }
                        }
                        Text(mod.description).font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Toggle("Enabled", isOn: Binding(
                                get: { mod.enabled },
                                set: { value in viewModel.toggle(mod: mod, enabled: value) }
                            ))
                            .toggleStyle(.switch)
                            .disabled(viewModel.trialActive || mod.required || viewModel.isPerformingAction)

                            Spacer()
                            Button(role: .destructive) {
                                modPendingDeletion = mod
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 16, height: 16)
                            }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.trialActive || mod.required || mod.isCamera || viewModel.isPerformingAction)
                                .help("Delete mod")
                                .accessibilityLabel("Delete mod")
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .padding()
        .frame(minWidth: 550, minHeight: 500)
        .onAppear { viewModel.refresh() }
        .alert(item: $viewModel.alert) { alert in
            Alert(title: Text("Mods"), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
        .alert(item: $modPendingDeletion) { mod in
            Alert(
                title: Text("Delete Mod?"),
                message: Text("This will remove \(mod.name) from the mods folder and from dlls.txt."),
                primaryButton: .destructive(Text("Delete")) {
                    viewModel.delete(mod: mod)
                },
                secondaryButton: .cancel()
            )
        }
    }

    private func installDLL() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "dll")].compactMap { $0 }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Install DLL Mod"
        panel.message = "Choose a DLL file to copy into the mods folder and enable."

        if panel.runModal() == .OK, let url = panel.url {
            viewModel.install(from: url)
        }
    }
}
