import Darwin
import Foundation

enum RuntimeRegistryError: LocalizedError, Equatable, Sendable {
    case unsafeSymbolicLink(String)
    case persistenceBlocked(String)
    case invalidTransition(runtimeID: String, from: RuntimeLifecycleState, to: RuntimeLifecycleState)
    case unknownRuntime(String)
    case storageOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsafeSymbolicLink(let path):
            return "Refusing to use a symbolic link in managed runtime storage: \(path)"
        case .persistenceBlocked(let reason):
            return "Runtime registry persistence is blocked: \(reason)"
        case .invalidTransition(let runtimeID, let from, let to):
            return "Invalid runtime lifecycle transition for \(runtimeID): \(from.rawValue) -> \(to.rawValue)."
        case .unknownRuntime(let id):
            return "Unknown runtime identifier: \(id)."
        case .storageOperationFailed(let reason):
            return "Runtime storage operation failed: \(reason)"
        }
    }
}

/// Persistent runtime registry and safe storage helpers for the universal on-demand runtime architecture.
///
/// The registry JSON lives at `<storageBase>/RuntimeRegistry/registry.json` and is written atomically
/// with private permissions. Unreadable or unsupported (future schema) files are preserved through
/// `CorruptFileBackup.preserve`; if preservation fails, persistence stays blocked and `save` refuses
/// to overwrite the original file.
struct RuntimeRegistry: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let registryDirectoryName = "RuntimeRegistry"
    static let registryFileName = "registry.json"
    static let runtimesDirectoryName = "Runtimes"
    static let downloadsDirectoryName = "Downloads"
    static let stagingDirectoryName = "Staging"
    static let bottlesDirectoryName = "Bottles"
    static let clientsDirectoryName = "Clients"

    var schemaVersion: Int
    var activeRuntimeID: String?
    var selectedRuntimeID: String?
    var lastKnownWorkingRuntimeID: String?
    var records: [String: RuntimeRecord]
    var migratedFromLegacy: Bool

    init(
        schemaVersion: Int = RuntimeRegistry.currentSchemaVersion,
        activeRuntimeID: String? = nil,
        selectedRuntimeID: String? = nil,
        lastKnownWorkingRuntimeID: String? = nil,
        records: [String: RuntimeRecord] = [:],
        migratedFromLegacy: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.activeRuntimeID = activeRuntimeID
        self.selectedRuntimeID = selectedRuntimeID
        self.lastKnownWorkingRuntimeID = lastKnownWorkingRuntimeID
        self.records = records
        self.migratedFromLegacy = migratedFromLegacy
    }

    static func makeDefault() -> RuntimeRegistry {
        RuntimeRegistry()
    }

    struct LoadResult: Equatable, Sendable {
        var registry: RuntimeRegistry
        var decodeFailed: Bool
        var backupURL: URL?
        /// True when an unreadable file could not be set aside (or a symlink was encountered),
        /// so callers must not persist over the original file.
        var persistenceBlocked: Bool

        init(
            registry: RuntimeRegistry,
            decodeFailed: Bool = false,
            backupURL: URL? = nil,
            persistenceBlocked: Bool = false
        ) {
            self.registry = registry
            self.decodeFailed = decodeFailed
            self.backupURL = backupURL
            self.persistenceBlocked = persistenceBlocked
        }
    }

    // MARK: - Locations

    static func registryDirectoryURL(storageBase: URL) -> URL {
        storageBase.appendingPathComponent(registryDirectoryName, isDirectory: true)
    }

    static func registryFileURL(storageBase: URL) -> URL {
        registryDirectoryURL(storageBase: storageBase)
            .appendingPathComponent(registryFileName, isDirectory: false)
    }

    // MARK: - Load & Save

    static func load(storageBase: URL, fileManager: FileManager = .default) -> LoadResult {
        let directory = registryDirectoryURL(storageBase: storageBase)
        let file = registryFileURL(storageBase: storageBase)

        let directoryType = posixType(at: directory)
        if directoryType == Int32(S_IFLNK) {
            return LoadResult(
                registry: makeDefault(),
                decodeFailed: true,
                backupURL: nil,
                persistenceBlocked: true
            )
        }
        if let directoryType, directoryType != Int32(S_IFDIR) {
            return LoadResult(
                registry: makeDefault(),
                decodeFailed: true,
                backupURL: nil,
                persistenceBlocked: true
            )
        }

        let fileType = posixType(at: file)
        if fileType == Int32(S_IFLNK) {
            return LoadResult(
                registry: makeDefault(),
                decodeFailed: true,
                backupURL: nil,
                persistenceBlocked: true
            )
        }
        guard let fileType else {
            // No registry yet.
            return LoadResult(registry: makeDefault())
        }
        guard fileType == Int32(S_IFREG) else {
            return LoadResult(
                registry: makeDefault(),
                decodeFailed: true,
                backupURL: nil,
                persistenceBlocked: true
            )
        }

        do {
            let data = try Data(contentsOf: file)
            let decoded = try JSONDecoder().decode(RuntimeRegistry.self, from: data)
            guard decoded.schemaVersion == currentSchemaVersion else {
                throw RuntimeRegistryError.storageOperationFailed(
                    "Unsupported RuntimeRegistry schemaVersion \(decoded.schemaVersion)."
                )
            }
            return LoadResult(registry: decoded)
        } catch {
            if let backup = CorruptFileBackup.preserve(file, fileManager: fileManager) {
                return LoadResult(
                    registry: makeDefault(),
                    decodeFailed: true,
                    backupURL: backup,
                    persistenceBlocked: false
                )
            }
            return LoadResult(
                registry: makeDefault(),
                decodeFailed: true,
                backupURL: nil,
                persistenceBlocked: true
            )
        }
    }

    static func save(
        _ registry: RuntimeRegistry,
        storageBase: URL,
        fileManager: FileManager = .default
    ) throws {
        let baseType = posixType(at: storageBase)
        if baseType == Int32(S_IFLNK) {
            throw RuntimeRegistryError.unsafeSymbolicLink(storageBase.path)
        }
        if let baseType, baseType != Int32(S_IFDIR) {
            throw RuntimeRegistryError.storageOperationFailed(
                "Storage base is not a directory: \(storageBase.path)."
            )
        }

        let directory = registryDirectoryURL(storageBase: storageBase)
        let file = registryFileURL(storageBase: storageBase)

        if let type = posixType(at: directory) {
            if type == Int32(S_IFLNK) {
                throw RuntimeRegistryError.unsafeSymbolicLink(directory.path)
            }
            guard type == Int32(S_IFDIR) else {
                throw RuntimeRegistryError.storageOperationFailed(
                    "Registry directory path exists but is not a directory: \(directory.path)."
                )
            }
        } else {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard posixType(at: directory) == Int32(S_IFDIR) else {
                throw RuntimeRegistryError.storageOperationFailed(
                    "Failed to create a real registry directory at \(directory.path)."
                )
            }
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        if let type = posixType(at: file) {
            if type == Int32(S_IFLNK) {
                throw RuntimeRegistryError.unsafeSymbolicLink(file.path)
            }
            guard type == Int32(S_IFREG) else {
                throw RuntimeRegistryError.storageOperationFailed(
                    "Registry path exists but is not a regular file: \(file.path)."
                )
            }
            // Never overwrite an unreadable or unsupported-schema registry. `load` normally
            // preserves it; this guard also protects direct `save` callers.
            do {
                let existingData = try Data(contentsOf: file)
                let existing = try JSONDecoder().decode(RuntimeRegistry.self, from: existingData)
                guard existing.schemaVersion == currentSchemaVersion else {
                    throw RuntimeRegistryError.persistenceBlocked(
                        "Existing registry.json has unsupported schemaVersion \(existing.schemaVersion)."
                    )
                }
            } catch let error as RuntimeRegistryError {
                throw error
            } catch {
                throw RuntimeRegistryError.persistenceBlocked(
                    "Existing registry.json is unreadable; it was not overwritten (\(error.localizedDescription))."
                )
            }
        }

        var normalized = registry
        normalized.schemaVersion = currentSchemaVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(normalized)
        } catch {
            throw RuntimeRegistryError.storageOperationFailed(
                "Could not encode runtime registry: \(error.localizedDescription)"
            )
        }

        if let existing = try? Data(contentsOf: file), existing == data {
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return
        }

        do {
            try data.write(to: file, options: .atomic)
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            throw RuntimeRegistryError.storageOperationFailed(
                "Could not write runtime registry atomically: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Record Helpers

    static func makeRecord(
        for descriptor: StandardRuntime.RuntimeDescriptor,
        state: RuntimeLifecycleState = .notInstalled,
        now: Date = Date()
    ) -> RuntimeRecord {
        RuntimeRecord(
            id: descriptor.id,
            family: descriptor.engine,
            version: descriptor.releaseTag,
            channel: RuntimeProviders.provider(for: descriptor.engine).channel,
            state: state,
            installPath: nil,
            previousVersionID: nil,
            sourceKind: nil,
            installedBytes: nil,
            lastVerifiedAt: nil,
            lastVerifiedSHA256Fingerprint: nil,
            lastSuccessfulLaunchAt: nil,
            failureStage: nil,
            failureReason: nil,
            updatedAt: now
        )
    }

    /// Updates (or creates) a runtime record while enforcing `RuntimeLifecycleState.canTransition(to:)`.
    @discardableResult
    mutating func recordTransition(
        id: String,
        to next: RuntimeLifecycleState,
        failureStage: String? = nil,
        failureReason: String? = nil,
        installedPath: String? = nil,
        installedBytes: Int64? = nil,
        sourceKind: RuntimeSourceKind? = nil,
        lastVerifiedAt: Date? = nil,
        fingerprint: String? = nil,
        now: Date = Date()
    ) throws -> RuntimeRecord {
        let emptyRecord: RuntimeRecord
        if let existing = records[id] {
            emptyRecord = existing
        } else {
            guard let descriptor = StandardRuntime.descriptor(id: id) else {
                throw RuntimeRegistryError.unknownRuntime(id)
            }
            emptyRecord = Self.makeRecord(for: descriptor, state: .notInstalled, now: now)
        }

        let previousState = records[id]?.state ?? .notInstalled
        guard previousState.canTransition(to: next) else {
            throw RuntimeRegistryError.invalidTransition(
                runtimeID: id,
                from: previousState,
                to: next
            )
        }

        var record = emptyRecord
        record.state = next

        if failureStage != nil || failureReason != nil {
            record.failureStage = failureStage
            record.failureReason = failureReason
        } else if next.isUsable {
            record.failureStage = nil
            record.failureReason = nil
        }

        if let installedPath {
            record.installPath = installedPath
        }
        if let installedBytes {
            record.installedBytes = installedBytes
        }
        if next == .removed || next == .notInstalled {
            record.installPath = nil
            record.installedBytes = nil
        }
        if let sourceKind {
            record.sourceKind = sourceKind
        }
        if let lastVerifiedAt {
            record.lastVerifiedAt = lastVerifiedAt
        }
        if let fingerprint {
            record.lastVerifiedSHA256Fingerprint = fingerprint
        }
        record.updatedAt = now

        records[id] = record

        if next == .active {
            activeRuntimeID = id
            selectedRuntimeID = id
        } else if activeRuntimeID == id {
            activeRuntimeID = nil
        }
        if next == .removed, selectedRuntimeID == id {
            selectedRuntimeID = nil
        }

        return record
    }

    @discardableResult
    mutating func recordSuccessfulLaunch(runtimeID: String, at date: Date = Date()) -> RuntimeRecord? {
        var record: RuntimeRecord
        if let existing = records[runtimeID] {
            record = existing
        } else if let descriptor = StandardRuntime.descriptor(id: runtimeID) {
            record = Self.makeRecord(for: descriptor, state: .notInstalled, now: date)
        } else {
            return nil
        }

        if record.state != .active,
           record.isUsable,
           record.state.canTransition(to: .active) {
            record.state = .active
        }
        record.lastSuccessfulLaunchAt = date
        record.failureStage = nil
        record.failureReason = nil
        record.updatedAt = date
        records[runtimeID] = record
        lastKnownWorkingRuntimeID = runtimeID
        if record.state == .active {
            activeRuntimeID = runtimeID
            selectedRuntimeID = runtimeID
        }
        return record
    }

    // MARK: - Offline Discovery

    /// Inspects only local managed storage (zero network access) and reconciles records for
    /// `StandardRuntime.manifest`. Never deletes or modifies runtime files on disk.
    mutating func discoverOffline(
        storageBase: URL,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) {
        schemaVersion = Self.currentSchemaVersion

        for descriptor in StandardRuntime.manifest {
            let container = StandardRuntime.runtimeContainerURL(
                descriptor: descriptor,
                storageBase: storageBase
            )
            let current = StandardRuntime.installedRoot(
                descriptor: descriptor,
                storageBase: storageBase
            )
            let existing = records[descriptor.id]

            let containerType = Self.posixType(at: container)
            let currentType = Self.posixType(at: current)

            let currentExists = currentType != nil
            let containerExists = containerType != nil
            let hasUnsafeType = containerType == Int32(S_IFLNK)
                || currentType == Int32(S_IFLNK)
                || (containerExists && containerType != Int32(S_IFDIR))
                || (currentExists && currentType != Int32(S_IFDIR))

            if hasUnsafeType {
                let updated = Self.updateRepairRequired(
                    existing: existing,
                    descriptor: descriptor,
                    installPath: currentExists ? current.path : nil,
                    installedBytes: currentExists ? Self.byteSize(of: current, fileManager: fileManager) : nil,
                    reason: "Managed runtime path contains a symbolic link or unexpected file type.",
                    now: now
                )
                records[descriptor.id] = updated
                if activeRuntimeID == descriptor.id { activeRuntimeID = nil }
                continue
            }

            if currentType == Int32(S_IFDIR) {
                let minimalInstalled = StandardRuntime.isInstalled(
                    descriptor: descriptor,
                    storageBase: storageBase,
                    fileManager: fileManager
                )
                var verificationError: Error?
                if minimalInstalled {
                    do {
                        try StandardRuntime.verifyInstalled(
                            descriptor: descriptor,
                            storageBase: storageBase,
                            fileManager: fileManager
                        )
                    } catch {
                        verificationError = error
                    }
                }

                if minimalInstalled, verificationError == nil {
                    var record = existing ?? Self.makeRecord(for: descriptor, now: now)
                    if !record.state.isUsable {
                        record.state = .ready
                    }
                    if record.state == .active, activeRuntimeID == nil {
                        activeRuntimeID = descriptor.id
                    }
                    record.installPath = current.path
                    record.installedBytes = Self.byteSize(of: current, fileManager: fileManager)
                    record.lastVerifiedAt = now
                    record.lastVerifiedSHA256Fingerprint = Self.runtimeFingerprint(
                        descriptor: descriptor,
                        wineRoot: current.appendingPathComponent("Wine", isDirectory: true)
                    )
                    record.failureStage = nil
                    record.failureReason = nil
                    if record.updatedAt > now || existing != record {
                        record.updatedAt = now
                    }
                    records[descriptor.id] = record
                } else {
                    let reason: String
                    if let verificationError {
                        reason = verificationError.localizedDescription
                    } else {
                        reason = "Runtime files are incomplete or missing required components."
                    }
                    let updated = Self.updateRepairRequired(
                        existing: existing,
                        descriptor: descriptor,
                        installPath: current.path,
                        installedBytes: Self.byteSize(of: current, fileManager: fileManager),
                        reason: reason,
                        now: now
                    )
                    records[descriptor.id] = updated
                    if activeRuntimeID == descriptor.id { activeRuntimeID = nil }
                }
                continue
            }

            // No real current directory.
            let hasLeftovers: Bool
            if containerExists {
                let children = (try? fileManager.contentsOfDirectory(atPath: container.path)) ?? []
                hasLeftovers = !children.isEmpty
            } else {
                hasLeftovers = false
            }

            if currentExists || hasLeftovers {
                let updated = Self.updateRepairRequired(
                    existing: existing,
                    descriptor: descriptor,
                    installPath: nil,
                    installedBytes: nil,
                    reason: currentExists
                        ? "Runtime current path is not a directory."
                        : "Runtime container is present without a current installation.",
                    now: now
                )
                records[descriptor.id] = updated
                if activeRuntimeID == descriptor.id { activeRuntimeID = nil }
            } else {
                var record = existing ?? Self.makeRecord(for: descriptor, now: now)
                if record.state != .notInstalled || record.installPath != nil
                    || record.failureStage != nil || record.failureReason != nil {
                    record.state = .notInstalled
                    record.installPath = nil
                    record.installedBytes = nil
                    record.failureStage = nil
                    record.failureReason = nil
                    record.updatedAt = now
                }
                records[descriptor.id] = record
                if activeRuntimeID == descriptor.id { activeRuntimeID = nil }
            }
        }
    }

    // MARK: - Legacy Selection Migration

    /// Versioned, idempotent, non-destructive mapping of legacy `VersionManager.rosettaProfiles`
    /// (Rosetta vs bundled FEX selection) into registry selection/records. Never touches
    /// `versions.json`; callers persist the registry separately if desired.
    @discardableResult
    mutating func migrateLegacySelection(
        from versionsManager: VersionManager,
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard !migratedFromLegacy else { return false }
        schemaVersion = Self.currentSchemaVersion

        discoverOffline(storageBase: storageBase, fileManager: fileManager)

        let prefersRosetta = versionsManager.rosettaProfiles?
            .contains(versionsManager.currentVersionID) == true
        let targetID = prefersRosetta ? StandardRuntime.rosetta.id : StandardRuntime.fex.id

        if selectedRuntimeID == nil {
            selectedRuntimeID = targetID
        }

        if let targetRecord = records[targetID], targetRecord.isUsable {
            if lastKnownWorkingRuntimeID == nil {
                lastKnownWorkingRuntimeID = targetID
            }
            if var record = records[targetID], record.sourceKind == nil {
                record.sourceKind = .migratedManaged
                records[targetID] = record
            }
        }

        migratedFromLegacy = true
        return true
    }

    // MARK: - Storage Summary

    static func storageSummary(
        storageBase: URL,
        launcherAppURL: URL = Bundle.main.bundleURL,
        fileManager: FileManager = .default
    ) -> RuntimeStorageSummary {
        let skipBackup: (URL, String) -> Bool = { _, name in
            isBackupFileName(name)
        }

        let fexContainer = StandardRuntime.runtimeContainerURL(
            descriptor: StandardRuntime.fex,
            storageBase: storageBase
        )
        let rosettaContainer = StandardRuntime.runtimeContainerURL(
            descriptor: StandardRuntime.rosetta,
            storageBase: storageBase
        )

        let fexBottle = storageBase
            .appendingPathComponent(bottlesDirectoryName, isDirectory: true)
            .appendingPathComponent(RuntimeProviders.fex.bottleDirectoryName, isDirectory: true)
        let rosettaBottle = storageBase
            .appendingPathComponent(bottlesDirectoryName, isDirectory: true)
            .appendingPathComponent(RuntimeProviders.rosetta.bottleDirectoryName, isDirectory: true)

        let skipBottleContents: (URL, String) -> Bool = { child, name in
            if isBackupFileName(name) { return true }
            if name == "graphics-cache" {
                let parent = child.deletingLastPathComponent().standardizedFileURL.path
                return parent == fexBottle.standardizedFileURL.path
                    || parent == rosettaBottle.standardizedFileURL.path
            }
            return false
        }

        let launcherBytes = byteSize(
            of: launcherAppURL,
            fileManager: fileManager,
            skip: skipBackup
        )
        let fexRuntimeBytes = byteSize(
            of: fexContainer,
            fileManager: fileManager,
            skip: skipBackup
        )
        let rosettaRuntimeBytes = byteSize(
            of: rosettaContainer,
            fileManager: fileManager,
            skip: skipBackup
        )
        let downloadCacheBytes = byteSize(
            of: storageBase.appendingPathComponent(downloadsDirectoryName, isDirectory: true),
            fileManager: fileManager,
            skip: skipBackup
        )
        let stagingBytes = saturatingAdd(
            byteSize(
                of: storageBase.appendingPathComponent(stagingDirectoryName, isDirectory: true),
                fileManager: fileManager,
                skip: skipBackup
            ),
            byteSize(
                of: storageBase
                    .appendingPathComponent(runtimesDirectoryName, isDirectory: true)
                    .appendingPathComponent("staging", isDirectory: true),
                fileManager: fileManager,
                skip: skipBackup
            )
        )
        let fexBottleBytes = byteSize(
            of: fexBottle,
            fileManager: fileManager,
            skip: skipBottleContents
        )
        let rosettaBottleBytes = byteSize(
            of: rosettaBottle,
            fileManager: fileManager,
            skip: skipBottleContents
        )
        let clientOverlayBytes = byteSize(
            of: storageBase.appendingPathComponent(clientsDirectoryName, isDirectory: true),
            fileManager: fileManager,
            skip: skipBackup
        )
        let graphicsCacheBytes = saturatingAdd(
            byteSize(
                of: fexBottle.appendingPathComponent("graphics-cache", isDirectory: true),
                fileManager: fileManager,
                skip: skipBackup
            ),
            byteSize(
                of: rosettaBottle.appendingPathComponent("graphics-cache", isDirectory: true),
                fileManager: fileManager,
                skip: skipBackup
            )
        )
        let backupBytes = backupFilesByteSize(
            under: storageBase,
            fileManager: fileManager
        )

        return RuntimeStorageSummary(
            launcherBytes: launcherBytes,
            fexRuntimeBytes: fexRuntimeBytes,
            rosettaRuntimeBytes: rosettaRuntimeBytes,
            downloadCacheBytes: downloadCacheBytes,
            stagingBytes: stagingBytes,
            fexBottleBytes: fexBottleBytes,
            rosettaBottleBytes: rosettaBottleBytes,
            clientOverlayBytes: clientOverlayBytes,
            graphicsCacheBytes: graphicsCacheBytes,
            backupBytes: backupBytes
        )
    }

    // MARK: - Safe Cleanup Helpers

    /// Removes leftover entries under `<storageBase>/Staging/` (and `Runtimes/staging/`).
    /// Never follows symlinks and never touches runtimes, bottles, clients, or game assets.
    static func cleanAbandonedStaging(
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Int64 {
        var freed: Int64 = 0
        let roots = [
            storageBase.appendingPathComponent(stagingDirectoryName, isDirectory: true),
            storageBase
                .appendingPathComponent(runtimesDirectoryName, isDirectory: true)
                .appendingPathComponent("staging", isDirectory: true)
        ]
        for root in roots {
            guard posixType(at: root) == Int32(S_IFDIR) else { continue }
            freed = saturatingAdd(freed, removeChildren(of: root, fileManager: fileManager) { _ in true })
        }
        return freed
    }

    /// Removes completed download cache entries under `<storageBase>/Downloads/`.
    /// Partial/in-progress downloads and directories are left untouched.
    static func cleanCompletedDownloads(
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Int64 {
        let downloads = storageBase.appendingPathComponent(downloadsDirectoryName, isDirectory: true)
        guard posixType(at: downloads) == Int32(S_IFDIR) else { return 0 }
        let inProgressSuffixes = [
            ".part", ".part.etag", ".partial", ".download", ".downloading", ".tmp", ".incomplete"
        ]
        return removeChildren(of: downloads, fileManager: fileManager) { child in
            let name = child.lastPathComponent.lowercased()
            guard !inProgressSuffixes.contains(where: { name.hasSuffix($0) }) else { return false }
            return posixType(at: child) == Int32(S_IFREG)
        }
    }

    /// Clears the graphics cache inside the dedicated bottle for `engine`.
    /// Game assets, bottle state, and runtime installations are never touched.
    static func clearGraphicsCaches(
        for engine: StandardRuntime.RuntimeEngine,
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Int64 {
        let provider = RuntimeProviders.provider(for: engine)
        let bottles = storageBase.appendingPathComponent(bottlesDirectoryName, isDirectory: true)
        guard posixType(at: bottles) == Int32(S_IFDIR) else { return 0 }
        let bottle = bottles.appendingPathComponent(provider.bottleDirectoryName, isDirectory: true)
        guard posixType(at: bottle) == Int32(S_IFDIR) else { return 0 }
        let cache = bottle.appendingPathComponent("graphics-cache", isDirectory: true)
        guard posixType(at: cache) == Int32(S_IFDIR) else { return 0 }
        let freed = byteSize(of: cache, fileManager: fileManager)
        do {
            try fileManager.removeItem(at: cache)
            return freed
        } catch {
            return 0
        }
    }

    /// Removes a rollback snapshot only when the current installation verifies successfully.
    /// Never deletes the current/active runtime or the last remaining usable copy.
    static func removeUnusedRollback(
        for engine: StandardRuntime.RuntimeEngine,
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Int64 {
        let descriptor: StandardRuntime.RuntimeDescriptor = engine == .fex
            ? StandardRuntime.fex
            : StandardRuntime.rosetta
        guard StandardRuntime.isInstalled(
            descriptor: descriptor,
            storageBase: storageBase,
            fileManager: fileManager
        ) else {
            return 0
        }
        do {
            try StandardRuntime.verifyInstalled(
                descriptor: descriptor,
                storageBase: storageBase,
                fileManager: fileManager
            )
        } catch {
            return 0
        }

        let container = StandardRuntime.runtimeContainerURL(
            descriptor: descriptor,
            storageBase: storageBase
        )
        guard posixType(at: container) == Int32(S_IFDIR) else { return 0 }
        let previous = StandardRuntime.rollbackRoot(
            descriptor: descriptor,
            storageBase: storageBase
        )
        guard posixType(at: previous) == Int32(S_IFDIR) else { return 0 }
        let freed = byteSize(of: previous, fileManager: fileManager)
        do {
            try fileManager.removeItem(at: previous)
            return freed
        } catch {
            return 0
        }
    }

    // MARK: - Internal Helpers

    private static func updateRepairRequired(
        existing: RuntimeRecord?,
        descriptor: StandardRuntime.RuntimeDescriptor,
        installPath: String?,
        installedBytes: Int64?,
        reason: String,
        now: Date
    ) -> RuntimeRecord {
        var record = existing ?? makeRecord(for: descriptor, now: now)
        record.state = .repairRequired
        record.installPath = installPath
        record.installedBytes = installedBytes
        record.failureStage = "offline_discovery"
        record.failureReason = reason
        record.updatedAt = now
        return record
    }

    private static func runtimeFingerprint(
        descriptor: StandardRuntime.RuntimeDescriptor,
        wineRoot: URL
    ) -> String? {
        let lockURL = wineRoot.appendingPathComponent(descriptor.lockFileRelativePath, isDirectory: false)
        guard posixType(at: lockURL) == Int32(S_IFREG) else { return nil }
        return TurtleClientFingerprint.sha256Hex(of: lockURL)
    }

    private static func isBackupFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains(".backup") || lower.contains(".corrupt-")
    }

    private static func backupFilesByteSize(
        under root: URL,
        fileManager: FileManager
    ) -> Int64 {
        guard posixType(at: root) == Int32(S_IFDIR) else { return 0 }
        var total: Int64 = 0
        var stack: [URL] = [root]
        while let current = stack.popLast() {
            let children = (try? fileManager.contentsOfDirectory(atPath: current.path)) ?? []
            for name in children {
                let child = current.appendingPathComponent(name)
                guard let type = posixType(at: child) else { continue }
                if type == Int32(S_IFLNK) { continue }
                if type == Int32(S_IFDIR) {
                    stack.append(child)
                } else if type == Int32(S_IFREG), isBackupFileName(name) {
                    total = saturatingAdd(total, regularFileSize(at: child))
                }
            }
        }
        return total
    }

    private static func removeChildren(
        of directory: URL,
        fileManager: FileManager,
        filter: (URL) -> Bool
    ) -> Int64 {
        guard posixType(at: directory) == Int32(S_IFDIR) else { return 0 }
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        var freed: Int64 = 0
        for name in names {
            let child = directory.appendingPathComponent(name)
            guard filter(child) else { continue }
            guard let type = posixType(at: child) else { continue }
            if type == Int32(S_IFLNK) {
                if (try? fileManager.removeItem(at: child)) != nil {
                    // Symlink itself occupies no target bytes.
                }
                continue
            }
            let size = (type == Int32(S_IFDIR) || type == Int32(S_IFREG))
                ? byteSize(of: child, fileManager: fileManager)
                : 0
            do {
                try fileManager.removeItem(at: child)
                freed = saturatingAdd(freed, size)
            } catch {
                continue
            }
        }
        return freed
    }

    private static func byteSize(
        of url: URL,
        fileManager: FileManager,
        skip: ((URL, String) -> Bool)? = nil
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
                if skip?(child, name) == true { continue }
                guard let childType = posixType(at: child) else { continue }
                if childType == Int32(S_IFDIR) {
                    stack.append(child)
                } else if childType == Int32(S_IFREG) {
                    total = saturatingAdd(total, regularFileSize(at: child))
                }
                // Symbolic links and special files are not followed or counted.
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

/// Serializes mutating runtime operations so conflicting install/repair/remove/switch/import
/// actions cannot overlap on the same runtime or globally (when `runtimeID` is nil or the
/// operation is a switch/cleanup operation).
actor RuntimeOperationCoordinator {
    enum Operation: String, Equatable, Sendable {
        case install
        case repair
        case remove
        case switchRuntime = "switch"
        case importRuntime = "import"
        case verify
        case cleanup
    }

    struct Lease: Equatable, Sendable {
        let id: UUID
        let operation: Operation
        let runtimeID: String?
    }

    enum CoordinationError: LocalizedError, Equatable, Sendable {
        case operationInProgress(operation: Operation, runtimeID: String?)

        var errorDescription: String? {
            switch self {
            case .operationInProgress(let operation, let runtimeID):
                if let runtimeID {
                    return "Another runtime operation is already in progress for \(runtimeID) or globally (active: \(operation.rawValue))."
                }
                return "Another runtime operation is already in progress globally (active: \(operation.rawValue))."
            }
        }
    }

    static let shared = RuntimeOperationCoordinator()

    private var leases: [UUID: Lease] = [:]

    init() {}

    private func effectiveRuntimeID(for operation: Operation, runtimeID: String?) -> String? {
        switch operation {
        case .switchRuntime, .cleanup:
            return nil
        default:
            return runtimeID
        }
    }

    func acquire(_ operation: Operation, runtimeID: String? = nil) throws -> Lease {
        let effectiveID = effectiveRuntimeID(for: operation, runtimeID: runtimeID)
        let conflict = leases.values.first { active in
            if let requestedID = effectiveID {
                guard let activeID = active.runtimeID else { return true }
                return activeID == requestedID
            }
            // A global operation conflicts with every active operation.
            return true
        }
        if let conflict {
            throw CoordinationError.operationInProgress(
                operation: conflict.operation,
                runtimeID: conflict.runtimeID
            )
        }

        let lease = Lease(id: UUID(), operation: operation, runtimeID: effectiveID)
        leases[lease.id] = lease
        return lease
    }

    func release(_ lease: Lease) {
        leases.removeValue(forKey: lease.id)
    }

    func end(_ lease: Lease) {
        leases.removeValue(forKey: lease.id)
    }

    func isBusy(runtimeID: String? = nil) -> Bool {
        if let runtimeID {
            return leases.values.contains { lease in
                lease.runtimeID == nil || lease.runtimeID == runtimeID
            }
        }
        return !leases.isEmpty
    }

    func isBusyGlobally() -> Bool {
        !leases.isEmpty
    }

    func activeLeases() -> [Lease] {
        Array(leases.values)
    }

    func withExclusiveOperation<T: Sendable>(
        _ operation: Operation,
        runtimeID: String? = nil,
        perform body: @Sendable () async throws -> T
    ) async throws -> T {
        let lease = try acquire(operation, runtimeID: runtimeID)
        defer { leases.removeValue(forKey: lease.id) }
        return try await body()
    }
}
