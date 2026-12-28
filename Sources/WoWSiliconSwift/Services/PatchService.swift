import Foundation
import Darwin

enum PatchServiceError: LocalizedError {
    case gamePathMissing
    case invalidGamePath(String)
    case gameClientNotDetected
    case resourceMissing(String)
    case fileOperationFailed(String)
    case bundledWineMissing(String)

    var errorDescription: String? {
        switch self {
        case .gamePathMissing:
            return "Game path is not set. Please choose your game directory first."
        case .invalidGamePath(let path):
            return "The selected game path is invalid or inaccessible: \(path)"
        case .gameClientNotDetected:
            return "This folder does not look like a World of Warcraft client. Select the folder containing DivxDecoder.dll."
        case .resourceMissing(let name):
            return "Bundled resource \(name) is missing from the application package."
        case .fileOperationFailed(let reason):
            return reason
        case .bundledWineMissing(let path):
            return "Bundled Wine executable not found at \(path)"
        }
    }
}

enum PatchService {
    static var loaderDirectory: String {
        BundledWineRuntime.usesFEX() ? "Patching/DllLoader" : "Patching/winerosetta"
    }

    static func checkFEXLoader(in gameURL: URL) throws {
        let list = gameURL.appendingPathComponent("dlls.txt")
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: list.path)) != nil {
            throw PatchServiceError.fileOperationFailed("Refusing to use a linked dlls.txt for FEX.")
        }
        if FileManager.default.fileExists(atPath: list.path) {
            let info = try list.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink == false,
                  FileManager.default.isReadableFile(atPath: list.path) else {
                throw PatchServiceError.fileOperationFailed("Use a readable, regular dlls.txt for FEX.")
            }
        }
        let report = LoaderDiagnostics.inspect(gameURL: gameURL, isARM64FEX: true)
        if report.entries.contains(where: { entry in
            let base = (entry.normalizedPath as NSString).lastPathComponent
            return base == "winerosetta.dll"
                || base.contains("rosettax87")
                || base.contains("x87sidecar")
        }) {
            throw PatchServiceError.fileOperationFailed("Rosetta-only components (winerosetta.dll / rosettax87 / x87sidecar) cannot be loaded on FEX. The DLL list was left unchanged.")
        }
        if report.hasVanillaHelpersListed {
            guard try CompanionTrial.active(gameURL) else {
                throw PatchServiceError.fileOperationFailed("Use DLL load order to prepare the pinned VanillaHelpers and TortoiseCamera trial after patching.")
            }
            try CompanionTrial.validate(gameURL)
        }
    }

    static func applyGamePatch(for version: GameVersion) throws {
        if let root = version.gameDirectoryURL, try CompanionTrial.active(root) {
            throw ModServiceError.writeFailed("Restore the saved DLL list before changing this trial.")
        }
        guard !version.profileKind.isUnknown else {
            throw PatchServiceError.fileOperationFailed("This profile uses an unsupported type (\(version.profileKind.rawValue)) and cannot be patched.")
        }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let gameURL = version.gameDirectoryURL else {
            throw PatchServiceError.gamePathMissing
        }

        try ensureDirectoryExists(gameURL, errorOnMissing: .invalidGamePath(version.gamePath))
        if version.profileKind == .genericD3D9 {
            try installD3D9DLL(for: version)
            return
        }

        guard isSupportedGameClient(at: gameURL) else {
            throw PatchServiceError.gameClientNotDetected
        }

        let fex = BundledWineRuntime.usesFEX()
        if fex { try checkFEXLoader(in: gameURL) }
        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsURL, withIntermediateDirectories: true)

        if !fex {
            try copyResource(named: "winerosetta", extension: "dll", subdirectory: "Patching/winerosetta", to: modsURL.appendingPathComponent("winerosetta.dll"))
        }
        try installD3D9DLL(for: version)
        guard let mtld3dConfigurationURL = BundledWineRuntime.mtld3dConfigurationURL() else {
            throw PatchServiceError.resourceMissing("mtld3d.conf")
        }
        let metalConfig = gameURL.appendingPathComponent("mtld3d.conf")
        if !FileManager.default.fileExists(atPath: metalConfig.path) {
            try FileManager.default.copyItem(at: mtld3dConfigurationURL, to: metalConfig)
            try ConfigService.applyMtld3dSettings(for: version)
        }
        try DXVKConfigService.setCursorSizeMultiplier(
            gamePath: version.gamePath,
            multiplier: version.settings.cursorSizeMultiplier
        )

        // Remove legacy exe-patching artifacts
        try removeIfExists(gameURL.appendingPathComponent("Wow_patched.exe"))
        try removeIfExists(modsURL.appendingPathComponent("libDllLdr.dll"))

        if version.usesRosettaPatching && version.supportsDLLLoading {
            try copyResource(named: "libDllLdr", extension: "dll", subdirectory: loaderDirectory, to: gameURL.appendingPathComponent("libDllLdr.dll"))
        } else {
            try removeIfExists(gameURL.appendingPathComponent("libDllLdr.dll"))
        }

        if version.settings.enableLibSiliconPatch, let subdir = version.libSiliconPatchSubdirectory {
            try copyResource(named: "libSiliconPatch", extension: "dll", subdirectory: subdir, to: modsURL.appendingPathComponent("libSiliconPatch.dll"))
        } else {
            try removeIfExists(modsURL.appendingPathComponent("libSiliconPatch.dll"))
        }

        // Optional utility used by vanilla tweaks
        if version.supportsVanillaTweaks, let vanillaTweaksURL = resourceURL(named: "vanilla-tweaks", extension: "exe", subdirectory: "Patching/vanilla-tweaks") {
            let destination = gameURL.appendingPathComponent("vanilla-tweaks.exe")
            try copyItem(from: vanillaTweaksURL, to: destination)
        }

        if !fex { try removeIfExists(gameURL.appendingPathComponent("rosettax87", isDirectory: true)) }

        let siliconPatch = version.settings.enableLibSiliconPatch && version.libSiliconPatchSubdirectory != nil
        if fex {
            try updateFEXList(in: gameURL, enabled: siliconPatch)
        } else {
            if !RuntimeSession.downloaded { try normalizeRootDllMods(in: gameURL) }
            try updateDllsTxt(in: gameURL, enableLibSiliconPatch: siliconPatch)
        }

        if version.usesRosettaPatching && version.supportsDLLLoading {
            try patchDivxDecoder(gameURL: gameURL, customVariables: version.settings.environmentVariables)
        } else {
            try revertDivxDecoder(gameURL: gameURL)
        }

        ensureGxResolution(in: gameURL)
    }

    private static func patchDivxDecoder(gameURL: URL, customVariables: String) throws {
        try revertDivxDecoder(gameURL: gameURL)

        guard let wineExecutable = BundledWineRuntime.wineExecutableURL() else {
            let expectedPath = BundledWineRuntime.rootURL()?
                .appendingPathComponent("bin/wine", isDirectory: false).path ?? "Contents/Resources/Wine/bin/wine"
            throw PatchServiceError.bundledWineMissing(expectedPath)
        }

        var env = BundledWineRuntime.makeEnvironment(customVariables: customVariables)
        env["WINEDLLOVERRIDES"] = "winemenubuilder.exe=d;mscoree=d;mshtml=d"
        env["WINEDEBUG"] = "-all"
        env["WINE_LARGE_ADDRESS_AWARE"] = "1"

        let patches: [(entry: String, file: String)] = [
            ("PatchDivxDecoder", "DivxDecoder.dll"),
            ("PatchDivxTac",     "DivxTac.dll"),
        ]

        for patch in patches {
            guard FileManager.default.fileExists(atPath: gameURL.appendingPathComponent(patch.file).path) else {
                continue  // this client doesn't have this DLL — skip
            }

            let result = try ProcessRunner.run(
                executablePath: wineExecutable.path,
                arguments: ["rundll32", "libDllLdr.dll,\(patch.entry)", gameURL.path],
                environment: env,
                currentDirectory: gameURL,
                timeout: 120
            )

            if result.exitCode != 0 {
                throw PatchServiceError.fileOperationFailed("Failed to run \(patch.entry): \(result.combinedOutput)")
            }

            try validatePatchedDLL(named: patch.file, in: gameURL)
        }
    }

    static func validatePatchedDLL(named name: String, in gameURL: URL) throws {
        let fileURL = gameURL.appendingPathComponent(name)
        let backupURL = gameURL.appendingPathComponent("\(name).bak")

        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw PatchServiceError.fileOperationFailed(
                "The patch helper did not create \(name).bak. Verify that the game folder is writable and try again."
            )
        }

        do {
            let original = try Data(contentsOf: backupURL)
            let patched = try Data(contentsOf: fileURL)
            guard original != patched else {
                throw PatchServiceError.fileOperationFailed(
                    "The patch helper did not modify \(name). The file may be unsupported or read-only."
                )
            }
        } catch let error as PatchServiceError {
            throw error
        } catch {
            throw PatchServiceError.fileOperationFailed(
                "Could not verify the patch for \(name): \(error.localizedDescription)"
            )
        }
    }

    static func revertDivxDecoder(gameURL: URL) throws {
        for name in ["DivxDecoder.dll", "DivxTac.dll"] {
            let fileURL = gameURL.appendingPathComponent(name)
            let bakURL  = gameURL.appendingPathComponent("\(name).bak")
            guard FileManager.default.fileExists(atPath: bakURL.path) else { continue }
            try removeIfExists(fileURL)
            do {
                try FileManager.default.moveItem(at: bakURL, to: fileURL)
            } catch {
                throw PatchServiceError.fileOperationFailed("Failed to restore \(name) from backup: \(error.localizedDescription)")
            }
        }
    }

    static func isSupportedGameClient(at gameURL: URL) -> Bool {
        FileManager.default.fileExists(atPath: gameURL.appendingPathComponent("DivxDecoder.dll").path)
            || FileManager.default.fileExists(atPath: gameURL.appendingPathComponent("DivxDecoder.dll.bak").path)
    }

    static func d3d9ResourceSubdirectory(for driver: VulkanDriver) -> String {
        switch driver {
        case .moltenVK:
            return "Patching/d9vk"
        case .kosmicKrisp:
            return "Patching/dxvk-kosmickrisp"
        }
    }

    static func installD3D9DLL(for version: GameVersion) throws {
        guard let gameURL = version.gameDirectoryURL else {
            throw PatchServiceError.gamePathMissing
        }

        let fex = BundledWineRuntime.usesFEX()
        let driver = version.settings.graphicsSettings.runtimeDriver
        if fex, let root = BundledWineRuntime.rootURL() {
            try GraphicsRuntime.validateRuntime(root: root, backend: version.settings.graphicsSettings.backend)
        }
        let source = try GraphicsRuntime.source(driver, fex: fex)
        try GraphicsRuntime.install(source: source, destination: gameURL.appendingPathComponent("d3d9.dll"),
                                    expected: GraphicsRuntime.expectedHash(driver, fex: fex))
    }

    static func removeGamePatch(for version: GameVersion) throws {
        if let root = version.gameDirectoryURL, try CompanionTrial.active(root) {
            throw ModServiceError.writeFailed("Restore the saved DLL list before changing this trial.")
        }
        guard !version.profileKind.isUnknown else {
            throw PatchServiceError.fileOperationFailed("This profile uses an unsupported type (\(version.profileKind.rawValue)) and cannot be unpatched.")
        }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let gameURL = version.gameDirectoryURL else {
            throw PatchServiceError.gamePathMissing
        }

        try ensureDirectoryExists(gameURL, errorOnMissing: .invalidGamePath(version.gamePath))

        if version.profileKind == .genericD3D9 {
            try removeIfExists(gameURL.appendingPathComponent("d3d9.dll"))
            return
        }

        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)

        try removeIfExists(modsURL.appendingPathComponent("winerosetta.dll"))
        try removeIfExists(modsURL.appendingPathComponent("libSiliconPatch.dll"))
        try removeIfExists(modsURL.appendingPathComponent("libDllLdr.dll"))
        try removeIfExists(gameURL.appendingPathComponent("libDllLdr.dll"))
        try removeIfExists(gameURL.appendingPathComponent("Wow_patched.exe"))
        try removeIfExists(gameURL.appendingPathComponent("d3d9.dll"))
        try removeIfExists(gameURL.appendingPathComponent("mtld3d.conf"))
        try removeIfExists(gameURL.appendingPathComponent("vanilla-tweaks.exe"))
        try removeIfExists(gameURL.appendingPathComponent("rosettax87", isDirectory: true))
        try revertDivxDecoder(gameURL: gameURL)

        try removeDllEntries(in: gameURL)

    }

    // MARK: - Helpers

    private static func ensureDirectoryExists(_ url: URL, errorOnMissing: PatchServiceError) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw errorOnMissing
        }
    }

    private static func copyResource(named name: String, extension ext: String?, subdirectory: String, to destination: URL) throws {
        guard let source = resourceURL(named: name, extension: ext, subdirectory: subdirectory) else {
            let resourceName = ext == nil ? name : "\(name).\(ext!)"
            throw PatchServiceError.resourceMissing(resourceName)
        }
        try copyItem(from: source, to: destination)
    }

    private static func copyItem(from source: URL, to destination: URL) throws {
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }

            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            let reason: String
            if (error as NSError).code == EPERM {
                reason = "Insufficient permissions to modify \(destination.path). Grant the app access in System Settings > Privacy & Security > App Management."
            } else {
                reason = "Failed to copy \(source.lastPathComponent) to \(destination.path): \(error.localizedDescription)"
            }
            throw PatchServiceError.fileOperationFailed(reason)
        }
    }

    private static func removeIfExists(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                throw PatchServiceError.fileOperationFailed("Failed to remove \(url.path): \(error.localizedDescription)")
            }
        }
    }

    private static func ensureGxResolution(in gameURL: URL) {
        let configURL = gameURL
            .appendingPathComponent("WTF", isDirectory: true)
            .appendingPathComponent("Config.wtf", isDirectory: false)
            .resolvingSymlinksInPath()

        let fm = FileManager.default
        let configExists = fm.fileExists(atPath: configURL.path)

        if configExists {
            // WoW has historically written Config.wtf in non-UTF-8 encodings on some
            // platforms. If the read fails, do NOT fall back to empty-string —
            // that would clobber the user's entire config with a single SET line.
            var usedEncoding: UInt = 0
            guard var text = try? NSString(contentsOf: configURL, usedEncoding: &usedEncoding) as String else {
                return
            }

            let hasResolution = text.range(of: "SET\\s+gxResolution\\s+\"", options: [.regularExpression, .caseInsensitive]) != nil
            if hasResolution { return }

            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
            text += "SET gxResolution \"2560x1600\"\n"
            let encoding = String.Encoding(rawValue: usedEncoding == 0 ? String.Encoding.utf8.rawValue : usedEncoding)
            try? text.write(to: configURL, atomically: true, encoding: encoding)
        } else {
            // Fresh install: create WTF/ and seed a minimal Config.wtf.
            let wtfDir = configURL.deletingLastPathComponent()
            try? fm.createDirectory(at: wtfDir, withIntermediateDirectories: true)
            let seed = "SET gxResolution \"2560x1600\"\n"
            try? seed.write(to: configURL, atomically: true, encoding: .utf8)
        }
    }

    /// Moves legacy mod DLLs loaded from the game root into `mods/` and updates
    /// their dlls.txt entries. Only bare DLL names already present in dlls.txt
    /// are considered, so client DLLs and unrelated files are left untouched.
    static func normalizeRootDllMods(in gameDirectory: URL) throws {
        let fileManager = FileManager.default
        let dllsURL = gameDirectory.appendingPathComponent("dlls.txt")
        guard let content = try? String(contentsOf: dllsURL, encoding: .utf8) else {
            return
        }

        let excludedNames: Set<String> = [
            "d3d9.dll",
            "divxdecoder.dll",
            "divxtac.dll",
            "libdllldr.dll",
            "libsiliconpatch.dll",
            "winerosetta.dll",
            "vanillahelpers.dll",
            "tortoisecamera.dll",
        ]

        let rootItems: [URL]
        do {
            rootItems = try fileManager.contentsOfDirectory(
                at: gameDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw PatchServiceError.fileOperationFailed(
                "Failed to inspect \(gameDirectory.path) for mod DLLs: \(error.localizedDescription)"
            )
        }

        var rootDllsByName: [String: URL] = [:]
        for item in rootItems where item.pathExtension.lowercased() == "dll" {
            guard (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            rootDllsByName[item.lastPathComponent.lowercased()] = item
        }

        let modsURL = gameDirectory.appendingPathComponent("mods", isDirectory: true)
        var outputLines: [String] = []
        var migratedEntries: [String: String] = [:]
        var seenDllEntries: Set<String> = []
        var changed = false

        func appendUnique(_ line: String, entry: String? = nil) {
            let candidate = (entry ?? line).trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = candidate.replacingOccurrences(of: "\\", with: "/").lowercased()
            guard (normalized as NSString).pathExtension == "dll" else {
                outputLines.append(line)
                return
            }
            guard seenDllEntries.insert(normalized).inserted else {
                if outputLines.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                    outputLines.removeLast()
                }
                changed = true
                return
            }
            outputLines.append(line)
        }

        for originalLine in content.components(separatedBy: .newlines) {
            let entry = originalLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let lowercasedEntry = entry.lowercased()
            let isBareDllName = !entry.contains("/")
                && !entry.contains("\\")
                && (entry as NSString).pathExtension.lowercased() == "dll"

            if let migratedEntry = migratedEntries[lowercasedEntry] {
                appendUnique(migratedEntry)
                changed = true
                continue
            }

            guard isBareDllName,
                  !excludedNames.contains(lowercasedEntry),
                  let sourceURL = rootDllsByName[lowercasedEntry] else {
                appendUnique(originalLine)
                continue
            }

            do {
                try fileManager.createDirectory(at: modsURL, withIntermediateDirectories: true)
                let destinationURL = modsURL.appendingPathComponent(sourceURL.lastPathComponent)
                if fileManager.fileExists(atPath: destinationURL.path) {
                    // The root copy was delivered by the latest client update and
                    // is therefore authoritative over an older migrated copy.
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.moveItem(at: sourceURL, to: destinationURL)
                let migratedEntry = "mods/\(sourceURL.lastPathComponent)"
                migratedEntries[lowercasedEntry] = migratedEntry
                appendUnique(migratedEntry)
                changed = true
            } catch {
                throw PatchServiceError.fileOperationFailed(
                    "Failed to move \(sourceURL.lastPathComponent) into the mods folder: \(error.localizedDescription)"
                )
            }
        }

        guard changed else { return }
        do {
            try outputLines.joined(separator: "\n").write(to: dllsURL, atomically: true, encoding: .utf8)
        } catch {
            throw PatchServiceError.fileOperationFailed(
                "Failed to update dlls.txt after moving mod DLLs: \(error.localizedDescription)"
            )
        }
    }

    // Leave all unrelated loader lines, comments, ordering and non-UTF8 bytes intact.
    static func updateFEXList(in game: URL, enabled: Bool) throws {
        let url = game.appendingPathComponent("dlls.txt")
        try checkFEXLoader(in: game)
        var data = Data()
        if FileManager.default.fileExists(atPath: url.path) {
            data = try Data(contentsOf: url)
        }
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = data.starts(with: bom) ? bom : Data()
        var output = prefix
        let body = data.dropFirst(prefix.count)
        var found = false
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let name = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .replacingOccurrences(of: "\\", with: "/")
            let managed = name == "mods/libsiliconpatch.dll" || name == "libsiliconpatch.dll"
            if !managed || enabled { output.append(contentsOf: line) }
            found = found || managed
            start = end
        }
        if enabled && !found {
            let newline = data.range(of: Data([13, 10])) == nil ? "\n" : "\r\n"
            if !body.isEmpty && output.last != 10 { output.append(contentsOf: newline.utf8) }
            output.append(contentsOf: ("mods/libSiliconPatch.dll" + newline).utf8)
        }
        if output != data { try output.write(to: url, options: .atomic) }
    }

    private static func updateDllsTxt(in gameDirectory: URL, enableLibSiliconPatch: Bool) throws {
        let dllsURL = gameDirectory.appendingPathComponent("dlls.txt")
        let fm = FileManager.default
        let original = fm.fileExists(atPath: dllsURL.path) ? try Data(contentsOf: dllsURL) : Data()
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = original.starts(with: bom) ? bom : Data()
        let body = original.dropFirst(prefix.count)
        let newline = body.range(of: Data([13, 10])) == nil ? "\n" : "\r\n"

        var outputLines: [Data] = []
        var hasWinerosetta = false
        var hasSiliconPatch = false

        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = Data(body[start..<end])
            let raw = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "\\", with: "/")
            let isWinerosetta = raw == "mods/winerosetta.dll" || raw == "winerosetta.dll"
            let isSilicon = raw == "mods/libsiliconpatch.dll" || raw == "libsiliconpatch.dll"
            if isWinerosetta {
                if !hasWinerosetta {
                    outputLines.append(line)
                    hasWinerosetta = true
                }
            } else if isSilicon {
                if enableLibSiliconPatch && !hasSiliconPatch {
                    outputLines.append(line)
                    hasSiliconPatch = true
                }
            } else {
                outputLines.append(line)
            }
            start = end
        }

        var output = prefix
        // Prepend winerosetta.dll only when absent so existing user load order is preserved.
        if !hasWinerosetta {
            output.append(contentsOf: ("mods/winerosetta.dll" + newline).utf8)
        }
        for line in outputLines {
            output.append(contentsOf: line)
        }
        if enableLibSiliconPatch && !hasSiliconPatch {
            if !output.isEmpty && output.last != 10 {
                output.append(contentsOf: newline.utf8)
            }
            output.append(contentsOf: ("mods/libSiliconPatch.dll" + newline).utf8)
        }
        if output != original {
            try output.write(to: dllsURL, options: .atomic)
        }
    }

    private static func removeDllEntries(in gameDirectory: URL) throws {
        let dllsURL = gameDirectory.appendingPathComponent("dlls.txt")
        guard let original = try? Data(contentsOf: dllsURL) else {
            return
        }
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = original.starts(with: bom) ? bom : Data()
        let body = original.dropFirst(prefix.count)
        var output = prefix
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let raw = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "\\", with: "/")
            let managed = raw == "mods/winerosetta.dll" || raw == "winerosetta.dll"
                || raw == "mods/libsiliconpatch.dll" || raw == "libsiliconpatch.dll"
            if !managed {
                output.append(contentsOf: line)
            }
            start = end
        }
        if output != original {
            try output.write(to: dllsURL, options: .atomic)
        }
    }

    static func resourceURL(named name: String, extension ext: String?, subdirectory: String) -> URL? {
        if (RuntimeSession.universal || RuntimeSession.downloaded) && subdirectory.hasPrefix("Patching/") {
            let path = subdirectory + "/" + name + (ext.map { "." + $0 } ?? "")
            guard StandardRuntime.isSafeRelativePath(path) else { return nil }
            let runtimeRoot = RuntimeSession.universal
                ? RuntimeSession.activeInstalledRoot
                : StandardRuntime.installedRoot
            let file = runtimeRoot.appendingPathComponent(path)
            let resolvedRoot = runtimeRoot.resolvingSymlinksInPath().standardizedFileURL.path
            let resolvedFile = file.resolvingSymlinksInPath().standardizedFileURL.path
            if resolvedFile.hasPrefix(resolvedRoot + "/"),
               FileManager.default.fileExists(atPath: file.path) {
                return file
            }
            // In universal mode, never fall back to bundled runtime-specific DLLs for
            // FEX/Rosetta payloads (prevents cross-runtime contamination).
            if RuntimeSession.universal {
                let relativeInPatching = String(subdirectory.dropFirst("Patching/".count))
                let topEntry = relativeInPatching.split(separator: "/").first.map(String.init) ?? ""
                let runtimeSpecificEntries: Set<String> = [
                    "d9vk", "dxvk-kosmickrisp", "winerosetta", "DllLoader",
                    "rosettax87", "x87sidecar", "libSiliconPatch"
                ]
                if runtimeSpecificEntries.contains(topEntry) {
                    return nil
                }
            } else {
                return nil
            }
        }
        for bundle in CandidateBundles.all {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
                return url
            }
            if let url = bundle.url(forResource: name, withExtension: ext) {
                return url
            }
            if let lastComponent = subdirectory.split(separator: "/").last,
               let url = bundle.url(forResource: name, withExtension: ext, subdirectory: String(lastComponent)) {
                return url
            }
        }

        // Fallback to manually building the path inside the main bundle's resource directory.
        if let manualURL = CandidateBundles.locateManually(named: name, extension: ext, subdirectory: subdirectory) {
            return manualURL
        }

        return nil
    }
}

private enum CandidateBundles {
    private static let resourceBundleNames = [
        "WoWSilicon-swift_WoWSiliconSwift",
        "WoWSilicon_WoWSiliconSwift",
        "WoWSiliconSwift_WoWSiliconSwift"
    ]

    static let all: [Bundle] = {
        var bundles: [Bundle] = []
        var seenPaths = Set<String>()

        func addBundle(_ bundle: Bundle?) {
            guard let bundle else { return }
            let path = bundle.bundlePath
            guard !seenPaths.contains(path) else { return }
            seenPaths.insert(path)
            bundles.append(bundle)
        }

        addBundle(Bundle.main)

        if let resourceURL = Bundle.main.resourceURL {
            if let contents = try? FileManager.default.contentsOfDirectory(at: resourceURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for url in contents where url.pathExtension == "bundle" {
                    addBundle(Bundle(url: url))
                }
            }
        }

        class BundleToken {}
        let finderBundle = Bundle(for: BundleToken.self)
        addBundle(finderBundle)

        for candidate in candidateDirectories(from: finderBundle) + candidateDirectories(from: Bundle.main) {
            for name in resourceBundleNames {
                let bundleURL = candidate.appendingPathComponent("\(name).bundle")
                addBundle(Bundle(url: bundleURL))
            }
        }

        return bundles
    }()

    private static func candidateDirectories(from bundle: Bundle) -> [URL] {
        var urls: [URL] = []
        if let resourceURL = bundle.resourceURL {
            urls.append(resourceURL)
            urls.append(resourceURL.deletingLastPathComponent())
        }
        urls.append(bundle.bundleURL)
        urls.append(bundle.bundleURL.deletingLastPathComponent())
        return urls
    }

    static func locateManually(named name: String, extension ext: String?, subdirectory: String) -> URL? {
        guard let resourceRoot = Bundle.main.resourceURL else { return nil }
        let pathsToTry: [URL] = [
            resourceRoot.appendingPathComponent(subdirectory),
            resourceRoot.appendingPathComponent((subdirectory as NSString).lastPathComponent)
        ]

        let possibleFileNames: [String]
        if let ext, !ext.isEmpty {
            possibleFileNames = ["\(name).\(ext)"]
        } else {
            possibleFileNames = [name]
        }

        for directory in pathsToTry {
            for file in possibleFileNames {
                let candidate = directory.appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
        }

        return nil
    }
}
