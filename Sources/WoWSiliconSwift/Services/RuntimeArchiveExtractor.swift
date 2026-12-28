import Darwin
import Foundation

enum RuntimeArchiveExtractorError: LocalizedError, Equatable, Sendable {
    case invalidDescriptor(String)
    case unsupportedArchiveFormat(String)
    case archiveFormatMismatch(expected: String, actual: String)
    case archiveMissing(String)
    case sizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch(expected: String, actual: String)
    case verificationFailed(String)
    case invalidArchive(String)
    case zip64Unsupported
    case entryLimitExceeded(Int)
    case uncompressedSizeLimitExceeded(Int64)
    case compressionRatioExceeded(path: String)
    case unsafeArchiveEntry(String)
    case missingExpectedEntry(String)
    case missingComponent(String)
    case appBundleNotFound(String)
    case mountFailed(String)
    case extractionFailed(String)
    case stagingFailed(String)
    case invalidStage(String)
    case activationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidDescriptor(let reason):
            return "Invalid runtime descriptor: \(reason)"
        case .unsupportedArchiveFormat(let reason):
            return "Unsupported runtime archive format: \(reason)"
        case .archiveFormatMismatch(let expected, let actual):
            return "Runtime archive format mismatch (expected .\(expected), got .\(actual))."
        case .archiveMissing(let path):
            return "Runtime archive is missing or not a regular file: \(path)"
        case .sizeMismatch(let expected, let actual):
            return "Runtime archive size mismatch (expected \(expected) bytes, got \(actual) bytes)."
        case .checksumMismatch(let expected, let actual):
            return "Runtime archive failed SHA-256 verification (expected \(expected), got \(actual))."
        case .verificationFailed(let reason):
            return "Runtime archive verification failed: \(reason)"
        case .invalidArchive(let reason):
            return "Invalid runtime archive: \(reason)"
        case .zip64Unsupported:
            return "ZIP64 runtime archives are not supported by the pure-Swift inspector."
        case .entryLimitExceeded(let maximum):
            return "Runtime archive exceeds the maximum of \(maximum) entries."
        case .uncompressedSizeLimitExceeded(let maximum):
            return "Runtime archive exceeds the maximum uncompressed size of \(maximum) bytes."
        case .compressionRatioExceeded(let path):
            return "Runtime archive entry has an unsafe compression ratio: \(path)"
        case .unsafeArchiveEntry(let reason):
            return "Rejected unsafe runtime archive entry: \(reason)"
        case .missingExpectedEntry(let reason):
            return "Runtime archive is missing expected entries: \(reason)"
        case .missingComponent(let path):
            return "Required runtime component is missing from the upstream archive: \(path)"
        case .appBundleNotFound(let reason):
            return "Could not locate the upstream WoWSilicon application bundle: \(reason)"
        case .mountFailed(let reason):
            return "Failed to mount the runtime disk image safely: \(reason)"
        case .extractionFailed(let reason):
            return "Runtime archive extraction failed: \(reason)"
        case .stagingFailed(let reason):
            return "Runtime staging failed: \(reason)"
        case .invalidStage(let reason):
            return "Extracted runtime failed validation: \(reason)"
        case .activationFailed(let reason):
            return "Failed to activate the extracted runtime: \(reason)"
        }
    }
}

/// Summary of a pure-Swift ZIP central-directory safety inspection.
struct RuntimeZIPInspection: Equatable, Sendable {
    let entryCount: Int
    let totalUncompressedBytes: Int64
    let symlinkCount: Int
    let hasWineDirectory: Bool
    let hasPatchingDirectory: Bool
}

/// Unified verifier/extractor for FEX ZIP and Rosetta DMG runtime archives.
///
/// Security invariants:
/// - Archive byte size and SHA-256 are verified before any extraction or mounting,
///   including offline/local archive installation (never weakened).
/// - ZIP archives are validated in pure Swift (EOCD + central directory + local headers)
///   before invoking `/usr/bin/ditto -x -k`; no upstream application is ever executed.
/// - DMGs are mounted read-only via `RosettaInstaller`, and are always detached on success,
///   error, or cancellation.
/// - Only `Wine/` and `Patching/` (and optional `X87/` for Rosetta) are staged and then
///   validated with `StandardRuntime.verifyStage`.
enum RuntimeArchiveExtractor {
    static let defaultMaxZIPEntries = 50_000
    static let defaultMaxZIPUncompressedBytes: Int64 = 2 * 1024 * 1024 * 1024
    static let maxZIPCompressionRatio = 200.0
    static let compressionRatioThresholdBytes: Int64 = 1_048_576
    static let maxZIPEntryDepth = 64
    static let maxZIPPathBytes = 4_096
    static let maxZIPSymlinkTargetBytes = 4_096
    static let maxZIPCompressedSymlinkBytes = 64 * 1024
    static let maxZIPCentralDirectoryBytes: UInt64 = 128 * 1024 * 1024

    // MARK: - Public API

    /// Verifies an archive against its pinned descriptor, extracts only the required runtime
    /// components into a private 0700 staging directory, validates the final stage, and returns
    /// the verified stage URL. The caller owns the returned stage directory and should activate
    /// it via `StandardRuntime.activate(stage:descriptor:storageBase:)` and clean it up afterward.
    @discardableResult
    static func extract(
        archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        stagingRoot: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let reporter = ExtractionProgressReporter(sink: progress)
        try Task.checkCancellation()
        try validateDescriptorAndArchive(descriptor: descriptor, archiveURL: archiveURL)
        reporter.report(0.02)
        try verifyArchiveStrict(at: archiveURL, descriptor: descriptor, removeOnFailure: false) { fraction in
            reporter.report(0.02 + min(max(fraction, 0), 1) * 0.13)
        }
        try Task.checkCancellation()
        let stage = try await extractVerifiedArchive(
            archiveURL: archiveURL,
            descriptor: descriptor,
            stagingRoot: stagingRoot,
            reporter: reporter
        )
        reporter.report(1.0)
        return stage
    }

    @discardableResult
    static func extract(
        archive: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        stagingRoot: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        try await extract(
            archiveURL: archive,
            descriptor: descriptor,
            stagingRoot: stagingRoot,
            progress: progress
        )
    }

    /// Local/offline archive installation with the same strict descriptor, exact byte size,
    /// SHA-256, ZIP/DMG safety inspection, component staging, and final stage verification.
    /// The user's source archive is never modified or deleted. The verified stage is activated
    /// atomically via `StandardRuntime.activate`; returns the installed runtime root URL.
    @discardableResult
    static func installLocalArchive(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        stagingRoot: URL,
        storageBase: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let reporter = ExtractionProgressReporter(sink: progress)
        try Task.checkCancellation()
        try validateDescriptorAndArchive(descriptor: descriptor, archiveURL: archiveURL)
        reporter.report(0.02)
        try verifyArchiveStrict(at: archiveURL, descriptor: descriptor, removeOnFailure: false) { fraction in
            reporter.report(0.02 + min(max(fraction, 0), 1) * 0.13)
        }
        try Task.checkCancellation()

        let stageDir = try await extractVerifiedArchive(
            archiveURL: archiveURL,
            descriptor: descriptor,
            stagingRoot: stagingRoot,
            reporter: reporter
        )
        let installedRoot = StandardRuntime.installedRoot(
            descriptor: descriptor,
            storageBase: storageBase
        )
        do {
            try Task.checkCancellation()
            reporter.report(0.97)
            try StandardRuntime.activate(
                stage: stageDir,
                descriptor: descriptor,
                storageBase: storageBase
            )
        } catch is CancellationError {
            removeEntryIfExists(stageDir)
            throw CancellationError()
        } catch {
            removeEntryIfExists(stageDir)
            throw RuntimeArchiveExtractorError.activationFailed(error.localizedDescription)
        }
        removeEntryIfExists(stageDir)
        reporter.report(1.0)
        return installedRoot
    }

    @discardableResult
    static func installLocalArchive(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        try await installLocalArchive(
            at: archiveURL,
            descriptor: descriptor,
            stagingRoot: StandardRuntime.stagingRoot(storageBase: storageBase),
            storageBase: storageBase,
            progress: progress
        )
    }

    /// Preflights a local/offline archive with the same strict descriptor check, exact byte
    /// size, and SHA-256 verification used by download and installation paths. Never deletes
    /// or modifies the caller's source archive.
    static func verifyLocalArchive(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor
    ) throws {
        try validateDescriptorAndArchive(descriptor: descriptor, archiveURL: archiveURL)
        try verifyArchiveStrict(at: archiveURL, descriptor: descriptor, removeOnFailure: false)
    }

    // MARK: - Pure-Swift ZIP Inspector

    /// Parses the ZIP End-of-Central-Directory record and every Central Directory + local header
    /// record without subprocesses or app execution. Supports standard ZIP32 and rejects ZIP64
    /// cleanly. Throws `RuntimeArchiveExtractorError` on any unsafe/conflicting/oversized entry.
    @discardableResult
    static func inspectZIPArchive(
        at archiveURL: URL,
        expectedMaxEntries: Int = defaultMaxZIPEntries,
        expectedMaxUncompressedBytes: Int64 = defaultMaxZIPUncompressedBytes
    ) throws -> RuntimeZIPInspection {
        guard expectedMaxEntries > 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive("expectedMaxEntries must be greater than zero.")
        }
        guard expectedMaxUncompressedBytes > 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "expectedMaxUncompressedBytes must be greater than zero."
            )
        }
        guard isRegularFileNoFollowExtractor(archiveURL) else {
            throw RuntimeArchiveExtractorError.archiveMissing(archiveURL.lastPathComponent)
        }
        let fileSize = regularFileSizeExtractor(archiveURL)
        guard fileSize >= 22 else {
            throw RuntimeArchiveExtractorError.invalidArchive("ZIP archive is too small.")
        }

        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: archiveURL)
        } catch {
            throw RuntimeArchiveExtractorError.archiveMissing(archiveURL.lastPathComponent)
        }
        defer { try? handle.close() }
        let reader = ZIPFileReader(handle: handle, fileSize: UInt64(fileSize))

        // Locate the EOCD record within the last 22 + 65,535 bytes.
        let tailLength = Int(min(UInt64(fileSize), UInt64(22 + 65_535)))
        let tailOffset = UInt64(fileSize) - UInt64(tailLength)
        let tailData = try reader.read(at: tailOffset, count: tailLength)
        let tail = [UInt8](tailData)
        var eocdIndex: Int?
        var searchIndex = tail.count - 22
        while searchIndex >= 0 {
            if tail[searchIndex] == 0x50,
               tail[searchIndex + 1] == 0x4B,
               tail[searchIndex + 2] == 0x05,
               tail[searchIndex + 3] == 0x06 {
                let commentLength = Int(leUInt16(tail, at: searchIndex + 20))
                if searchIndex + 22 + commentLength == tail.count {
                    eocdIndex = searchIndex
                    break
                }
            }
            searchIndex -= 1
        }
        guard let eocd = eocdIndex else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "Missing ZIP end-of-central-directory record."
            )
        }

        let diskNumber = leUInt16(tail, at: eocd + 4)
        let cdStartDisk = leUInt16(tail, at: eocd + 6)
        let entriesOnDisk = leUInt16(tail, at: eocd + 8)
        let totalEntries = leUInt16(tail, at: eocd + 10)
        let cdSize32 = leUInt32(tail, at: eocd + 12)
        let cdOffset32 = leUInt32(tail, at: eocd + 16)

        if diskNumber == 0xFFFF || cdStartDisk == 0xFFFF || entriesOnDisk == 0xFFFF ||
            totalEntries == 0xFFFF || cdSize32 == 0xFFFFFFFF || cdOffset32 == 0xFFFFFFFF {
            throw RuntimeArchiveExtractorError.zip64Unsupported
        }
        guard diskNumber == 0, cdStartDisk == 0, entriesOnDisk == totalEntries else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "Multi-disk ZIP archives are not supported."
            )
        }
        guard totalEntries > 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive("ZIP archive contains no entries.")
        }
        guard Int(totalEntries) <= expectedMaxEntries else {
            throw RuntimeArchiveExtractorError.entryLimitExceeded(expectedMaxEntries)
        }

        let cdOffset = UInt64(cdOffset32)
        let cdSize = UInt64(cdSize32)
        let eocdAbsoluteOffset = tailOffset + UInt64(eocd)
        guard cdOffset <= UInt64(fileSize), cdSize <= UInt64(fileSize) - cdOffset else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "ZIP central directory extends past end of file."
            )
        }
        let (cdEnd, cdEndOverflow) = cdOffset.addingReportingOverflow(cdSize)
        guard !cdEndOverflow, cdEnd <= eocdAbsoluteOffset else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "ZIP central directory overlaps the end-of-central-directory record."
            )
        }
        guard cdSize <= maxZIPCentralDirectoryBytes else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "ZIP central directory is unreasonably large."
            )
        }

        let cdData = try reader.read(at: cdOffset, count: Int(cdSize))
        let cd = [UInt8](cdData)

        var cursor = 0
        var entriesByCaseKey: [String: ZIPEntryKind] = [:]
        var entryMetadata: [(path: String, components: [String])] = []
        var directoryPaths = Set<String>()
        var totalUncompressedBytes: Int64 = 0
        var symlinkCount = 0

        for _ in 0..<Int(totalEntries) {
            guard cursor + 46 <= cd.count else {
                throw RuntimeArchiveExtractorError.invalidArchive("Truncated ZIP central directory.")
            }
            guard leUInt32(cd, at: cursor) == 0x02014b50 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Invalid ZIP central directory record signature."
                )
            }

            let versionMadeBy = leUInt16(cd, at: cursor + 4)
            let flags = leUInt16(cd, at: cursor + 8)
            let method = leUInt16(cd, at: cursor + 10)
            let crc32 = leUInt32(cd, at: cursor + 16)
            let compressedSize = leUInt32(cd, at: cursor + 20)
            let uncompressedSize = leUInt32(cd, at: cursor + 24)
            let nameLength = Int(leUInt16(cd, at: cursor + 28))
            let extraLength = Int(leUInt16(cd, at: cursor + 30))
            let commentLength = Int(leUInt16(cd, at: cursor + 32))
            let diskStart = leUInt16(cd, at: cursor + 34)
            let externalAttributes = leUInt32(cd, at: cursor + 38)
            let localHeaderOffset32 = leUInt32(cd, at: cursor + 42)
            cursor += 46

            guard nameLength > 0 else {
                throw RuntimeArchiveExtractorError.invalidArchive("ZIP entry has an empty name.")
            }
            let variableLength = nameLength + extraLength + commentLength
            guard cursor + variableLength <= cd.count else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP central directory entry extends past its bounds."
                )
            }
            let nameBytes = Array(cd[cursor..<(cursor + nameLength)])
            let extraStart = cursor + nameLength
            let extraBytes = Array(cd[extraStart..<(extraStart + extraLength)])
            cursor += variableLength

            if (flags & 0x0001) != 0 || (flags & 0x0040) != 0 {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Encrypted ZIP entries are not allowed."
                )
            }
            if compressedSize == 0xFFFFFFFF || uncompressedSize == 0xFFFFFFFF ||
                localHeaderOffset32 == 0xFFFFFFFF || diskStart == 0xFFFF {
                throw RuntimeArchiveExtractorError.zip64Unsupported
            }
            if containsZIP64Extra(extraBytes) {
                throw RuntimeArchiveExtractorError.zip64Unsupported
            }
            guard diskStart == 0 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Multi-disk ZIP entries are not supported."
                )
            }
            guard method == 0 || method == 8 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Unsupported ZIP compression method \(method)."
                )
            }
            guard let rawName = String(bytes: nameBytes, encoding: .utf8) else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "ZIP entry name is not valid UTF-8."
                )
            }
            let parsedName = try parseZIPEntryName(rawName)
            let normalizedPath = parsedName.path
            let caseKey = normalizedPath.lowercased()
            guard entriesByCaseKey[caseKey] == nil else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Duplicate or conflicting ZIP entry: \(normalizedPath)"
                )
            }

            let hostOS = UInt8(versionMadeBy >> 8)
            let rawUnixMode = externalAttributes >> 16
            let unixMode: UInt32 = (hostOS == 3 || hostOS == 19 || rawUnixMode != 0)
                ? rawUnixMode
                : 0
            if (unixMode & 0o6000) != 0 {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "ZIP entry has setuid/setgid bits: \(normalizedPath)"
                )
            }

            let typeBits = unixMode & 0xF000
            let kind: ZIPEntryKind
            if typeBits == 0 {
                kind = parsedName.trailingSlash ? .directory : .regular
            } else if typeBits == 0x4000 {
                kind = .directory
            } else if typeBits == 0x8000 {
                guard !parsedName.trailingSlash else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Regular file ZIP entry ends with '/': \(normalizedPath)"
                    )
                }
                kind = .regular
            } else if typeBits == 0xA000 {
                guard !parsedName.trailingSlash else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Symlink ZIP entry ends with '/': \(normalizedPath)"
                    )
                }
                kind = .symlink
            } else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Special ZIP entry type (FIFO/device/socket) is not allowed: \(normalizedPath)"
                )
            }

            // Validate the corresponding local file header and data bounds.
            let localOffset = UInt64(localHeaderOffset32)
            guard localOffset <= UInt64(fileSize) else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP local header offset is past end of file: \(normalizedPath)"
                )
            }
            let localHeaderBytes = [UInt8](try reader.read(at: localOffset, count: 30))
            guard leUInt32(localHeaderBytes, at: 0) == 0x04034b50 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Invalid ZIP local file header signature: \(normalizedPath)"
                )
            }
            let localFlags = leUInt16(localHeaderBytes, at: 6)
            let localMethod = leUInt16(localHeaderBytes, at: 8)
            let localCRC = leUInt32(localHeaderBytes, at: 14)
            let localCompressedSize = leUInt32(localHeaderBytes, at: 18)
            let localUncompressedSize = leUInt32(localHeaderBytes, at: 22)
            let localNameLength = Int(leUInt16(localHeaderBytes, at: 26))
            let localExtraLength = Int(leUInt16(localHeaderBytes, at: 28))

            if (localFlags & 0x0001) != 0 || (localFlags & 0x0040) != 0 {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Encrypted ZIP local header: \(normalizedPath)"
                )
            }
            guard localMethod == method else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP local header compression method mismatch: \(normalizedPath)"
                )
            }
            guard localNameLength == nameLength else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP local header name length mismatch: \(normalizedPath)"
                )
            }
            if localCompressedSize == 0xFFFFFFFF || localUncompressedSize == 0xFFFFFFFF {
                throw RuntimeArchiveExtractorError.zip64Unsupported
            }
            let localVariableLength = localNameLength + localExtraLength
            let localVariableBytes: [UInt8]
            if localVariableLength > 0 {
                let localVariableData = try reader.read(
                    at: localOffset + 30,
                    count: localVariableLength
                )
                localVariableBytes = [UInt8](localVariableData)
            } else {
                localVariableBytes = []
            }
            guard Array(localVariableBytes.prefix(localNameLength)) == nameBytes else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP local header filename mismatch: \(normalizedPath)"
                )
            }
            if (flags & 0x0008) == 0 {
                guard localCRC == crc32,
                      localCompressedSize == compressedSize,
                      localUncompressedSize == uncompressedSize else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "ZIP local header metadata mismatch: \(normalizedPath)"
                    )
                }
            } else {
                if localCRC != 0, localCRC != crc32 {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "ZIP local header CRC mismatch: \(normalizedPath)"
                    )
                }
                if localCompressedSize != 0, localCompressedSize != compressedSize {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "ZIP local header compressed size mismatch: \(normalizedPath)"
                    )
                }
                if localUncompressedSize != 0, localUncompressedSize != uncompressedSize {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "ZIP local header uncompressed size mismatch: \(normalizedPath)"
                    )
                }
            }

            let (dataOffset, dataOffsetOverflow) = (localOffset + 30)
                .addingReportingOverflow(UInt64(localVariableLength))
            guard !dataOffsetOverflow else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP local header offset overflow: \(normalizedPath)"
                )
            }
            let (dataEnd, dataEndOverflow) = dataOffset
                .addingReportingOverflow(UInt64(compressedSize))
            guard !dataEndOverflow, dataEnd <= cdOffset else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP entry data extends outside the local data area: \(normalizedPath)"
                )
            }

            let uncompressed64 = Int64(uncompressedSize)
            let compressed64 = Int64(compressedSize)
            if method == 0 && kind != .directory && compressedSize != uncompressedSize {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Stored ZIP entry has mismatched compressed/uncompressed sizes: \(normalizedPath)"
                )
            }
            if kind != .directory {
                if uncompressed64 > compressionRatioThresholdBytes {
                    guard compressed64 > 0,
                          Double(uncompressed64) / Double(compressed64) <= maxZIPCompressionRatio else {
                        throw RuntimeArchiveExtractorError.compressionRatioExceeded(
                            path: normalizedPath
                        )
                    }
                } else if compressed64 == 0 && uncompressed64 > 0 {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "ZIP entry has zero compressed size with nonzero data: \(normalizedPath)"
                    )
                }
            } else if uncompressed64 != 0 {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "ZIP directory entry has nonzero uncompressed size: \(normalizedPath)"
                )
            }

            let (newTotal, totalOverflow) = totalUncompressedBytes
                .addingReportingOverflow(uncompressed64)
            if totalOverflow || newTotal > expectedMaxUncompressedBytes {
                throw RuntimeArchiveExtractorError.uncompressedSizeLimitExceeded(
                    expectedMaxUncompressedBytes
                )
            }
            totalUncompressedBytes = newTotal

            if kind == .symlink {
                symlinkCount += 1
                guard uncompressed64 > 0,
                      uncompressed64 <= Int64(maxZIPSymlinkTargetBytes),
                      compressed64 > 0,
                      compressed64 <= Int64(maxZIPCompressedSymlinkBytes) else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Symlink target size is invalid: \(normalizedPath)"
                    )
                }
                let compressedData = try reader.read(
                    at: dataOffset,
                    count: Int(compressedSize)
                )
                let targetData: Data
                if method == 0 {
                    guard compressedData.count == Int(uncompressedSize) else {
                        throw RuntimeArchiveExtractorError.invalidArchive(
                            "Stored symlink target size mismatch: \(normalizedPath)"
                        )
                    }
                    targetData = compressedData
                } else {
                    targetData = try inflateRawDeflate(
                        [UInt8](compressedData),
                        expectedOutputSize: Int(uncompressedSize),
                        maxOutputSize: maxZIPSymlinkTargetBytes
                    )
                }
                guard let target = String(data: targetData, encoding: .utf8) else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Symlink target is not valid UTF-8: \(normalizedPath)"
                    )
                }
                try validateSymlinkTarget(target, at: normalizedPath)
            }

            entriesByCaseKey[caseKey] = kind
            entryMetadata.append((path: normalizedPath, components: parsedName.components))
            if parsedName.components.count > 1 {
                for componentCount in 1..<parsedName.components.count {
                    directoryPaths.insert(
                        parsedName.components[0..<componentCount].joined(separator: "/")
                    )
                }
            }
            if kind == .directory {
                directoryPaths.insert(normalizedPath)
            }
        }

        guard cursor == cd.count else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "ZIP central directory contains trailing bytes."
            )
        }
        guard entriesByCaseKey.count == Int(totalEntries) else {
            throw RuntimeArchiveExtractorError.invalidArchive("ZIP entry count mismatch.")
        }

        // Detect file/symlink entries that conflict with a parent path used by another entry.
        for entry in entryMetadata where entry.components.count > 1 {
            for componentCount in 1..<entry.components.count {
                let prefixKey = entry.components[0..<componentCount]
                    .joined(separator: "/")
                    .lowercased()
                if let prefixKind = entriesByCaseKey[prefixKey], prefixKind != .directory {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "ZIP entry '\(entry.path)' conflicts with a non-directory parent path."
                    )
                }
            }
        }

        let hasWineDirectory = directoryPaths.contains { path in
            path == "Contents/Resources/Wine" || path.hasSuffix("/Contents/Resources/Wine")
        }
        let hasPatchingDirectory = directoryPaths.contains { path in
            path == "Patching" || path.hasSuffix("/Patching")
        }
        guard hasWineDirectory, hasPatchingDirectory else {
            throw RuntimeArchiveExtractorError.missingExpectedEntry(
                "ZIP must contain Contents/Resources/Wine/ and Patching/ directories."
            )
        }

        return RuntimeZIPInspection(
            entryCount: entriesByCaseKey.count,
            totalUncompressedBytes: totalUncompressedBytes,
            symlinkCount: symlinkCount,
            hasWineDirectory: hasWineDirectory,
            hasPatchingDirectory: hasPatchingDirectory
        )
    }

    // MARK: - Unified Extraction Core

    private static func validateDescriptorAndArchive(
        descriptor: StandardRuntime.RuntimeDescriptor,
        archiveURL: URL
    ) throws {
        do {
            try RuntimeDownloader.validateDescriptor(descriptor)
        } catch let error as RuntimeDownloaderError {
            switch error {
            case .invalidDescriptor(let reason):
                throw RuntimeArchiveExtractorError.invalidDescriptor(reason)
            default:
                throw RuntimeArchiveExtractorError.invalidDescriptor(error.localizedDescription)
            }
        }
        guard archiveURL.isFileURL else {
            throw RuntimeArchiveExtractorError.invalidDescriptor(
                "Runtime archive must be a local file URL."
            )
        }
        let expectedExtension = descriptor.archiveFormat.rawValue.lowercased()
        let actualExtension = archiveURL.pathExtension.lowercased()
        guard actualExtension == expectedExtension else {
            throw RuntimeArchiveExtractorError.archiveFormatMismatch(
                expected: expectedExtension,
                actual: actualExtension
            )
        }
    }

    private static func verifyArchiveStrict(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        removeOnFailure: Bool,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        do {
            try RuntimeDownloader.verifyArchive(
                at: archiveURL,
                descriptor: descriptor,
                removeOnFailure: removeOnFailure,
                progress: progress
            )
        } catch let error as RuntimeDownloaderError {
            switch error {
            case .sizeMismatch(let expected, let actual):
                throw RuntimeArchiveExtractorError.sizeMismatch(expected: expected, actual: actual)
            case .checksumMismatch(let expected, let actual):
                throw RuntimeArchiveExtractorError.checksumMismatch(expected: expected, actual: actual)
            case .archiveMissing(let path):
                throw RuntimeArchiveExtractorError.archiveMissing(path)
            case .invalidDescriptor(let reason):
                throw RuntimeArchiveExtractorError.invalidDescriptor(reason)
            default:
                throw RuntimeArchiveExtractorError.verificationFailed(error.localizedDescription)
            }
        }
    }

    private static func extractVerifiedArchive(
        archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        stagingRoot: URL,
        reporter: ExtractionProgressReporter
    ) async throws -> URL {
        let safeStagingRoot: URL
        do {
            safeStagingRoot = try RosettaInstaller.prepareStagingRoot(stagingRoot)
        } catch let error as RosettaInstallerError {
            throw mapRosettaError(error)
        } catch {
            throw RuntimeArchiveExtractorError.stagingFailed(error.localizedDescription)
        }

        var createdWorkDir: URL?
        let workDir: URL
        let stageDir: URL
        do {
            let newWorkDir = try createPrivateDirectory(
                parent: safeStagingRoot,
                name: "extract-work-\(UUID().uuidString)"
            )
            createdWorkDir = newWorkDir
            workDir = newWorkDir
            stageDir = try createPrivateDirectory(
                parent: safeStagingRoot,
                name: "stage-\(UUID().uuidString)"
            )
        } catch let error as RuntimeArchiveExtractorError {
            if let createdWorkDir {
                removeEntryIfExists(createdWorkDir)
            }
            throw error
        } catch {
            if let createdWorkDir {
                removeEntryIfExists(createdWorkDir)
            }
            throw RuntimeArchiveExtractorError.stagingFailed(error.localizedDescription)
        }

        do {
            try Task.checkCancellation()
            switch descriptor.archiveFormat {
            case .zip:
                try await extractZIP(
                    archiveURL: archiveURL,
                    descriptor: descriptor,
                    workDir: workDir,
                    stageDir: stageDir,
                    reporter: reporter
                )
            case .dmg:
                try await extractDMG(
                    archiveURL: archiveURL,
                    descriptor: descriptor,
                    workDir: workDir,
                    stageDir: stageDir,
                    reporter: reporter
                )
            }
            try Task.checkCancellation()
            reporter.report(0.93)
            do {
                try StandardRuntime.verifyStage(stageDir, descriptor: descriptor)
            } catch {
                throw RuntimeArchiveExtractorError.invalidStage(error.localizedDescription)
            }
            removeEntryIfExists(workDir)
            reporter.report(0.96)
            return stageDir
        } catch {
            removeEntryIfExists(workDir)
            removeEntryIfExists(stageDir)
            throw error
        }
    }

    // MARK: - FEX ZIP Extraction

    private static func extractZIP(
        archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        workDir: URL,
        stageDir: URL,
        reporter: ExtractionProgressReporter
    ) async throws {
        // Pure-Swift safety inspection must pass before ditto is ever invoked.
        let inspection = try inspectZIPArchive(at: archiveURL)
        guard inspection.hasWineDirectory, inspection.hasPatchingDirectory else {
            throw RuntimeArchiveExtractorError.missingExpectedEntry(
                "ZIP must contain Contents/Resources/Wine/ and Patching/ directories."
            )
        }
        reporter.report(0.18)
        try Task.checkCancellation()

        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/ditto") else {
            throw RuntimeArchiveExtractorError.extractionFailed("/usr/bin/ditto is unavailable.")
        }
        let unpackedDir = try createPrivateDirectory(parent: workDir, name: "unpacked")

        let result: ProcessRunResult
        do {
            result = try await runProcessAsync(
                executablePath: "/usr/bin/ditto",
                arguments: ["-x", "-k", archiveURL.path, unpackedDir.path],
                timeout: 600,
                maximumOutputBytes: 64 * 1024
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ProcessRunnerError {
            throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
        } catch {
            throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
        }
        try Task.checkCancellation()
        guard result.exitCode == 0 else {
            let output = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            throw RuntimeArchiveExtractorError.extractionFailed(
                output.isEmpty
                    ? "/usr/bin/ditto exited with status \(result.exitCode)."
                    : output
            )
        }
        reporter.report(0.30)

        let appURL: URL
        do {
            appURL = try RosettaInstaller.locateUpstreamAppBundle(in: unpackedDir)
        } catch let error as RosettaInstallerError {
            throw mapRosettaError(error)
        }
        let resourcesURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try ensureRealDirectory(resourcesURL, label: "Contents/Resources")
        let wineSource = resourcesURL.appendingPathComponent("Wine", isDirectory: true)
        try ensureRealDirectory(wineSource, label: "Contents/Resources/Wine")

        let patchingSource: URL
        do {
            patchingSource = try RosettaInstaller.locatePatchingDirectory(in: resourcesURL)
        } catch let error as RosettaInstallerError {
            throw mapRosettaError(error)
        }

        // Copy ONLY Wine/ and filtered FEX Patching/ components; never copy the upstream .app.
        do {
            try RosettaInstaller.copyDirectorySafely(
                from: wineSource,
                to: stageDir.appendingPathComponent("Wine", isDirectory: true)
            ) { fraction in
                reporter.report(0.30 + min(max(fraction, 0), 1) * 0.35)
            }
        } catch let error as RosettaInstallerError {
            throw mapRosettaError(error)
        } catch {
            throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
        }
        try Task.checkCancellation()
        reporter.report(0.66)

        let filteredPatchingRoot = try createPrivateDirectory(
            parent: workDir,
            name: "patching-filtered"
        )
        try prepareFilteredFEXPatchingSource(
            from: patchingSource,
            requiredPins: descriptor.requiredPatchingFiles,
            into: filteredPatchingRoot
        )
        do {
            try RosettaInstaller.copyDirectorySafely(
                from: filteredPatchingRoot,
                to: stageDir.appendingPathComponent("Patching", isDirectory: true)
            ) { fraction in
                reporter.report(0.66 + min(max(fraction, 0), 1) * 0.24)
            }
        } catch let error as RosettaInstallerError {
            throw mapRosettaError(error)
        } catch {
            throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
        }
        try Task.checkCancellation()
        reporter.report(0.91)
    }

    private static func prepareFilteredFEXPatchingSource(
        from patchingSource: URL,
        requiredPins: [StandardRuntime.FilePin],
        into filteredRoot: URL
    ) throws {
        guard !requiredPins.isEmpty else {
            throw RuntimeArchiveExtractorError.missingComponent("Patching/ required components")
        }

        var copiedRelativePaths = Set<String>()
        var licenseCandidateDirectories = Set<String>()

        for pin in requiredPins {
            let relativePath = pin.relativePath
            guard StandardRuntime.isSafeRelativePath(relativePath) else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Invalid required Patching path '\(relativePath)'."
                )
            }
            let sourceURL = patchingSource.appendingPathComponent(relativePath, isDirectory: false)
            try copyFilteredRegularFile(
                from: sourceURL,
                relativePath: relativePath,
                to: filteredRoot
            )
            copiedRelativePaths.insert(relativePath)

            licenseCandidateDirectories.insert("")
            let components = relativePath.split(separator: "/").map(String.init)
            if components.count > 1 {
                for count in 1..<components.count {
                    licenseCandidateDirectories.insert(
                        components[0..<count].joined(separator: "/")
                    )
                }
            }
        }

        // Include LICENSE/COPYING/NOTICE files next to required components or their parent dirs.
        for directoryRelativePath in licenseCandidateDirectories.sorted() {
            let directoryURL = directoryRelativePath.isEmpty
                ? patchingSource
                : patchingSource.appendingPathComponent(directoryRelativePath, isDirectory: true)
            if !directoryRelativePath.isEmpty {
                guard isRealDirectoryExtractor(directoryURL) else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Patching directory is not a real directory: \(directoryRelativePath)"
                    )
                }
            } else {
                guard isRealDirectoryExtractor(directoryURL) else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Patching/ source is not a real directory."
                    )
                }
            }

            let names: [String]
            do {
                names = try FileManager.default
                    .contentsOfDirectory(atPath: directoryURL.path)
                    .sorted()
            } catch {
                throw RuntimeArchiveExtractorError.extractionFailed(
                    "Could not enumerate Patching/\(directoryRelativePath): \(error.localizedDescription)"
                )
            }
            for name in names where isLicenseFilename(name) {
                let relativePath = directoryRelativePath.isEmpty
                    ? name
                    : "\(directoryRelativePath)/\(name)"
                if copiedRelativePaths.contains(relativePath) {
                    continue
                }
                guard StandardRuntime.isSafeRelativePath(relativePath) else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Invalid sibling Patching path '\(relativePath)'."
                    )
                }
                let sourceURL = directoryURL.appendingPathComponent(name, isDirectory: false)
                try copyFilteredRegularFile(
                    from: sourceURL,
                    relativePath: relativePath,
                    to: filteredRoot
                )
                copiedRelativePaths.insert(relativePath)
            }
        }

        guard !copiedRelativePaths.isEmpty else {
            throw RuntimeArchiveExtractorError.missingComponent("Patching/")
        }
    }

    private static func copyFilteredRegularFile(
        from sourceURL: URL,
        relativePath: String,
        to root: URL
    ) throws {
        var statBuffer = stat()
        guard lstat(sourceURL.path, &statBuffer) == 0 else {
            throw RuntimeArchiveExtractorError.missingComponent("Patching/\(relativePath)")
        }
        let mode = Int32(statBuffer.st_mode)
        let fileType = mode & Int32(S_IFMT)
        guard fileType == Int32(S_IFREG) else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Required Patching component is not a regular file or is a symlink: \(relativePath)"
            )
        }
        guard (mode & Int32(0o6000)) == 0 else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Required Patching component has setuid/setgid bits: \(relativePath)"
            )
        }
        let sanitizedPermissions = (Int(statBuffer.st_mode) & 0o755) | 0o200
        let destinationURL = root.appendingPathComponent(relativePath, isDirectory: false)
        do {
            try FileManager.default.createDirectory(
                at: destinationURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw RuntimeArchiveExtractorError.stagingFailed(
                "Could not create filtered Patching directory: \(error.localizedDescription)"
            )
        }
        guard FileManager.default.createFile(
            atPath: destinationURL.path,
            contents: nil,
            attributes: [.posixPermissions: sanitizedPermissions]
        ) else {
            throw RuntimeArchiveExtractorError.stagingFailed(
                "Could not create filtered Patching file '\(relativePath)'."
            )
        }
        guard let reader = try? FileHandle(forReadingFrom: sourceURL),
              let writer = try? FileHandle(forWritingTo: destinationURL) else {
            throw RuntimeArchiveExtractorError.stagingFailed(
                "Could not open file streams for '\(relativePath)'."
            )
        }
        defer {
            try? reader.close()
            try? writer.close()
        }

        let chunkSize = 128 * 1024
        do {
            while let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty {
                try Task.checkCancellation()
                try writer.write(contentsOf: chunk)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RuntimeArchiveExtractorError.extractionFailed(
                "Failed copying Patching/\(relativePath): \(error.localizedDescription)"
            )
        }
        try? FileManager.default.setAttributes(
            [.posixPermissions: sanitizedPermissions],
            ofItemAtPath: destinationURL.path
        )
    }

    private static func isLicenseFilename(_ name: String) -> Bool {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\0") else {
            return false
        }
        let upper = name.uppercased()
        return upper.contains("LICENSE") || upper.contains("COPYING") || upper.contains("NOTICE")
    }

    // MARK: - Rosetta DMG Extraction

    private static func extractDMG(
        archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        workDir: URL,
        stageDir: URL,
        reporter: ExtractionProgressReporter
    ) async throws {
        _ = descriptor
        let mountPoint = try createPrivateDirectory(parent: workDir, name: "mount")
        reporter.report(0.16)
        var mountedVolume: RosettaInstaller.MountedVolume?

        do {
            let volume: RosettaInstaller.MountedVolume
            do {
                volume = try await RosettaInstaller.mountDMGReadOnly(
                    dmgURL: archiveURL,
                    mountPoint: mountPoint
                )
            } catch let error as RosettaInstallerError {
                throw mapRosettaError(error)
            }
            mountedVolume = volume
            try Task.checkCancellation()
            reporter.report(0.28)

            let appURL: URL
            do {
                appURL = try RosettaInstaller.locateUpstreamAppBundle(in: volume.mountPoint)
            } catch let error as RosettaInstallerError {
                throw mapRosettaError(error)
            }
            let resourcesURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
            try ensureRealDirectory(resourcesURL, label: "Contents/Resources")
            let wineSource = resourcesURL.appendingPathComponent("Wine", isDirectory: true)
            try ensureRealDirectory(wineSource, label: "Contents/Resources/Wine")

            let patchingSource: URL
            do {
                patchingSource = try RosettaInstaller.locatePatchingDirectory(in: resourcesURL)
            } catch let error as RosettaInstallerError {
                throw mapRosettaError(error)
            }

            let x87Source = resourcesURL.appendingPathComponent("X87", isDirectory: true)
            let hasX87: Bool
            if let x87Type = lstatFileTypeExtractor(x87Source) {
                if x87Type == Int32(S_IFLNK) {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Contents/Resources/X87 must not be a symbolic link."
                    )
                }
                guard x87Type == Int32(S_IFDIR) else {
                    throw RuntimeArchiveExtractorError.missingComponent("Contents/Resources/X87")
                }
                hasX87 = true
            } else {
                hasX87 = false
            }

            do {
                try RosettaInstaller.copyDirectorySafely(
                    from: wineSource,
                    to: stageDir.appendingPathComponent("Wine", isDirectory: true)
                ) { fraction in
                    reporter.report(0.28 + min(max(fraction, 0), 1) * 0.32)
                }
            } catch let error as RosettaInstallerError {
                throw mapRosettaError(error)
            } catch {
                throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
            }
            try Task.checkCancellation()

            do {
                try RosettaInstaller.copyDirectorySafely(
                    from: patchingSource,
                    to: stageDir.appendingPathComponent("Patching", isDirectory: true)
                ) { fraction in
                    reporter.report(0.60 + min(max(fraction, 0), 1) * 0.24)
                }
            } catch let error as RosettaInstallerError {
                throw mapRosettaError(error)
            } catch {
                throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
            }
            try Task.checkCancellation()

            if hasX87 {
                do {
                    try RosettaInstaller.copyDirectorySafely(
                        from: x87Source,
                        to: stageDir.appendingPathComponent("X87", isDirectory: true)
                    ) { fraction in
                        reporter.report(0.84 + min(max(fraction, 0), 1) * 0.08)
                    }
                } catch let error as RosettaInstallerError {
                    throw mapRosettaError(error)
                } catch {
                    throw RuntimeArchiveExtractorError.extractionFailed(error.localizedDescription)
                }
                try Task.checkCancellation()
            }
            reporter.report(0.92)

            // Unmount as soon as staging is complete and before validation.
            if let volumeToDetach = mountedVolume {
                mountedVolume = nil
                await RosettaInstaller.detachDMG(volume: volumeToDetach)
            }
        } catch {
            if let volumeToDetach = mountedVolume {
                await RosettaInstaller.detachDMG(volume: volumeToDetach)
            }
            throw error
        }
    }

    // MARK: - Error Mapping & Filesystem Helpers

    private static func mapRosettaError(_ error: RosettaInstallerError) -> RuntimeArchiveExtractorError {
        switch error {
        case .unsafeArchiveEntry(let reason):
            return .unsafeArchiveEntry(reason)
        case .missingComponent(let path):
            return .missingComponent(path)
        case .appBundleNotFound(let reason):
            return .appBundleNotFound(reason)
        case .mountFailed(let reason):
            return .mountFailed(reason)
        case .invalidStagingRoot(let reason):
            return .stagingFailed(reason)
        default:
            return .extractionFailed(error.localizedDescription)
        }
    }

    private static func createPrivateDirectory(parent: URL, name: String) throws -> URL {
        let directory = parent.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw RuntimeArchiveExtractorError.stagingFailed(
                "Could not create staging directory '\(name)': \(error.localizedDescription)"
            )
        }
        return directory
    }

    private static func removeEntryIfExists(_ url: URL) {
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0 else { return }
        let type = Int32(statBuffer.st_mode) & Int32(S_IFMT)
        if type == Int32(S_IFBLK) || type == Int32(S_IFCHR) ||
            type == Int32(S_IFIFO) || type == Int32(S_IFSOCK) {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }

    private static func ensureRealDirectory(_ url: URL, label: String) throws {
        if let type = lstatFileTypeExtractor(url) {
            if type == Int32(S_IFLNK) {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "\(label) must not be a symbolic link."
                )
            }
            if type == Int32(S_IFDIR) {
                return
            }
        }
        throw RuntimeArchiveExtractorError.missingComponent(label)
    }

    private static func lstatFileTypeExtractor(_ url: URL) -> Int32? {
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0 else { return nil }
        return Int32(statBuffer.st_mode) & Int32(S_IFMT)
    }

    private static func isRegularFileNoFollowExtractor(_ url: URL) -> Bool {
        lstatFileTypeExtractor(url) == Int32(S_IFREG)
    }

    private static func isRealDirectoryExtractor(_ url: URL) -> Bool {
        lstatFileTypeExtractor(url) == Int32(S_IFDIR)
    }

    private static func regularFileSizeExtractor(_ url: URL) -> Int64 {
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0,
              (Int32(statBuffer.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else {
            return 0
        }
        return Int64(statBuffer.st_size)
    }

    // MARK: - ZIP Record Name / Symlink Validation

    private static func parseZIPEntryName(
        _ raw: String
    ) throws -> (path: String, components: [String], trailingSlash: Bool) {
        guard !raw.isEmpty else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry("Empty ZIP entry name.")
        }
        guard !raw.contains("\0") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry name contains a NUL byte."
            )
        }
        guard !raw.contains("\\") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry name contains a backslash: \(raw)"
            )
        }
        guard !raw.hasPrefix("/") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Absolute ZIP entry path is not allowed: \(raw)"
            )
        }
        guard !raw.contains(":") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry name contains a drive letter or colon: \(raw)"
            )
        }
        guard raw.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry name contains control characters."
            )
        }
        guard raw.utf8.count <= maxZIPPathBytes else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry path is too long."
            )
        }

        let trailingSlash = raw.hasSuffix("/")
        let trimmed = trailingSlash ? String(raw.dropLast()) : raw
        guard !trimmed.isEmpty else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry name is empty or root-only."
            )
        }
        let components = trimmed
            .split(separator: "/", omittingEmptySubsequences: false)
            .map(String.init)
        guard !components.isEmpty, components.count <= maxZIPEntryDepth else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "ZIP entry nesting exceeds maximum depth: \(raw)"
            )
        }
        for component in components {
            guard !component.isEmpty else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "ZIP entry contains an empty path component: \(raw)"
                )
            }
            guard component != ".", component != ".." else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "Path traversal rejected in ZIP entry: \(raw)"
                )
            }
            guard component.utf8.count <= 255 else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "ZIP entry path component is too long: \(raw)"
                )
            }
        }
        return (components.joined(separator: "/"), components, trailingSlash)
    }

    private static func validateSymlinkTarget(_ target: String, at entryPath: String) throws {
        guard !target.isEmpty else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Empty symlink target at '\(entryPath)'."
            )
        }
        guard !target.contains("\0") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Symlink target contains a NUL byte at '\(entryPath)'."
            )
        }
        guard !target.hasPrefix("/") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Absolute symlink target rejected at '\(entryPath)' -> '\(target)'."
            )
        }
        guard !target.contains("\\") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Symlink target contains a backslash at '\(entryPath)'."
            )
        }
        guard !target.contains(":") else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Symlink target contains a drive letter or colon at '\(entryPath)'."
            )
        }

        var resolvedComponents = entryPath.split(separator: "/").map(String.init)
        guard !resolvedComponents.isEmpty else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Invalid symlink entry path '\(entryPath)'."
            )
        }
        resolvedComponents.removeLast() // Parent directory of the symlink entry.

        for segment in target.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.isEmpty || segment == "." {
                continue
            } else if segment == ".." {
                guard !resolvedComponents.isEmpty else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Symlink target escapes archive root: '\(entryPath)' -> '\(target)'."
                    )
                }
                resolvedComponents.removeLast()
            } else {
                resolvedComponents.append(String(segment))
            }
        }

        guard !resolvedComponents.isEmpty else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "Symlink resolves to archive root: '\(entryPath)' -> '\(target)'."
            )
        }

        // Prevent Wine/ and Patching/ symlinks from escaping their respective subtree roots.
        let entryParts = entryPath.split(separator: "/").map(String.init)
        for boundary in ["Contents/Resources/Wine", "Patching"] {
            let bParts = boundary.split(separator: "/").map(String.init)
            if let idx = entryParts.indices.first(where: { start in
                start + bParts.count <= entryParts.count
                    && Array(entryParts[start..<(start + bParts.count)]) == bParts
            }) {
                let requiredPrefix = Array(entryParts[0..<(idx + bParts.count)])
                guard resolvedComponents.count >= requiredPrefix.count,
                      Array(resolvedComponents[0..<requiredPrefix.count]) == requiredPrefix else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "Symlink target escapes '\(boundary)' subtree: '\(entryPath)' -> '\(target)'."
                    )
                }
                break
            }
        }
    }

    private static func containsZIP64Extra(_ extra: [UInt8]) -> Bool {
        var index = 0
        while index + 4 <= extra.count {
            let headerID = UInt16(extra[index]) | (UInt16(extra[index + 1]) << 8)
            let dataSize = Int(UInt16(extra[index + 2]) | (UInt16(extra[index + 3]) << 8))
            index += 4
            if headerID == 0x0001 {
                return true
            }
            guard index + dataSize <= extra.count else { return false }
            index += dataSize
        }
        return false
    }

    private static func leUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func leUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
            (UInt32(bytes[offset + 1]) << 8) |
            (UInt32(bytes[offset + 2]) << 16) |
            (UInt32(bytes[offset + 3]) << 24)
    }

    // MARK: - Minimal Raw DEFLATE Inflater (Symlink Targets Only)

    private static let deflateLengthBases = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
    ]
    private static let deflateLengthExtras = [
        0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
    ]
    private static let deflateDistanceBases = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577
    ]
    private static let deflateDistanceExtras = [
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    ]
    private static let deflateCodeLengthOrder = [
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15
    ]

    private static func inflateRawDeflate(
        _ input: [UInt8],
        expectedOutputSize: Int,
        maxOutputSize: Int
    ) throws -> Data {
        guard expectedOutputSize >= 0, expectedOutputSize <= maxOutputSize else {
            throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                "DEFLATE output exceeds safety limit."
            )
        }

        var reader = DeflateBitReader(input)
        var output: [UInt8] = []
        output.reserveCapacity(min(expectedOutputSize, maxOutputSize))

        var blockCount = 0
        while true {
            blockCount += 1
            guard blockCount <= 10_000 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "DEFLATE stream contains too many blocks."
                )
            }
            let finalBlock = try reader.readBits(1)
            let blockType = try reader.readBits(2)
            switch blockType {
            case 0:
                reader.alignToByte()
                let length = Int(try reader.readAlignedByte()) |
                    (Int(try reader.readAlignedByte()) << 8)
                let complement = Int(try reader.readAlignedByte()) |
                    (Int(try reader.readAlignedByte()) << 8)
                guard (length ^ 0xFFFF) == complement else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Invalid stored DEFLATE block length."
                    )
                }
                guard output.count + length <= maxOutputSize else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "DEFLATE output exceeds safety limit."
                    )
                }
                for _ in 0..<length {
                    output.append(try reader.readAlignedByte())
                }
            case 1:
                let tables = try fixedDeflateTables()
                try decodeDeflateBlock(
                    &reader,
                    literalTable: tables.literal,
                    distanceTable: tables.distance,
                    output: &output,
                    maxOutputSize: maxOutputSize
                )
            case 2:
                let literalCount = try reader.readBits(5) + 257
                let distanceCount = try reader.readBits(5) + 1
                let codeLengthCount = try reader.readBits(4) + 4
                guard literalCount <= 286, distanceCount <= 32 else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Invalid dynamic DEFLATE header."
                    )
                }
                var codeLengths = [Int](repeating: 0, count: 19)
                for index in 0..<codeLengthCount {
                    codeLengths[deflateCodeLengthOrder[index]] = try reader.readBits(3)
                }
                let codeLengthTable = try DeflateHuffmanTable(codeLengths: codeLengths)
                let totalCodes = literalCount + distanceCount
                var lengths: [Int] = []
                lengths.reserveCapacity(totalCodes)
                while lengths.count < totalCodes {
                    let symbol = try codeLengthTable.decode(&reader)
                    switch symbol {
                    case 0...15:
                        lengths.append(symbol)
                    case 16:
                        guard let previous = lengths.last else {
                            throw RuntimeArchiveExtractorError.invalidArchive(
                                "Invalid DEFLATE repeat code."
                            )
                        }
                        let repeatCount = try reader.readBits(2) + 3
                        guard lengths.count + repeatCount <= totalCodes else {
                            throw RuntimeArchiveExtractorError.invalidArchive(
                                "DEFLATE code length repeat exceeds table bounds."
                            )
                        }
                        lengths.append(contentsOf: repeatElement(previous, count: repeatCount))
                    case 17:
                        let repeatCount = try reader.readBits(3) + 3
                        guard lengths.count + repeatCount <= totalCodes else {
                            throw RuntimeArchiveExtractorError.invalidArchive(
                                "DEFLATE code length repeat exceeds table bounds."
                            )
                        }
                        lengths.append(contentsOf: repeatElement(0, count: repeatCount))
                    case 18:
                        let repeatCount = try reader.readBits(7) + 11
                        guard lengths.count + repeatCount <= totalCodes else {
                            throw RuntimeArchiveExtractorError.invalidArchive(
                                "DEFLATE code length repeat exceeds table bounds."
                            )
                        }
                        lengths.append(contentsOf: repeatElement(0, count: repeatCount))
                    default:
                        throw RuntimeArchiveExtractorError.invalidArchive(
                            "Invalid DEFLATE code length symbol."
                        )
                    }
                }
                let literalLengths = Array(lengths[0..<literalCount])
                let distanceLengths = Array(lengths[literalCount..<(literalCount + distanceCount)])
                guard literalLengths[256] > 0 else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Missing DEFLATE end-of-block code."
                    )
                }
                let literalTable = try DeflateHuffmanTable(codeLengths: literalLengths)
                let distanceTable = try DeflateHuffmanTable(codeLengths: distanceLengths)
                try decodeDeflateBlock(
                    &reader,
                    literalTable: literalTable,
                    distanceTable: distanceTable,
                    output: &output,
                    maxOutputSize: maxOutputSize
                )
            default:
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Invalid DEFLATE block type."
                )
            }
            if finalBlock == 1 {
                break
            }
        }

        guard output.count == expectedOutputSize else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "DEFLATE output size mismatch."
            )
        }
        return Data(output)
    }

    private static func fixedDeflateTables() throws -> (
        literal: DeflateHuffmanTable,
        distance: DeflateHuffmanTable
    ) {
        var literalLengths = [Int](repeating: 8, count: 288)
        for symbol in 144..<256 {
            literalLengths[symbol] = 9
        }
        for symbol in 256..<280 {
            literalLengths[symbol] = 7
        }
        let distanceLengths = [Int](repeating: 5, count: 32)
        return (
            try DeflateHuffmanTable(codeLengths: literalLengths),
            try DeflateHuffmanTable(codeLengths: distanceLengths)
        )
    }

    private static func decodeDeflateBlock(
        _ reader: inout DeflateBitReader,
        literalTable: DeflateHuffmanTable,
        distanceTable: DeflateHuffmanTable,
        output: inout [UInt8],
        maxOutputSize: Int
    ) throws {
        var symbolCount = 0
        while true {
            symbolCount += 1
            guard symbolCount <= maxOutputSize + 1_024 else {
                throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                    "DEFLATE stream exceeds symbol safety limit."
                )
            }
            let symbol = try literalTable.decode(&reader)
            if symbol < 256 {
                guard output.count < maxOutputSize else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "DEFLATE output exceeds safety limit."
                    )
                }
                output.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else if symbol <= 285 {
                let lengthIndex = symbol - 257
                guard lengthIndex >= 0, lengthIndex < deflateLengthBases.count else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Invalid DEFLATE length code."
                    )
                }
                let extraLengthBits = deflateLengthExtras[lengthIndex]
                let length = deflateLengthBases[lengthIndex] +
                    (try reader.readBits(extraLengthBits))
                let distanceSymbol = try distanceTable.decode(&reader)
                guard distanceSymbol >= 0, distanceSymbol < deflateDistanceBases.count else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Invalid DEFLATE distance code."
                    )
                }
                let extraDistanceBits = deflateDistanceExtras[distanceSymbol]
                let distance = deflateDistanceBases[distanceSymbol] +
                    (try reader.readBits(extraDistanceBits))
                guard distance > 0, distance <= output.count else {
                    throw RuntimeArchiveExtractorError.invalidArchive(
                        "Invalid DEFLATE back-reference distance."
                    )
                }
                guard length > 0, output.count + length <= maxOutputSize else {
                    throw RuntimeArchiveExtractorError.unsafeArchiveEntry(
                        "DEFLATE output exceeds safety limit."
                    )
                }
                for _ in 0..<length {
                    let copiedByte = output[output.count - distance]
                    output.append(copiedByte)
                }
            } else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Invalid DEFLATE literal/length symbol."
                )
            }
        }
    }

    // MARK: - Cancellable Process Execution (`/usr/bin/ditto` only)

    private static func runProcessAsync(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumOutputBytes: Int
    ) async throws -> ProcessRunResult {
        try Task.checkCancellation()

        let controller = ArchiveProcessController()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdoutBuffer = ArchiveBoundedPipeBuffer(maximumBytes: maximumOutputBytes)
                let stderrBuffer = ArchiveBoundedPipeBuffer(maximumBytes: maximumOutputBytes)
                let readGroup = DispatchGroup()

                let finishOnce = ArchiveOnceBox()
                let resume: @Sendable (Result<ProcessRunResult, Error>) -> Void = { result in
                    guard finishOnce.claim() else { return }
                    continuation.resume(with: result)
                }

                controller.attach(process: process)

                let readerOut = stdoutPipe.fileHandleForReading
                let readerErr = stderrPipe.fileHandleForReading
                readGroup.enter()
                readGroup.enter()
                process.terminationHandler = { terminated in
                    let status = terminated.terminationStatus
                    readGroup.notify(queue: .global(qos: .utility)) {
                        if controller.wasCancelled {
                            resume(.failure(CancellationError()))
                        } else if controller.didTimeOut {
                            resume(.failure(ProcessRunnerError.timedOut(timeout)))
                        } else {
                            resume(.success(ProcessRunResult(
                                exitCode: status,
                                stdout: stdoutBuffer.string,
                                stderr: stderrBuffer.string
                            )))
                        }
                    }
                }

                do {
                    try process.run()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    readGroup.leave()
                    readGroup.leave()
                    resume(.failure(ProcessRunnerError.launchFailed(error.localizedDescription)))
                    return
                }

                DispatchQueue.global(qos: .utility).async {
                    stdoutBuffer.readToEnd(from: readerOut)
                    readGroup.leave()
                }
                DispatchQueue.global(qos: .utility).async {
                    stderrBuffer.readToEnd(from: readerErr)
                    readGroup.leave()
                }

                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                    controller.timeout()
                }

                if controller.wasCancelled {
                    controller.terminateIfRunning()
                }
            }
        } onCancel: {
            controller.cancel()
        }
    }
}

// MARK: - ZIP File Reader

private struct ZIPFileReader {
    let handle: FileHandle
    let fileSize: UInt64

    func read(at offset: UInt64, count: Int) throws -> Data {
        guard count >= 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive("Negative ZIP read length.")
        }
        guard offset <= fileSize, UInt64(count) <= fileSize - offset else {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "ZIP record extends past end of file."
            )
        }
        do {
            try handle.seek(toOffset: offset)
            var data = Data()
            data.reserveCapacity(count)
            while data.count < count {
                let remaining = count - data.count
                guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else {
                    break
                }
                data.append(chunk)
            }
            guard data.count == count else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Unexpected end of ZIP file."
                )
            }
            return data
        } catch let error as RuntimeArchiveExtractorError {
            throw error
        } catch {
            throw RuntimeArchiveExtractorError.invalidArchive(
                "Failed to read ZIP archive: \(error.localizedDescription)"
            )
        }
    }
}

private enum ZIPEntryKind: Sendable {
    case regular
    case directory
    case symlink
}

// MARK: - Minimal DEFLATE Bit Reader & Huffman Table

private struct DeflateBitReader {
    private let bytes: [UInt8]
    private var byteIndex = 0
    private var bitBuffer: UInt32 = 0
    private var bitCount = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func readBits(_ count: Int) throws -> Int {
        guard count >= 0, count <= 24 else {
            throw RuntimeArchiveExtractorError.invalidArchive("Invalid DEFLATE bit count.")
        }
        if count == 0 { return 0 }
        while bitCount < count {
            guard byteIndex < bytes.count else {
                throw RuntimeArchiveExtractorError.invalidArchive("Truncated DEFLATE stream.")
            }
            bitBuffer |= UInt32(bytes[byteIndex]) << UInt32(bitCount)
            bitCount += 8
            byteIndex += 1
        }
        let mask: UInt32 = (UInt32(1) << UInt32(count)) - 1
        let value = bitBuffer & mask
        bitBuffer >>= UInt32(count)
        bitCount -= count
        return Int(value)
    }

    mutating func alignToByte() {
        bitBuffer = 0
        bitCount = 0
    }

    mutating func readAlignedByte() throws -> UInt8 {
        guard bitCount == 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive("Invalid DEFLATE alignment.")
        }
        guard byteIndex < bytes.count else {
            throw RuntimeArchiveExtractorError.invalidArchive("Truncated DEFLATE stream.")
        }
        let value = bytes[byteIndex]
        byteIndex += 1
        return value
    }
}

private struct DeflateHuffmanTable {
    private let tables: [[Int: Int]]
    private let maxBits: Int

    init(codeLengths: [Int]) throws {
        var maxLength = 0
        var counts = [Int](repeating: 0, count: 16)
        for length in codeLengths {
            guard length >= 0, length <= 15 else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Invalid DEFLATE Huffman code length."
                )
            }
            if length > 0 {
                counts[length] += 1
                if length > maxLength {
                    maxLength = length
                }
            }
        }
        var nextCode = [Int](repeating: 0, count: 16)
        var code = 0
        for bits in 1...15 {
            code = (code + counts[bits - 1]) << 1
            nextCode[bits] = code
        }
        var built = [[Int: Int]](repeating: [:], count: 16)
        for (symbol, length) in codeLengths.enumerated() where length > 0 {
            let assigned = nextCode[length]
            nextCode[length] += 1
            guard assigned >= 0, assigned < (1 << length) else {
                throw RuntimeArchiveExtractorError.invalidArchive(
                    "Over-subscribed DEFLATE Huffman table."
                )
            }
            built[length][assigned] = symbol
        }
        self.tables = built
        self.maxBits = maxLength
    }

    func decode(_ reader: inout DeflateBitReader) throws -> Int {
        guard maxBits > 0 else {
            throw RuntimeArchiveExtractorError.invalidArchive("Empty DEFLATE Huffman table.")
        }
        var code = 0
        for length in 1...maxBits {
            let bit = try reader.readBits(1)
            code = (code << 1) | bit
            if let symbol = tables[length][code] {
                return symbol
            }
        }
        throw RuntimeArchiveExtractorError.invalidArchive("Invalid DEFLATE Huffman code.")
    }
}

// MARK: - Extraction Progress & Process Helpers

private final class ExtractionProgressReporter: @unchecked Sendable {
    private let lock = NSLock()
    private let sink: @Sendable (Double) -> Void
    private var lastReported: Double = -1

    init(sink: @escaping @Sendable (Double) -> Void) {
        self.sink = sink
    }

    func report(_ value: Double) {
        guard value.isFinite else { return }
        let clamped = min(max(value, 0), 1)
        let emit: Bool
        lock.lock()
        if clamped > lastReported {
            lastReported = clamped
            emit = true
        } else {
            emit = false
        }
        lock.unlock()
        if emit {
            sink(clamped)
        }
    }
}

private final class ArchiveOnceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

private final class ArchiveBoundedPipeBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let maximumBytes: Int
    private var data = Data()

    init(maximumBytes: Int) {
        self.maximumBytes = max(0, maximumBytes)
    }

    func readToEnd(from handle: FileHandle) {
        while let chunk = try? handle.read(upToCount: 16_384), !chunk.isEmpty {
            lock.lock()
            let remaining = maximumBytes - data.count
            if remaining > 0 {
                data.append(chunk.prefix(remaining))
            }
            lock.unlock()
        }
    }

    var string: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

private final class ArchiveProcessController: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelledFlag = false
    private var timedOutFlag = false

    var wasCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledFlag
    }

    var didTimeOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOutFlag
    }

    func attach(process: Process) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelledFlag = true
        lock.unlock()
        terminateIfRunning()
    }

    func timeout() {
        let shouldTerminate: Bool
        lock.lock()
        if let process, process.isRunning, !cancelledFlag {
            timedOutFlag = true
            shouldTerminate = true
        } else {
            shouldTerminate = false
        }
        lock.unlock()

        if shouldTerminate {
            terminateIfRunning()
        }
    }

    func terminateIfRunning() {
        let runningProcess: Process?
        lock.lock()
        runningProcess = (process?.isRunning == true) ? process : nil
        lock.unlock()

        guard let runningProcess else { return }
        let pid = runningProcess.processIdentifier
        runningProcess.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            self.lock.lock()
            defer { self.lock.unlock() }
            if self.process?.processIdentifier == pid && self.process?.isRunning == true {
                kill(pid, SIGKILL)
            }
        }
    }
}
