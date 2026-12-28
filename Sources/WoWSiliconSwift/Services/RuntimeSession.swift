import Foundation
import CryptoKit

/// The active engine is immutable for a launcher session. Only an isolated staging
/// transaction can temporarily resolve a different engine, scoped to its own task.
enum RuntimeSession {
    static let home = URL.applicationSupportDirectory.appendingPathComponent(AppIdentity.supportDirectoryName)
    static let universal: Bool = Bundle.main.resourceURL.map {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("universal-runtime").path)
        || FileManager.default.fileExists(atPath: $0.appendingPathComponent("RuntimeManifests/fex-preview-3.3.0-r18.json").path)
    } ?? false
    static let legacyStandard: Bool = Bundle.main.resourceURL.map {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("standard-runtime").path)
        || FileManager.default.fileExists(atPath: $0.appendingPathComponent("Wine/share/wowsilicon/arm64-runtime-lock.json").path)
    } ?? false
    static let standard: Bool = universal || legacyStandard
    static let bootRosetta: Bool = {
        guard standard, let data = try? Data(contentsOf: home.appendingPathComponent("versions.json")),
              let manager = try? JSONDecoder().decode(VersionManager.self, from: data) else { return false }
        return manager.usesDownloadedRuntime
    }()
    @TaskLocal static var preparing: Bool?
    static var downloaded: Bool { preparing ?? bootRosetta }
    static var activeDescriptor: StandardRuntime.RuntimeDescriptor {
        downloaded ? StandardRuntime.rosetta : StandardRuntime.fex
    }
    static var activeProvider: any RuntimeProvider {
        downloaded ? RuntimeProviders.rosetta : RuntimeProviders.fex
    }
    static var bottle: URL { home.appendingPathComponent("Bottles/rosetta-v3.2.2-r17") }
    static var fexBottle: URL { home.appendingPathComponent("Bottles/fex-preview-3.3.0-r18") }
    static var selectedBottle: URL { downloaded ? bottle : fexBottle }
    static var installedWine: URL { StandardRuntime.installedRoot.appendingPathComponent("Wine") }
    static var activeInstalledRoot: URL {
        StandardRuntime.installedRoot(descriptor: activeDescriptor, storageBase: home)
    }
    static var activeInstalledWine: URL {
        activeInstalledRoot.appendingPathComponent("Wine", isDirectory: true)
    }
    static var hasAnyInstalledRuntime: Bool {
        StandardRuntime.isInstalled(descriptor: .fex, storageBase: home)
            || StandardRuntime.isInstalled(descriptor: .rosetta, storageBase: home)
    }
    static func isActiveRuntimeInstalled() -> Bool {
        if universal {
            return StandardRuntime.isInstalled(descriptor: activeDescriptor, storageBase: home)
        }
        return downloaded ? StandardRuntime.isInstalled(descriptor: .rosetta, storageBase: home) : legacyStandard
    }

    private struct VerificationStamp: Equatable, Sendable {
        let runtimeID: String
        let wineExecutableSize: Int64
        let wineExecutableModified: Date
        let lockFileSize: Int64
        let lockFileModified: Date
    }

    private final class VerificationCache: @unchecked Sendable {
        private let lock = NSLock()
        private var stamps: [String: VerificationStamp] = [:]

        func get(_ id: String) -> VerificationStamp? {
            lock.lock()
            defer { lock.unlock() }
            return stamps[id]
        }

        func set(_ stamp: VerificationStamp, for id: String) {
            lock.lock()
            defer { lock.unlock() }
            stamps[id] = stamp
        }

        func invalidate(_ id: String?) {
            lock.lock()
            defer { lock.unlock() }
            if let id {
                stamps.removeValue(forKey: id)
            } else {
                stamps.removeAll()
            }
        }
    }

    private static let verificationCache = VerificationCache()

    static func invalidateVerificationCache(for runtimeID: String? = nil) {
        verificationCache.invalidate(runtimeID)
    }

    private static func currentStamp(for descriptor: StandardRuntime.RuntimeDescriptor) -> VerificationStamp? {
        let root = StandardRuntime.installedRoot(descriptor: descriptor, storageBase: home)
        let wineBinPath = descriptor.engine == .fex
            ? "Wine/lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine"
            : "Wine/bin/wine"
        let wineBin = root.appendingPathComponent(wineBinPath)
        let lockName = descriptor.engine == .fex ? "arm64-runtime-lock.json" : "runtime-lock.json"
        let lockFile = root.appendingPathComponent("Wine/share/wowsilicon/\(lockName)")
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let wineInfo = try? wineBin.resourceValues(forKeys: keys),
              let lockInfo = try? lockFile.resourceValues(forKeys: keys),
              let wineDate = wineInfo.contentModificationDate,
              let lockDate = lockInfo.contentModificationDate else {
            return nil
        }
        return VerificationStamp(
            runtimeID: descriptor.id,
            wineExecutableSize: Int64(wineInfo.fileSize ?? 0),
            wineExecutableModified: wineDate,
            lockFileSize: Int64(lockInfo.fileSize ?? 0),
            lockFileModified: lockDate
        )
    }

    private static func isRuntimeTrusted(_ rosetta: Bool) -> Bool {
        (try? verifyCached(rosetta)) != nil
    }

    static func allowExecutable() -> Bool {
        guard standard else { return true }
        guard isActiveRuntimeInstalled() else { return false }
        guard preparing != nil || isRuntimeTrusted(downloaded) else { return false }
        do {
            try validateManaged(selectedBottle)
            try FileManager.default.createDirectory(at: selectedBottle.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            return true
        } catch { return false }
    }

    static func fail(_ message: String) -> PatchServiceError { .fileOperationFailed(message) }

    static func ensureIdle() throws {
        for prefix in [bottle, fexBottle] {
            guard WineProcessMonitor.processIDs(inBottle: prefix)?.isEmpty == true else {
                throw fail("Close Wine and the game before managing runtimes. No process was stopped.")
            }
        }
    }

    static func validateManaged(_ url: URL) throws {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(home.standardizedFileURL.path + "/"),
              url.resolvingSymlinksInPath().standardizedFileURL.path == path else {
            throw fail("Unsafe managed runtime path. Check for linked directories.")
        }
        var component = url.standardizedFileURL
        while component.path != home.standardizedFileURL.path {
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: component.path)) != nil {
                throw fail("Linked runtime path refused.")
            }
            component.deleteLastPathComponent()
        }
    }

    static func verifyCached(_ rosetta: Bool) throws {
        let descriptor = rosetta ? StandardRuntime.rosetta : StandardRuntime.fex
        if let stamp = currentStamp(for: descriptor),
           verificationCache.get(descriptor.id) == stamp {
            return
        }
        try verify(rosetta)
        if let stamp = currentStamp(for: descriptor) {
            verificationCache.set(stamp, for: descriptor.id)
        }
    }

    static func verify(_ rosetta: Bool) throws {
        if rosetta {
            let root = StandardRuntime.installedRoot(descriptor: .rosetta, storageBase: home)
            try validateManaged(root)
            try StandardRuntime.verifyInstalled(descriptor: .rosetta, storageBase: home)
            let compat = RuntimeProviders.rosetta.checkHostCompatibility(
                currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
                isARM64Host: RuntimeHostProbe.isARM64Host(),
                isAppleRosettaInstalled: DependencyService.isRosettaInstalled()
            )
            guard compat.isSupported else { throw fail(compat.summary) }
            guard DependencyService.isRosettaInstalled() else { throw fail("Install Apple Rosetta 2 first.") }
        } else {
            let compat = RuntimeProviders.fex.checkHostCompatibility(
                currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
                isARM64Host: RuntimeHostProbe.isARM64Host(),
                isAppleRosettaInstalled: false
            )
            guard compat.isSupported else { throw fail(compat.summary) }
            if universal {
                let root = StandardRuntime.installedRoot(descriptor: .fex, storageBase: home)
                try validateManaged(root)
                try StandardRuntime.verifyInstalled(descriptor: .fex, storageBase: home)
            } else {
                try StandardRuntime.verifyFEX()
            }
        }
    }

    /// Builds and validates a single complete launch context binding runtime binaries,
    /// bottle, graphics stack, DLL loader, LibSiliconPatch, and cache paths.
    static func buildLaunchContext(
        for version: GameVersion,
        gameExecutableURL: URL
    ) throws -> RuntimeLaunchContext {
        let provider = activeProvider
        let descriptor = activeDescriptor
        let installRoot = activeInstalledRoot
        let wineRoot = universal || downloaded
            ? installRoot.appendingPathComponent("Wine", isDirectory: true)
            : (Bundle.main.resourceURL?.appendingPathComponent("Wine", isDirectory: true) ?? installRoot.appendingPathComponent("Wine", isDirectory: true))
        let patchingRoot = installRoot.appendingPathComponent("Patching", isDirectory: true)
        let wineExe = wineRoot.appendingPathComponent("bin/wine", isDirectory: false)
        let wineserverExe = wineRoot.appendingPathComponent("bin/wineserver", isDirectory: false)
        let prefix = selectedBottle
        let driver = provider.effectiveVulkanDriver(saved: version.settings.graphicsSettings.vulkanDriver)
        let backend = version.settings.graphicsSettings.backend
        let manifestURL = backend == .d9vk
            ? wineRoot.appendingPathComponent("lib/vulkan/icd.d/\(driver.manifestFileName)", isDirectory: false)
            : nil
        let d3d9Subdir = PatchService.d3d9ResourceSubdirectory(for: driver)
        let d3d9URL = patchingRoot.appendingPathComponent(
            "\(d3d9Subdir.replacingOccurrences(of: "Patching/", with: ""))/d3d9.dll",
            isDirectory: false
        )
        let loaderRel = provider.dllLoaderSubdirectory.replacingOccurrences(of: "Patching/", with: "") + "/libDllLdr.dll"
        let loaderURL = patchingRoot.appendingPathComponent(loaderRel, isDirectory: false)
        let patchURL = patchingRoot.appendingPathComponent("libSiliconPatch/vanilla/libSiliconPatch.dll", isDirectory: false)
        let x87 = provider.effectiveX87Backend(saved: version.settings.x87Backend)
        let compat = provider.checkHostCompatibility(
            currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
            isARM64Host: RuntimeHostProbe.isARM64Host(),
            isAppleRosettaInstalled: descriptor.engine == .rosetta ? DependencyService.isRosettaInstalled() : false
        )
        let context = RuntimeLaunchContext(
            runtimeID: descriptor.id,
            family: descriptor.engine,
            runtimeVersion: descriptor.releaseTag,
            runtimeInstallRoot: installRoot,
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            wineExecutable: wineExe,
            wineserverExecutable: wineserverExe,
            winePrefix: prefix,
            graphicsBackend: backend,
            vulkanDriver: driver,
            vulkanManifestURL: manifestURL,
            d3d9SourceURL: d3d9URL,
            expectedD3D9SHA256: provider.expectedD3D9SHA256(for: driver),
            dllLoaderURL: loaderURL,
            libSiliconPatchURL: patchURL,
            x87Backend: x87,
            cacheDirectory: prefix.appendingPathComponent("graphics-cache", isDirectory: true),
            gameExecutableURL: gameExecutableURL,
            provenanceRevision: descriptor.runtimeRevision,
            hostCompatibility: compat
        )
        if universal || downloaded {
            try context.validate()
        }
        return context
    }

    static func validateClient(_ version: GameVersion) throws {
        guard standard, downloaded else { return }
        guard let game = version.gameDirectoryURL,
              game.standardizedFileURL.path == overlay(for: version.id).standardizedFileURL.path else {
            throw fail("Rosetta requires its isolated client. Switch back to FEX to change the source.")
        }
        try validateManaged(game)
        try validateManaged(bottle)
    }

    static func overlay(for id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return home.appendingPathComponent("Clients/rosetta-v3.2.2-r17/" + key)
    }

    static func rejectLinkedFiles(_ root: URL) throws {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        final class Failure: @unchecked Sendable { var failed = false }
        let state = Failure()
        guard let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
            errorHandler: { _, _ in state.failed = true; return false }) else { throw fail("Client folder is unreadable.") }
        for case let file as URL in items {
            try Task.checkCancellation()
            let info = try file.resourceValues(forKeys: Set(keys))
            guard info.isSymbolicLink == false, info.isRegularFile == true || info.isDirectory == true else {
                throw fail("Remove links and special files from the disposable source copy first.")
            }
        }
        if state.failed { throw fail("Could not inspect every client file.") }
    }

    /// Keep a private APFS copy. FileManager can fall back to copying on other volumes.
    static func prepareRosettaClient(from original: GameVersion) throws -> GameVersion {
        let fm = FileManager.default
        guard original.isWorldOfWarcraft, original.wowVersion == "1.12.1",
              let src = original.gameDirectoryURL?.resolvingSymlinksInPath(),
              let exe = original.gameExecutableURL, exe.lastPathComponent.lowercased() == "wow.exe",
              TurtleClientFingerprint.identify(executableURL: exe) != .unknown else {
            throw fail("Choose an original Turtle WoW 7272 or 7979 WoW.exe first.")
        }
        let target = overlay(for: original.id)
        try validateManaged(target)
        guard !target.path.hasPrefix(src.path + "/"), !fm.fileExists(atPath: target.path) else {
            throw fail("The isolated client location is occupied. Preserve the existing client and review the profile.")
        }
        try rejectLinkedFiles(src)
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(UUID().uuidString)
        defer { if fm.fileExists(atPath: stage.path) { try? fm.removeItem(at: stage) } }
        try fm.copyItem(at: src, to: stage)
        try rejectLinkedFiles(stage)
        var clone = original
        clone.gamePath = stage.appendingPathComponent(exe.lastPathComponent).path
        clone.launcherExePath = ""
        clone.wantsLauncher = false
        clone.settings.graphicsSettings.vulkanDriver = .moltenVK
        let saved = stage.appendingPathComponent(".original-" + UUID().uuidString)
        try fm.createDirectory(at: saved, withIntermediateDirectories: false)
        for name in ["WoW_tweaked.exe", "mtld3d.conf", "dxvk.conf", "WoW.dxvk-cache", "mtld3d_shaders.bin", "mtld3d-logs"] {
            let item = stage.appendingPathComponent(name)
            if fm.fileExists(atPath: item.path) { try fm.moveItem(at: item, to: saved.appendingPathComponent(name)) }
        }
        if let entries = try? fm.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for entry in entries where entry.pathExtension.lowercased() == "dxvk-cache" {
                try fm.moveItem(at: entry, to: saved.appendingPathComponent(entry.lastPathComponent))
            }
        }
        let list = stage.appendingPathComponent("dlls.txt")
        if fm.fileExists(atPath: list.path) {
            try fm.copyItem(at: list, to: saved.appendingPathComponent("dlls.txt"))
        }
        try PatchService.applyGamePatch(for: clone)
        if clone.settings.enableVanillaTweaks { try VanillaTweaksService.applyTweaks(version: clone) }
        try GraphicsRuntime.check(clone)
        guard PatchingStatusChecker.evaluateGamePatch(for: clone).applied,
              let sha = TurtleClientFingerprint.sha256Hex(of: exe),
              sha == TurtleClientFingerprint.sha256Hex(of: URL(fileURLWithPath: clone.gamePath)) else {
            throw fail("The isolated game patch did not verify. Original profile retained.")
        }
        try Data((StandardRuntime.rosetta.id + " " + sha).utf8).write(to: saved.appendingPathComponent("source.txt"))
        try Task.checkCancellation()
        try fm.moveItem(at: stage, to: target)
        clone.gamePath = target.appendingPathComponent(exe.lastPathComponent).path
        return clone
    }
}

extension VersionManager {
    var usesDownloadedRuntime: Bool { rosettaProfiles?.contains(currentVersionID) == true }

    mutating func switchRuntime(toRosetta: Bool, target: GameVersion) throws {
        guard let original = currentVersion, original.id == target.id, usesDownloadedRuntime != toRosetta else {
            throw RuntimeSession.fail("Profile changed during runtime preparation.")
        }
        var family = rosettaProfiles ?? []
        if toRosetta { family.insert(currentVersionID) } else { family.remove(currentVersionID) }
        rosettaProfiles = family
        var other = alternateProfiles ?? [:]
        other[currentVersionID] = original
        alternateProfiles = other
        versions[currentVersionID] = target
    }
}

extension RuntimeSession {
    static func installedSize() -> Int64? {
        installedSize(for: StandardRuntime.rosetta)
    }

    static func installedSize(for descriptor: StandardRuntime.RuntimeDescriptor) -> Int64? {
        let root = StandardRuntime.installedRoot(descriptor: descriptor, storageBase: home)
        guard StandardRuntime.isInstalled(descriptor: descriptor, storageBase: home),
              let items = FileManager.default.enumerator(at: root,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return nil }
        var bytes: Int64 = 0
        for case let file as URL in items {
            if let info = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               info.isRegularFile == true { bytes += Int64(info.fileSize ?? 0) }
        }
        return bytes
    }

    static func changeBottle(restore: Bool) throws {
        let fm = FileManager.default
        let live = selectedBottle
        let previous = live.appendingPathExtension("previous")
        try validateManaged(live)
        try validateManaged(previous)
        let archive = live.appendingPathExtension(UUID().uuidString)
        let exists = fm.fileExists(atPath: live.path)
        if restore {
            guard WineBottleService.isWineBottle(at: previous) else { throw fail("No previous bottle to restore.") }
            if exists { try fm.moveItem(at: live, to: archive) }
            do { try fm.moveItem(at: previous, to: live) }
            catch {
                if exists { try? fm.moveItem(at: archive, to: live) }
                throw error
            }
            if exists { try fm.moveItem(at: archive, to: previous) }
        } else {
            guard WineBottleService.isWineBottle(at: live) else { throw fail("No initialized bottle to archive.") }
            if fm.fileExists(atPath: previous.path) { try fm.moveItem(at: previous, to: archive) }
            try fm.moveItem(at: live, to: previous)
        }
    }

    static func prepare(current: GameVersion, saved: GameVersion?, toRosetta: Bool) throws -> GameVersion {
        try ensureIdle()
        try verify(toRosetta)
        return try $preparing.withValue(toRosetta) {
            try validateManaged(selectedBottle)
            let fm = FileManager.default
            try fm.createDirectory(at: selectedBottle, withIntermediateDirectories: true)
            if !WineBottleService.isWineBottle(at: selectedBottle) {
                guard let wine = BundledWineRuntime.wineExecutableURL() else { throw fail("Missing Wine executable.") }
                let result = try ProcessRunner.run(executablePath: wine.path, arguments: ["wineboot", "--init"],
                    environment: BundledWineRuntime.makeEnvironment(winePrefixURL: selectedBottle), timeout: 180)
                guard result.exitCode == 0, WineBottleService.isWineBottle(at: selectedBottle) else {
                    throw fail("Bottle setup failed. The previous profile remains selected.")
                }
            }
            if let saved {
                try validateClient(saved)
                guard let exe = saved.gameExecutableURL, fm.fileExists(atPath: exe.path) else {
                    throw fail("Previous game folder is unavailable. Reconnect its volume first.")
                }
                if toRosetta {
                    try GraphicsRuntime.check(saved)
                    guard PatchingStatusChecker.evaluateGamePatch(for: saved).applied else {
                        throw fail("The isolated Rosetta client needs repair.")
                    }
                }
                return saved
            }
            guard toRosetta else { throw fail("Missing saved FEX profile.") }
            return try prepareRosettaClient(from: current)
        }
    }
}
