import Foundation

struct ModInfo: Identifiable, Equatable, Sendable {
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
        guard fex else { return nil }
        switch name.lowercased() {
        case "vanillahelpers.dll": return "VanillaHelpers is blocked under FEX pending Turtle client verification."
        case "winerosetta.dll": return "WineRosetta requires the Rosetta runtime."
        default: return nil
        }
    }

    static func loaderSummary(in root: URL, fex: Bool) -> [String] {
        let report = LoaderDiagnostics.inspect(gameURL: root, isARM64FEX: fex)
        var lines = report.entries.enumerated().map { index, entry in
            var flags: [String] = []
            if entry.isUnsafePath { flags.append("unsafe path") }
            else if !entry.fileExists { flags.append("missing") }
            if entry.isDuplicate { flags.append("duplicate") }
            let name = (entry.normalizedPath as NSString).lastPathComponent
            if activationBlock(name, fex: fex) != nil { flags.append("blocked on FEX") }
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
        BundledWineRuntime.usesFEX() ? [] : ["winerosetta.dll"]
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

        return mods.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    static func installMod(from sourceURL: URL, version: GameVersion, supportsDLL: Bool) throws -> ModInfo {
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
        if let reason = activationBlock(name, fex: BundledWineRuntime.usesFEX()) {
            throw ModServiceError.copyFailed(reason)
        }
        if name.caseInsensitiveCompare("VanillaHelpers.dll") == .orderedSame {
            throw ModServiceError.copyFailed("VanillaHelpers must be installed separately in the client root. It is never enabled automatically.")
        }
        if name.caseInsensitiveCompare("TortoiseCamera.dll") == .orderedSame {
            throw ModServiceError.copyFailed("Keep TortoiseCamera.dll and TortoiseCamera.ini together beside WoW.exe. Single-file import is unavailable.")
        }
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
        guard !mod.required else { return mod }
        guard !version.profileKind.isUnknown else { throw ModServiceError.modsNotSupported }
        guard !version.gamePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ModServiceError.gamePathMissing
        }

        let requiredMods = getRequiredMods(for: version)
        var enabledMods = enabledModSet(gamePath: version.gamePath, requiredMods: requiredMods)

        if enabled {
            if let reason = activationBlock(mod.name, fex: BundledWineRuntime.usesFEX()) {
                throw ModServiceError.writeFailed(reason)
            }
            enabledMods.insert(normalizedDllEntry("mods/" + mod.name))
        } else {
            enabledMods.remove(normalizedDllEntry("mods/" + mod.name))
        }

        try writeDllsFile(enabledMods: enabledMods, displayEntries: ["mods/" + mod.name], gamePath: version.gamePath)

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
        case "libsiliconpatch.dll":
            return "Replaces X87 instructions with SSE2 instructions for significant FPS gains."
        case "winerosetta.dll":
            return "Required Wine shim that enables WoW to run under Rosetta on Apple Silicon."
        case "d3d9.dll":
            return "Direct3D 9 wrapper providing compatibility and performance improvements."
        default:
            return "No description available."
        }
    }
}
