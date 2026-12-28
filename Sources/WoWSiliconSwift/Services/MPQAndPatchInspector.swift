import Foundation

/// Read-only MPQ header metadata parsed without extracting or modifying any archive (TS-16).
struct MPQArchiveInfo: Equatable, Sendable {
    let filename: String
    let fileSizeBytes: Int64
    let isValidHeader: Bool
    let isUserDataHeader: Bool
    let formatVersion: UInt16?
    let headerSize: UInt32?
    let archiveSize: UInt32?
    let sectorSizeShift: UInt16?
    let hashTableEntries: UInt32?
    let blockTableEntries: UInt32?
    let errorMessage: String?
}

/// Strictly read-only inspection report for client MPQs, executable fingerprint, and patch state (TS-16).
/// Never writes, extracts, renames, or triggers binary patches on unknown builds.
struct MPQAndPatchInspectionReport: Equatable, Sendable {
    let clientProfileSummary: String
    let patchStatusSummary: String
    let dllsHasBOM: Bool
    let dllsActiveCount: Int
    let dllsWarnings: [String]
    let mpqArchives: [MPQArchiveInfo]
    let isReadOnly: Bool

    func formattedLines() -> [String] {
        var lines: [String] = [
            "Mode: Read-only (zero client writes, no MPQ extraction, no auto-patching)",
            "Client fingerprint: \(clientProfileSummary)",
            "Patch status: \(patchStatusSummary)",
            "dlls.txt: \(dllsActiveCount) active entries\(dllsHasBOM ? " (UTF-8 BOM detected)" : "")"
        ]
        for warning in dllsWarnings {
            lines.append("Warning: \(warning)")
        }
        if mpqArchives.isEmpty {
            lines.append("MPQ archives: none found under Data/")
        } else {
            lines.append("MPQ archives (\(mpqArchives.count)):")
            for archive in mpqArchives {
                if archive.isValidHeader {
                    let versionLabel = archive.formatVersion.map { "v\($0 + 1)" } ?? "unknown"
                    let hashCount = archive.hashTableEntries.map(String.init) ?? "?"
                    let blockCount = archive.blockTableEntries.map(String.init) ?? "?"
                    lines.append("  • \(archive.filename) — \(archive.fileSizeBytes) B, MPQ \(versionLabel), hash=\(hashCount), block=\(blockCount)")
                } else {
                    lines.append("  • \(archive.filename) — INVALID/UNREADABLE (\(archive.errorMessage ?? "bad header"))")
                }
            }
        }
        return lines
    }
}

enum MPQAndPatchInspector {
    /// Bounded header read size (64 bytes covers MPQ v1-v4 headers and user-data headers).
    static let maxHeaderReadBytes = 64
    private static let mpqArchiveMagic: [UInt8] = [0x4D, 0x50, 0x51, 0x1A] // "MPQ\x1A"
    private static let mpqUserDataMagic: [UInt8] = [0x4D, 0x50, 0x51, 0x1B] // "MPQ\x1B"

    /// Parses an MPQ archive header strictly read-only with bounded I/O.
    static func parseMPQHeader(at url: URL, fileManager: FileManager = .default) -> MPQArchiveInfo {
        let filename = url.lastPathComponent
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: 0, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: "Symlink refused"
            )
        }
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink == false else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: 0, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: "Not a regular file"
            )
        }
        let fileSize = Int64(values.fileSize ?? 0)
        guard fileSize >= 32, let handle = try? FileHandle(forReadingFrom: url) else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSize, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: fileSize < 32 ? "Truncated (< 32 B)" : "Unreadable"
            )
        }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxHeaderReadBytes), data.count >= 32 else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSize, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: "Short header read"
            )
        }
        return parseMPQHeaderBytes(filename: filename, fileSizeBytes: fileSize, data: data)
    }

    static func parseMPQHeaderBytes(filename: String, fileSizeBytes: Int64, data: Data) -> MPQArchiveInfo {
        guard data.count >= 32 else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSizeBytes, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: "Truncated header"
            )
        }
        let bytes = Array(data)
        let magic = Array(bytes[0..<4])
        if magic == mpqUserDataMagic {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSizeBytes, isValidHeader: true, isUserDataHeader: true,
                formatVersion: nil, headerSize: readUInt32LE(bytes, offset: 4), archiveSize: nil,
                sectorSizeShift: nil, hashTableEntries: nil, blockTableEntries: nil, errorMessage: nil
            )
        }
        guard magic == mpqArchiveMagic else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSizeBytes, isValidHeader: false, isUserDataHeader: false,
                formatVersion: nil, headerSize: nil, archiveSize: nil, sectorSizeShift: nil,
                hashTableEntries: nil, blockTableEntries: nil, errorMessage: "Invalid MPQ magic"
            )
        }
        let headerSize = readUInt32LE(bytes, offset: 4)
        let archiveSize = readUInt32LE(bytes, offset: 8)
        let formatVersion = readUInt16LE(bytes, offset: 12)
        let sectorSizeShift = readUInt16LE(bytes, offset: 14)
        let hashTableEntries = readUInt32LE(bytes, offset: 24)
        let blockTableEntries = readUInt32LE(bytes, offset: 28)

        guard headerSize >= 32 else {
            return MPQArchiveInfo(
                filename: filename, fileSizeBytes: fileSizeBytes, isValidHeader: false, isUserDataHeader: false,
                formatVersion: formatVersion, headerSize: headerSize, archiveSize: archiveSize,
                sectorSizeShift: sectorSizeShift, hashTableEntries: hashTableEntries,
                blockTableEntries: blockTableEntries, errorMessage: "Invalid headerSize (\(headerSize))"
            )
        }
        return MPQArchiveInfo(
            filename: filename, fileSizeBytes: fileSizeBytes, isValidHeader: true, isUserDataHeader: false,
            formatVersion: formatVersion, headerSize: headerSize, archiveSize: archiveSize,
            sectorSizeShift: sectorSizeShift, hashTableEntries: hashTableEntries,
            blockTableEntries: blockTableEntries, errorMessage: nil
        )
    }

    /// Runs a read-only inspection of `Data/*.mpq`, client fingerprint, `PatchingStatusChecker`, and `dlls.txt`.
    static func inspect(version: GameVersion, isARM64FEX: Bool = BundledWineRuntime.usesFEX(), fileManager: FileManager = .default) -> MPQAndPatchInspectionReport {
        guard let gameURL = version.gameDirectoryURL else {
            return MPQAndPatchInspectionReport(
                clientProfileSummary: "Game path not set",
                patchStatusSummary: "Unavailable",
                dllsHasBOM: false,
                dllsActiveCount: 0,
                dllsWarnings: [],
                mpqArchives: [],
                isReadOnly: true
            )
        }

        let fingerprintSummary: String
        if let exeURL = version.gameExecutableURL, fileManager.fileExists(atPath: exeURL.path) {
            let fp = TurtleClientFingerprint.identify(executableURL: exeURL)
            fingerprintSummary = fp.displayName
        } else {
            fingerprintSummary = "Executable not found"
        }

        let patchStatus = PatchingStatusChecker.evaluateGamePatch(for: version)
        let loaderReport = LoaderDiagnostics.inspect(gameURL: gameURL, isARM64FEX: isARM64FEX, fileManager: fileManager)

        var archives: [MPQArchiveInfo] = []
        let dataDir = gameURL.appendingPathComponent("Data", isDirectory: true)
        if let dirInfo = try? dataDir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
           dirInfo.isDirectory == true, dirInfo.isSymbolicLink == false,
           let items = try? fileManager.contentsOfDirectory(at: dataDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let mpqFiles = items
                .filter { $0.pathExtension.lowercased() == "mpq" }
                .sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
            for file in mpqFiles {
                archives.append(parseMPQHeader(at: file, fileManager: fileManager))
            }
        }

        return MPQAndPatchInspectionReport(
            clientProfileSummary: fingerprintSummary,
            patchStatusSummary: patchStatus.text,
            dllsHasBOM: loaderReport.hasBOM,
            dllsActiveCount: loaderReport.entries.count,
            dllsWarnings: loaderReport.warnings,
            mpqArchives: archives,
            isReadOnly: true
        )
    }

    private static func readUInt16LE(_ bytes: [UInt8], offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
