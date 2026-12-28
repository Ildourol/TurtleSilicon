import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// First-launch runtime selection sheet shown when no valid managed runtime is installed
/// in universal on-demand mode. Never forces downloading both runtimes and allows
/// postponing installation or opening Settings.
struct RuntimeOnboardingView: View {
    let onSelectDownload: (StandardRuntime.RuntimeDescriptor) -> Void
    let onImportCandidate: (RuntimeImportService.ImportCandidate) -> Void
    let onSelectLocalArchive: (StandardRuntime.RuntimeDescriptor, URL) -> Void
    let onOpenSettings: () -> Void
    let onPostpone: () -> Void

    @State private var appleRosettaInstalled: Bool?
    @State private var importCandidates: [RuntimeImportService.ImportCandidate] = []
    @State private var statusMessage = ""
    @State private var selectedLocalDescriptor: StandardRuntime.RuntimeDescriptor?

    private var fexCompat: RuntimeHostCompatibility {
        RuntimeProviders.fex.checkHostCompatibility(
            currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
            isARM64Host: RuntimeHostProbe.isARM64Host(),
            isAppleRosettaInstalled: false
        )
    }

    private var rosettaCompat: RuntimeHostCompatibility {
        RuntimeProviders.rosetta.checkHostCompatibility(
            currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
            isARM64Host: RuntimeHostProbe.isARM64Host(),
            isAppleRosettaInstalled: appleRosettaInstalled ?? false
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a Runtime for \(AppIdentity.displayName)")
                .font(.title2.bold())
            Text("This launcher ships without Wine bundled inside the app. Download or import one verified runtime to play; your game files and settings stay separate.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !importCandidates.isEmpty {
                GroupBox("Existing Runtime Detected") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(importCandidates) { candidate in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.displayLabel).fontWeight(.medium)
                                    Text(candidate.sourceURL.path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button("Import") {
                                    onImportCandidate(candidate)
                                }
                            }
                        }
                        Text("Source installations are kept untouched. Importing avoids re-downloading.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                runtimeCard(
                    title: "FEX — Next Generation",
                    subtitle: "WoWSilicon Preview 3.3.0 (Preview)",
                    sizeText: "~199 MB ZIP download",
                    osText: "macOS 26.5 or later required",
                    detailText: "Native ARM64 Wine 11.13 r18 with FEX, DXVK 3.1.1 / KosmicKrisp, or MTLD3D v0.13.0.",
                    compat: fexCompat,
                    descriptor: .fex
                )

                runtimeCard(
                    title: "Rosetta — Compatibility",
                    subtitle: "WoWSilicon v3.2.2",
                    sizeText: "~160 MB DMG download",
                    osText: "macOS 26.2+ (KosmicKrisp requires 26.5+)",
                    detailText: "x86_64 Wine 11.13 r17, MoltenVK, KosmicKrisp, or MTLD3D v0.7.0. Requires Apple Rosetta 2.",
                    compat: rosettaCompat,
                    descriptor: .rosetta,
                    extraStatus: appleRosettaInstalled.map {
                        $0 ? "Apple Rosetta 2: Available" : "Apple Rosetta 2: Not installed"
                    }
                )
            }

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Menu("Install from Local Archive...") {
                    Button("FEX Preview 3.3.0 (.zip)...") { pickLocalArchive(for: .fex) }
                    Button("Rosetta Compatibility v3.2.2 (.dmg)...") { pickLocalArchive(for: .rosetta) }
                }
                Spacer()
                Button("Open Settings") { onOpenSettings() }
                Button("Set Up Later", role: .cancel) { onPostpone() }
            }
        }
        .padding(20)
        .frame(width: 620)
        .task {
            appleRosettaInstalled = await RosettaInstaller.appleAvailable()
            importCandidates = await Task.detached {
                RuntimeImportService.discoverCandidates(
                    currentBundleResourceURL: Bundle.main.resourceURL,
                    applicationsURL: URL(fileURLWithPath: "/Applications", isDirectory: true),
                    storageBase: RuntimeSession.home
                )
            }.value
        }
    }

    @ViewBuilder
    private func runtimeCard(
        title: String,
        subtitle: String,
        sizeText: String,
        osText: String,
        detailText: String,
        compat: RuntimeHostCompatibility,
        descriptor: StandardRuntime.RuntimeDescriptor,
        extraStatus: String? = nil
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.headline)
                    if compat.isRecommended {
                        Text("Recommended")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                Text(sizeText).font(.caption)
                Text(osText).font(.caption)
                if let extraStatus {
                    Text(extraStatus).font(.caption)
                }
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(compat.summary)
                    .font(.caption.bold())
                    .foregroundStyle(compat.isSupported ? .green : .orange)
                Spacer(minLength: 4)
                Button("Download and Install") {
                    onSelectDownload(descriptor)
                }
                .disabled(!compat.isSupported)
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 195, alignment: .topLeading)
        }
    }

    private func pickLocalArchive(for descriptor: StandardRuntime.RuntimeDescriptor) {
        selectedLocalDescriptor = descriptor
        let panel = NSOpenPanel()
        panel.title = "Select Official \(descriptor.releaseTag) Runtime Archive"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let extType = UTType(filenameExtension: descriptor.archiveFormat.rawValue) {
            panel.allowedContentTypes = [extType]
        }
        guard panel.runModal() == .OK, let url = panel.url, let chosen = selectedLocalDescriptor else { return }
        statusMessage = "Selected \(url.lastPathComponent) for verification."
        onSelectLocalArchive(chosen, url)
    }
}
