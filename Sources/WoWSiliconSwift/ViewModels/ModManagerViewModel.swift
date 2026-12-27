import Foundation
import AppKit

@MainActor
final class ModManagerViewModel: ObservableObject, Identifiable {
    let id = UUID()

    enum Status {
        case idle
        case loading(String)
        case ready
        case error(String)
    }

    @Published private(set) var loaderLines: [String] = []
    let usesFEX = BundledWineRuntime.usesFEX()

    @Published var mods: [ModInfo] = []
    @Published var status: Status = .idle
    @Published var alert: ManagerAlert?
    @Published var isPerformingAction = false

    private let version: GameVersion
    private let supportsDLL: Bool

    init(version: GameVersion, supportsDLL: Bool) {
        self.version = version
        self.supportsDLL = supportsDLL
    }

    var canOpenModsDirectory: Bool {
        guard let directory = modsDirectoryURL else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    func openModsDirectory() {
        guard canOpenModsDirectory, let directory = modsDirectoryURL else { return }
        NSWorkspace.shared.open(directory)
    }

    private var modsDirectoryURL: URL? {
        version.gameDirectoryURL?
            .appendingPathComponent("mods", isDirectory: true)
    }

    @Published private(set) var trialActive = false

    var supportsNineDLLs: Bool {
        supportsDLL && version.isWorldOfWarcraft && version.wowVersion == "1.12.1"
    }

    func changeTrial(fullSet: Bool = false) {
        guard supportsDLL, !fullSet || supportsNineDLLs, !version.profileKind.isUnknown, !isPerformingAction,
              let root = version.gameDirectoryURL else { return }
        let restore = trialActive
        isPerformingAction = true
        Task {
            defer { isPerformingAction = false }
            do {
                try await Task.detached {
                    try CompanionTrial.apply(root, restore: restore, fullSet: fullSet)
                }.value
                trialActive = !restore
                refresh()
            } catch {
                alert = ManagerAlert(message: error.localizedDescription)
                refresh()
            }
        }
    }

    func refresh() {
        status = .loading("Scanning mods…")
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let mods = try ModService.scanMods(version: self.version, supportsDLL: self.supportsDLL)
                let active = try self.version.gameDirectoryURL.map { try CompanionTrial.active($0) } ?? false
                let lines = self.version.gameDirectoryURL.map {
                    ModService.loaderSummary(in: $0, fex: self.usesFEX)
                } ?? []
                Task { @MainActor in
                    self.trialActive = active
                    self.loaderLines = lines
                    self.mods = mods
                    self.status = .ready
                }
            } catch {
                Task { @MainActor in
                    self.mods = []
                    self.status = .error(error.localizedDescription)
                }
            }
        }
    }

    func toggle(mod: ModInfo, enabled: Bool) {
        guard !isPerformingAction else { return }
        isPerformingAction = true
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let updated = try ModService.setMod(mod, enabled: enabled, version: self.version)
                Task { @MainActor in
                    if let index = self.mods.firstIndex(of: mod) {
                        self.mods[index] = updated
                    }
                    self.isPerformingAction = false
                    self.refresh()
                }
            } catch {
                Task { @MainActor in
                    self.isPerformingAction = false
                    self.alert = ManagerAlert(message: error.localizedDescription)
                }
            }
        }
    }

    func install(from sourceURL: URL) {
        guard !isPerformingAction else { return }
        isPerformingAction = true
        status = .loading("Installing mod…")
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                _ = try ModService.installMod(from: sourceURL, version: self.version, supportsDLL: self.supportsDLL)
                Task { @MainActor in
                    self.isPerformingAction = false
                    self.refresh()
                }
            } catch {
                Task { @MainActor in
                    self.status = self.mods.isEmpty ? .idle : .ready
                    self.isPerformingAction = false
                    self.alert = ManagerAlert(message: error.localizedDescription)
                }
            }
        }
    }

    func delete(mod: ModInfo) {
        guard !isPerformingAction else { return }
        isPerformingAction = true
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                try ModService.delete(mod: mod, version: self.version)
                Task { @MainActor in
                    self.mods.removeAll { $0 == mod }
                    self.isPerformingAction = false
                    self.refresh()
                }
            } catch {
                Task { @MainActor in
                    self.isPerformingAction = false
                    self.alert = ManagerAlert(message: error.localizedDescription)
                }
            }
        }
    }
}
