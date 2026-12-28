import Darwin
import Foundation

enum RuntimeImportError: LocalizedError, Equatable, Sendable {
    case invalidCandidate(String)
    case unsupportedBundle(String)
    case missingComponent(String)
    case unsafePath(String)
    case provenanceMismatch(String)
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case diskSpaceCheckUnavailable(String)
    case verificationFailed(String)
    case storageOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidCandidate(let reason):
            return "Invalid runtime import candidate: \(reason)"
        case .unsupportedBundle(let reason):
            return "Unsupported app bundle for runtime import: \(reason)"
        case .missingComponent(let path):
            return "Missing runtime component for import: \(path)"
        case .unsafePath(let reason):
            return "Unsafe path encountered during runtime import: \(reason)"
        case .provenanceMismatch(let reason):
            return "Runtime provenance mismatch: \(reason)"
        case .insufficientDiskSpace(let requiredBytes, let availableBytes):
            return "Not enough free disk space to import the runtime (need \(requiredBytes) bytes, available \(availableBytes) bytes)."
        case .diskSpaceCheckUnavailable(let reason):
            return "Could not determine free disk space for runtime import: \(reason)"
        case .verificationFailed(let reason):
            return "Runtime import verification failed: \(reason)"
        case .storageOperationFailed(let reason):
            return "Runtime import storage operation failed: \(reason)"
        }
    }
}

/// Non-destructive import of existing verified FEX/Rosetta runtimes into managed storage at
/// `<storageBase>/Runtimes/<runtime id>/current`. Sources (including signed `.app` bundles)
/// are only read and copied from; they are never moved, modified, or executed.
enum RuntimeImportService {
    struct ImportCandidate: Equatable, Identifiable, Sendable {
        let id: String
        let descriptorID: String
        let sourceKind: RuntimeSourceKind
        let sourceURL: URL
        let wineRoot: URL
        let patchingRoot: URL
        let displayLabel: String
        let estimatedBytes: Int64
        let isVerified: Bool
        let notes: [String]
    }

    static let diskHeadroomBytes: Int64 = 256 * 1024 * 1024
    private static let maximumCopyDepth = 64
    private static let maximumCopyEntries = 100_000
    private static let maximumSymlinkHops = 16
    private static let forbiddenFEXPatchingNames: Set<String> = [
        "winerosetta", "d9vk", "rosettax87", "x87sidecar"
    ]
    private static let resourceBundleNames = [
        "WoWSilicon-swift_WoWSiliconSwift",
        "WoWSilicon_WoWSiliconSwift",
        "WoWSiliconSwift_WoWSiliconSwift",
    ]

    // MARK: - Candidate Discovery

    static func discoverCandidates(
        currentBundleResourceURL: URL? = Bundle.main.resourceURL,
        applicationsURL: URL = URL(fileURLWithPath: "/Applications", isDirectory: true),
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> [ImportCandidate] {
        var candidates: [ImportCandidate] = []
        var seen = Set<String>()

        func append(_ candidate: ImportCandidate?) {
            guard let candidate, seen.insert(candidate.id).inserted else { return }
            candidates.append(candidate)
        }

        // 1. Current application bundle (read-only; no execution).
        if let currentBundleResourceURL {
            append(inspectCurrentBundle(resourceURL: currentBundleResourceURL, fileManager: fileManager))
        }

        // 2. Previously installed fork app bundles in /Applications. Upstream `WoWSilicon.app`
        //    does not match the fork name patterns and is never touched.
        if posixType(at: applicationsURL) == Int32(S_IFDIR) {
            let entries = (try? fileManager.contentsOfDirectory(
                at: applicationsURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard entry.pathExtension.lowercased() == "app" else { continue }
                let baseName = entry.deletingPathExtension().lastPathComponent
                guard isMatchingLegacyForkAppName(baseName) else { continue }
                append(inspectAppBundle(at: entry, fileManager: fileManager))
            }
        }

        // 3. Existing managed runtime directories under `<storageBase>/Runtimes/`.
        for descriptor in StandardRuntime.manifest {
            append(inspectManagedCandidate(
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            ))
        }

        return candidates
    }

    static func inspectUserSelectedAppBundle(
        at appURL: URL,
        fileManager: FileManager = .default
    ) -> ImportCandidate? {
        guard appURL.pathExtension.lowercased() == "app" else { return nil }
        return inspectAppBundle(at: appURL, fileManager: fileManager)
    }

    // MARK: - Import

    static func importCandidate(
        _ candidate: ImportCandidate,
        storageBase: URL,
        availableDiskBytes: Int64? = nil,
        fileManager: FileManager = .default
    ) throws -> RuntimeRecord {
        guard let descriptor = StandardRuntime.descriptor(id: candidate.descriptorID) else {
            throw RuntimeImportError.invalidCandidate(
                "Unknown runtime descriptor id '\(candidate.descriptorID)'."
            )
        }

        try validateSourceRoots(candidate, fileManager: fileManager)

        let installedRoot = StandardRuntime.installedRoot(
            descriptor: descriptor,
            storageBase: storageBase
        )
        let didChooseManagedSource = candidate.sourceKind == .migratedManaged
            && samePath(candidate.sourceURL, installedRoot)

        if didChooseManagedSource {
            return try registerExistingManagedCandidate(
                candidate,
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            )
        }

        // A source inside the destination runtime container or staging tree would be mutated
        // or removed by activation/cleanup. Refuse rather than violate non-destructive import.
        let container = StandardRuntime.runtimeContainerURL(
            descriptor: descriptor,
            storageBase: storageBase
        )
        let stagingRoot = storageBase.appendingPathComponent(
            RuntimeRegistry.stagingDirectoryName,
            isDirectory: true
        )
        let legacyStagingRoot = storageBase
            .appendingPathComponent(RuntimeRegistry.runtimesDirectoryName, isDirectory: true)
            .appendingPathComponent("staging", isDirectory: true)
        let sourcePaths = [candidate.sourceURL, candidate.wineRoot, candidate.patchingRoot]
        for sourcePath in sourcePaths {
            if isPath(sourcePath, insideOrEqual: container)
                || isPath(sourcePath, insideOrEqual: stagingRoot)
                || isPath(sourcePath, insideOrEqual: legacyStagingRoot) {
                throw RuntimeImportError.invalidCandidate(
                    "Source runtime must not reside inside managed runtime or staging storage: \(sourcePath.path)"
                )
            }
        }

        try validateProvenance(
            descriptor: descriptor,
            wineRoot: candidate.wineRoot,
            fileManager: fileManager
        )

        let sourceBytes = sourceByteSize(
            candidate: candidate,
            descriptor: descriptor,
            fileManager: fileManager
        )
        let requiredBytes = saturatingAdd(sourceBytes, diskHeadroomBytes)
        let available = availableDiskBytes ?? queryAvailableDiskBytes(at: storageBase)
        guard let available else {
            throw RuntimeImportError.diskSpaceCheckUnavailable(storageBase.path)
        }
        guard available >= requiredBytes else {
            throw RuntimeImportError.insufficientDiskSpace(
                requiredBytes: requiredBytes,
                availableBytes: available
            )
        }

        let safeStagingRoot = try prepareStagingRoot(
            storageBase: storageBase,
            fileManager: fileManager
        )
        let stageDir = safeStagingRoot.appendingPathComponent(
            "import-\(descriptor.engine.rawValue)-\(UUID().uuidString)",
            isDirectory: true
        )
        do {
            try fileManager.createDirectory(
                at: stageDir,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw RuntimeImportError.storageOperationFailed(
                "Could not create private import staging directory: \(error.localizedDescription)"
            )
        }
        defer {
            try? fileManager.removeItem(at: stageDir)
        }

        let wineExclusions: Set<String> = descriptor.engine == .fex
            ? forbiddenFEXPatchingNames
            : []
        let patchingExclusions: Set<String>
        if descriptor.engine == .fex {
            patchingExclusions = forbiddenFEXPatchingNames.union(descriptor.forbiddenPatchingEntries)
        } else {
            patchingExclusions = Set(descriptor.forbiddenPatchingEntries)
        }

        try copyDirectorySafely(
            from: candidate.wineRoot,
            to: stageDir.appendingPathComponent("Wine", isDirectory: true),
            allowRelativeSymlinks: true,
            excludingTopLevelNames: wineExclusions,
            fileManager: fileManager
        )
        try copyDirectorySafely(
            from: candidate.patchingRoot,
            to: stageDir.appendingPathComponent("Patching", isDirectory: true),
            allowRelativeSymlinks: false,
            excludingTopLevelNames: patchingExclusions,
            fileManager: fileManager
        )

        if descriptor.engine == .rosetta {
            let sourceX87 = candidate.wineRoot
                .deletingLastPathComponent()
                .appendingPathComponent("X87", isDirectory: true)
            if let x87Type = posixType(at: sourceX87) {
                guard x87Type == Int32(S_IFDIR) else {
                    throw RuntimeImportError.unsafePath(
                        "Optional X87 source is not a real directory: \(sourceX87.path)"
                    )
                }
                try copyDirectorySafely(
                    from: sourceX87,
                    to: stageDir.appendingPathComponent("X87", isDirectory: true),
                    allowRelativeSymlinks: false,
                    excludingTopLevelNames: [],
                    fileManager: fileManager
                )
            }
        }

        do {
            try StandardRuntime.verifyStage(
                stageDir,
                descriptor: descriptor,
                fileManager: fileManager
            )
        } catch let error as StandardRuntimeError {
            throw RuntimeImportError.verificationFailed(error.localizedDescription)
        } catch {
            throw RuntimeImportError.verificationFailed(error.localizedDescription)
        }

        do {
            try StandardRuntime.activate(
                stage: stageDir,
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            )
        } catch let error as StandardRuntimeError {
            throw error
        } catch {
            throw RuntimeImportError.storageOperationFailed(
                "Could not activate imported runtime: \(error.localizedDescription)"
            )
        }

        let now = Date()
        var record = RuntimeRegistry.makeRecord(
            for: descriptor,
            state: .installed,
            now: now
        )
        record.installPath = installedRoot.path
        record.installedBytes = byteSize(
            of: installedRoot,
            fileManager: fileManager
        )
        record.sourceKind = candidate.sourceKind == .migratedManaged
            ? .migratedManaged
            : .importedBundle
        record.lastVerifiedAt = now
        record.lastVerifiedSHA256Fingerprint = runtimeLockFingerprint(
            descriptor: descriptor,
            wineRoot: installedRoot.appendingPathComponent("Wine", isDirectory: true),
            fileManager: fileManager
        )
        record.failureStage = nil
        record.failureReason = nil
        record.updatedAt = now
        return record
    }

    // MARK: - Candidate Inspection

    private static func inspectCurrentBundle(
        resourceURL: URL,
        fileManager: FileManager
    ) -> ImportCandidate? {
        let standardized = resourceURL.standardizedFileURL
        if standardized.pathExtension.lowercased() == "app"
            || posixType(at: standardized.appendingPathComponent("Contents/Resources", isDirectory: true)) == Int32(S_IFDIR) {
            return inspectAppBundle(at: standardized, fileManager: fileManager)
        }

        if standardized.lastPathComponent == "Resources",
           standardized.deletingLastPathComponent().lastPathComponent == "Contents" {
            let appURL = standardized
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            if posixType(at: appURL) == Int32(S_IFDIR) {
                return inspectAppBundle(at: appURL, fileManager: fileManager)
            }
        }

        let baseName = standardized.lastPathComponent
        return inspectResourceDirectory(
            resourcesURL: standardized,
            sourceURL: standardized,
            displayPrefix: "\(baseName) (current app resources)",
            sourceKind: .importedBundle,
            fileManager: fileManager
        )
    }

    private static func inspectAppBundle(
        at appURL: URL,
        fileManager: FileManager
    ) -> ImportCandidate? {
        let standardized = appURL.standardizedFileURL
        guard posixType(at: standardized) == Int32(S_IFDIR) else { return nil }
        let contents = standardized.appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        guard posixType(at: contents) == Int32(S_IFDIR),
              posixType(at: resources) == Int32(S_IFDIR) else {
            return nil
        }
        let baseName = standardized.deletingPathExtension().lastPathComponent
        return inspectResourceDirectory(
            resourcesURL: resources,
            sourceURL: standardized,
            displayPrefix: baseName,
            sourceKind: .importedBundle,
            fileManager: fileManager
        )
    }

    private static func inspectResourceDirectory(
        resourcesURL: URL,
        sourceURL: URL,
        displayPrefix: String,
        sourceKind: RuntimeSourceKind,
        fileManager: FileManager
    ) -> ImportCandidate? {
        let wineRoot = resourcesURL.appendingPathComponent("Wine", isDirectory: true)
        guard posixType(at: wineRoot) == Int32(S_IFDIR),
              let patchingRoot = locatePatchingRoot(in: resourcesURL, fileManager: fileManager),
              let descriptor = detectDescriptor(in: wineRoot) else {
            return nil
        }

        let x87Root = resourcesURL.appendingPathComponent("X87", isDirectory: true)
        let estimatedBytes = sourceByteSize(
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            x87Root: descriptor.engine == .rosetta ? x87Root : nil,
            fileManager: fileManager
        )

        var notes = ["Read-only inspection; the source is never modified or executed."]
        var isVerified = false
        do {
            try validateProvenance(
                descriptor: descriptor,
                wineRoot: wineRoot,
                fileManager: fileManager
            )
            if descriptor.engine == .rosetta, let x87Type = posixType(at: x87Root), x87Type != Int32(S_IFDIR) {
                throw RuntimeImportError.unsafePath("Optional X87 source is not a real directory.")
            }
            try StandardRuntime.verifyFEX(
                wineRoot: wineRoot,
                patchingRoot: patchingRoot,
                descriptor: descriptor,
                fileManager: fileManager
            )
            isVerified = true
            notes.append("Verified against \(descriptor.id) pins.")
        } catch {
            notes.append("Not fully verified: \(error.localizedDescription)")
        }

        let label = "\(displayPrefix) — \(descriptor.displayName)"
        let id = candidateID(
            sourceKind: sourceKind,
            descriptorID: descriptor.id,
            sourceURL: sourceURL
        )
        return ImportCandidate(
            id: id,
            descriptorID: descriptor.id,
            sourceKind: sourceKind,
            sourceURL: sourceURL,
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            displayLabel: label,
            estimatedBytes: estimatedBytes,
            isVerified: isVerified,
            notes: notes
        )
    }

    private static func inspectManagedCandidate(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL,
        fileManager: FileManager
    ) -> ImportCandidate? {
        let installedRoot = StandardRuntime.installedRoot(
            descriptor: descriptor,
            storageBase: storageBase
        )
        guard posixType(at: installedRoot) == Int32(S_IFDIR) else { return nil }
        let wineRoot = installedRoot.appendingPathComponent("Wine", isDirectory: true)
        let patchingRoot = installedRoot.appendingPathComponent("Patching", isDirectory: true)
        guard posixType(at: wineRoot) == Int32(S_IFDIR),
              posixType(at: patchingRoot) == Int32(S_IFDIR) else {
            return nil
        }

        var notes = [
            "Existing managed runtime discovered read-only under Runtimes/; no files are modified during inspection."
        ]
        var isVerified = false
        do {
            try validateProvenance(
                descriptor: descriptor,
                wineRoot: wineRoot,
                fileManager: fileManager
            )
            try StandardRuntime.verifyInstalled(
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            )
            isVerified = true
            notes.append("Verified against \(descriptor.id) pins.")
        } catch {
            notes.append("Not fully verified: \(error.localizedDescription)")
        }

        return ImportCandidate(
            id: candidateID(
                sourceKind: .migratedManaged,
                descriptorID: descriptor.id,
                sourceURL: installedRoot
            ),
            descriptorID: descriptor.id,
            sourceKind: .migratedManaged,
            sourceURL: installedRoot,
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            displayLabel: "\(descriptor.displayName) — Managed runtime",
            estimatedBytes: byteSize(of: installedRoot, fileManager: fileManager),
            isVerified: isVerified,
            notes: notes
        )
    }

    private static func registerExistingManagedCandidate(
        _ candidate: ImportCandidate,
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL,
        fileManager: FileManager
    ) throws -> RuntimeRecord {
        let installedRoot = StandardRuntime.installedRoot(
            descriptor: descriptor,
            storageBase: storageBase
        )
        let expectedWine = installedRoot.appendingPathComponent("Wine", isDirectory: true)
        let expectedPatching = installedRoot.appendingPathComponent("Patching", isDirectory: true)
        guard posixType(at: installedRoot) == Int32(S_IFDIR),
              samePath(candidate.wineRoot, expectedWine),
              samePath(candidate.patchingRoot, expectedPatching) else {
            throw RuntimeImportError.invalidCandidate(
                "Managed candidate paths do not match the installed runtime location."
            )
        }

        try validateProvenance(
            descriptor: descriptor,
            wineRoot: expectedWine,
            fileManager: fileManager
        )

        do {
            try StandardRuntime.verifyInstalled(
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            )
        } catch {
            throw RuntimeImportError.verificationFailed(error.localizedDescription)
        }

        let now = Date()
        var record = RuntimeRegistry.makeRecord(
            for: descriptor,
            state: .installed,
            now: now
        )
        record.installPath = installedRoot.path
        record.installedBytes = byteSize(of: installedRoot, fileManager: fileManager)
        record.sourceKind = .migratedManaged
        record.lastVerifiedAt = now
        record.lastVerifiedSHA256Fingerprint = runtimeLockFingerprint(
            descriptor: descriptor,
            wineRoot: expectedWine,
            fileManager: fileManager
        )
        record.failureStage = nil
        record.failureReason = nil
        record.updatedAt = now
        return record
    }

    private static func locatePatchingRoot(
        in resourceURL: URL,
        fileManager: FileManager
    ) -> URL? {
        var candidates = resourceBundleNames.map { name in
            resourceURL
                .appendingPathComponent("\(name).bundle", isDirectory: true)
                .appendingPathComponent("Contents/Resources/Patching", isDirectory: true)
        }
        candidates += resourceBundleNames.map { name in
            resourceURL
                .appendingPathComponent("\(name).bundle", isDirectory: true)
                .appendingPathComponent("Patching", isDirectory: true)
        }
        candidates.append(resourceURL.appendingPathComponent("Patching", isDirectory: true))
        for candidate in candidates {
            guard let type = posixType(at: candidate) else { continue }
            if type == Int32(S_IFDIR) { return candidate }
            if type == Int32(S_IFLNK) { return nil }
        }
        return nil
    }

    private static func detectDescriptor(
        in wineRoot: URL
    ) -> StandardRuntime.RuntimeDescriptor? {
        let share = wineRoot.appendingPathComponent("share/wowsilicon", isDirectory: true)
        let commonLock = share.appendingPathComponent("runtime-lock.json", isDirectory: false)
        let arm64Lock = share.appendingPathComponent("arm64-runtime-lock.json", isDirectory: false)

        let arm64Type = posixType(at: arm64Lock)
        if let arm64Type {
            if arm64Type == Int32(S_IFREG) {
                return StandardRuntime.fex
            }
            return nil
        }
        if posixType(at: commonLock) == Int32(S_IFREG) {
            return StandardRuntime.rosetta
        }
        return nil
    }

    private static func isMatchingLegacyForkAppName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("tortoise")
            || lower.contains("turtlesilicon")
            || lower.contains("turtle silicon")
            || lower.contains("turtle-silicon")
    }

    private static func candidateID(
        sourceKind: RuntimeSourceKind,
        descriptorID: String,
        sourceURL: URL
    ) -> String {
        "\(sourceKind.rawValue)|\(descriptorID)|\(sourceURL.standardizedFileURL.path)"
    }

    // MARK: - Source Validation & Provenance

    private static func validateSourceRoots(
        _ candidate: ImportCandidate,
        fileManager: FileManager
    ) throws {
        guard posixType(at: candidate.sourceURL) == Int32(S_IFDIR) else {
            throw RuntimeImportError.invalidCandidate(
                "Source URL is missing or not a real directory: \(candidate.sourceURL.path)"
            )
        }
        guard posixType(at: candidate.wineRoot) == Int32(S_IFDIR) else {
            throw RuntimeImportError.missingComponent("Wine/ at \(candidate.wineRoot.path)")
        }
        guard posixType(at: candidate.patchingRoot) == Int32(S_IFDIR) else {
            throw RuntimeImportError.missingComponent("Patching/ at \(candidate.patchingRoot.path)")
        }
    }

    private static func validateProvenance(
        descriptor: StandardRuntime.RuntimeDescriptor,
        wineRoot: URL,
        fileManager: FileManager
    ) throws {
        let share = wineRoot.appendingPathComponent("share/wowsilicon", isDirectory: true)
        let commonLock = share.appendingPathComponent("runtime-lock.json", isDirectory: false)
        let arm64Lock = share.appendingPathComponent("arm64-runtime-lock.json", isDirectory: false)

        guard posixType(at: share) == Int32(S_IFDIR) else {
            throw RuntimeImportError.provenanceMismatch(
                "Missing share/wowsilicon directory in source Wine tree."
            )
        }
        guard posixType(at: commonLock) == Int32(S_IFREG) else {
            throw RuntimeImportError.provenanceMismatch(
                "Missing real regular share/wowsilicon/runtime-lock.json."
            )
        }

        switch descriptor.engine {
        case .fex:
            guard posixType(at: arm64Lock) == Int32(S_IFREG) else {
                throw RuntimeImportError.provenanceMismatch(
                    "FEX import requires a real regular share/wowsilicon/arm64-runtime-lock.json."
                )
            }
        case .rosetta:
            if posixType(at: arm64Lock) != nil {
                throw RuntimeImportError.provenanceMismatch(
                    "Rosetta import must not contain share/wowsilicon/arm64-runtime-lock.json."
                )
            }
        }
    }

    private static func runtimeLockFingerprint(
        descriptor: StandardRuntime.RuntimeDescriptor,
        wineRoot: URL,
        fileManager: FileManager
    ) -> String? {
        let lockURL = wineRoot.appendingPathComponent(
            descriptor.lockFileRelativePath,
            isDirectory: false
        )
        guard posixType(at: lockURL) == Int32(S_IFREG) else { return nil }
        return TurtleClientFingerprint.sha256Hex(of: lockURL)
    }

    private static func sourceByteSize(
        candidate: ImportCandidate,
        descriptor: StandardRuntime.RuntimeDescriptor,
        fileManager: FileManager
    ) -> Int64 {
        let x87Root: URL? = descriptor.engine == .rosetta
            ? candidate.wineRoot
                .deletingLastPathComponent()
                .appendingPathComponent("X87", isDirectory: true)
            : nil
        return sourceByteSize(
            wineRoot: candidate.wineRoot,
            patchingRoot: candidate.patchingRoot,
            x87Root: x87Root,
            fileManager: fileManager
        )
    }

    private static func sourceByteSize(
        wineRoot: URL,
        patchingRoot: URL,
        x87Root: URL?,
        fileManager: FileManager
    ) -> Int64 {
        var total = byteSize(of: wineRoot, fileManager: fileManager)
        total = saturatingAdd(total, byteSize(of: patchingRoot, fileManager: fileManager))
        if let x87Root {
            total = saturatingAdd(total, byteSize(of: x87Root, fileManager: fileManager))
        }
        return total
    }

    // MARK: - Staging & Safe Copy

    private static func prepareStagingRoot(
        storageBase: URL,
        fileManager: FileManager
    ) throws -> URL {
        let baseType = posixType(at: storageBase)
        if baseType == Int32(S_IFLNK) {
            throw RuntimeImportError.unsafePath("Storage base must not be a symbolic link.")
        }
        if baseType == nil {
            do {
                try fileManager.createDirectory(
                    at: storageBase,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw RuntimeImportError.storageOperationFailed(
                    "Could not create storage base: \(error.localizedDescription)"
                )
            }
        } else if baseType != Int32(S_IFDIR) {
            throw RuntimeImportError.unsafePath("Storage base is not a directory.")
        }

        let stagingRoot = storageBase.appendingPathComponent(
            RuntimeRegistry.stagingDirectoryName,
            isDirectory: true
        )
        if let type = posixType(at: stagingRoot) {
            if type == Int32(S_IFLNK) {
                throw RuntimeImportError.unsafePath(
                    "Staging directory must not be a symbolic link: \(stagingRoot.path)"
                )
            }
            guard type == Int32(S_IFDIR) else {
                throw RuntimeImportError.unsafePath(
                    "Staging path exists but is not a directory: \(stagingRoot.path)"
                )
            }
        } else {
            do {
                try fileManager.createDirectory(
                    at: stagingRoot,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw RuntimeImportError.storageOperationFailed(
                    "Could not create staging directory: \(error.localizedDescription)"
                )
            }
        }
        guard posixType(at: stagingRoot) == Int32(S_IFDIR) else {
            throw RuntimeImportError.storageOperationFailed(
                "Staging root is not a real directory: \(stagingRoot.path)"
            )
        }
        try? fileManager.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: stagingRoot.path
        )
        return stagingRoot
    }

    private static func copyDirectorySafely(
        from sourceRoot: URL,
        to destinationRoot: URL,
        allowRelativeSymlinks: Bool,
        excludingTopLevelNames: Set<String>,
        fileManager: FileManager
    ) throws {
        guard posixType(at: sourceRoot) == Int32(S_IFDIR) else {
            throw RuntimeImportError.unsafePath(
                "Source component is not a real directory: \(sourceRoot.path)"
            )
        }
        do {
            try fileManager.createDirectory(
                at: destinationRoot,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw RuntimeImportError.storageOperationFailed(
                "Could not create staging destination \(destinationRoot.path): \(error.localizedDescription)"
            )
        }

        struct PendingDirectory {
            let relativePath: String
            let depth: Int
        }

        var stack: [PendingDirectory] = [PendingDirectory(relativePath: "", depth: 0)]
        var recordedSymlinks: [(relativePath: String, target: String)] = []
        var entryCount = 0

        while let current = stack.popLast() {
            try Task.checkCancellation()
            guard current.depth <= maximumCopyDepth else {
                throw RuntimeImportError.unsafePath("Directory nesting exceeded maximum depth.")
            }

            let currentSource = current.relativePath.isEmpty
                ? sourceRoot
                : sourceRoot.appendingPathComponent(current.relativePath, isDirectory: true)
            let children: [String]
            do {
                children = try fileManager.contentsOfDirectory(atPath: currentSource.path).sorted()
            } catch {
                throw RuntimeImportError.storageOperationFailed(
                    "Could not enumerate \(currentSource.path): \(error.localizedDescription)"
                )
            }

            for name in children {
                try Task.checkCancellation()
                if name == ".DS_Store" || name.hasPrefix("._") { continue }
                guard isSafePathComponent(name) else {
                    throw RuntimeImportError.unsafePath("Invalid entry name '\(name)'.")
                }
                if current.relativePath.isEmpty, excludingTopLevelNames.contains(name) {
                    continue
                }

                entryCount += 1
                guard entryCount <= maximumCopyEntries else {
                    throw RuntimeImportError.unsafePath("Source runtime exceeded maximum entry count.")
                }

                let relativePath = current.relativePath.isEmpty ? name : "\(current.relativePath)/\(name)"
                let childSource = sourceRoot.appendingPathComponent(relativePath)
                let childDestination = destinationRoot.appendingPathComponent(relativePath)

                var st = stat()
                guard lstat(childSource.path, &st) == 0 else {
                    throw RuntimeImportError.unsafePath("Unable to inspect '\(relativePath)'.")
                }
                let fileType = Int32(st.st_mode) & Int32(S_IFMT)
                guard (Int(st.st_mode) & 0o6000) == 0 else {
                    throw RuntimeImportError.unsafePath("Setuid/setgid bit rejected on '\(relativePath)'.")
                }
                let sanitizedMode = Int(st.st_mode) & 0o755

                switch fileType {
                case Int32(S_IFDIR):
                    do {
                        try fileManager.createDirectory(
                            at: childDestination,
                            withIntermediateDirectories: false,
                            attributes: [.posixPermissions: sanitizedMode | 0o700]
                        )
                    } catch {
                        throw RuntimeImportError.storageOperationFailed(
                            "Could not create staged directory '\(relativePath)': \(error.localizedDescription)"
                        )
                    }
                    stack.append(PendingDirectory(
                        relativePath: relativePath,
                        depth: current.depth + 1
                    ))

                case Int32(S_IFLNK):
                    guard allowRelativeSymlinks else {
                        throw RuntimeImportError.unsafePath(
                            "Symbolic link not permitted in this component: '\(relativePath)'."
                        )
                    }
                    let rawTarget: String
                    do {
                        rawTarget = try fileManager.destinationOfSymbolicLink(atPath: childSource.path)
                    } catch {
                        throw RuntimeImportError.unsafePath(
                            "Could not read symbolic link '\(relativePath)'."
                        )
                    }
                    _ = try resolveRelativeSymlinkTarget(
                        from: relativePath,
                        target: rawTarget
                    )
                    do {
                        try fileManager.createSymbolicLink(
                            atPath: childDestination.path,
                            withDestinationPath: rawTarget
                        )
                    } catch {
                        throw RuntimeImportError.storageOperationFailed(
                            "Could not preserve symbolic link '\(relativePath)': \(error.localizedDescription)"
                        )
                    }
                    recordedSymlinks.append((relativePath: relativePath, target: rawTarget))

                case Int32(S_IFREG):
                    try copyRegularFileSafely(
                        from: childSource,
                        to: childDestination,
                        mode: sanitizedMode | 0o200,
                        relativePath: relativePath,
                        fileManager: fileManager
                    )

                default:
                    throw RuntimeImportError.unsafePath(
                        "Special file type rejected at '\(relativePath)'."
                    )
                }
            }
        }

        for link in recordedSymlinks {
            try Task.checkCancellation()
            try verifySymlinkChainInsideRoot(
                relativePath: link.relativePath,
                rootURL: destinationRoot,
                fileManager: fileManager
            )
        }
    }

    private static func copyRegularFileSafely(
        from source: URL,
        to destination: URL,
        mode: Int,
        relativePath: String,
        fileManager: FileManager
    ) throws {
        guard fileManager.createFile(
            atPath: destination.path,
            contents: nil,
            attributes: [.posixPermissions: mode]
        ) else {
            throw RuntimeImportError.storageOperationFailed(
                "Could not create staged file '\(relativePath)'."
            )
        }
        guard let reader = try? FileHandle(forReadingFrom: source),
              let writer = try? FileHandle(forWritingTo: destination) else {
            throw RuntimeImportError.storageOperationFailed(
                "Could not open file streams for '\(relativePath)'."
            )
        }
        defer {
            try? reader.close()
            try? writer.close()
        }

        let chunkSize = 128 * 1024
        while let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty {
            try Task.checkCancellation()
            try writer.write(contentsOf: chunk)
        }
        try? fileManager.setAttributes(
            [.posixPermissions: mode],
            ofItemAtPath: destination.path
        )
    }

    private static func resolveRelativeSymlinkTarget(
        from relativePath: String,
        target: String
    ) throws -> String {
        guard !target.isEmpty else {
            throw RuntimeImportError.unsafePath(
                "Empty symbolic link target at '\(relativePath)'."
            )
        }
        guard !target.hasPrefix("/") else {
            throw RuntimeImportError.unsafePath(
                "Absolute symbolic link rejected at '\(relativePath)' -> '\(target)'."
            )
        }
        guard !target.contains("\0") else {
            throw RuntimeImportError.unsafePath(
                "Symbolic link target contains NUL byte at '\(relativePath)'."
            )
        }

        var parts = relativePath.split(separator: "/").map(String.init)
        guard !parts.isEmpty else {
            throw RuntimeImportError.unsafePath("Invalid symbolic link path '\(relativePath)'.")
        }
        parts.removeLast()

        for segment in target.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.isEmpty || segment == "." {
                continue
            } else if segment == ".." {
                guard !parts.isEmpty else {
                    throw RuntimeImportError.unsafePath(
                        "Symbolic link escapes component root: '\(relativePath)' -> '\(target)'."
                    )
                }
                parts.removeLast()
            } else {
                parts.append(String(segment))
            }
        }

        guard !parts.isEmpty else {
            throw RuntimeImportError.unsafePath(
                "Symbolic link resolves to component root itself at '\(relativePath)'."
            )
        }
        return parts.joined(separator: "/")
    }

    private static func verifySymlinkChainInsideRoot(
        relativePath: String,
        rootURL: URL,
        fileManager: FileManager
    ) throws {
        var current = relativePath
        var hops = 0
        while hops < maximumSymlinkHops {
            let url = rootURL.appendingPathComponent(current)
            var st = stat()
            guard lstat(url.path, &st) == 0 else {
                throw RuntimeImportError.unsafePath(
                    "Dangling symbolic link at '\(relativePath)' (missing '\(current)')."
                )
            }
            let type = Int32(st.st_mode) & Int32(S_IFMT)
            if type == Int32(S_IFLNK) {
                let nextTarget: String
                do {
                    nextTarget = try fileManager.destinationOfSymbolicLink(atPath: url.path)
                } catch {
                    throw RuntimeImportError.unsafePath(
                        "Could not read staged symbolic link '\(current)'."
                    )
                }
                current = try resolveRelativeSymlinkTarget(from: current, target: nextTarget)
                hops += 1
            } else {
                return
            }
        }
        throw RuntimeImportError.unsafePath(
            "Symbolic link loop or excessive indirection at '\(relativePath)'."
        )
    }

    // MARK: - Path & Size Helpers

    private static func isSafePathComponent(_ component: String) -> Bool {
        !component.isEmpty
            && component != "."
            && component != ".."
            && !component.contains("/")
            && !component.contains("\\")
            && !component.contains("\0")
    }

    private static func resolvedPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func samePath(_ lhs: URL, _ rhs: URL) -> Bool {
        resolvedPath(lhs) == resolvedPath(rhs)
    }

    private static func isPath(_ url: URL, insideOrEqual root: URL) -> Bool {
        let path = resolvedPath(url)
        let rootPath = resolvedPath(root)
        return path == rootPath || path.hasPrefix(rootPath + "/")
    }

    private static func queryAvailableDiskBytes(at url: URL) -> Int64? {
        var candidate = url.standardizedFileURL
        while posixType(at: candidate) == nil {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        if let values = try? candidate.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        ) {
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                return Int64(important)
            }
            if let regular = values.volumeAvailableCapacity {
                return Int64(regular)
            }
        }
        return nil
    }

    private static func byteSize(
        of url: URL,
        fileManager: FileManager
    ) -> Int64 {
        guard let type = posixType(at: url) else { return 0 }
        if type == Int32(S_IFREG) {
            return regularFileSize(at: url)
        }
        guard type == Int32(S_IFDIR) else { return 0 }

        var total: Int64 = 0
        var stack: [URL] = [url]
        while let current = stack.popLast() {
            let names = (try? fileManager.contentsOfDirectory(atPath: current.path)) ?? []
            for name in names {
                let child = current.appendingPathComponent(name)
                guard let childType = posixType(at: child) else { continue }
                if childType == Int32(S_IFDIR) {
                    stack.append(child)
                } else if childType == Int32(S_IFREG) {
                    total = saturatingAdd(total, regularFileSize(at: child))
                }
            }
        }
        return total
    }

    private static func regularFileSize(at url: URL) -> Int64 {
        var st = stat()
        guard lstat(url.path, &st) == 0,
              (Int32(st.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else {
            return 0
        }
        return Int64(st.st_size)
    }

    private static func posixType(at url: URL) -> Int32? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        return Int32(st.st_mode) & Int32(S_IFMT)
    }

    private static func saturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? (rhs > 0 ? Int64.max : Int64.min) : result
    }
}
