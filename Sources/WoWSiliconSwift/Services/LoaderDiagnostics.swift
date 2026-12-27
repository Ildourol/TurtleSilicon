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
            warnings.append("VanillaHelpers.dll is listed in dlls.txt and is a reported FEX launch blocker (ADR-002). Disable it before launching under FEX.")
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
