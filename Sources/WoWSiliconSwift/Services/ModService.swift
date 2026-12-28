import Foundation

struct ModInfo: Identifiable, Equatable, Sendable {
    var isCamera: Bool { name.lowercased() == "tortoisecamera.dll" }
    let id: String
    let name: String
    let path: String
    let enabled: Bool
    let required: Bool
    let size: Int64
    let lastModified: Date
    let description: String

    init(
        id: String,
        name: String,
        path: String,
        enabled: Bool,
        required: Bool,
        size: Int64,
        lastModified: Date,
        description: String
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.enabled = enabled
        self.required = required
        self.size = size
        self.lastModified = lastModified
        self.description = description
    }

    static func == (lhs: ModInfo, rhs: ModInfo) -> Bool {
        lhs.id == rhs.id
    }
}

enum ModServiceError: LocalizedError {
    case gamePathMissing
    case modsNotSupported
    case modsDirectoryMissing(String)
    case invalidModFile(String)
    case protectedMod(String)
    case copyFailed(String)
    case writeFailed(String)
    case deleteFailed(String)

    var errorDescription: String? {
        switch self {
        case .gamePathMissing:
            return "Game path is not set. Configure it before managing mods."
        case .modsNotSupported:
            return "Mods are not supported for this version."
        case .modsDirectoryMissing(let path):
            return "Mods directory not found: \(path)"
        case .invalidModFile(let path):
            return "Only DLL files can be installed as mods: \(path)"
        case .protectedMod(let name):
            return "\(name) is managed by \(AppIdentity.displayName) and cannot be replaced from the Mod Manager."
        case .copyFailed(let reason):
            return reason
        case .writeFailed(let reason):
            return reason
        case .deleteFailed(let reason):
            return reason
        }
    }
}

enum ModService {
    static func activationBlock(_ name: String, fex: Bool) -> String? {
        return nil
    }

    static func loaderSummary(in root: URL, fex: Bool) -> [String] {
        let report = LoaderDiagnostics.inspect(gameURL: root, isARM64FEX: fex)
        var lines = report.entries.enumerated().map { index, entry in
            var flags: [String] = []
            if entry.isUnsafePath { flags.append("unsafe path") }
            else if !entry.fileExists { flags.append("missing") }
            if entry.isDuplicate { flags.append("duplicate") }
            if flags.isEmpty { flags.append("present") }
            return "\(index + 1). \(entry.normalizedPath) - \(flags.joined(separator: ", "))"
        }
        if lines.isEmpty { lines.append("No active DLL entries found.") }
        lines += LoaderDiagnostics.companionSummary(in: root)
        lines += report.warnings
        let active = Set(report.entries.map { ($0.normalizedPath as NSString).lastPathComponent })
        if active.contains("tortoisecamera.dll") && active.contains("unitxp_sp3.dll") {
            lines.append("Camera and UnitXP are both listed. Review respect_unitxp_offsets to avoid duplicate camera offsets.")
        }
        return lines
    }

    private static func getRequiredMods(for version: GameVersion) -> Set<String> {
        var required: Set<String> = BundledWineRuntime.usesFEX() ? [] : ["winerosetta.dll"]
        if version.settings.enableLibSiliconPatch && version.libSiliconPatchSubdirectory != nil {
            required.insert("libsiliconpatch.dll")
        }
        return required
    }

    static func scanMods(version: GameVersion, supportsDLL: Bool) throws -> [ModInfo] {
        guard supportsDLL, !version.profileKind.isUnknown else { throw ModServiceError.modsNotSupported }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let gameURL = version.gameDirectoryURL else {
            throw ModServiceError.gamePathMissing
        }

        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsURL, withIntermediateDirectories: true)

        let requiredMods = getRequiredMods(for: version)
        let enabledMods = enabledModSet(gamePath: version.gamePath, requiredMods: requiredMods)
        let entries = try FileManager.default.contentsOfDirectory(at: modsURL, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey], options: .skipsHiddenFiles)

        var mods: [ModInfo] = []
        for entry in entries {
            let values = try entry.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
            guard values.isRegularFile == true else { continue }
            guard entry.pathExtension.lowercased() == "dll" else { continue }

            let name = entry.lastPathComponent
            let required = requiredMods.contains(name.lowercased())
            let enabled = enabledMods.contains(normalizedDllEntry("mods/" + name))
            let description = descriptionForMod(name)
            let mod = ModInfo(
                id: entry.path,
                name: name,
                path: entry.path,
                enabled: enabled || required,
                required: required,
                size: Int64(values.fileSize ?? 0),
                lastModified: values.contentModificationDate ?? Date.distantPast,
                description: description
            )
            mods.append(mod)
        }

        let camera = gameURL.appendingPathComponent("TortoiseCamera.dll")
        if let info = try? camera.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]),
           info.isRegularFile == true, info.isSymbolicLink == false {
            let folder = gameURL.appendingPathComponent("TortoiseCamera.ini")
            let paired = FileManager.default.fileExists(atPath: folder.path)
            mods.append(ModInfo(id: camera.path, name: camera.lastPathComponent, path: camera.path,
                enabled: enabledMods.contains("tortoisecamera.dll"), required: false,
                size: Int64(info.fileSize ?? 0), lastModified: info.contentModificationDate ?? .distantPast,
                description: paired ? "Client root. Camera settings are managed by the DLL." : "Client root. TortoiseCamera.ini is missing."))
        }

        // Also surface root-level companion/mod DLLs beside WoW.exe (e.g. actioncamera.dll,
        // twow-voice-bridge.dll, nampower.dll, VanillaHelpers.dll, UnitXP_SP3.dll, ClassicAPI.dll, lexara112.dll).
        if let rootEntries = try? FileManager.default.contentsOfDirectory(
            at: gameURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        ) {
            for entry in rootEntries {
                guard entry.pathExtension.lowercased() == "dll" else { continue }
                let lowerName = entry.lastPathComponent.lowercased()
                guard lowerName != "tortoisecamera.dll", !isIgnoredRootDLL(lowerName) else { continue }
                guard let info = try? entry.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]),
                      info.isRegularFile == true, info.isSymbolicLink == false else { continue }
                let name = entry.lastPathComponent
                let required = requiredMods.contains(lowerName)
                let enabled = enabledMods.contains(normalizedDllEntry(name))
                let desc = "Client root. " + descriptionForMod(name)
                mods.append(ModInfo(
                    id: entry.path,
                    name: name,
                    path: entry.path,
                    enabled: enabled || required,
                    required: required,
                    size: Int64(info.fileSize ?? 0),
                    lastModified: info.contentModificationDate ?? Date.distantPast,
                    description: desc
                ))
            }
        }
        return mods.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    static func isRootDLL(_ mod: ModInfo, in gameURL: URL) -> Bool {
        URL(fileURLWithPath: mod.path).deletingLastPathComponent().standardizedFileURL.path
            == gameURL.standardizedFileURL.path
    }

    private static let ignoredRootDLLNames: Set<String> = [
        "fmod.dll", "divxdecoder.dll", "divxtac.dll", "unicows.dll", "d3d9.dll",
        "vfpatcher.dll", "libdllldr.dll", "mtld3d.dll", "dbghelp.dll", "wow_dbghelp.dll",
        "winerosetta.dll", "nvapi.dll"
    ]

    static func isIgnoredRootDLL(_ lowercasedName: String) -> Bool {
        if ignoredRootDLLNames.contains(lowercasedName) { return true }
        return lowercasedName.hasPrefix("d3dx9")
            || lowercasedName.hasPrefix("msvcr")
            || lowercasedName.hasPrefix("msvcp")
            || lowercasedName.hasPrefix("vcruntime")
    }

    static func installMod(from sourceURL: URL, version: GameVersion, supportsDLL: Bool) throws -> ModInfo {
        if let root = version.gameDirectoryURL, try CompanionTrial.active(root) {
            throw ModServiceError.writeFailed("Restore the saved DLL list before changing this trial.")
        }
        guard supportsDLL, !version.profileKind.isUnknown else { throw ModServiceError.modsNotSupported }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let gameURL = version.gameDirectoryURL else {
            throw ModServiceError.gamePathMissing
        }
        guard sourceURL.pathExtension.lowercased() == "dll" else {
            throw ModServiceError.invalidModFile(sourceURL.lastPathComponent)
        }

        let requiredMods = getRequiredMods(for: version)
        let name = sourceURL.lastPathComponent
        guard !requiredMods.contains(name.lowercased()) else {
            throw ModServiceError.protectedMod(name)
        }

        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)
        let destinationURL = modsURL.appendingPathComponent(name, isDirectory: false)

        do {
            try FileManager.default.createDirectory(at: modsURL, withIntermediateDirectories: true)
            if sourceURL.standardizedFileURL != destinationURL.standardizedFileURL {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            }
        } catch {
            throw ModServiceError.copyFailed(error.localizedDescription)
        }

        var enabledMods = enabledModSet(gamePath: version.gamePath, requiredMods: requiredMods)
        enabledMods.insert(normalizedDllEntry("mods/" + name))
        try writeDllsFile(enabledMods: enabledMods, displayEntries: ["mods/" + name], gamePath: version.gamePath)

        let mods = try scanMods(version: version, supportsDLL: supportsDLL)
        if let installed = mods.first(where: { $0.name == name }) {
            return installed
        }

        throw ModServiceError.copyFailed("Installed \(name), but it could not be found in the mods directory.")
    }

    static func setMod(_ mod: ModInfo, enabled: Bool, version: GameVersion) throws -> ModInfo {
        if let root = version.gameDirectoryURL, try CompanionTrial.active(root) {
            throw ModServiceError.writeFailed("Restore the saved DLL list before changing this trial.")
        }
        guard !mod.required else { return mod }
        guard !version.profileKind.isUnknown else { throw ModServiceError.modsNotSupported }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ModServiceError.gamePathMissing
        }

        if mod.name.caseInsensitiveCompare(WowTurboService.moduleFilename) == .orderedSame,
           let root = version.gameDirectoryURL {
            if enabled {
                try WowTurboService.enable(in: root, executableURL: version.gameExecutableURL)
            } else {
                try WowTurboService.disable(in: root)
            }
        } else if mod.isCamera, let root = version.gameDirectoryURL,
           mod.path == root.appendingPathComponent("TortoiseCamera.dll").path {
            try setRootCamera(in: root, enabled: enabled)
        } else {
            let requiredMods = getRequiredMods(for: version)
            var enabledMods = enabledModSet(gamePath: version.gamePath, requiredMods: requiredMods)
            let dllEntry: String
            if let root = version.gameDirectoryURL, isRootDLL(mod, in: root) {
                dllEntry = mod.name
            } else {
                dllEntry = "mods/" + mod.name
            }
            if enabled {
                if mod.isCamera { throw ModServiceError.writeFailed("Use the camera DLL and INI beside WoW.exe.") }
                enabledMods.insert(normalizedDllEntry(dllEntry))
            } else {
                enabledMods.remove(normalizedDllEntry(dllEntry))
            }

            try writeDllsFile(enabledMods: enabledMods, displayEntries: [dllEntry], gamePath: version.gamePath)
        }
        return ModInfo(
            id: mod.id,
            name: mod.name,
            path: mod.path,
            enabled: enabled,
            required: mod.required,
            size: mod.size,
            lastModified: mod.lastModified,
            description: mod.description
        )
    }

    static func delete(mod: ModInfo, version: GameVersion) throws {
        if let root = version.gameDirectoryURL, try CompanionTrial.active(root) {
            throw ModServiceError.writeFailed("Restore the saved DLL list before changing this trial.")
        }
        guard !mod.isCamera else { throw ModServiceError.protectedMod(mod.name) }
        guard !mod.required else { return }
        guard !version.profileKind.isUnknown else { throw ModServiceError.modsNotSupported }
        do {
            try FileManager.default.removeItem(atPath: mod.path)
        } catch {
            throw ModServiceError.deleteFailed(error.localizedDescription)
        }

        let requiredMods = getRequiredMods(for: version)
        var enabledMods = enabledModSet(gamePath: version.gamePath, requiredMods: requiredMods)
        enabledMods.remove(normalizedDllEntry("mods/" + mod.name))
        try writeDllsFile(enabledMods: enabledMods, displayEntries: [], gamePath: version.gamePath)
    }

    // Change only the root loader entry. Never rewrite the camera DLL or its settings.
    private static func setRootCamera(in root: URL, enabled: Bool) throws {
        let fm = FileManager.default
        let url = root.appendingPathComponent("dlls.txt")
        let name = "TortoiseCamera.dll"
        let marker = "# Tortoise disabled: "
        let failure = ModServiceError.writeFailed("Check the camera files and dlls.txt. Use regular files and only one camera entry.")
        for file in [url] + (enabled ? [root.appendingPathComponent(name), root.appendingPathComponent("TortoiseCamera.ini")] : []) {
            if (try? fm.destinationOfSymbolicLink(atPath: file.path)) != nil { throw failure }
            if file == url && !fm.fileExists(atPath: file.path) { continue }
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw failure }
        }
        let exists = fm.fileExists(atPath: url.path)
        let original = exists ? try Data(contentsOf: url) : Data()
        guard !original.starts(with: [0xef, 0xbb, 0xbf]) else { throw failure }
        var result = Data()
        var found = false
        var start = original.startIndex
        while start < original.endIndex {
            let end = original[start...].firstIndex(of: 10).map { $0 + 1 } ?? original.endIndex
            let bytes = original[start..<end]
            let line = String(decoding: bytes, as: UTF8.self)
            let disabled = line.hasPrefix(marker)
            let body = disabled ? String(line.dropFirst(marker.count)) : line
            let entry = normalizedDllEntry(body.trimmingCharacters(in: .newlines))
            if enabled && !disabled && entry.hasSuffix("/tortoisecamera.dll") { throw failure }
            if entry == name.lowercased() {
                if found && enabled { throw failure }
                found = true
                if !enabled { result.append(contentsOf: marker.utf8) }
                result.append(contentsOf: bytes.dropFirst(disabled ? marker.utf8.count : 0))
            } else {
                result.append(contentsOf: bytes)
            }
            start = end
        }
        if enabled && !found {
            let newline = original.range(of: Data([13, 10])) == nil ? "\n" : "\r\n"
            if !result.isEmpty && result.last != 10 { result.append(contentsOf: newline.utf8) }
            result.append(contentsOf: (name + newline).utf8)
        }
        guard original != result else { return }
        if exists {
            guard try Data(contentsOf: url) == original else { throw failure }
            try result.write(to: url, options: .atomic)
        } else {
            try result.write(to: url, options: .withoutOverwriting)
        }
    }

    // MARK: - Helpers

    private static func gameDirectoryURL(from gamePath: String) -> URL {
        let trimmed = gamePath.trimmingCharacters(in: .whitespacesAndNewlines)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDir) {
            return isDir.boolValue ? URL(fileURLWithPath: trimmed, isDirectory: true) : URL(fileURLWithPath: trimmed).deletingLastPathComponent()
        }
        let url = URL(fileURLWithPath: trimmed)
        return url.pathExtension.lowercased() == "exe" ? url.deletingLastPathComponent() : url
    }

    private static func normalizedDllEntry(_ raw: String) -> String {
        let withoutInlineComment = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        return withoutInlineComment
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\\", with: "/")
            .lowercased()
    }

    private static func readDllsFile(at dllsURL: URL) -> (content: String, encoding: String.Encoding)? {
        guard let data = try? Data(contentsOf: dllsURL) else { return nil }
        if let utf8 = String(data: data, encoding: .utf8) {
            return (utf8, .utf8)
        }
        guard let latin1 = String(data: data, encoding: .isoLatin1) else { return nil }
        return (latin1, .isoLatin1)
    }

    private static func enabledModSet(gamePath: String, requiredMods: Set<String>) -> Set<String> {
        let dllsURL = gameDirectoryURL(from: gamePath).appendingPathComponent("dlls.txt")
        var set = Set(requiredMods.map { normalizedDllEntry("mods/" + $0) })
        guard let (content, _) = readDllsFile(at: dllsURL) else {
            return set
        }
        for line in content.components(separatedBy: "\n") {
            let trimmed = (line.hasSuffix("\r") ? String(line.dropLast()) : line)
                .trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let key = normalizedDllEntry(trimmed)
            if !key.isEmpty {
                set.insert(key)
            }
        }
        return set
    }

    /// Updates `dlls.txt` while preserving existing `#` comment lines, inline comments,
    /// blank lines, original line endings (CRLF/LF), text encoding, and DLL load order.
    private static func writeDllsFile(enabledMods: Set<String>, displayEntries: [String], gamePath: String) throws {
        let dllsURL = gameDirectoryURL(from: gamePath).appendingPathComponent("dlls.txt")
        let loaded = readDllsFile(at: dllsURL)
        let existingContent = loaded?.content ?? ""
        let encoding = loaded?.encoding ?? .utf8
        let eol = existingContent.contains("\r\n") ? "\r\n" : "\n"
        var remaining = enabledMods
        var displayByKey: [String: String] = [:]
        for entry in displayEntries {
            displayByKey[normalizedDllEntry(entry)] = entry
        }
        var outputLines: [String] = []
        let rawLines = existingContent.components(separatedBy: "\n")
        // Use utf8 byte check: in Swift "\r\n" is one Character, so hasSuffix("\n") is false for CRLF.
        let hadTrailingNewline = existingContent.utf8.last == 0x0A
        let iterLines = hadTrailingNewline && rawLines.last == "" ? Array(rawLines.dropLast()) : rawLines

        for rawLine in iterLines {
            let hasCR = rawLine.utf8.last == 0x0D
            let body = hasCR ? String(rawLine.dropLast()) : rawLine
            let trimmed = body.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                outputLines.append(rawLine)
                continue
            }
            let key = normalizedDllEntry(body)
            if remaining.remove(key) != nil {
                outputLines.append(rawLine)
            }
        }

        let crSuffix = eol == "\r\n" ? "\r" : ""
        for key in remaining.sorted() {
            let text = displayByKey[key] ?? key
            outputLines.append(text + crSuffix)
        }

        let content = outputLines.isEmpty ? "" : outputLines.joined(separator: "\n") + "\n"
        guard let outputData = content.data(using: encoding) else {
            throw ModServiceError.writeFailed("dlls.txt could not be encoded in its original text encoding.")
        }
        do {
            try outputData.write(to: dllsURL, options: .atomic)
        } catch {
            throw ModServiceError.writeFailed(error.localizedDescription)
        }
    }

    private static func descriptionForMod(_ name: String) -> String {
        switch name.lowercased() {
        case "wow_turbo.dll":
            return "Optional SSE optimization DLL (athei/wow-mods v1.13.3, MIT). Unblocked for manual testing; overlaps UnitXP_SP3, libSiliconPatch, and transmogfix."
        case "libsiliconpatch.dll":
            return "Replaces X87 instructions with SSE2 instructions for FPS gains. Note: loading before nampower.dll may block nampower."
        case "winerosetta.dll":
            return "Required Wine shim that enables WoW to run under Rosetta on Apple Silicon."
        case "d3d9.dll":
            return "Direct3D 9 wrapper providing compatibility and performance improvements."
        case "nampower.dll":
            return "Spell queueing and combat event extensions."
        case "superwowhook.dll":
            return "SuperWoW client hook and addon event extensions."
        case "unitxp_sp3.dll":
            return "Distance, line-of-sight, nameplate range, and camera extensions."
        case "vanillahelpers.dll":
            return "HD texture allocator and Lua helper extensions. Reported FEX startup issues; unblocked for testing."
        case "comfyatmos.dll":
            return "Atmosphere and lighting mod (experimental on Apple Silicon)."
        case "transmogfix.dll":
            return "Transmog coalescing and disk-lookup patch (overlaps wow_turbo.dll)."
        case "twow-voice-bridge.dll":
            return "Proximity voice bridge DLL (audio/UDP 9442/TCP 9444 unverified under Wine/FEX/Rosetta)."
        case "actioncamera.dll":
            return "Action camera DLL (unverified under Wine/Rosetta/FEX; check launch logs if inactive)."
        case "classicapi.dll":
            return "Modern WoW API compatibility layer for 1.12 clients."
        case "lexara112.dll":
            return "Sharp text renderer DLL (use v1.1.0+ on FEX; earlier versions crash under FEX)."
        case "tortoisecamera.dll":
            return "TortoiseCamera DLL. Camera settings are managed by TortoiseCamera.ini."
        default:
            return "No description available."
        }
    }
}
