import Foundation

/// Unified coordinator for TurtleSilicon's universal on-demand FEX and Rosetta runtimes.
///
/// Orchestrates `RuntimeProviders`, `RuntimeRegistry`, `RuntimeDownloader`,
/// `RuntimeArchiveExtractor`, `RuntimeImportService`, `StandardRuntime`, and
/// `RuntimeOperationCoordinator` without executing upstream apps or mixing
/// runtime components.
enum UniversalRuntimeManager {
    struct InstallProgress: Equatable, Sendable {
        let runtimeID: String
        let stage: RuntimeLifecycleState
        let fraction: Double
        let bytesPerSecond: Double?
        let estimatedRemainingSeconds: Double?
        let detail: String
    }

    /// Downloads, verifies, extracts, validates, atomically activates, and registers
    /// a pinned runtime package (FEX ZIP or Rosetta DMG).
    @discardableResult
    static func install(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL = RuntimeSession.home,
        forceRedownload: Bool = false,
        progress: @escaping @Sendable (InstallProgress) -> Void = { _ in }
    ) async throws -> RuntimeRecord {
        let provider = RuntimeProviders.provider(for: descriptor.engine)
        return try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .install,
            runtimeID: descriptor.id
        ) {
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            var registry = loaded.registry
            let canPersist = !loaded.persistenceBlocked

            func saveIfAllowed() {
                guard canPersist else { return }
                try? RuntimeRegistry.save(registry, storageBase: storageBase)
            }

            func transition(
                _ state: RuntimeLifecycleState,
                stage: String? = nil,
                reason: String? = nil,
                fraction: Double = 0,
                speed: Double? = nil,
                eta: Double? = nil,
                detail: String = ""
            ) {
                try? registry.recordTransition(
                    id: descriptor.id,
                    to: state,
                    failureStage: stage,
                    failureReason: reason
                )
                saveIfAllowed()
                progress(InstallProgress(
                    runtimeID: descriptor.id,
                    stage: state,
                    fraction: min(max(fraction, 0), 1),
                    bytesPerSecond: speed,
                    estimatedRemainingSeconds: eta,
                    detail: detail.isEmpty ? state.displayName : detail
                ))
            }

            do {
                try Task.checkCancellation()
                transition(.checkingCompatibility, fraction: 0.01, detail: "Checking host compatibility…")

                let appleRosettaOK = descriptor.engine == .rosetta
                    ? await RosettaInstaller.appleAvailable()
                    : false
                let compat = provider.checkHostCompatibility(
                    currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
                    isARM64Host: RuntimeHostProbe.isARM64Host(),
                    isAppleRosettaInstalled: appleRosettaOK
                )
                guard compat.isSupported else {
                    transition(.incompatible, stage: "compatibility", reason: compat.summary, detail: compat.summary)
                    throw StandardRuntimeError.invalidLock(compat.summary)
                }
                if descriptor.engine == .rosetta && !appleRosettaOK {
                    transition(.incompatible, stage: "apple-rosetta", reason: "Apple Rosetta 2 is required.", detail: "Apple Rosetta 2 is required.")
                    throw RosettaInstallerError.appleRosettaMissing
                }

                transition(.available, fraction: 0.02)
                transition(.downloading, fraction: 0.03, detail: "Downloading \(descriptor.releaseTag)…")

                let cachedArchive = try await RuntimeDownloader.download(
                    descriptor: descriptor,
                    storageBase: storageBase,
                    forceRedownload: forceRedownload
                ) { dl in
                    progress(InstallProgress(
                        runtimeID: descriptor.id,
                        stage: .downloading,
                        fraction: 0.03 + dl.fraction * 0.62,
                        bytesPerSecond: dl.bytesPerSecond,
                        estimatedRemainingSeconds: dl.estimatedRemainingSeconds,
                        detail: "Downloading \(descriptor.releaseTag)…"
                    ))
                }

                try Task.checkCancellation()
                transition(.downloaded, fraction: 0.65, detail: "Download complete.")
                transition(.verifyingArchive, fraction: 0.66, detail: "Verifying archive integrity…")
                try RuntimeDownloader.verifyArchive(at: cachedArchive, descriptor: descriptor, removeOnFailure: true)

                try Task.checkCancellation()
                transition(.extracting, fraction: 0.72, detail: "Extracting verified archive…")
                let stageDir = try await RuntimeArchiveExtractor.extract(
                    archiveURL: cachedArchive,
                    descriptor: descriptor,
                    stagingRoot: StandardRuntime.stagingRoot(storageBase: storageBase)
                ) { frac in
                    progress(InstallProgress(
                        runtimeID: descriptor.id,
                        stage: .extracting,
                        fraction: 0.72 + min(max(frac, 0), 1) * 0.20,
                        bytesPerSecond: nil,
                        estimatedRemainingSeconds: nil,
                        detail: "Extracting and verifying components…"
                    ))
                }
                defer { try? FileManager.default.removeItem(at: stageDir) }

                try Task.checkCancellation()
                transition(.verifyingComponents, fraction: 0.93, detail: "Validating extracted components…")
                try StandardRuntime.verifyStage(stageDir, descriptor: descriptor)

                try Task.checkCancellation()
                transition(.installing, fraction: 0.96, detail: "Activating runtime atomically…")
                try StandardRuntime.activate(
                    stage: stageDir,
                    descriptor: descriptor,
                    storageBase: storageBase
                )
                RuntimeSession.invalidateVerificationCache(for: descriptor.id)

                let installedRoot = StandardRuntime.installedRoot(descriptor: descriptor, storageBase: storageBase)
                let installedBytes = RuntimeSession.installedSize(for: descriptor)
                let record = try registry.recordTransition(
                    id: descriptor.id,
                    to: .installed,
                    installedPath: installedRoot.path,
                    installedBytes: installedBytes,
                    sourceKind: .remoteDownload,
                    lastVerifiedAt: Date(),
                    fingerprint: descriptor.sha256
                )
                saveIfAllowed()
                progress(InstallProgress(
                    runtimeID: descriptor.id,
                    stage: .installed,
                    fraction: 1.0,
                    bytesPerSecond: nil,
                    estimatedRemainingSeconds: 0,
                    detail: "\(descriptor.releaseTag) installed and verified."
                ))
                return record
            } catch is CancellationError {
                try? registry.recordTransition(
                    id: descriptor.id,
                    to: .downloadCancelled,
                    failureStage: "download",
                    failureReason: "Cancelled by user; resumable partial data retained if safe."
                )
                saveIfAllowed()
                throw CancellationError()
            } catch {
                try? registry.recordTransition(
                    id: descriptor.id,
                    to: .installationFailed,
                    failureStage: registry.records[descriptor.id]?.state.rawValue ?? "install",
                    failureReason: error.localizedDescription
                )
                saveIfAllowed()
                throw error
            }
        }
    }

    /// Installs a verified local official `.zip` or `.dmg` archive offline without network access.
    @discardableResult
    static func installFromLocalArchive(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL = RuntimeSession.home,
        progress: @escaping @Sendable (InstallProgress) -> Void = { _ in }
    ) async throws -> RuntimeRecord {
        try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .install,
            runtimeID: descriptor.id
        ) {
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            var registry = loaded.registry
            let canPersist = !loaded.persistenceBlocked
            let previousRecord = registry.records[descriptor.id]
            let wasUsable = previousRecord?.isUsable == true
            func saveIfAllowed() {
                if canPersist {
                    try? RuntimeRegistry.save(registry, storageBase: storageBase)
                }
            }

            let provider = RuntimeProviders.provider(for: descriptor.engine)
            let appleRosettaOK = descriptor.engine == .rosetta ? await RosettaInstaller.appleAvailable() : false
            let compat = provider.checkHostCompatibility(
                currentMacOS: ProcessInfo.processInfo.operatingSystemVersion,
                isARM64Host: RuntimeHostProbe.isARM64Host(),
                isAppleRosettaInstalled: appleRosettaOK
            )
            guard compat.isSupported else {
                if !wasUsable {
                    try? registry.recordTransition(
                        id: descriptor.id,
                        to: .incompatible,
                        failureStage: "checking_compatibility",
                        failureReason: compat.reasons.first ?? compat.summary
                    )
                    saveIfAllowed()
                }
                throw RosettaInstallerError.unsupportedHost(compat.reasons.first ?? compat.summary)
            }
            if descriptor.engine == .rosetta && !compat.missingSystemDependencies.isEmpty {
                throw RosettaInstallerError.appleRosettaMissing
            }

            try? registry.recordTransition(id: descriptor.id, to: .verifyingArchive)
            saveIfAllowed()
            progress(InstallProgress(
                runtimeID: descriptor.id,
                stage: .verifyingArchive,
                fraction: 0.05,
                bytesPerSecond: nil,
                estimatedRemainingSeconds: nil,
                detail: "Verifying local archive checksum and size…"
            ))

            do {
                let installedRoot = try await RuntimeArchiveExtractor.installLocalArchive(
                    at: archiveURL,
                    descriptor: descriptor,
                    storageBase: storageBase
                ) { frac in
                    let stage: RuntimeLifecycleState = frac < 0.15 ? .verifyingArchive : (frac < 0.7 ? .extracting : (frac < 0.9 ? .verifyingComponents : .installing))
                    progress(InstallProgress(
                        runtimeID: descriptor.id,
                        stage: stage,
                        fraction: min(max(frac, 0), 1),
                        bytesPerSecond: nil,
                        estimatedRemainingSeconds: nil,
                        detail: frac < 0.15 ? "Verifying local archive checksum and size…" : "Installing from local archive…"
                    ))
                }
                RuntimeSession.invalidateVerificationCache(for: descriptor.id)

                try? registry.recordTransition(id: descriptor.id, to: .verifyingComponents)
                try? registry.recordTransition(id: descriptor.id, to: .installing)
                let record = try registry.recordTransition(
                    id: descriptor.id,
                    to: .installed,
                    installedPath: installedRoot.path,
                    installedBytes: RuntimeSession.installedSize(for: descriptor),
                    sourceKind: .localArchive,
                    lastVerifiedAt: Date(),
                    fingerprint: descriptor.sha256
                )
                saveIfAllowed()
                return record
            } catch {
                // Preserve an already working installation if local reinstall fails before activation.
                if wasUsable, let prev = previousRecord {
                    var preserved = prev
                    preserved.failureStage = "local_archive"
                    preserved.failureReason = error.localizedDescription
                    preserved.updatedAt = Date()
                    registry.records[descriptor.id] = preserved
                } else {
                    try? registry.recordTransition(
                        id: descriptor.id,
                        to: .installationFailed,
                        failureStage: registry.records[descriptor.id]?.state.rawValue ?? "local_archive",
                        failureReason: error.localizedDescription
                    )
                }
                saveIfAllowed()
                throw error
            }
        }
    }

    /// Non-destructively imports an existing verified runtime bundle into managed external storage.
    @discardableResult
    static func importExisting(
        _ candidate: RuntimeImportService.ImportCandidate,
        storageBase: URL = RuntimeSession.home
    ) async throws -> RuntimeRecord {
        try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .importRuntime,
            runtimeID: candidate.descriptorID
        ) {
            let record = try RuntimeImportService.importCandidate(candidate, storageBase: storageBase)
            RuntimeSession.invalidateVerificationCache(for: candidate.descriptorID)
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            if !loaded.persistenceBlocked {
                var registry = loaded.registry
                registry.records[record.id] = record
                try? RuntimeRegistry.save(registry, storageBase: storageBase)
            }
            return record
        }
    }

    /// Verifies an installed runtime and updates its persistent registry record.
    static func verify(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL = RuntimeSession.home
    ) async throws {
        try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .verify,
            runtimeID: descriptor.id
        ) {
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            var registry = loaded.registry
            let canPersist = !loaded.persistenceBlocked
            do {
                try StandardRuntime.verifyInstalled(descriptor: descriptor, storageBase: storageBase)
                let root = StandardRuntime.installedRoot(descriptor: descriptor, storageBase: storageBase)
                let current = registry.records[descriptor.id]?.state ?? .installed
                let targetState: RuntimeLifecycleState = current == .active ? .active : .ready
                if current.canTransition(to: targetState) {
                    try? registry.recordTransition(
                        id: descriptor.id,
                        to: targetState,
                        installedPath: root.path,
                        installedBytes: RuntimeSession.installedSize(for: descriptor),
                        lastVerifiedAt: Date(),
                        fingerprint: descriptor.sha256
                    )
                }
                if canPersist { try? RuntimeRegistry.save(registry, storageBase: storageBase) }
            } catch {
                try? registry.recordTransition(
                    id: descriptor.id,
                    to: .repairRequired,
                    failureStage: "verify",
                    failureReason: error.localizedDescription
                )
                if canPersist { try? RuntimeRegistry.save(registry, storageBase: storageBase) }
                throw error
            }
        }
    }

    /// Rolls back to the verified previous runtime snapshot (never deleting the active bottle).
    static func rollback(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL = RuntimeSession.home
    ) async throws {
        try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .repair,
            runtimeID: descriptor.id
        ) {
            try RuntimeSession.ensureIdle()
            try StandardRuntime.rollback(descriptor: descriptor, storageBase: storageBase)
            RuntimeSession.invalidateVerificationCache(for: descriptor.id)
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            if !loaded.persistenceBlocked {
                var registry = loaded.registry
                let root = StandardRuntime.installedRoot(descriptor: descriptor, storageBase: storageBase)
                try? registry.recordTransition(
                    id: descriptor.id,
                    to: .installed,
                    installedPath: root.path,
                    installedBytes: RuntimeSession.installedSize(for: descriptor),
                    lastVerifiedAt: Date(),
                    fingerprint: descriptor.sha256
                )
                try? RuntimeRegistry.save(registry, storageBase: storageBase)
            }
        }
    }

    /// Uninstalls a managed runtime package without deleting Wine bottles or game files.
    static func uninstall(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL = RuntimeSession.home
    ) async throws {
        try await RuntimeOperationCoordinator.shared.withExclusiveOperation(
            .remove,
            runtimeID: descriptor.id
        ) {
            try RuntimeSession.ensureIdle()
            let loaded = RuntimeRegistry.load(storageBase: storageBase)
            var registry = loaded.registry
            let canPersist = !loaded.persistenceBlocked
            if registry.activeRuntimeID == descriptor.id {
                throw RuntimeRegistryError.storageOperationFailed(
                    "Cannot remove the currently active runtime. Switch runtimes first."
                )
            }
            try? registry.recordTransition(id: descriptor.id, to: .removing)
            if canPersist { try? RuntimeRegistry.save(registry, storageBase: storageBase) }
            try StandardRuntime.uninstall(descriptor: descriptor, storageBase: storageBase)
            RuntimeSession.invalidateVerificationCache(for: descriptor.id)
            try? registry.recordTransition(id: descriptor.id, to: .removed)
            if canPersist { try? RuntimeRegistry.save(registry, storageBase: storageBase) }
        }
    }

    /// Classifies runtime/launch errors into actionable recovery categories without triggering fallback loops.
    static func classifyFailure(_ error: Error) -> RuntimeFailureCategory {
        if let rosetta = error as? RosettaInstallerError {
            switch rosetta {
            case .appleRosettaMissing, .appleRosettaUnavailableOnHost, .appleRosettaInstallFailed:
                return .missingAppleRosetta
            case .unsupportedHost:
                return .unsupportedOS
            case .invalidRuntime, .checksumMismatch, .sizeMismatch, .missingComponent, .unsafeArchiveEntry:
                return .invalidRuntime
            default:
                return .unknown
            }
        }
        if let downloader = error as? RuntimeDownloaderError {
            switch downloader {
            case .archiveMissing:
                return .missingRuntime
            case .sizeMismatch, .checksumMismatch, .invalidDescriptor:
                return .invalidRuntime
            case .storageFailed, .invalidDownloadDirectory:
                return .permissionFailure
            default:
                return .unknown
            }
        }
        if let extractor = error as? RuntimeArchiveExtractorError {
            switch extractor {
            case .archiveMissing:
                return .missingRuntime
            case .sizeMismatch, .checksumMismatch, .verificationFailed, .invalidArchive,
                 .zip64Unsupported, .entryLimitExceeded, .uncompressedSizeLimitExceeded,
                 .compressionRatioExceeded, .unsafeArchiveEntry, .missingExpectedEntry,
                 .missingComponent, .appBundleNotFound, .invalidStage, .archiveFormatMismatch,
                 .unsupportedArchiveFormat, .invalidDescriptor:
                return .invalidRuntime
            case .stagingFailed, .activationFailed:
                return .permissionFailure
            default:
                return .unknown
            }
        }
        if let standard = error as? StandardRuntimeError {
            switch standard {
            case .notInstalled:
                return .missingRuntime
            case .missingComponent, .checksumMismatch, .sizeMismatch, .architectureMismatch, .invalidLock, .unsafeSymlink, .pathEscape, .unexpectedComponent, .notExecutable:
                return .invalidRuntime
            default:
                return .unknown
            }
        }
        let message = error.localizedDescription.lowercased()
        if message.contains("vk_khr_surface") {
            return .missingVulkanExtension
        }
        if message.contains("d3d9.dll") && message.contains("match") {
            return .graphicsVersionMismatch
        }
        if message.contains("dxvk") || message.contains("vulkan") || message.contains("kosmickrisp") {
            return .graphicsInitializationFailed
        }
        if message.contains("rosetta") {
            return .missingAppleRosetta
        }
        if message.contains("macos") && message.contains("require") {
            return .unsupportedOS
        }
        if message.contains("permission") || message.contains("eperm") {
            return .permissionFailure
        }
        if message.contains("dlls.txt") || message.contains("vanillahelpers") || message.contains("winerosetta") {
            return .dllCompatibilityFailure
        }
        if message.contains("bottle") || message.contains("wineprefix") {
            return .invalidBottle
        }
        if message.contains("executable not found") || message.contains("wow.exe") {
            return .missingExecutable
        }
        return .unknown
    }
}
