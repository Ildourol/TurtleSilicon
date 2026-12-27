import Foundation

/// Read-only `dlls.txt` & loader compatibility diagnostics (TS-09).
///
/// Adapted cleanly from MIT `tortoise-mac` `DLLCompatibility.swift` / `DllsTxt.swift` concepts.
/// Never writes to client folders, never enables `VanillaHelpers.dll`, and separates
/// *listed* entries from *file-present* DLLs.
struct LoaderDiagnosticEntry: Equatable, Sendable {
    let rawLine: String
    let normalizedPath: String
    let fileExists: Bool
    let isDuplicate: Bool
    let isUnsafePath: Bool
    let isFEXBlocker: Bool
}

struct LoaderDiagnosticsReport: Equatable, Sendable {
    let hasBOM: Bool
    let hasVanillaFixesExe: Bool
    let hasVfPatcherDLL: Bool
    let hasVanillaHelpersListed: Bool
    let hasVanillaHelpersPresent: Bool
    let commentedEntries: [String]
    let entries: [LoaderDiagnosticEntry]
    let warnings: [String]

    var missingListedEntries: [LoaderDiagnosticEntry] {
        entries.filter { !$0.fileExists && !$0.isUnsafePath }
    }

    var unsafeEntries: [LoaderDiagnosticEntry] {
        entries.filter(\.isUnsafePath)
    }

    var duplicateEntries: [LoaderDiagnosticEntry] {
        entries.filter(\.isDuplicate)
    }
}

enum LoaderDiagnostics {
    // Identification only. Never load a DLL or infer runtime compatibility from a digest.
    static let pins = [
            ("VanillaHelpers.dll", 254976, "1e74ddf6484c23482550d5f9e5f9d291085c4ac538d3b3ed9d87155521841196", "v1.1.2"),
            ("TortoiseCamera.dll", 211968, "34d353635489e5fd736aaef56f2f1e61bc3c242a66870a93167570845b09f254", "supplied build"),
            ("TortoiseCamera.ini", 1698, "e49eb02bb23ff08efeea39239f06812234d408191bac980269d0a789089d7ddf", "v0.3.0-r3 preset")
        ]
    static func companionSummary(in root: URL) -> [String] {
        var lines: [String] = []
        for folder in [root, root.appendingPathComponent("mods")] {
            guard let info = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  info.isDirectory == true, info.isSymbolicLink == false else { continue }
            let prefix = folder == root ? "" : "mods/"
            var found = Set<String>()
            for (name, size, digest, label) in pins {
                let url = folder.appendingPathComponent(name)
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                      values.isRegularFile == true, values.isSymbolicLink == false else { continue }
                found.insert(name)
                let matches = values.fileSize == size && TurtleClientFingerprint.sha256Hex(of: url) == digest
                let status = matches ? label : (name.hasSuffix(".ini") ? "custom or unknown preset" : "unrecognized build")
                lines.append("\(prefix)\(name): \(status)")
            }
            if found.contains("TortoiseCamera.dll") && !found.contains("TortoiseCamera.ini") {
                lines.append("TortoiseCamera.ini not found beside \(prefix)TortoiseCamera.dll")
            }
        }
        return lines
    }

    static let knownFEXBlockers: Set<String> = [
        "vanillahelpers.dll"
    ]

    /// Inspects `gameURL` strictly read-only. Never creates, modifies, or deletes files.
    static func inspect(
        gameURL: URL,
        isARM64FEX: Bool = false,
        fileManager: FileManager = .default
    ) -> LoaderDiagnosticsReport {
        let hasVanillaFixesExe = fileManager.fileExists(atPath: gameURL.appendingPathComponent("VanillaFixes.exe").path)
        let hasVfPatcherDLL = fileManager.fileExists(atPath: gameURL.appendingPathComponent("VfPatcher.dll").path)
        let hasVanillaHelpersPresent = fileManager.fileExists(atPath: gameURL.appendingPathComponent("VanillaHelpers.dll").path)
            || fileManager.fileExists(atPath: gameURL.appendingPathComponent("mods/VanillaHelpers.dll").path)

        var warnings: [String] = []
        let dllsURL = gameURL.appendingPathComponent("dlls.txt")
        guard let rawData = try? Data(contentsOf: dllsURL) else {
            return LoaderDiagnosticsReport(
                hasBOM: false,
                hasVanillaFixesExe: hasVanillaFixesExe,
                hasVfPatcherDLL: hasVfPatcherDLL,
                hasVanillaHelpersListed: false,
                hasVanillaHelpersPresent: hasVanillaHelpersPresent,
                commentedEntries: [],
                entries: [],
                warnings: []
            )
        }

        let hasBOM = rawData.starts(with: [0xEF, 0xBB, 0xBF])
        if hasBOM {
            warnings.append("dlls.txt starts with a UTF-8 BOM, which some Windows loaders fail to parse.")
        }

        let bodyData = hasBOM ? rawData.dropFirst(3) : rawData[...]
        let text = String(data: bodyData, encoding: .utf8)
            ?? String(data: bodyData, encoding: .isoLatin1)
            ?? ""

        var seen: Set<String> = []
        var commented: [String] = []
        var entries: [LoaderDiagnosticEntry] = []
        var vanillaHelpersListed = false

        for rawLine in text.split(whereSeparator: \.isNewline).map(String.init) {
            let line = rawLine.utf8.last == 0x0D ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("#") {
                commented.append(trimmed)
                continue
            }

            let withoutInline = trimmed
                .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? trimmed
            guard !withoutInline.isEmpty else { continue }

            let slashNormalized = withoutInline.replacingOccurrences(of: "\\", with: "/")
            let normalized = slashNormalized.lowercased()
            let unsafe = isUnsafeRelativePath(slashNormalized)
            let duplicate = !seen.insert(normalized).inserted
            let baseName = (normalized as NSString).lastPathComponent
            let fexBlocker = knownFEXBlockers.contains(baseName)
            if fexBlocker {
                vanillaHelpersListed = true
            }

            let exists = !unsafe && fileManager.fileExists(atPath: gameURL.appendingPathComponent(slashNormalized).path)
            entries.append(LoaderDiagnosticEntry(
                rawLine: trimmed,
                normalizedPath: normalized,
                fileExists: exists,
                isDuplicate: duplicate,
                isUnsafePath: unsafe,
                isFEXBlocker: fexBlocker
            ))
        }

        if entries.contains(where: \.isUnsafePath) {
            warnings.append("dlls.txt contains unsafe absolute or parent-directory paths.")
        }
        if entries.contains(where: \.isDuplicate) {
            warnings.append("dlls.txt contains duplicate DLL entries (case-insensitive).")
        }
        if vanillaHelpersListed && isARM64FEX {
            warnings.append("VanillaHelpers.dll has reported FEX startup issues. Only the pinned companion trial permits it. In-game support is unverified.")
        }
        if hasVanillaFixesExe != hasVfPatcherDLL {
            warnings.append("Incomplete VanillaFixes pair detected (expected both VanillaFixes.exe and VfPatcher.dll).")
        }

        return LoaderDiagnosticsReport(
            hasBOM: hasBOM,
            hasVanillaFixesExe: hasVanillaFixesExe,
            hasVfPatcherDLL: hasVfPatcherDLL,
            hasVanillaHelpersListed: vanillaHelpersListed,
            hasVanillaHelpersPresent: hasVanillaHelpersPresent,
            commentedEntries: commented,
            entries: entries,
            warnings: warnings
        )
    }

    static func isUnsafeRelativePath(_ path: String) -> Bool {
        if path.hasPrefix("/") || path.hasPrefix("\\") {
            return true
        }
        // Reject Windows drive-letter paths like C:/foo.dll.
        let bytes = Array(path.utf8)
        if bytes.count >= 2 && bytes[1] == 0x3A { // ':'
            return true
        }
        return path.split(separator: "/").contains("..")
    }
}
