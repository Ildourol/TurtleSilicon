import Foundation

/// Extensible runtime release channel identifiers.
enum RuntimeChannel: String, Codable, CaseIterable, Equatable, Sendable {
    case fexPreview = "fex-preview"
    case rosettaCompatibility = "rosetta-compatibility"
    case fexStable = "fex-stable"
    case fexExperimental = "fex-experimental"

    var displayName: String {
        switch self {
        case .fexPreview: return "FEX Preview"
        case .rosettaCompatibility: return "Rosetta Compatibility"
        case .fexStable: return "FEX Stable"
        case .fexExperimental: return "FEX Experimental"
        }
    }

    var isPreview: Bool {
        self == .fexPreview || self == .fexExperimental
    }
}

/// Persistent lifecycle states for any managed runtime package.
enum RuntimeLifecycleState: String, Codable, CaseIterable, Equatable, Sendable {
    case notInstalled = "not_installed"
    case available = "available"
    case checkingCompatibility = "checking_compatibility"
    case downloading = "downloading"
    case downloadPaused = "download_paused"
    case downloadCancelled = "download_cancelled"
    case downloaded = "downloaded"
    case verifyingArchive = "verifying_archive"
    case extracting = "extracting"
    case verifyingComponents = "verifying_components"
    case installing = "installing"
    case installed = "installed"
    case initializing = "initializing"
    case ready = "ready"
    case active = "active"
    case updateAvailable = "update_available"
    case repairRequired = "repair_required"
    case incompatible = "incompatible"
    case installationFailed = "installation_failed"
    case removing = "removing"
    case removed = "removed"

    var displayName: String {
        switch self {
        case .notInstalled: return "Not installed"
        case .available: return "Available"
        case .checkingCompatibility: return "Checking compatibility"
        case .downloading: return "Downloading"
        case .downloadPaused: return "Download paused"
        case .downloadCancelled: return "Download cancelled"
        case .downloaded: return "Downloaded"
        case .verifyingArchive: return "Verifying archive"
        case .extracting: return "Extracting"
        case .verifyingComponents: return "Verifying components"
        case .installing: return "Installing"
        case .installed: return "Installed"
        case .initializing: return "Initializing"
        case .ready: return "Ready"
        case .active: return "Active"
        case .updateAvailable: return "Update available"
        case .repairRequired: return "Repair required"
        case .incompatible: return "Incompatible"
        case .installationFailed: return "Installation failed"
        case .removing: return "Removing"
        case .removed: return "Removed"
        }
    }

    var isTransitional: Bool {
        switch self {
        case .checkingCompatibility, .downloading, .verifyingArchive,
             .extracting, .verifyingComponents, .installing,
             .initializing, .removing:
            return true
        default:
            return false
        }
    }

    var isUsable: Bool {
        self == .installed || self == .ready || self == .active || self == .updateAvailable
    }

    /// Validates lifecycle transitions so incomplete or unverified installations can never become active.
    func canTransition(to next: RuntimeLifecycleState) -> Bool {
        if self == next { return true }
        switch self {
        case .notInstalled, .removed:
            return [.available, .checkingCompatibility, .verifyingArchive, .incompatible, .installed, .ready, .active].contains(next)
        case .available:
            return [.checkingCompatibility, .downloading, .verifyingArchive, .incompatible, .notInstalled].contains(next)
        case .checkingCompatibility:
            return [.available, .downloading, .verifyingArchive, .incompatible, .installationFailed, .installed, .ready, .active, .repairRequired].contains(next)
        case .downloading:
            return [.downloadPaused, .downloadCancelled, .downloaded, .installationFailed].contains(next)
        case .downloadPaused:
            return [.downloading, .downloadCancelled, .notInstalled, .available].contains(next)
        case .downloadCancelled:
            return [.available, .downloading, .checkingCompatibility, .notInstalled].contains(next)
        case .downloaded:
            return [.verifyingArchive, .installationFailed, .notInstalled].contains(next)
        case .verifyingArchive:
            return [.extracting, .installationFailed, .available].contains(next)
        case .extracting:
            return [.verifyingComponents, .installationFailed].contains(next)
        case .verifyingComponents:
            return [.installing, .installationFailed].contains(next)
        case .installing:
            return [.installed, .installationFailed].contains(next)
        case .installed:
            return [.checkingCompatibility, .initializing, .ready, .active, .repairRequired, .updateAvailable, .removing, .verifyingArchive, .downloading].contains(next)
        case .initializing:
            return [.ready, .active, .repairRequired, .installationFailed].contains(next)
        case .ready:
            return [.active, .repairRequired, .updateAvailable, .removing, .checkingCompatibility, .initializing, .verifyingArchive, .downloading, .installed].contains(next)
        case .active:
            return [.ready, .repairRequired, .updateAvailable, .checkingCompatibility, .initializing, .verifyingArchive, .downloading, .installed].contains(next)
        case .updateAvailable:
            return [.downloading, .verifyingArchive, .checkingCompatibility, .ready, .active, .repairRequired, .removing].contains(next)
        case .repairRequired:
            return [.checkingCompatibility, .downloading, .verifyingArchive, .ready, .installed, .removing, .installationFailed].contains(next)
        case .incompatible:
            return [.checkingCompatibility, .available, .notInstalled, .removing].contains(next)
        case .installationFailed:
            return [.available, .checkingCompatibility, .downloading, .verifyingArchive, .repairRequired, .ready, .installed, .notInstalled].contains(next)
        case .removing:
            return [.removed, .notInstalled, .repairRequired].contains(next)
        }
    }
}

/// Origin of an installed runtime package.
enum RuntimeSourceKind: String, Codable, Equatable, Sendable {
    case remoteDownload = "remote_download"
    case localArchive = "local_archive"
    case importedBundle = "imported_bundle"
    case migratedManaged = "migrated_managed"
}

/// Host compatibility check outcome for a runtime descriptor.
struct RuntimeHostCompatibility: Equatable, Sendable {
    let runtimeID: String
    let isSupported: Bool
    let isRecommended: Bool
    let hostArchitectureOK: Bool
    let macOSVersionOK: Bool
    let requiredMacOSVersion: String
    let currentMacOSVersion: String
    let missingSystemDependencies: [String]
    let reasons: [String]
    let notes: [String]

    var summary: String {
        if isSupported {
            if missingSystemDependencies.isEmpty {
                return "Compatible"
            }
            return "Requires " + missingSystemDependencies.joined(separator: ", ")
        }
        return reasons.first ?? "Incompatible with this Mac"
    }
}

/// Parsed macOS dotted version for reliable comparisons (e.g. "26.2" vs "26.5").
struct RuntimeSemanticVersion: Comparable, Equatable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    init(major: Int, minor: Int = 0, patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".").map(String.init)
        guard !parts.isEmpty, parts.count <= 3,
              let major = Int(parts[0]) else { return nil }
        let minor = parts.count >= 2 ? Int(parts[1]) : 0
        let patch = parts.count >= 3 ? Int(parts[2]) : 0
        guard let minor, let patch, major >= 0, minor >= 0, patch >= 0 else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    static func < (lhs: RuntimeSemanticVersion, rhs: RuntimeSemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    var operatingSystemVersion: OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }
}

/// Declarative runtime release manifest metadata (schemaVersion 2).
/// Manifests MUST NOT contain arbitrary shell commands.
struct RuntimeReleaseManifest: Codable, Equatable, Sendable {
    struct ExtractionLayout: Codable, Equatable, Sendable {
        let archiveRootApp: String
        let wineSourceRelativePath: String
        let patchingSourceRelativePath: String
        let stagedWineDirectory: String
        let stagedPatchingDirectory: String
        let optionalX87SourceRelativePath: String?
    }

    struct GraphicsCapabilities: Codable, Equatable, Sendable {
        let availableBackends: [String]
        let availableVulkanDrivers: [String]
        let defaultBackend: String
        let defaultVulkanDriver: String
        let mtld3dVersion: String
        let dxvkVersion: String
        let kosmicKrispVersion: String
        let kosmicKrispMinimumMacOSVersion: String
        let dxvkD3D9SHA256: String
        let kosmicKrispD3D9SHA256: String?
    }

    struct ComponentMetadata: Codable, Equatable, Sendable {
        let relativePath: String
        let sha256: String
        let bytes: Int64
        let requiresWineRosetta: Bool?
    }

    struct LicenseAttribution: Codable, Equatable, Sendable {
        let upstream: String
        let components: [String]
        let sourceAvailabilityNote: String
    }

    struct RecoverySource: Codable, Equatable, Sendable {
        let kind: String
        let url: URL?
        let expectedBytes: Int64
        let sha256: String
        let requiresApproval: Bool
    }

    let schemaVersion: Int
    let id: String
    let family: StandardRuntime.RuntimeEngine
    let displayName: String
    let channel: RuntimeChannel
    let upstreamRepository: String
    let upstreamTag: String
    let upstreamCommitSHA: String
    let runtimeRevision: Int
    let wineVersion: String
    let wineCommitSHA: String
    let fexCommitSHA: String?
    let downloadURL: URL
    let archiveFormat: StandardRuntime.RuntimeArchiveFormat
    let archiveFilename: String
    let expectedArchiveBytes: Int64
    let archiveSHA256: String
    let extractedWineBytes: Int64
    let extractedWineRegularBytes: Int64?
    let extractedWineSymlinkBytes: Int64?
    let extractedPatchingBytes: Int64?
    let extractionLayout: ExtractionLayout
    let supportedHostArchitectures: [StandardRuntime.RuntimeArchitecture]
    let guestArchitectures: [String]?
    let minimumMacOSVersion: String
    let signingRequirement: String?
    let recoverySources: [RecoverySource]?
    let pinnedSymlinkTargets: [String: String]?
    let requiredLicenseEntries: [String]?
    let requiredSystemComponents: [String]
    let graphicsCapabilities: GraphicsCapabilities
    let supportedX87Strategies: [X87Backend]
    let dllLoaderMetadata: ComponentMetadata
    let libSiliconPatchMetadata: ComponentMetadata
    let requiredWineDirectories: [String]
    let requiredWineFiles: [StandardRuntime.FilePin]
    let requiredPatchingFiles: [StandardRuntime.FilePin]
    let forbiddenPatchingEntries: [String]
    let supportedGameProfiles: [String]
    let compatibilityStatus: String
    let minimumLauncherVersion: String
    let maximumLauncherVersion: String?
    let licenseAttribution: LicenseAttribution
}

/// Comparison report proving equivalence (or listing exact differences) between two
/// staged/installed runtime trees (e.g., official network download vs local archive import).
struct RuntimeEquivalenceReport: Equatable, Sendable {
    let runtimeID: String
    let checkedFiles: Int
    let checkedSymlinks: Int
    let mismatches: [String]

    var isEquivalent: Bool {
        mismatches.isEmpty
    }
}

/// Persisted state entry inside `RuntimeRegistry`.
struct RuntimeRecord: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var family: StandardRuntime.RuntimeEngine
    var version: String
    var channel: RuntimeChannel
    var state: RuntimeLifecycleState
    var installPath: String?
    var previousVersionID: String?
    var sourceKind: RuntimeSourceKind?
    var installedBytes: Int64?
    var lastVerifiedAt: Date?
    var lastVerifiedSHA256Fingerprint: String?
    var lastSuccessfulLaunchAt: Date?
    var failureStage: String?
    var failureReason: String?
    var updatedAt: Date

    var isUsable: Bool {
        state.isUsable && installPath != nil
    }
}

/// Aggregated disk usage across managed runtime directories.
struct RuntimeStorageSummary: Equatable, Sendable {
    var launcherBytes: Int64
    var fexRuntimeBytes: Int64
    var rosettaRuntimeBytes: Int64
    var downloadCacheBytes: Int64
    var stagingBytes: Int64
    var fexBottleBytes: Int64
    var rosettaBottleBytes: Int64
    var clientOverlayBytes: Int64
    var graphicsCacheBytes: Int64
    var backupBytes: Int64

    var totalBytes: Int64 {
        launcherBytes
            + fexRuntimeBytes
            + rosettaRuntimeBytes
            + downloadCacheBytes
            + stagingBytes
            + fexBottleBytes
            + rosettaBottleBytes
            + clientOverlayBytes
            + graphicsCacheBytes
            + backupBytes
    }
}

/// Categorized startup/runtime failure classes for non-looping recovery guidance.
enum RuntimeFailureCategory: String, Codable, Equatable, Sendable {
    case missingRuntime = "missing_runtime"
    case unsupportedOS = "unsupported_os"
    case missingAppleRosetta = "missing_apple_rosetta"
    case invalidRuntime = "invalid_runtime"
    case missingExecutable = "missing_executable"
    case invalidBottle = "invalid_bottle"
    case graphicsInitializationFailed = "graphics_init_failed"
    case missingVulkanExtension = "missing_vulkan_extension"
    case graphicsVersionMismatch = "graphics_version_mismatch"
    case dllCompatibilityFailure = "dll_compatibility_failure"
    case executablePatchFailure = "executable_patch_failure"
    case permissionFailure = "permission_failure"
    case unknown = "unknown"

    var recommendedActions: [String] {
        switch self {
        case .missingRuntime:
            return ["Download and install a compatible runtime", "Import an existing runtime", "Install from a local archive"]
        case .unsupportedOS:
            return ["Check macOS version requirements", "Switch to another compatible runtime if installed"]
        case .missingAppleRosetta:
            return ["Install Apple Rosetta 2 via Terminal", "Switch to FEX if your Mac supports macOS 26.5+"]
        case .invalidRuntime:
            return ["Verify runtime", "Repair runtime", "Roll back to previous verified version"]
        case .missingExecutable:
            return ["Reconnect the game volume", "Verify the selected game path"]
        case .invalidBottle:
            return ["Verify bottle", "Restore previous bottle", "Create a clean bottle"]
        case .graphicsInitializationFailed, .missingVulkanExtension:
            return ["Repair graphics DLLs", "Switch graphics backend to MTLD3D", "Open diagnostic log"]
        case .graphicsVersionMismatch:
            return ["Repair graphics DLLs for the active runtime", "Verify runtime"]
        case .dllCompatibilityFailure:
            return ["Launch in safe mode without optional DLLs", "Review DLL load order"]
        case .executablePatchFailure:
            return ["Re-apply patch", "Verify game executable fingerprint"]
        case .permissionFailure:
            return ["Review macOS Privacy & Security permissions", "Open diagnostic log"]
        case .unknown:
            return ["Retry", "Verify runtime", "Open diagnostic log"]
        }
    }
}

/// Complete, validated runtime launch context.
/// No component may mix FEX and Rosetta paths or fall back to bundled Wine in universal mode.
struct RuntimeLaunchContext: Equatable, Sendable {
    let runtimeID: String
    let family: StandardRuntime.RuntimeEngine
    let runtimeVersion: String
    let runtimeInstallRoot: URL
    let wineRoot: URL
    let patchingRoot: URL
    let wineExecutable: URL
    let wineserverExecutable: URL
    let winePrefix: URL
    let graphicsBackend: GraphicsBackend
    let vulkanDriver: VulkanDriver
    let vulkanManifestURL: URL?
    let d3d9SourceURL: URL
    let expectedD3D9SHA256: String
    let dllLoaderURL: URL
    let libSiliconPatchURL: URL
    let x87Backend: X87Backend
    let cacheDirectory: URL
    let gameExecutableURL: URL
    let provenanceRevision: Int
    let hostCompatibility: RuntimeHostCompatibility

    /// Fails closed if any FEX/Rosetta component boundary is violated.
    func validate() throws {
        let wineBase = wineRoot.standardizedFileURL.path
        let patchBase = patchingRoot.standardizedFileURL.path
        let expectedRoot = runtimeInstallRoot.standardizedFileURL.path

        guard wineBase.hasPrefix(expectedRoot + "/"),
              patchBase.hasPrefix(expectedRoot + "/") else {
            throw StandardRuntimeError.pathEscape("Launch context mixes paths outside \(expectedRoot).")
        }
        guard wineExecutable.standardizedFileURL.path.hasPrefix(wineBase + "/"),
              wineserverExecutable.standardizedFileURL.path.hasPrefix(wineBase + "/") else {
            throw StandardRuntimeError.unexpectedComponent("Wine executables must belong to the active runtime root.")
        }
        guard dllLoaderURL.standardizedFileURL.path.hasPrefix(patchBase + "/"),
              libSiliconPatchURL.standardizedFileURL.path.hasPrefix(patchBase + "/"),
              d3d9SourceURL.standardizedFileURL.path.hasPrefix(patchBase + "/") else {
            throw StandardRuntimeError.unexpectedComponent("Patching and graphics DLLs must belong to the active runtime root.")
        }
        if family == .fex {
            guard vulkanDriver == .kosmicKrisp else {
                throw StandardRuntimeError.unexpectedComponent("FEX supports KosmicKrisp Vulkan driver only (got \(vulkanDriver.rawValue)).")
            }
            guard x87Backend == .disabled else {
                throw StandardRuntimeError.unexpectedComponent("FEX does not permit Rosetta x87 sidecar helpers.")
            }
            guard expectedD3D9SHA256.lowercased() == GraphicsRuntime.previewHash else {
                throw StandardRuntimeError.unexpectedComponent("FEX D3D9 hash mismatch against Preview DXVK 3.1.1.")
            }
            guard !winePrefix.lastPathComponent.lowercased().contains("rosetta") else {
                throw StandardRuntimeError.unexpectedComponent("FEX cannot launch with a Rosetta Wine bottle.")
            }
        } else {
            guard !winePrefix.lastPathComponent.lowercased().contains("fex") else {
                throw StandardRuntimeError.unexpectedComponent("Rosetta cannot launch with a FEX Wine bottle.")
            }
            guard expectedD3D9SHA256.lowercased() != GraphicsRuntime.previewHash else {
                throw StandardRuntimeError.unexpectedComponent("Rosetta cannot use the FEX Preview DXVK DLL.")
            }
        }
        guard hostCompatibility.isSupported else {
            throw StandardRuntimeError.invalidLock(hostCompatibility.summary)
        }
    }
}

/// Progress snapshot emitted by `RuntimeDownloader` and `UniversalRuntimeManager`.
struct RuntimeDownloadProgress: Equatable, Sendable {
    let bytesWritten: Int64
    let expectedBytes: Int64
    let bytesPerSecond: Double
    let estimatedRemainingSeconds: Double?

    var fraction: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(max(Double(bytesWritten) / Double(expectedBytes), 0), 1)
    }
}
