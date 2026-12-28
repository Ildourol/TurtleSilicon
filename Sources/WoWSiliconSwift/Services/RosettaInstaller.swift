import CryptoKit
import Darwin
import Foundation
import Security

enum RosettaInstallerError: LocalizedError, Equatable {
    case alreadyInstalling
    case unsupportedHost(String)
    case appleRosettaMissing
    case appleRosettaUnavailableOnHost
    case appleRosettaInstallFailed(String)
    case invalidArchiveSpec(String)
    case disallowedURL(String)
    case disallowedRedirect(String)
    case invalidStagingRoot(String)
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case downloadFailed(String)
    case httpStatus(Int)
    case unexpectedResponse(String)
    case sizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch(expected: String, actual: String)
    case mountFailed(String)
    case appBundleNotFound(String)
    case missingComponent(String)
    case unsafeArchiveEntry(String)
    case invalidRuntime(String)
    case activationFailed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyInstalling:
            return "A Rosetta runtime installation is already in progress."
        case .unsupportedHost(let reason):
            return "This Mac cannot install the Rosetta runtime: \(reason)"
        case .appleRosettaMissing:
            return "Apple Rosetta 2 is required before installing the WoWSilicon v3.2.2 runtime. Install Rosetta 2 first and try again."
        case .appleRosettaUnavailableOnHost:
            return "Apple Rosetta 2 is only available on Apple Silicon Macs running a supported version of macOS."
        case .appleRosettaInstallFailed(let reason):
            return reason.isEmpty ? "Failed to open Apple's Rosetta 2 installer." : "Failed to open Apple's Rosetta 2 installer: \(reason)"
        case .invalidArchiveSpec(let reason):
            return "Invalid Rosetta runtime archive specification: \(reason)"
        case .disallowedURL(let reason):
            return "Refusing to download Rosetta runtime from an untrusted URL: \(reason)"
        case .disallowedRedirect(let reason):
            return "Refusing unsafe download redirect: \(reason)"
        case .invalidStagingRoot(let reason):
            return "Invalid runtime staging directory: \(reason)"
        case .insufficientDiskSpace(let requiredBytes, let availableBytes):
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            let required = formatter.string(fromByteCount: requiredBytes)
            let available = formatter.string(fromByteCount: availableBytes)
            return "Not enough free disk space to install Rosetta. Required: \(required), available: \(available)."
        case .downloadFailed(let reason):
            return "Failed to download the Rosetta runtime: \(reason)"
        case .httpStatus(let code):
            return "Rosetta runtime download failed with HTTP status \(code)."
        case .unexpectedResponse(let reason):
            return "Unexpected server response while downloading Rosetta runtime: \(reason)"
        case .sizeMismatch(let expected, let actual):
            return "Downloaded Rosetta archive size mismatch (expected \(expected) bytes, got \(actual) bytes)."
        case .checksumMismatch(let expected, let actual):
            return "Downloaded Rosetta archive failed SHA-256 verification (expected \(expected), got \(actual))."
        case .mountFailed(let reason):
            return "Failed to mount the Rosetta runtime disk image safely: \(reason)"
        case .appBundleNotFound(let reason):
            return "Could not locate the upstream WoWSilicon application bundle in the mounted disk image: \(reason)"
        case .missingComponent(let path):
            return "Required Rosetta runtime component is missing from the upstream archive: \(path)"
        case .unsafeArchiveEntry(let reason):
            return "Rejected unsafe entry in the Rosetta runtime archive: \(reason)"
        case .invalidRuntime(let reason):
            return "Extracted Rosetta runtime failed validation: \(reason)"
        case .activationFailed(let reason):
            return "Failed to activate the staged Rosetta runtime: \(reason)"
        }
    }
}

/// Transactional downloader, verifier, extractor, and validator for the pinned
/// upstream WoWSilicon v3.2.2 Rosetta Wine runtime.
///
/// Staged directory layout passed to `StandardRuntime.activate(stage:)`:
/// - `Wine/` — Wine runtime (`bin/wine`, `bin/wineserver`, `lib/mtld3d.conf`,
///   `lib/wine/{i386-windows,x86_64-windows,x86_64-unix}`, `lib/external/`,
///   `share/wowsilicon/runtime-lock.json`)
/// - `Patching/` — Matching Rosetta patching payloads (`d9vk/`, `dxvk-kosmickrisp/`,
///   `winerosetta/`, `libSiliconPatch/`, optional `rosettax87/`, `x87sidecar/`, `vanilla-tweaks/`)
/// - `X87/` — Optional top-level x87 directory, staged only if present in `Contents/Resources/X87`
enum RosettaInstaller {
    struct ArchiveSpec: Equatable, Sendable {
        let url: URL
        let sha256: String
        let bytes: Int64
    }

    struct MountedVolume: Equatable, Sendable {
        let mountPoint: URL
        let deviceEntity: String?
    }

    struct HostEnvironment: Sendable {
        var isARM64Host: @Sendable () -> Bool
        var isSupportedMacOS: @Sendable () -> Bool
        var availableDiskBytes: @Sendable (URL) -> Int64?

        static let live = HostEnvironment(
            isARM64Host: {
                #if arch(arm64)
                return true
                #else
                var value: Int32 = 0
                var size = MemoryLayout<Int32>.size
                return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
                #endif
            },
            isSupportedMacOS: {
                // Conservative verified Mach-O LC_BUILD_VERSION minos for v3.2.2 DMG
                // bin/wine and bin/wineserver is 26.2 (KosmicKrisp dylib is 26.5).
                ProcessInfo.processInfo.isOperatingSystemAtLeast(
                    OperatingSystemVersion(majorVersion: 26, minorVersion: 2, patchVersion: 0)
                )
            },
            availableDiskBytes: { url in
                RosettaInstaller.queryAvailableDiskBytes(at: url)
            }
        )
    }

    struct Dependencies: Sendable {
        var host: HostEnvironment
        var appleAvailable: @Sendable () async -> Bool
        var download: @Sendable (ArchiveSpec, URL, @escaping @Sendable (Double) -> Void) async throws -> Void
        var mount: @Sendable (URL, URL) async throws -> MountedVolume
        var unmount: @Sendable (MountedVolume) async -> Void
        var activate: @Sendable (URL) throws -> Void

        static let live = Dependencies(
            host: .live,
            appleAvailable: { await RosettaInstaller.appleAvailable() },
            download: { spec, destination, progress in
                try await RosettaInstaller.downloadWithRetry(
                    spec: spec,
                    destination: destination,
                    progress: progress
                )
            },
            mount: { dmgURL, mountPoint in
                try await RosettaInstaller.mountDMGReadOnly(dmgURL: dmgURL, mountPoint: mountPoint)
            },
            unmount: { volume in
                await RosettaInstaller.detachDMG(volume: volume)
            },
            activate: { stageURL in
                try StandardRuntime.activate(stage: stageURL)
            }
        )
    }

    static let allowedInitialHosts: Set<String> = [
        "github.com"
    ]
    static let allowedRedirectHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
        "github-releases.githubusercontent.com"
    ]
    static let expectedReleasePathPrefix = "/WoWSilicon/WoWSilicon/releases/download/"
    static let maxDownloadAttempts = 3
    static let maxExtractionDepth = 64
    static let maxExtractionEntries = 50_000
    static let maxSymlinkHops = 16
    static let minimumHeadroomBytes: Int64 = 768 * 1024 * 1024
    static let patchingBundleCandidates: [String] = [
        "WoWSilicon-swift_WoWSiliconSwift.bundle/Patching",
        "WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching",
        "WoWSilicon_WoWSiliconSwift.bundle/Patching",
        "WoWSiliconSwift_WoWSiliconSwift.bundle/Patching",
        "Patching"
    ]
    static let requiredWineModuleDirs: [String] = [
        "lib/wine/i386-windows",
        "lib/wine/x86_64-windows",
        "lib/wine/x86_64-unix"
    ]
    static let requiredWineGraphicsFiles: [String] = [
        "lib/wine/i386-windows/d3d9.dll",
        "lib/wine/i386-windows/mtld3d.dll",
        "lib/wine/x86_64-unix/mtld3d.so",
        "lib/external/libMoltenVK.dylib",
        "lib/wine/x86_64-unix/secur32.so"
    ]
    static let requiredPatchingFiles: [String] = [
        "d9vk/d3d9.dll",
        "dxvk-kosmickrisp/d3d9.dll",
        "winerosetta/winerosetta.dll",
        "winerosetta/libDllLdr.dll",
        "libSiliconPatch/vanilla/libSiliconPatch.dll"
    ]

    private static let installGate = InstallGate()

    // MARK: - Public API

    /// Downloads, verifies, mounts read-only, extracts only required components, validates,
    /// and atomically activates the pinned upstream WoWSilicon v3.2.2 Rosetta runtime.
    static func install(progress: @escaping @Sendable (Double) -> Void) async throws {
        try RuntimeSession.validateManaged(StandardRuntime.stagingRoot)
        let spec = ArchiveSpec(
            url: StandardRuntime.rosetta.url,
            sha256: StandardRuntime.rosetta.sha256,
            bytes: StandardRuntime.rosetta.bytes
        )
        try await install(
            spec: spec,
            stagingRoot: StandardRuntime.stagingRoot,
            dependencies: .live,
            progress: progress
        )
    }

    /// Detects whether Apple's Rosetta 2 translation service is currently available on this Mac.
    static func appleAvailable() async -> Bool {
        guard HostEnvironment.live.isARM64Host(),
              HostEnvironment.live.isSupportedMacOS() else {
            return false
        }
        guard let result = try? await runProcessAsync(
            executablePath: "/usr/bin/arch",
            arguments: ["-x86_64", "/usr/bin/true"],
            timeout: 15,
            maximumOutputBytes: 4_096
        ) else {
            return false
        }
        return DependencyService.rosettaProbeIndicatesInstalled(exitCode: result.exitCode)
    }

    /// Opens Apple's interactive Rosetta 2 installer (`/usr/sbin/softwareupdate --install-rosetta`)
    /// without passing `--agree-to-license`, so the user must explicitly approve system software.
    /// Callers should revalidate with `await RosettaInstaller.appleAvailable()` afterward.
    static func installApple() async throws {
        try Task.checkCancellation()

        if await appleAvailable() {
            return
        }

        guard HostEnvironment.live.isARM64Host(),
              HostEnvironment.live.isSupportedMacOS() else {
            throw RosettaInstallerError.appleRosettaUnavailableOnHost
        }

        guard FileManager.default.isExecutableFile(atPath: "/usr/sbin/softwareupdate") else {
            throw RosettaInstallerError.appleRosettaUnavailableOnHost
        }

        let command = DependencyService.rosettaInstallCommand
        let script = """
        tell application "Terminal"
            do script "\(command)"
            activate
        end tell
        """

        let result: ProcessRunResult
        do {
            result = try await runProcessAsync(
                executablePath: "/usr/bin/osascript",
                arguments: ["-e", script],
                timeout: 30,
                maximumOutputBytes: 64 * 1024
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RosettaInstallerError.appleRosettaInstallFailed(error.localizedDescription)
        }

        guard result.exitCode == 0 else {
            throw RosettaInstallerError.appleRosettaInstallFailed(result.combinedOutput)
        }
    }

    // MARK: - Testable Core Pipeline

    static func install(
        spec: ArchiveSpec,
        stagingRoot: URL,
        dependencies: Dependencies,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard await installGate.tryAcquire() else {
            throw RosettaInstallerError.alreadyInstalling
        }

        let reporter = ProgressReporter(sink: progress)
        var workDir: URL?
        var mountedVolume: MountedVolume?

        do {
            try Task.checkCancellation()
            reporter.report(0.0)

            // 1. Validate archive pin & URL before any filesystem/network work.
            let normalizedSpec = try validateArchiveSpec(spec)

            // 2. Host compatibility check.
            guard dependencies.host.isARM64Host() else {
                throw RosettaInstallerError.unsupportedHost("Rosetta requires an Apple Silicon (arm64) Mac.")
            }
            guard dependencies.host.isSupportedMacOS() else {
                throw RosettaInstallerError.unsupportedHost("macOS 26.2 or later is required for WoWSilicon v3.2.2 Wine binaries.")
            }

            // 3. Ensure managed staging root exists safely (no symlink traversal).
            let safeStagingRoot = try prepareStagingRoot(stagingRoot)

            // 4. Verify free disk space (archive + extracted runtime + headroom).
            let requiredBytes = requiredFreeBytes(forArchiveBytes: normalizedSpec.bytes)
            if let availableBytes = dependencies.host.availableDiskBytes(safeStagingRoot),
               availableBytes < requiredBytes {
                throw RosettaInstallerError.insufficientDiskSpace(
                    requiredBytes: requiredBytes,
                    availableBytes: availableBytes
                )
            }

            // 5. Verify Apple Rosetta 2 prerequisite (never install system software silently).
            guard await dependencies.appleAvailable() else {
                throw RosettaInstallerError.appleRosettaMissing
            }
            try Task.checkCancellation()

            // 6. Create isolated per-attempt workspace inside stagingRoot.
            let attemptDir = try createPrivateSubdirectory(
                parent: safeStagingRoot,
                name: "rosetta-install-\(UUID().uuidString)"
            )
            workDir = attemptDir
            let downloadDir = try createPrivateSubdirectory(parent: attemptDir, name: "download")
            let mountPoint = try createPrivateSubdirectory(parent: attemptDir, name: "mount")
            let stageDir = try createPrivateSubdirectory(parent: attemptDir, name: "stage")
            let dmgURL = downloadDir.appendingPathComponent("WoWSilicon-3.2.2.dmg.part", isDirectory: false)

            reporter.report(0.02)

            // 7. Download via HTTPS with progress, cancellation, bounded retry, and resume.
            try await dependencies.download(normalizedSpec, dmgURL) { fraction in
                let clamped = min(max(fraction, 0.0), 1.0)
                reporter.report(0.02 + clamped * 0.63)
            }
            try Task.checkCancellation()

            // 8. Verify archive byte size and SHA-256 before mounting.
            reporter.report(0.65)
            try verifyDownloadedArchive(
                at: dmgURL,
                expectedBytes: normalizedSpec.bytes,
                expectedSHA256: normalizedSpec.sha256
            ) { fraction in
                let clamped = min(max(fraction, 0.0), 1.0)
                reporter.report(0.65 + clamped * 0.10)
            }
            try Task.checkCancellation()

            // 9. Mount DMG safely and read-only.
            reporter.report(0.75)
            let volume = try await dependencies.mount(dmgURL, mountPoint)
            mountedVolume = volume
            try Task.checkCancellation()
            reporter.report(0.80)

            // 10. Locate upstream app bundle and extract only required runtime components.
            let appURL = try locateUpstreamAppBundle(in: volume.mountPoint)
            let resourcesURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
            try ensureRealDirectory(resourcesURL, error: .missingComponent("Contents/Resources"))

            let wineSource = resourcesURL.appendingPathComponent("Wine", isDirectory: true)
            try ensureRealDirectory(wineSource, error: .missingComponent("Contents/Resources/Wine"))

            let patchingSource = try locatePatchingDirectory(in: resourcesURL)
            let x87Source = resourcesURL.appendingPathComponent("X87", isDirectory: true)
            let hasOptionalX87 = isRealDirectory(x87Source)

            let wineStage = stageDir.appendingPathComponent("Wine", isDirectory: true)
            let patchingStage = stageDir.appendingPathComponent("Patching", isDirectory: true)

            try copyDirectorySafely(from: wineSource, to: wineStage) { fraction in
                reporter.report(0.80 + fraction * 0.09)
            }
            try Task.checkCancellation()

            try copyDirectorySafely(from: patchingSource, to: patchingStage) { fraction in
                reporter.report(0.89 + fraction * 0.025)
            }
            try Task.checkCancellation()

            if hasOptionalX87 {
                let x87Stage = stageDir.appendingPathComponent("X87", isDirectory: true)
                try copyDirectorySafely(from: x87Source, to: x87Stage) { _ in }
                try Task.checkCancellation()
            }
            reporter.report(0.92)

            // 11. Unmount as soon as extraction finishes (before long verification/activation).
            if let volumeToDetach = mountedVolume {
                mountedVolume = nil
                await dependencies.unmount(volumeToDetach)
            }

            // 12. Validate staged components, symlinks, Mach-O architectures, provenance & graphics.
            try validateStagedRuntime(stageURL: stageDir)
            reporter.report(0.97)
            try Task.checkCancellation()

            // 13. Atomically activate via shared StandardRuntime.activate(stage:).
            do {
                try dependencies.activate(stageDir)
            } catch let error as RosettaInstallerError {
                throw error
            } catch {
                throw RosettaInstallerError.activationFailed(error.localizedDescription)
            }

            // 14. Clean up temporary DMG, mount point, and empty attempt directory.
            removeDirectoryIfExists(attemptDir)
            workDir = nil

            reporter.report(1.0)
            await installGate.release()
        } catch {
            // Unmount before removing mountPoint/workDir so we never delete an active mount.
            if let volumeToDetach = mountedVolume {
                await dependencies.unmount(volumeToDetach)
            }
            if let dir = workDir {
                removeDirectoryIfExists(dir)
            }
            await installGate.release()
            throw error
        }
    }

    // MARK: - Spec, URL & Disk Space Validation

    static func requiredFreeBytes(forArchiveBytes archiveBytes: Int64) -> Int64 {
        let clamped = max(archiveBytes, 0)
        let extra = max(clamped.saturatingMultiply(4), minimumHeadroomBytes)
        return clamped.saturatingAdd(extra)
    }

    static func validateArchiveSpec(_ spec: ArchiveSpec) throws -> ArchiveSpec {
        try validateDownloadURL(spec.url, isRedirect: false)

        let normalizedHash = spec.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedHash.count == 64,
              normalizedHash.utf8.allSatisfy(isHexDigit) else {
            throw RosettaInstallerError.invalidArchiveSpec("Expected a 64-character hexadecimal SHA-256 digest.")
        }

        guard spec.bytes > 0 else {
            throw RosettaInstallerError.invalidArchiveSpec("Expected archive byte size must be greater than zero.")
        }

        return ArchiveSpec(url: spec.url, sha256: normalizedHash, bytes: spec.bytes)
    }

    static func validateDownloadURL(_ url: URL, isRedirect: Bool) throws {
        guard url.scheme?.lowercased() == "https" else {
            let reason = "URL must use HTTPS."
            throw isRedirect ? RosettaInstallerError.disallowedRedirect(reason) : RosettaInstallerError.disallowedURL(reason)
        }
        guard url.user == nil && url.password == nil else {
            let reason = "URL must not contain embedded credentials."
            throw isRedirect ? RosettaInstallerError.disallowedRedirect(reason) : RosettaInstallerError.disallowedURL(reason)
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            let reason = "URL is missing a host."
            throw isRedirect ? RosettaInstallerError.disallowedRedirect(reason) : RosettaInstallerError.disallowedURL(reason)
        }

        if isRedirect {
            guard allowedRedirectHosts.contains(host) else {
                throw RosettaInstallerError.disallowedRedirect("Redirect host '\(host)' is not allowlisted.")
            }
        } else {
            guard allowedInitialHosts.contains(host) else {
                throw RosettaInstallerError.disallowedURL("Host '\(host)' is not allowlisted.")
            }
            guard url.path.hasPrefix(expectedReleasePathPrefix) else {
                throw RosettaInstallerError.disallowedURL("Path must reside under \(expectedReleasePathPrefix).")
            }
            guard url.pathExtension.lowercased() == "dmg" else {
                throw RosettaInstallerError.disallowedURL("Expected a .dmg release asset URL.")
            }
        }
    }

    static func prepareStagingRoot(_ stagingRoot: URL) throws -> URL {
        let fm = FileManager.default
        let standardized = stagingRoot.standardizedFileURL

        guard standardized.isFileURL, standardized.path != "/" else {
            throw RosettaInstallerError.invalidStagingRoot("Staging root must be a dedicated local directory.")
        }

        if isSymbolicLink(standardized) {
            throw RosettaInstallerError.invalidStagingRoot("Staging root must not be a symbolic link.")
        }

        if fm.fileExists(atPath: standardized.path) {
            guard isRealDirectory(standardized) else {
                throw RosettaInstallerError.invalidStagingRoot("Staging root exists but is not a directory.")
            }
        } else {
            do {
                try fm.createDirectory(
                    at: standardized,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw RosettaInstallerError.invalidStagingRoot("Could not create staging directory: \(error.localizedDescription)")
            }
        }

        return standardized.resolvingSymlinksInPath().standardizedFileURL
    }

    static func queryAvailableDiskBytes(at url: URL) -> Int64? {
        var candidate = url.standardizedFileURL
        let fm = FileManager.default
        while !fm.fileExists(atPath: candidate.path) {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path {
                break
            }
            candidate = parent
        }

        if let values = try? candidate.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        ) {
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                return important
            }
            if let regular = values.volumeAvailableCapacity {
                return Int64(regular)
            }
        }

        var stats = statfs()
        guard statfs(candidate.path, &stats) == 0 else {
            return nil
        }
        return Int64(stats.f_bavail).saturatingMultiply(Int64(stats.f_bsize))
    }

    // MARK: - HTTPS Streaming Download (Retry + Resume + Cancellation)

    static func downloadWithRetry(
        spec: ArchiveSpec,
        destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var lastError: Error?
        var savedETag: String?
        let fm = FileManager.default

        for attempt in 1...maxDownloadAttempts {
            try Task.checkCancellation()

            let existingOffset = existingRegularFileSize(at: destination)
            let resumeOffset: Int64
            if existingOffset > 0 && existingOffset < spec.bytes {
                resumeOffset = existingOffset
            } else {
                if fm.fileExists(atPath: destination.path) {
                    try? fm.removeItem(at: destination)
                }
                resumeOffset = 0
            }

            do {
                let result = try await performSingleDownload(
                    spec: spec,
                    destination: destination,
                    resumeOffset: resumeOffset,
                    ifRangeETag: resumeOffset > 0 ? savedETag : nil,
                    progress: progress
                )
                if let etag = result.etag, !etag.isEmpty, !etag.hasPrefix("W/") {
                    savedETag = etag
                }
                return
            } catch let error as CancellationError {
                throw error
            } catch let error as RosettaInstallerError {
                switch error {
                case .disallowedURL, .disallowedRedirect, .invalidArchiveSpec, .sizeMismatch, .checksumMismatch:
                    throw error
                case .httpStatus(let code):
                    if code == 416 {
                        try? fm.removeItem(at: destination)
                        lastError = error
                    } else if code == 429 || (500...599).contains(code) {
                        lastError = error
                    } else {
                        throw error
                    }
                default:
                    lastError = error
                }
            } catch let urlError as URLError {
                if urlError.code == .cancelled {
                    throw CancellationError()
                }
                guard isRetryableURLError(urlError) else {
                    throw RosettaInstallerError.downloadFailed(urlError.localizedDescription)
                }
                lastError = RosettaInstallerError.downloadFailed(urlError.localizedDescription)
            } catch {
                lastError = RosettaInstallerError.downloadFailed(error.localizedDescription)
            }

            if attempt < maxDownloadAttempts {
                let backoffNanoseconds = UInt64(attempt) * 1_000_000_000
                try await Task.sleep(nanoseconds: backoffNanoseconds)
            }
        }

        throw lastError ?? RosettaInstallerError.downloadFailed("Download failed after \(maxDownloadAttempts) attempts.")
    }

    private static func isRetryableURLError(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut,
             .cannotFindHost,
             .cannotConnectToHost,
             .networkConnectionLost,
             .dnsLookupFailed,
             .notConnectedToInternet,
             .resourceUnavailable,
             .internationalRoamingOff,
             .dataNotAllowed:
            return true
        default:
            return false
        }
    }

    fileprivate struct DownloadAttemptResult: Sendable {
        let etag: String?
    }

    private static func performSingleDownload(
        spec: ArchiveSpec,
        destination: URL,
        resumeOffset: Int64,
        ifRangeETag: String?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> DownloadAttemptResult {
        var request = URLRequest(url: spec.url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 120
        if resumeOffset > 0 {
            request.setValue("bytes=\(resumeOffset)-", forHTTPHeaderField: "Range")
            if let ifRangeETag {
                request.setValue(ifRangeETag, forHTTPHeaderField: "If-Range")
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 1800
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12

        let delegate = StreamingDownloadDelegate(
            destination: destination,
            expectedBytes: spec.bytes,
            requestedResumeOffset: resumeOffset,
            progress: progress
        )
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(task: task, continuation: continuation)
                task.resume()
            }
        } onCancel: {
            delegate.cancel()
        }
    }

    static func parseContentRange(
        _ header: String,
        expectedOffset: Int64,
        expectedTotalBytes: Int64
    ) -> Bool {
        let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("bytes ") else { return false }
        let specPart = trimmed.dropFirst(6)
        let parts = specPart.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }

        let rangeParts = parts[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard rangeParts.count == 2,
              let start = Int64(rangeParts[0]),
              let end = Int64(rangeParts[1]),
              start == expectedOffset,
              end >= start,
              end < expectedTotalBytes else {
            return false
        }

        let totalPart = parts[1].trimmingCharacters(in: .whitespaces)
        if totalPart != "*" {
            guard let total = Int64(totalPart), total == expectedTotalBytes else {
                return false
            }
        }
        return true
    }

    // MARK: - Streaming Verification

    static func verifyDownloadedArchive(
        at fileURL: URL,
        expectedBytes: Int64,
        expectedSHA256: String,
        progress: @escaping @Sendable (Double) -> Void
    ) throws {
        guard isRegularFile(fileURL) else {
            throw RosettaInstallerError.downloadFailed("Downloaded archive is missing or not a regular file.")
        }

        let actualSize = existingRegularFileSize(at: fileURL)
        guard actualSize == expectedBytes else {
            try? FileManager.default.removeItem(at: fileURL)
            throw RosettaInstallerError.sizeMismatch(expected: expectedBytes, actual: actualSize)
        }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            throw RosettaInstallerError.downloadFailed("Could not open downloaded archive for verification.")
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        var bytesHashed: Int64 = 0
        let chunkSize = 64 * 1024

        do {
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                try Task.checkCancellation()
                hasher.update(data: chunk)
                bytesHashed += Int64(chunk.count)
                if expectedBytes > 0 {
                    progress(Double(bytesHashed) / Double(expectedBytes))
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RosettaInstallerError.downloadFailed("Failed while hashing downloaded archive: \(error.localizedDescription)")
        }

        let actualSHA256 = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let normalizedExpected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard constantTimeEquals(actualSHA256, normalizedExpected) else {
            try? FileManager.default.removeItem(at: fileURL)
            throw RosettaInstallerError.checksumMismatch(expected: normalizedExpected, actual: actualSHA256)
        }
        progress(1.0)
    }

    // MARK: - Safe Read-Only DMG Mounting

    static func mountDMGReadOnly(dmgURL: URL, mountPoint: URL) async throws -> MountedVolume {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil") else {
            throw RosettaInstallerError.mountFailed("/usr/bin/hdiutil is unavailable.")
        }

        let result: ProcessRunResult
        do {
            result = try await runProcessAsync(
                executablePath: "/usr/bin/hdiutil",
                arguments: [
                    "attach",
                    dmgURL.path,
                    "-readonly",
                    "-nobrowse",
                    "-noautoopen",
                    "-noautofsck",
                    "-mountpoint",
                    mountPoint.path,
                    "-plist"
                ],
                timeout: 120,
                maximumOutputBytes: 1_048_576
            )
        } catch is CancellationError {
            // Best-effort cleanup in case hdiutil attached right as cancellation fired.
            await detachDMG(volume: MountedVolume(mountPoint: mountPoint, deviceEntity: nil))
            throw CancellationError()
        } catch {
            throw RosettaInstallerError.mountFailed(error.localizedDescription)
        }

        guard result.exitCode == 0 else {
            throw RosettaInstallerError.mountFailed(result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let resolvedMount = mountPoint.resolvingSymlinksInPath().standardizedFileURL.path
        let deviceEntity = parseAttachedDeviceEntity(
            plistOutput: result.stdout,
            expectedMountPoint: resolvedMount
        ) ?? parseAttachedDeviceEntity(
            plistOutput: result.stdout,
            expectedMountPoint: mountPoint.standardizedFileURL.path
        )

        guard isRealDirectory(mountPoint),
              let entries = try? FileManager.default.contentsOfDirectory(atPath: mountPoint.path),
              !entries.isEmpty else {
            await detachDMG(volume: MountedVolume(mountPoint: mountPoint, deviceEntity: deviceEntity))
            throw RosettaInstallerError.mountFailed("Mounted DMG did not expose any contents at \(mountPoint.path).")
        }

        return MountedVolume(mountPoint: mountPoint, deviceEntity: deviceEntity)
    }

    static func detachDMG(volume: MountedVolume) async {
        await Task.detached { await detachUncancelled(volume: volume) }.value
    }

    private static func detachUncancelled(volume: MountedVolume) async {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil") else { return }

        let target = volume.deviceEntity ?? volume.mountPoint.path
        let primary = try? await runProcessAsync(
            executablePath: "/usr/bin/hdiutil",
            arguments: ["detach", target],
            timeout: 30,
            maximumOutputBytes: 64 * 1024
        )
        if primary?.exitCode == 0 {
            return
        }

        // Wait briefly for Spotlight/FS events to release handles before force detach.
        try? await Task.sleep(nanoseconds: 500_000_000)
        _ = try? await runProcessAsync(
            executablePath: "/usr/bin/hdiutil",
            arguments: ["detach", "-force", target],
            timeout: 30,
            maximumOutputBytes: 64 * 1024
        )
    }

    static func parseAttachedDeviceEntity(plistOutput: String, expectedMountPoint: String) -> String? {
        guard let data = plistOutput.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            return nil
        }

        let target = URL(fileURLWithPath: expectedMountPoint).standardizedFileURL.path
        for entity in entities {
            guard let mountPath = entity["mount-point"] as? String else { continue }
            let normalizedMount = URL(fileURLWithPath: mountPath).standardizedFileURL.path
            if normalizedMount == target {
                return entity["dev-entry"] as? String
            }
        }
        return nil
    }

    // MARK: - Upstream Component Discovery & Safe Extraction

    static func locateUpstreamAppBundle(in mountPoint: URL) throws -> URL {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: mountPoint.path) else {
            throw RosettaInstallerError.appBundleNotFound("Unable to read mounted volume root.")
        }

        let appNames = entries.filter { $0.hasSuffix(".app") }.sorted()
        guard !appNames.isEmpty else {
            throw RosettaInstallerError.appBundleNotFound("No .app bundle found at volume root.")
        }

        let preferred: String
        if appNames.contains("WoWSilicon.app") {
            preferred = "WoWSilicon.app"
        } else if appNames.count == 1 {
            preferred = appNames[0]
        } else {
            let candidates = appNames.filter { name in
                let candidate = mountPoint.appendingPathComponent(name, isDirectory: true)
                let wineDir = candidate.appendingPathComponent("Contents/Resources/Wine", isDirectory: true)
                return isRealDirectory(candidate) && isRealDirectory(wineDir)
            }
            guard candidates.count == 1 else {
                throw RosettaInstallerError.appBundleNotFound("Found ambiguous .app bundles: \(appNames.joined(separator: ", ")).")
            }
            preferred = candidates[0]
        }

        let appURL = mountPoint.appendingPathComponent(preferred, isDirectory: true)
        guard !isSymbolicLink(appURL) else {
            throw RosettaInstallerError.unsafeArchiveEntry("Upstream application bundle '\(preferred)' must not be a symbolic link.")
        }
        guard isRealDirectory(appURL) else {
            throw RosettaInstallerError.appBundleNotFound("'\(preferred)' is not a directory.")
        }
        return appURL
    }

    static func locatePatchingDirectory(in resourcesURL: URL) throws -> URL {
        for relative in patchingBundleCandidates {
            let candidate = resourcesURL.appendingPathComponent(relative, isDirectory: true)
            if isSymbolicLink(candidate) {
                throw RosettaInstallerError.unsafeArchiveEntry("Patching directory candidate '\(relative)' must not be a symbolic link.")
            }
            if isRealDirectory(candidate) {
                return candidate
            }
        }
        throw RosettaInstallerError.missingComponent("Patching/ (checked \(patchingBundleCandidates.joined(separator: ", ")))")
    }

    /// Recursively copies `sourceRoot` to `destinationRoot` without following symlinks,
    /// rejecting absolute/escaping/dangling symlinks, special files, and setuid/setgid bits.
    static func copyDirectorySafely(
        from sourceRoot: URL,
        to destinationRoot: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) throws {
        guard isRealDirectory(sourceRoot) else {
            throw RosettaInstallerError.unsafeArchiveEntry("Source component is not a real directory: \(sourceRoot.lastPathComponent)")
        }

        let fm = FileManager.default
        try fm.createDirectory(
            at: destinationRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        struct PendingDir {
            let relativePath: String
            let depth: Int
        }

        var stack: [PendingDir] = [PendingDir(relativePath: "", depth: 0)]
        var recordedSymlinks: [(relativePath: String, target: String)] = []
        var entryCount = 0

        while let current = stack.popLast() {
            try Task.checkCancellation()

            guard current.depth <= maxExtractionDepth else {
                throw RosettaInstallerError.unsafeArchiveEntry("Directory nesting exceeded maximum depth of \(maxExtractionDepth).")
            }

            let currentSource = current.relativePath.isEmpty
                ? sourceRoot
                : sourceRoot.appendingPathComponent(current.relativePath, isDirectory: true)

            let children: [String]
            do {
                children = try fm.contentsOfDirectory(atPath: currentSource.path).sorted()
            } catch {
                throw RosettaInstallerError.unsafeArchiveEntry("Failed to enumerate \(current.relativePath): \(error.localizedDescription)")
            }

            for name in children {
                try Task.checkCancellation()

                if name == ".DS_Store" || name.hasPrefix("._") {
                    continue
                }
                guard isSafePathComponent(name) else {
                    throw RosettaInstallerError.unsafeArchiveEntry("Invalid entry name '\(name)'.")
                }

                entryCount += 1
                guard entryCount <= maxExtractionEntries else {
                    throw RosettaInstallerError.unsafeArchiveEntry("Archive component exceeded maximum entry count of \(maxExtractionEntries).")
                }

                let relativePath = current.relativePath.isEmpty ? name : "\(current.relativePath)/\(name)"
                let childSource = sourceRoot.appendingPathComponent(relativePath)
                let childDestination = destinationRoot.appendingPathComponent(relativePath)

                var statBuf = stat()
                guard lstat(childSource.path, &statBuf) == 0 else {
                    throw RosettaInstallerError.unsafeArchiveEntry("Unable to inspect '\(relativePath)'.")
                }

                let fileType = Int32(statBuf.st_mode) & Int32(S_IFMT)
                guard (Int(statBuf.st_mode) & 0o6000) == 0 else {
                    throw RosettaInstallerError.unsafeArchiveEntry("Setuid/setgid bit rejected on '\(relativePath)'.")
                }
                let sanitizedMode = Int(statBuf.st_mode) & 0o755

                switch fileType {
                case Int32(S_IFDIR):
                    try fm.createDirectory(
                        at: childDestination,
                        withIntermediateDirectories: false,
                        attributes: [.posixPermissions: sanitizedMode | 0o700]
                    )
                    stack.append(PendingDir(relativePath: relativePath, depth: current.depth + 1))

                case Int32(S_IFLNK):
                    let rawTarget: String
                    do {
                        rawTarget = try fm.destinationOfSymbolicLink(atPath: childSource.path)
                    } catch {
                        throw RosettaInstallerError.unsafeArchiveEntry("Could not read symlink '\(relativePath)'.")
                    }
                    _ = try resolveRelativeSymlinkTarget(from: relativePath, target: rawTarget)
                    try fm.createSymbolicLink(atPath: childDestination.path, withDestinationPath: rawTarget)
                    recordedSymlinks.append((relativePath: relativePath, target: rawTarget))

                case Int32(S_IFREG):
                    try copyRegularFilePreservingMode(
                        from: childSource,
                        to: childDestination,
                        mode: sanitizedMode | 0o200
                    )

                default:
                    throw RosettaInstallerError.unsafeArchiveEntry("Unsupported special file type at '\(relativePath)'.")
                }

                if entryCount % 250 == 0 {
                    progress(min(0.95, Double(entryCount) / 8_000.0))
                }
            }
        }

        // Verify all symlinks resolve cleanly inside destinationRoot (no dangling or chained escapes).
        for link in recordedSymlinks {
            try Task.checkCancellation()
            try verifySymlinkChainInsideRoot(
                relativePath: link.relativePath,
                rootURL: destinationRoot
            )
        }

        progress(1.0)
    }

    static func resolveRelativeSymlinkTarget(from relativePath: String, target: String) throws -> String {
        guard !target.isEmpty else {
            throw RosettaInstallerError.unsafeArchiveEntry("Empty symlink target at '\(relativePath)'.")
        }
        guard !target.hasPrefix("/") else {
            throw RosettaInstallerError.unsafeArchiveEntry("Absolute symlink rejected at '\(relativePath)' -> '\(target)'.")
        }
        guard !target.contains("\0") else {
            throw RosettaInstallerError.unsafeArchiveEntry("Symlink target contains NUL byte at '\(relativePath)'.")
        }

        var parts = relativePath.split(separator: "/").map(String.init)
        guard !parts.isEmpty else {
            throw RosettaInstallerError.unsafeArchiveEntry("Invalid symlink path '\(relativePath)'.")
        }
        parts.removeLast() // Parent directory of the symlink.

        for segment in target.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.isEmpty || segment == "." {
                continue
            } else if segment == ".." {
                guard !parts.isEmpty else {
                    throw RosettaInstallerError.unsafeArchiveEntry("Symlink escapes component root: '\(relativePath)' -> '\(target)'.")
                }
                parts.removeLast()
            } else {
                parts.append(String(segment))
            }
        }

        guard !parts.isEmpty else {
            throw RosettaInstallerError.unsafeArchiveEntry("Symlink resolves to component root itself at '\(relativePath)'.")
        }
        return parts.joined(separator: "/")
    }

    private static func verifySymlinkChainInsideRoot(relativePath: String, rootURL: URL) throws {
        var current = relativePath
        var hops = 0
        let fm = FileManager.default

        while hops < maxSymlinkHops {
            let url = rootURL.appendingPathComponent(current)
            var statBuf = stat()
            guard lstat(url.path, &statBuf) == 0 else {
                throw RosettaInstallerError.unsafeArchiveEntry("Dangling symlink at '\(relativePath)' (missing '\(current)').")
            }

            let fileType = Int32(statBuf.st_mode) & Int32(S_IFMT)
            if fileType == Int32(S_IFLNK) {
                let nextTarget = try fm.destinationOfSymbolicLink(atPath: url.path)
                current = try resolveRelativeSymlinkTarget(from: current, target: nextTarget)
                hops += 1
            } else {
                return
            }
        }

        throw RosettaInstallerError.unsafeArchiveEntry("Symlink loop or excessive indirection at '\(relativePath)'.")
    }

    private static func copyRegularFilePreservingMode(from source: URL, to destination: URL, mode: Int) throws {
        let fm = FileManager.default
        guard fm.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: mode]) else {
            throw RosettaInstallerError.unsafeArchiveEntry("Could not create staged file '\(destination.lastPathComponent)'.")
        }

        guard let reader = try? FileHandle(forReadingFrom: source),
              let writer = try? FileHandle(forWritingTo: destination) else {
            throw RosettaInstallerError.unsafeArchiveEntry("Could not open file streams for '\(destination.lastPathComponent)'.")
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

        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: destination.path)
    }

    // MARK: - Staged Runtime Validation

    static func validateStagedRuntime(stageURL: URL) throws {
        let wineURL = stageURL.appendingPathComponent("Wine", isDirectory: true)
        let patchingURL = stageURL.appendingPathComponent("Patching", isDirectory: true)

        try ensureRealDirectory(wineURL, error: .invalidRuntime("Staged Wine/ directory is missing."))
        try ensureRealDirectory(patchingURL, error: .invalidRuntime("Staged Patching/ directory is missing."))

        // Ensure this is a Rosetta runtime, not an ARM64 FEX runtime.
        let arm64LockURL = wineURL.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json", isDirectory: false)
        if FileManager.default.fileExists(atPath: arm64LockURL.path) {
            throw RosettaInstallerError.invalidRuntime("Staged runtime contains arm64-runtime-lock.json (FEX runtime rejected).")
        }

        let provenance = BundledWineRuntime.validateProvenance(rootURL: wineURL)
        guard provenance.isValid else {
            throw RosettaInstallerError.invalidRuntime(provenance.issues.joined(separator: " "))
        }
        guard !provenance.isARM64FEX else {
            throw RosettaInstallerError.invalidRuntime("Expected a Rosetta x86_64 Wine runtime, not ARM64 FEX.")
        }

        // Required Wine module trees must exist and be non-empty.
        for relativeDir in requiredWineModuleDirs {
            let dirURL = wineURL.appendingPathComponent(relativeDir, isDirectory: true)
            guard isRealDirectory(dirURL),
                  let contents = try? FileManager.default.contentsOfDirectory(atPath: dirURL.path),
                  !contents.isEmpty else {
                throw RosettaInstallerError.invalidRuntime("Required Wine module directory is missing or empty: \(relativeDir)")
            }
        }

        // Required Wine executables must be valid x86_64 Mach-O binaries.
        for exeRelative in ["bin/wine", "bin/wineserver"] {
            let exeURL = wineURL.appendingPathComponent(exeRelative, isDirectory: false)
            guard isRegularFile(exeURL, followingSymlinks: true),
                  isExecutable(exeURL),
                  machOContainsX86_64(at: exeURL) else {
                throw RosettaInstallerError.invalidRuntime("Required executable is missing, non-executable, or not x86_64 Mach-O: \(exeRelative)")
            }
        }

        // Required runtime-specific graphics and TLS files.
        for relativeFile in requiredWineGraphicsFiles {
            let fileURL = wineURL.appendingPathComponent(relativeFile, isDirectory: false)
            guard isNonEmptyRegularFile(fileURL, followingSymlinks: true) else {
                throw RosettaInstallerError.invalidRuntime("Required Wine runtime dependency is missing or empty: \(relativeFile)")
            }
            if relativeFile.hasSuffix(".dylib") || relativeFile.hasSuffix(".so") {
                guard machOContainsX86_64(at: fileURL) else {
                    throw RosettaInstallerError.invalidRuntime("Runtime library is not an x86_64 Mach-O binary: \(relativeFile)")
                }
            }
        }

        // Verify pinned overlay checksums from runtime-lock.json when present.
        try validateRuntimeLockOverlays(wineURL: wineURL)

        // Verify required Rosetta Patching components and block FEX DXVK contamination.
        try validatePatchingDirectory(patchingURL)

        // Validate optional top-level X87/ directory if staged.
        let x87URL = stageURL.appendingPathComponent("X87", isDirectory: true)
        if FileManager.default.fileExists(atPath: x87URL.path) {
            try ensureRealDirectory(x87URL, error: .invalidRuntime("Staged X87/ entry is not a directory."))
            try validateX87Helpers(in: x87URL)
        }
    }

    private static func validateRuntimeLockOverlays(wineURL: URL) throws {
        let lockURL = wineURL.appendingPathComponent("share/wowsilicon/runtime-lock.json", isDirectory: false)
        guard let data = try? Data(contentsOf: lockURL),
              let lock = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let overlays = lock["overlays"] as? [String: Any] else {
            return
        }

        for (_, rawEntries) in overlays {
            guard let entries = rawEntries as? [[String: Any]] else { continue }
            for entry in entries {
                try Task.checkCancellation()
                guard let destination = entry["destination"] as? String else { continue }
                let expectedHash = ((entry["assembledSha256"] as? String) ?? (entry["sha256"] as? String))?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()

                let safeRelative = try validateSafeRelativePath(destination)
                let targetURL = wineURL.appendingPathComponent(safeRelative, isDirectory: false)
                guard isNonEmptyRegularFile(targetURL, followingSymlinks: true) else {
                    throw RosettaInstallerError.invalidRuntime("Pinned overlay file missing: \(safeRelative)")
                }
                if let expectedHash, !expectedHash.isEmpty {
                    guard expectedHash.count == 64,
                          let actualHash = TurtleClientFingerprint.sha256Hex(of: targetURL),
                          constantTimeEquals(actualHash, expectedHash) else {
                        throw RosettaInstallerError.invalidRuntime("Pinned overlay checksum mismatch for \(safeRelative)")
                    }
                }
            }
        }
    }

    private static func validatePatchingDirectory(_ patchingURL: URL) throws {
        for relativeFile in requiredPatchingFiles {
            let fileURL = patchingURL.appendingPathComponent(relativeFile, isDirectory: false)
            guard isNonEmptyRegularFile(fileURL, followingSymlinks: true) else {
                throw RosettaInstallerError.invalidRuntime("Required Patching component missing or empty: Patching/\(relativeFile)")
            }
        }

        // Verify Rosetta D3D9 DLLs match v3.2.2 expectations and never contain the FEX Preview DLL.
        let checks: [(path: String, driver: VulkanDriver)] = [
            ("d9vk/d3d9.dll", .moltenVK),
            ("dxvk-kosmickrisp/d3d9.dll", .kosmicKrisp)
        ]
        for check in checks {
            let dllURL = patchingURL.appendingPathComponent(check.path, isDirectory: false)
            guard let actualHash = TurtleClientFingerprint.sha256Hex(of: dllURL) else {
                throw RosettaInstallerError.invalidRuntime("Could not hash Patching/\(check.path)")
            }
            guard !constantTimeEquals(actualHash, GraphicsRuntime.previewHash) else {
                throw RosettaInstallerError.invalidRuntime("Patching/\(check.path) unexpectedly contains the FEX Preview DXVK DLL.")
            }
            let expectedHash = GraphicsRuntime.expectedHash(check.driver, fex: false)
            guard constantTimeEquals(actualHash, expectedHash) else {
                throw RosettaInstallerError.invalidRuntime("Patching/\(check.path) checksum mismatch for v3.2.2 Rosetta.")
            }
        }

        try validateX87Helpers(in: patchingURL)
    }

    private static func validateX87Helpers(in baseURL: URL) throws {
        let pinned = Dictionary(
            uniqueKeysWithValues: StandardRuntime.rosetta.optionalX87Files.map { ($0.relativePath, $0) }
        )

        func verifyHelperPin(_ relativePath: String, at url: URL) throws {
            guard let pin = pinned[relativePath] else { return }
            if let expectedBytes = pin.bytes,
               let actualBytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value,
               actualBytes != expectedBytes {
                throw RosettaInstallerError.invalidRuntime("Size mismatch for \(relativePath): expected \(expectedBytes), got \(actualBytes).")
            }
            if let expectedSHA = pin.sha256?.lowercased() {
                guard let actualSHA = TurtleClientFingerprint.sha256Hex(of: url),
                      actualSHA.lowercased() == expectedSHA else {
                    throw RosettaInstallerError.invalidRuntime("Checksum mismatch for \(relativePath).")
                }
            }
        }

        let rosettaDir = baseURL.appendingPathComponent("rosettax87", isDirectory: true)
        if FileManager.default.fileExists(atPath: rosettaDir.path) {
            let exe = rosettaDir.appendingPathComponent("rosettax87", isDirectory: false)
            let companion = rosettaDir.appendingPathComponent("libRuntimeRosettax87", isDirectory: false)
            guard isNonEmptyRegularFile(exe, followingSymlinks: true), isExecutable(exe),
                  isNonEmptyRegularFile(companion, followingSymlinks: true), isExecutable(companion) else {
                throw RosettaInstallerError.invalidRuntime("Incomplete or non-executable rosettax87 helper.")
            }
            try verifyHelperPin("rosettax87/rosettax87", at: exe)
            try verifyHelperPin("rosettax87/libRuntimeRosettax87", at: companion)
        }

        let sidecarDir = baseURL.appendingPathComponent("x87sidecar", isDirectory: true)
        if FileManager.default.fileExists(atPath: sidecarDir.path) {
            let exe = sidecarDir.appendingPathComponent("x87sidecar", isDirectory: false)
            guard isNonEmptyRegularFile(exe, followingSymlinks: true), isExecutable(exe) else {
                throw RosettaInstallerError.invalidRuntime("Incomplete or non-executable x87sidecar helper.")
            }
            try verifyHelperPin("x87sidecar/x87sidecar", at: exe)
        }
    }

    // MARK: - Pure-Swift Mach-O Architecture Inspection

    static let machOCPUTypeX86_64: UInt32 = 0x0100_0007
    static let machOCPUTypeARM64: UInt32 = 0x0100_000C

    static func machOContainsX86_64(at url: URL) -> Bool {
        machOArchitectures(at: url).contains(machOCPUTypeX86_64)
    }

    static func machOArchitectures(at url: URL) -> Set<UInt32> {
        let fileSize = existingRegularFileSize(at: url, followingSymlinks: true)
        guard fileSize >= 8,
              let handle = try? FileHandle(forReadingFrom: url),
              let header = try? handle.read(upToCount: 4_096),
              header.count >= 8 else {
            return []
        }
        defer { try? handle.close() }

        let magicBE = readUInt32BE(header, at: 0)
        switch magicBE {
        case 0xFEED_FACE, 0xFEED_FACF: // Thin 32/64-bit big-endian
            return [readUInt32BE(header, at: 4)]
        case 0xCEFA_EDFE, 0xCFFA_EDFE: // Thin 32/64-bit little-endian
            return [readUInt32LE(header, at: 4)]
        case 0xCAFE_BABE: // Fat 32-bit big-endian
            let count = Int(readUInt32BE(header, at: 4))
            guard count >= 1, count <= 32, header.count >= 8 + count * 20 else {
                return []
            }
            var archs: Set<UInt32> = []
            for index in 0..<count {
                let entryOffset = 8 + index * 20
                let cpuType = readUInt32BE(header, at: entryOffset)
                let sliceOffset = Int64(readUInt32BE(header, at: entryOffset + 8))
                let sliceSize = Int64(readUInt32BE(header, at: entryOffset + 12))
                guard sliceOffset > 0, sliceSize > 0, sliceOffset.saturatingAdd(sliceSize) <= fileSize else {
                    return []
                }
                archs.insert(cpuType)
            }
            return archs
        case 0xCAFE_BABF: // Fat 64-bit big-endian
            let count = Int(readUInt32BE(header, at: 4))
            guard count >= 1, count <= 32, header.count >= 8 + count * 32 else {
                return []
            }
            var archs: Set<UInt32> = []
            for index in 0..<count {
                let entryOffset = 8 + index * 32
                let cpuType = readUInt32BE(header, at: entryOffset)
                let sliceOffset = readUInt64BE(header, at: entryOffset + 8)
                let sliceSize = readUInt64BE(header, at: entryOffset + 16)
                guard sliceOffset > 0,
                      sliceSize > 0,
                      sliceOffset <= UInt64(fileSize),
                      sliceSize <= UInt64(fileSize) - sliceOffset else {
                    return []
                }
                archs.insert(cpuType)
            }
            return archs
        default:
            return []
        }
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[data.startIndex + offset]) << 24)
            | (UInt32(data[data.startIndex + offset + 1]) << 16)
            | (UInt32(data[data.startIndex + offset + 2]) << 8)
            | UInt32(data[data.startIndex + offset + 3])
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[data.startIndex + offset])
            | (UInt32(data[data.startIndex + offset + 1]) << 8)
            | (UInt32(data[data.startIndex + offset + 2]) << 16)
            | (UInt32(data[data.startIndex + offset + 3]) << 24)
    }

    private static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        (UInt64(readUInt32BE(data, at: offset)) << 32)
            | UInt64(readUInt32BE(data, at: offset + 4))
    }

    // MARK: - Filesystem Helpers

    private static func createPrivateSubdirectory(parent: URL, name: String) throws -> URL {
        let dir = parent.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw RosettaInstallerError.invalidStagingRoot("Could not create staging folder '\(name)': \(error.localizedDescription)")
        }
        return dir
    }

    private static func removeDirectoryIfExists(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        try? fm.removeItem(at: url)
    }

    private static func isSafePathComponent(_ component: String) -> Bool {
        !component.isEmpty
            && component != "."
            && component != ".."
            && !component.contains("/")
            && !component.contains("\\")
            && !component.contains("\0")
    }

    private static func validateSafeRelativePath(_ path: String) throws -> String {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\0"), !path.contains("\\") else {
            throw RosettaInstallerError.unsafeArchiveEntry("Invalid relative path '\(path)'.")
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy(isSafePathComponent) else {
            throw RosettaInstallerError.unsafeArchiveEntry("Path traversal rejected in '\(path)'.")
        }
        return parts.joined(separator: "/")
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        var statBuf = stat()
        guard lstat(url.path, &statBuf) == 0 else { return false }
        return (Int32(statBuf.st_mode) & Int32(S_IFMT)) == Int32(S_IFLNK)
    }

    private static func isRealDirectory(_ url: URL) -> Bool {
        var statBuf = stat()
        guard lstat(url.path, &statBuf) == 0 else { return false }
        return (Int32(statBuf.st_mode) & Int32(S_IFMT)) == Int32(S_IFDIR)
    }

    private static func ensureRealDirectory(_ url: URL, error: RosettaInstallerError) throws {
        guard isRealDirectory(url) else {
            throw error
        }
    }

    private static func isRegularFile(_ url: URL, followingSymlinks: Bool = false) -> Bool {
        var statBuf = stat()
        let ok = followingSymlinks ? stat(url.path, &statBuf) : lstat(url.path, &statBuf)
        guard ok == 0 else { return false }
        return (Int32(statBuf.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG)
    }

    private static func isNonEmptyRegularFile(_ url: URL, followingSymlinks: Bool = false) -> Bool {
        var statBuf = stat()
        let ok = followingSymlinks ? stat(url.path, &statBuf) : lstat(url.path, &statBuf)
        guard ok == 0 else { return false }
        return (Int32(statBuf.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) && statBuf.st_size > 0
    }

    private static func existingRegularFileSize(at url: URL, followingSymlinks: Bool = false) -> Int64 {
        var statBuf = stat()
        let ok = followingSymlinks ? stat(url.path, &statBuf) : lstat(url.path, &statBuf)
        guard ok == 0, (Int32(statBuf.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else {
            return 0
        }
        return Int64(statBuf.st_size)
    }

    private static func isExecutable(_ url: URL) -> Bool {
        var statBuf = stat()
        guard stat(url.path, &statBuf) == 0 else { return false }
        return (statBuf.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (97...102).contains(byte)
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0..<a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }

    // MARK: - Non-Blocking Cancellable Process Execution

    private static func runProcessAsync(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumOutputBytes: Int
    ) async throws -> ProcessRunResult {
        try Task.checkCancellation()

        let controller = ProcessController()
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

                let stdoutBuffer = BoundedPipeBuffer(maximumBytes: maximumOutputBytes)
                let stderrBuffer = BoundedPipeBuffer(maximumBytes: maximumOutputBytes)
                let readGroup = DispatchGroup()

                let finishOnce = OnceBox()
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

// MARK: - Concurrency Helpers

private actor InstallGate {
    private var inProgress = false

    func tryAcquire() -> Bool {
        guard !inProgress else { return false }
        inProgress = true
        return true
    }

    func release() {
        inProgress = false
    }
}

private final class ProgressReporter: @unchecked Sendable {
    private let lock = NSLock()
    private let sink: @Sendable (Double) -> Void
    private var lastReported: Double = -1.0

    init(sink: @escaping @Sendable (Double) -> Void) {
        self.sink = sink
    }

    func report(_ value: Double) {
        guard value.isFinite else { return }
        let clamped = min(max(value, 0.0), 1.0)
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

private final class OnceBox: @unchecked Sendable {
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

private final class BoundedPipeBuffer: @unchecked Sendable {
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

private final class ProcessController: @unchecked Sendable {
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

private final class StreamingDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let destination: URL
    private let expectedBytes: Int64
    private let requestedResumeOffset: Int64
    private let progress: @Sendable (Double) -> Void

    private var task: URLSessionDataTask?
    private var continuation: CheckedContinuation<RosettaInstaller.DownloadAttemptResult, Error>?
    private var fileHandle: FileHandle?
    private var bytesWritten: Int64 = 0
    private var responseETag: String?
    private var capturedError: Error?
    private var cancelled = false

    init(
        destination: URL,
        expectedBytes: Int64,
        requestedResumeOffset: Int64,
        progress: @escaping @Sendable (Double) -> Void
    ) {
        self.destination = destination
        self.expectedBytes = expectedBytes
        self.requestedResumeOffset = requestedResumeOffset
        self.progress = progress
    }

    func start(
        task: URLSessionDataTask,
        continuation: CheckedContinuation<RosettaInstaller.DownloadAttemptResult, Error>
    ) {
        lock.lock()
        self.task = task
        self.continuation = continuation
        let alreadyCancelled = cancelled
        lock.unlock()

        if alreadyCancelled {
            task.cancel()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let activeTask = task
        lock.unlock()
        activeTask?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let nextURL = request.url else {
            recordErrorAndCancel(RosettaInstallerError.disallowedRedirect("Redirect missing destination URL."), task: task)
            completionHandler(nil)
            return
        }

        do {
            try RosettaInstaller.validateDownloadURL(nextURL, isRedirect: true)
            completionHandler(request)
        } catch {
            recordErrorAndCancel(error, task: task)
            completionHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            recordErrorAndCancel(RosettaInstallerError.unexpectedResponse("Non-HTTP response received."), task: dataTask)
            completionHandler(.cancel)
            return
        }

        let status = http.statusCode
        let etag = http.value(forHTTPHeaderField: "ETag")
        let fm = FileManager.default

        do {
            if requestedResumeOffset > 0 && status == 206 {
                guard let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                      RosettaInstaller.parseContentRange(
                          contentRange,
                          expectedOffset: requestedResumeOffset,
                          expectedTotalBytes: expectedBytes
                      ) else {
                    throw RosettaInstallerError.unexpectedResponse("Invalid Content-Range header for resumed download.")
                }

                let handle = try FileHandle(forWritingTo: destination)
                try handle.seek(toOffset: UInt64(requestedResumeOffset))
                try handle.truncate(atOffset: UInt64(requestedResumeOffset))

                lock.lock()
                self.fileHandle = handle
                self.bytesWritten = requestedResumeOffset
                self.responseETag = etag
                lock.unlock()
                progress(Double(requestedResumeOffset) / Double(expectedBytes))
                completionHandler(.allow)
                return
            }

            if status == 200 {
                if http.expectedContentLength > 0 && http.expectedContentLength != expectedBytes {
                    throw RosettaInstallerError.sizeMismatch(
                        expected: expectedBytes,
                        actual: http.expectedContentLength
                    )
                }

                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                guard fm.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                    throw RosettaInstallerError.downloadFailed("Could not create temporary download file.")
                }
                let handle = try FileHandle(forWritingTo: destination)

                lock.lock()
                self.fileHandle = handle
                self.bytesWritten = 0
                self.responseETag = etag
                lock.unlock()
                completionHandler(.allow)
                return
            }

            throw RosettaInstallerError.httpStatus(status)
        } catch {
            recordErrorAndCancel(error, task: dataTask)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let shouldReport: Double?
        var writeError: Error?

        lock.lock()
        if cancelled || capturedError != nil {
            lock.unlock()
            return
        }
        let nextTotal = bytesWritten.saturatingAdd(Int64(data.count))
        if nextTotal > expectedBytes {
            capturedError = RosettaInstallerError.sizeMismatch(expected: expectedBytes, actual: nextTotal)
            lock.unlock()
            dataTask.cancel()
            return
        }

        if let handle = fileHandle {
            do {
                try handle.write(contentsOf: data)
                bytesWritten = nextTotal
                shouldReport = Double(nextTotal) / Double(expectedBytes)
            } catch {
                writeError = RosettaInstallerError.downloadFailed("Failed writing downloaded data: \(error.localizedDescription)")
                capturedError = writeError
                shouldReport = nil
            }
        } else {
            shouldReport = nil
        }
        lock.unlock()

        if writeError != nil {
            dataTask.cancel()
        } else if let shouldReport {
            progress(shouldReport)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let pendingContinuation = continuation
        continuation = nil
        let recorded = capturedError
        let wasCancelled = cancelled
        let etag = responseETag
        let finalBytes = bytesWritten
        lock.unlock()

        try? handle?.close()

        guard let pendingContinuation else { return }

        if let recorded {
            pendingContinuation.resume(throwing: recorded)
        } else if wasCancelled {
            pendingContinuation.resume(throwing: CancellationError())
        } else if let error {
            pendingContinuation.resume(throwing: error)
        } else if finalBytes != expectedBytes {
            pendingContinuation.resume(
                throwing: RosettaInstallerError.sizeMismatch(expected: expectedBytes, actual: finalBytes)
            )
        } else {
            pendingContinuation.resume(returning: RosettaInstaller.DownloadAttemptResult(etag: etag))
        }
    }

    private func recordErrorAndCancel(_ error: Error, task: URLSessionTask) {
        lock.lock()
        if capturedError == nil {
            capturedError = error
        }
        lock.unlock()
        task.cancel()
    }
}

private extension Int64 {
    func saturatingAdd(_ other: Int64) -> Int64 {
        let (result, overflow) = self.addingReportingOverflow(other)
        return overflow ? (other > 0 ? Int64.max : Int64.min) : result
    }

    func saturatingMultiply(_ other: Int64) -> Int64 {
        let (result, overflow) = self.multipliedReportingOverflow(by: other)
        return overflow ? Int64.max : result
    }
}
