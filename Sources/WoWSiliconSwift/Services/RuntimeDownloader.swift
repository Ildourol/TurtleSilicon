import CryptoKit
import Darwin
import Foundation

enum RuntimeDownloaderError: LocalizedError, Equatable, Sendable {
    case invalidDescriptor(String)
    case disallowedURL(String)
    case disallowedRedirect(String)
    case invalidDownloadDirectory(String)
    case downloadFailed(String)
    case httpStatus(Int)
    case unexpectedResponse(String)
    case sizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch(expected: String, actual: String)
    case archiveMissing(String)
    case storageFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidDescriptor(let reason):
            return "Invalid runtime descriptor: \(reason)"
        case .disallowedURL(let reason):
            return "Refusing to download runtime archive from an untrusted URL: \(reason)"
        case .disallowedRedirect(let reason):
            return "Refusing unsafe runtime download redirect: \(reason)"
        case .invalidDownloadDirectory(let reason):
            return "Invalid runtime download directory: \(reason)"
        case .downloadFailed(let reason):
            return "Failed to download runtime archive: \(reason)"
        case .httpStatus(let code):
            return "Runtime archive download failed with HTTP status \(code)."
        case .unexpectedResponse(let reason):
            return "Unexpected server response while downloading runtime archive: \(reason)"
        case .sizeMismatch(let expected, let actual):
            return "Runtime archive size mismatch (expected \(expected) bytes, got \(actual) bytes)."
        case .checksumMismatch(let expected, let actual):
            return "Runtime archive failed SHA-256 verification (expected \(expected), got \(actual))."
        case .archiveMissing(let path):
            return "Runtime archive is missing or not a regular file: \(path)"
        case .storageFailed(let reason):
            return "Runtime download storage operation failed: \(reason)"
        }
    }
}

/// Shared HTTPS streaming downloader for both FEX `.zip` and Rosetta `.dmg` runtime archives.
///
/// Security invariants:
/// - HTTPS only, no embedded credentials, strict initial/redirect host allowlists.
/// - Initial URL path must be under `/WoWSilicon/WoWSilicon/releases/download/` and its
///   extension must match the descriptor archive format.
/// - Ephemeral URLSession with no cookies, no URL cache, and TLS 1.2+.
/// - Range + If-Range resume with strict Content-Range validation; paused/cancelled `.part`
///   files are preserved under `<storageBase>/Downloads/`, invalid or mismatched files are
///   removed immediately.
/// - Exact byte size and streaming CryptoKit SHA-256 verification with constant-time
///   digest comparison before promoting a cached archive.
enum RuntimeDownloader {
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

    private static let maximumETagLength = 256
    private static let hashChunkSize = 256 * 1024

    // MARK: - Public API

    /// Downloads, verifies, and caches the archive described by `descriptor`.
    /// Returns the verified cached archive URL under `<storageBase>/Downloads/`.
    /// Cancelling the calling task preserves `<archive>.part` and its `.etag` sidecar for resume.
    @discardableResult
    static func download(
        descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL,
        forceRedownload: Bool = false,
        progress: @escaping @Sendable (RuntimeDownloadProgress) -> Void = { _ in }
    ) async throws -> URL {
        try Task.checkCancellation()
        try validateDescriptor(descriptor)

        let downloads = try prepareDownloadsDirectory(storageBase: storageBase)
        let cachedURL = downloads.appendingPathComponent(archiveFilename(for: descriptor), isDirectory: false)
        let partURL = partialArchiveURL(for: descriptor, storageBase: storageBase)
        let etagURL = etagSidecarURL(for: partURL)
        let fm = FileManager.default

        if forceRedownload {
            removeFileOrSymlinkIfExists(cachedURL)
            removeFileOrSymlinkIfExists(partURL)
            removeFileOrSymlinkIfExists(etagURL)
        }

        if !forceRedownload {
            if pathEntryExists(cachedURL) {
                do {
                    try verifyArchive(at: cachedURL, descriptor: descriptor, removeOnFailure: true)
                    let expected = descriptor.bytes
                    progress(RuntimeDownloadProgress(
                        bytesWritten: expected,
                        expectedBytes: expected,
                        bytesPerSecond: 0,
                        estimatedRemainingSeconds: 0
                    ))
                    return cachedURL
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    removeFileOrSymlinkIfExists(cachedURL)
                }
            }

            // A previous run may have completed the `.part` file but stopped before promotion.
            if isRegularFileNoFollow(partURL), regularFileSizeNoFollow(partURL) == descriptor.bytes {
                do {
                    try verifyArchive(at: partURL, descriptor: descriptor, removeOnFailure: true)
                    removeFileOrSymlinkIfExists(etagURL)
                    try promote(partURL: partURL, to: cachedURL)
                    let expected = descriptor.bytes
                    progress(RuntimeDownloadProgress(
                        bytesWritten: expected,
                        expectedBytes: expected,
                        bytesPerSecond: 0,
                        estimatedRemainingSeconds: 0
                    ))
                    return cachedURL
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    removeFileOrSymlinkIfExists(etagURL)
                }
            } else if regularFileSizeNoFollow(partURL) > descriptor.bytes {
                removeFileOrSymlinkIfExists(partURL)
                removeFileOrSymlinkIfExists(etagURL)
            }
        }

        do {
            try await downloadWithRetry(
                descriptor: descriptor,
                destination: partURL,
                etagURL: etagURL,
                progress: progress
            )
            try Task.checkCancellation()

            do {
                try verifyArchive(at: partURL, descriptor: descriptor, removeOnFailure: true)
            } catch {
                removeFileOrSymlinkIfExists(etagURL)
                throw error
            }

            try promote(partURL: partURL, to: cachedURL)
            removeFileOrSymlinkIfExists(etagURL)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cachedURL.path)

            let expected = descriptor.bytes
            progress(RuntimeDownloadProgress(
                bytesWritten: expected,
                expectedBytes: expected,
                bytesPerSecond: 0,
                estimatedRemainingSeconds: 0
            ))
            return cachedURL
        } catch is CancellationError {
            // Keep `.part` and `.etag` for pause/resume. Never promote incomplete data.
            throw CancellationError()
        }
    }

    /// Streaming exact size + SHA-256 verification using CryptoKit with constant-time comparison.
    /// Invalid files are removed when `removeOnFailure` is true. Set it to false for user-owned
    /// local archives so a rejected import never deletes the user's source file.
    static func verifyArchive(
        at archiveURL: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        removeOnFailure: Bool = true,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        try validateDescriptor(descriptor)
        let fm = FileManager.default

        func discardInvalidFile() {
            guard removeOnFailure else { return }
            removeFileOrSymlinkIfExists(archiveURL)
        }

        guard isRegularFileNoFollow(archiveURL) else {
            discardInvalidFile()
            throw RuntimeDownloaderError.archiveMissing(archiveURL.lastPathComponent)
        }

        let actualSize = regularFileSizeNoFollow(archiveURL)
        guard actualSize == descriptor.bytes else {
            discardInvalidFile()
            throw RuntimeDownloaderError.sizeMismatch(expected: descriptor.bytes, actual: actualSize)
        }

        guard let handle = try? FileHandle(forReadingFrom: archiveURL) else {
            discardInvalidFile()
            throw RuntimeDownloaderError.archiveMissing(archiveURL.lastPathComponent)
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        var hashedBytes: Int64 = 0

        do {
            while let chunk = try handle.read(upToCount: hashChunkSize), !chunk.isEmpty {
                try Task.checkCancellation()
                hasher.update(data: chunk)
                hashedBytes += Int64(chunk.count)
                guard hashedBytes <= descriptor.bytes else {
                    discardInvalidFile()
                    throw RuntimeDownloaderError.sizeMismatch(
                        expected: descriptor.bytes,
                        actual: hashedBytes
                    )
                }
                if let progress, descriptor.bytes > 0 {
                    progress(min(max(Double(hashedBytes) / Double(descriptor.bytes), 0), 1))
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as RuntimeDownloaderError {
            throw error
        } catch {
            discardInvalidFile()
            throw RuntimeDownloaderError.downloadFailed(
                "Failed while hashing runtime archive: \(error.localizedDescription)"
            )
        }

        guard hashedBytes == descriptor.bytes else {
            discardInvalidFile()
            throw RuntimeDownloaderError.sizeMismatch(expected: descriptor.bytes, actual: hashedBytes)
        }

        let actualSHA256 = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let expectedSHA256 = descriptor.sha256
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard constantTimeEquals(actualSHA256, expectedSHA256) else {
            discardInvalidFile()
            throw RuntimeDownloaderError.checksumMismatch(
                expected: expectedSHA256,
                actual: actualSHA256
            )
        }
        progress?(1.0)
    }

    // MARK: - Download Cache Helpers

    static func downloadsDirectory(storageBase: URL) -> URL {
        storageBase
            .standardizedFileURL
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    static func cachedArchiveURL(
        for descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL
    ) -> URL {
        downloadsDirectory(storageBase: storageBase)
            .appendingPathComponent(archiveFilename(for: descriptor), isDirectory: false)
    }

    static func partialArchiveURL(
        for descriptor: StandardRuntime.RuntimeDescriptor,
        storageBase: URL
    ) -> URL {
        downloadsDirectory(storageBase: storageBase)
            .appendingPathComponent(archiveFilename(for: descriptor) + ".part", isDirectory: false)
    }

    /// Removes completed archives from `<storageBase>/Downloads/` while preserving paused `.part`
    /// files and their `.etag` sidecars. Returns the number of bytes removed (best-effort).
    @discardableResult
    static func clearCompletedDownloads(storageBase: URL) -> Int64 {
        let fm = FileManager.default
        let directory = downloadsDirectory(storageBase: storageBase)

        guard pathEntryExists(directory),
              !isSymbolicLinkNoFollow(directory),
              isRealDirectoryNoFollow(directory),
              let names = try? fm.contentsOfDirectory(atPath: directory.path) else {
            return 0
        }

        var freedBytes: Int64 = 0
        for name in names {
            if name.hasSuffix(".part") || name.hasSuffix(".part.etag") {
                continue
            }
            let url = directory.appendingPathComponent(name, isDirectory: false)
            guard let fileType = lstatFileType(url), fileType == Int32(S_IFREG) else {
                continue
            }
            let size = regularFileSizeNoFollow(url)
            if (try? fm.removeItem(at: url)) != nil {
                freedBytes += max(0, size)
            }
        }
        return freedBytes
    }

    static func cacheSizeBytes(storageBase: URL) -> Int64 {
        let directory = downloadsDirectory(storageBase: storageBase)
        guard !isSymbolicLinkNoFollow(directory), isRealDirectoryNoFollow(directory),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return 0
        }

        var total: Int64 = 0
        for name in names {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            guard let fileType = lstatFileType(url), fileType == Int32(S_IFREG) else {
                continue
            }
            let size = regularFileSizeNoFollow(url)
            if size > 0 {
                let (next, overflow) = total.addingReportingOverflow(size)
                total = overflow ? Int64.max : next
            }
        }
        return total
    }

    // MARK: - Descriptor & URL Validation

    static func validateDescriptor(_ descriptor: StandardRuntime.RuntimeDescriptor) throws {
        guard descriptor.bytes > 0 else {
            throw RuntimeDownloaderError.invalidDescriptor(
                "Expected archive byte size must be greater than zero."
            )
        }

        let normalizedHash = descriptor.sha256
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard normalizedHash.count == 64,
              normalizedHash.utf8.allSatisfy(isLowercaseHexDigit) else {
            throw RuntimeDownloaderError.invalidDescriptor(
                "Expected a 64-character hexadecimal SHA-256 digest."
            )
        }

        switch (descriptor.engine, descriptor.archiveFormat) {
        case (.fex, .zip), (.rosetta, .dmg):
            break
        default:
            throw RuntimeDownloaderError.invalidDescriptor(
                "Runtime engine \(descriptor.engine.rawValue) does not match archive format \(descriptor.archiveFormat.rawValue)."
            )
        }

        try validateDownloadURL(descriptor.url, descriptor: descriptor, isRedirect: false)
        _ = try validatedArchiveFilename(for: descriptor)
    }

    static func validateDownloadURL(
        _ url: URL,
        descriptor: StandardRuntime.RuntimeDescriptor,
        isRedirect: Bool
    ) throws {
        func fail(_ reason: String) -> RuntimeDownloaderError {
            isRedirect
                ? RuntimeDownloaderError.disallowedRedirect(reason)
                : RuntimeDownloaderError.disallowedURL(reason)
        }

        guard url.scheme?.lowercased() == "https" else {
            throw fail("URL must use HTTPS.")
        }
        guard url.user == nil && url.password == nil else {
            throw fail("URL must not contain embedded credentials.")
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            throw fail("URL is missing a host.")
        }
        if let port = url.port, port != 443 {
            throw fail("Non-default HTTPS port \(port) is not allowed.")
        }

        if isRedirect {
            guard allowedRedirectHosts.contains(host) else {
                throw fail("Redirect host '\(host)' is not allowlisted.")
            }
            return
        }

        guard allowedInitialHosts.contains(host) else {
            throw fail("Host '\(host)' is not allowlisted.")
        }
        guard url.path.hasPrefix(expectedReleasePathPrefix) else {
            throw fail("Path must reside under \(expectedReleasePathPrefix).")
        }
        guard url.query == nil, url.fragment == nil else {
            throw fail("Initial release URL must not contain a query string or fragment.")
        }
        let expectedExtension = descriptor.archiveFormat.rawValue.lowercased()
        guard url.pathExtension.lowercased() == expectedExtension else {
            throw fail("Expected a .\(expectedExtension) release asset URL.")
        }
        guard let lastComponent = url.pathComponents.last,
              !lastComponent.isEmpty,
              lastComponent != ".",
              lastComponent != "..",
              !lastComponent.contains("\0"),
              !lastComponent.contains("\\") else {
            throw fail("Invalid release asset filename.")
        }
    }

    // MARK: - Retry, Resume, Cancellation

    fileprivate struct DownloadAttemptResult: Sendable {
        let etag: String?
    }

    private static func downloadWithRetry(
        descriptor: StandardRuntime.RuntimeDescriptor,
        destination: URL,
        etagURL: URL,
        progress: @escaping @Sendable (RuntimeDownloadProgress) -> Void
    ) async throws {
        var lastError: Error?
        let fm = FileManager.default

        for attempt in 1...maxDownloadAttempts {
            try Task.checkCancellation()

            let existingOffset = isRegularFileNoFollow(destination)
                ? regularFileSizeNoFollow(destination)
                : 0
            let savedETag = readPersistedETag(at: etagURL)

            let resumeOffset: Int64
            let ifRangeETag: String?
            if existingOffset > 0, existingOffset < descriptor.bytes, let savedETag {
                resumeOffset = existingOffset
                ifRangeETag = savedETag
            } else {
                if pathEntryExists(destination) || isSymbolicLinkNoFollow(destination) {
                    removeFileOrSymlinkIfExists(destination)
                }
                removeFileOrSymlinkIfExists(etagURL)
                resumeOffset = 0
                ifRangeETag = nil
            }

            do {
                let result = try await performSingleDownload(
                    descriptor: descriptor,
                    destination: destination,
                    etagURL: etagURL,
                    resumeOffset: resumeOffset,
                    ifRangeETag: ifRangeETag,
                    progress: progress
                )
                if let etag = result.etag, isSafeETag(etag) {
                    persistETag(etag, to: etagURL)
                }
                return
            } catch let error as CancellationError {
                throw error
            } catch let error as RuntimeDownloaderError {
                switch error {
                case .invalidDescriptor, .disallowedURL, .disallowedRedirect,
                     .invalidDownloadDirectory, .storageFailed, .checksumMismatch:
                    throw error
                case .sizeMismatch, .archiveMissing:
                    removeFileOrSymlinkIfExists(destination)
                    removeFileOrSymlinkIfExists(etagURL)
                    throw error
                case .httpStatus(let code):
                    if code == 416 {
                        removeFileOrSymlinkIfExists(destination)
                        removeFileOrSymlinkIfExists(etagURL)
                        lastError = error
                    } else if code == 408 || code == 429 || (500...599).contains(code) {
                        lastError = error
                    } else {
                        throw error
                    }
                case .unexpectedResponse, .downloadFailed:
                    removeFileOrSymlinkIfExists(destination)
                    removeFileOrSymlinkIfExists(etagURL)
                    lastError = error
                }
            } catch let urlError as URLError {
                if urlError.code == .cancelled {
                    throw CancellationError()
                }
                guard isRetryableURLError(urlError) else {
                    throw RuntimeDownloaderError.downloadFailed(urlError.localizedDescription)
                }
                lastError = RuntimeDownloaderError.downloadFailed(urlError.localizedDescription)
            } catch {
                lastError = RuntimeDownloaderError.downloadFailed(error.localizedDescription)
            }

            if attempt < maxDownloadAttempts {
                let backoffNanoseconds = UInt64(attempt) * 1_000_000_000
                try await Task.sleep(nanoseconds: backoffNanoseconds)
            }
        }

        throw lastError ?? RuntimeDownloaderError.downloadFailed(
            "Download failed after \(maxDownloadAttempts) attempts."
        )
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

    private static func performSingleDownload(
        descriptor: StandardRuntime.RuntimeDescriptor,
        destination: URL,
        etagURL: URL,
        resumeOffset: Int64,
        ifRangeETag: String?,
        progress: @escaping @Sendable (RuntimeDownloadProgress) -> Void
    ) async throws -> DownloadAttemptResult {
        var request = URLRequest(url: descriptor.url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 120
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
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
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.tlsMinimumSupportedProtocolVersion = .TLSv12

        let delegate = StreamingDownloadDelegate(
            descriptor: descriptor,
            destination: destination,
            etagURL: etagURL,
            expectedBytes: descriptor.bytes,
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
              expectedTotalBytes > 0,
              start == expectedOffset,
              end >= start,
              end == expectedTotalBytes - 1 else {
            return false
        }

        let totalPart = parts[1].trimmingCharacters(in: .whitespaces)
        guard totalPart != "*",
              let total = Int64(totalPart),
              total == expectedTotalBytes else {
            return false
        }
        return true
    }

    // MARK: - Archive Promotion & File Helpers

    private static func promote(partURL: URL, to cachedURL: URL) throws {
        let fm = FileManager.default
        removeFileOrSymlinkIfExists(cachedURL)
        do {
            try fm.moveItem(at: partURL, to: cachedURL)
        } catch {
            throw RuntimeDownloaderError.storageFailed(
                "Could not move verified archive into cache: \(error.localizedDescription)"
            )
        }
    }

    private static func archiveFilename(
        for descriptor: StandardRuntime.RuntimeDescriptor
    ) -> String {
        guard let name = try? validatedArchiveFilename(for: descriptor) else {
            return "\(descriptor.id).\(descriptor.archiveFormat.rawValue)"
        }
        return name
    }

    private static func validatedArchiveFilename(
        for descriptor: StandardRuntime.RuntimeDescriptor
    ) throws -> String {
        let name = descriptor.url.lastPathComponent
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("\0"),
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains(":") else {
            throw RuntimeDownloaderError.invalidDescriptor("Invalid archive filename in descriptor URL.")
        }
        let expectedExtension = descriptor.archiveFormat.rawValue.lowercased()
        guard descriptor.url.pathExtension.lowercased() == expectedExtension else {
            throw RuntimeDownloaderError.invalidDescriptor(
                "Descriptor archive filename must end with .\(expectedExtension)."
            )
        }
        return name
    }

    private static func prepareDownloadsDirectory(storageBase: URL) throws -> URL {
        let fm = FileManager.default
        let base = storageBase.standardizedFileURL
        guard base.isFileURL, !base.path.isEmpty, base.path != "/" else {
            throw RuntimeDownloaderError.invalidDownloadDirectory(
                "Storage base must be a dedicated local directory."
            )
        }

        if pathEntryExists(base) {
            guard !isSymbolicLinkNoFollow(base), isRealDirectoryNoFollow(base) else {
                throw RuntimeDownloaderError.invalidDownloadDirectory(
                    "Storage base exists but is not a real directory."
                )
            }
        } else {
            do {
                try fm.createDirectory(
                    at: base,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw RuntimeDownloaderError.invalidDownloadDirectory(
                    "Could not create storage base: \(error.localizedDescription)"
                )
            }
        }

        let directory = downloadsDirectory(storageBase: storageBase)
        if pathEntryExists(directory) {
            guard !isSymbolicLinkNoFollow(directory), isRealDirectoryNoFollow(directory) else {
                throw RuntimeDownloaderError.invalidDownloadDirectory(
                    "Downloads directory exists but is not a real directory."
                )
            }
        } else {
            do {
                try fm.createDirectory(
                    at: directory,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw RuntimeDownloaderError.invalidDownloadDirectory(
                    "Could not create Downloads directory: \(error.localizedDescription)"
                )
            }
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        return directory
    }

    private static func etagSidecarURL(for partURL: URL) -> URL {
        partURL.deletingLastPathComponent()
            .appendingPathComponent(partURL.lastPathComponent + ".etag", isDirectory: false)
    }

    fileprivate static func isSafeETag(_ value: String) -> Bool {
        guard !value.isEmpty,
              value.count <= maximumETagLength,
              !value.hasPrefix("W/"),
              !value.contains("\r"),
              !value.contains("\n"),
              !value.contains("\0") else {
            return false
        }
        return true
    }

    fileprivate static func persistETag(_ etag: String?, to url: URL) {
        let fm = FileManager.default
        removeFileOrSymlinkIfExists(url)
        guard let etag, isSafeETag(etag) else { return }
        let data = Data(etag.utf8)
        guard fm.createFile(
            atPath: url.path,
            contents: data,
            attributes: [.posixPermissions: 0o600]
        ) else {
            return
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func readPersistedETag(at url: URL) -> String? {
        guard isRegularFileNoFollow(url),
              regularFileSizeNoFollow(url) > 0,
              regularFileSizeNoFollow(url) <= Int64(maximumETagLength) else {
            return nil
        }
        guard let data = try? Data(contentsOf: url),
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isSafeETag(trimmed) ? trimmed : nil
    }

    fileprivate static func removeFileOrSymlinkIfExists(_ url: URL) {
        guard let fileType = lstatFileType(url) else { return }
        guard fileType == Int32(S_IFREG) || fileType == Int32(S_IFLNK) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func pathEntryExists(_ url: URL) -> Bool {
        lstatFileType(url) != nil
    }

    private static func isSymbolicLinkNoFollow(_ url: URL) -> Bool {
        lstatFileType(url) == Int32(S_IFLNK)
    }

    private static func isRealDirectoryNoFollow(_ url: URL) -> Bool {
        lstatFileType(url) == Int32(S_IFDIR)
    }

    private static func isRegularFileNoFollow(_ url: URL) -> Bool {
        lstatFileType(url) == Int32(S_IFREG)
    }

    private static func lstatFileType(_ url: URL) -> Int32? {
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0 else { return nil }
        return Int32(statBuffer.st_mode) & Int32(S_IFMT)
    }

    private static func regularFileSizeNoFollow(_ url: URL) -> Int64 {
        var statBuffer = stat()
        guard lstat(url.path, &statBuffer) == 0,
              (Int32(statBuffer.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else {
            return 0
        }
        return Int64(statBuffer.st_size)
    }

    private static func isLowercaseHexDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (97...102).contains(byte)
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in 0..<a.count {
            difference |= a[index] ^ b[index]
        }
        return difference == 0
    }
}

// MARK: - Streaming URLSession Delegate

private final class StreamingDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let descriptor: StandardRuntime.RuntimeDescriptor
    private let destination: URL
    private let etagURL: URL
    private let expectedBytes: Int64
    private let requestedResumeOffset: Int64
    private let progress: @Sendable (RuntimeDownloadProgress) -> Void

    private var task: URLSessionDataTask?
    private var continuation: CheckedContinuation<RuntimeDownloader.DownloadAttemptResult, Error>?
    private var fileHandle: FileHandle?
    private var bytesWritten: Int64 = 0
    private var transferStartBytes: Int64 = 0
    private var transferStartUptime: UInt64 = 0
    private var lastProgressUptime: UInt64 = 0
    private var responseETag: String?
    private var capturedError: Error?
    private var cancelled = false

    init(
        descriptor: StandardRuntime.RuntimeDescriptor,
        destination: URL,
        etagURL: URL,
        expectedBytes: Int64,
        requestedResumeOffset: Int64,
        progress: @escaping @Sendable (RuntimeDownloadProgress) -> Void
    ) {
        self.descriptor = descriptor
        self.destination = destination
        self.etagURL = etagURL
        self.expectedBytes = expectedBytes
        self.requestedResumeOffset = requestedResumeOffset
        self.progress = progress
    }

    func start(
        task: URLSessionDataTask,
        continuation: CheckedContinuation<RuntimeDownloader.DownloadAttemptResult, Error>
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
            recordErrorAndCancel(
                RuntimeDownloaderError.disallowedRedirect("Redirect missing destination URL."),
                task: task
            )
            completionHandler(nil)
            return
        }

        do {
            try RuntimeDownloader.validateDownloadURL(nextURL, descriptor: descriptor, isRedirect: true)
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
            recordErrorAndCancel(
                RuntimeDownloaderError.unexpectedResponse("Non-HTTP response received."),
                task: dataTask
            )
            completionHandler(.cancel)
            return
        }

        let status = http.statusCode
        let etag = http.value(forHTTPHeaderField: "ETag")
        let fm = FileManager.default

        do {
            if requestedResumeOffset > 0 && status == 206 {
                guard let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                      RuntimeDownloader.parseContentRange(
                          contentRange,
                          expectedOffset: requestedResumeOffset,
                          expectedTotalBytes: expectedBytes
                      ) else {
                    throw RuntimeDownloaderError.unexpectedResponse(
                        "Invalid Content-Range header for resumed download."
                    )
                }
                try validateContentEncoding(http)
                if let contentLength = http.value(forHTTPHeaderField: "Content-Length"),
                   let length = Int64(contentLength) {
                    guard length == expectedBytes - requestedResumeOffset else {
                        throw RuntimeDownloaderError.unexpectedResponse(
                            "Content-Length does not match resumed byte range."
                        )
                    }
                }
                guard let handle = try? FileHandle(forWritingTo: destination) else {
                    throw RuntimeDownloaderError.downloadFailed(
                        "Could not open partial download file for resume."
                    )
                }
                try handle.seek(toOffset: UInt64(requestedResumeOffset))
                try handle.truncate(atOffset: UInt64(requestedResumeOffset))

                let now = DispatchTime.now().uptimeNanoseconds
                lock.lock()
                self.fileHandle = handle
                self.bytesWritten = requestedResumeOffset
                self.transferStartBytes = requestedResumeOffset
                self.transferStartUptime = now
                self.lastProgressUptime = now
                self.responseETag = etag
                lock.unlock()

                if let etag, RuntimeDownloader.isSafeETag(etag) {
                    RuntimeDownloader.persistETag(etag, to: etagURL)
                }
                progress(RuntimeDownloadProgress(
                    bytesWritten: requestedResumeOffset,
                    expectedBytes: expectedBytes,
                    bytesPerSecond: 0,
                    estimatedRemainingSeconds: nil
                ))
                completionHandler(.allow)
                return
            }

            if status == 200 {
                try validateContentEncoding(http)
                if http.expectedContentLength >= 0, http.expectedContentLength != expectedBytes {
                    throw RuntimeDownloaderError.sizeMismatch(
                        expected: expectedBytes,
                        actual: http.expectedContentLength
                    )
                }

                RuntimeDownloader.persistETag(nil, to: etagURL)
                if let etag, RuntimeDownloader.isSafeETag(etag) {
                    RuntimeDownloader.persistETag(etag, to: etagURL)
                }

                RuntimeDownloader.removeFileOrSymlinkIfExists(destination)
                if pathEntryExistsAt(destination) {
                    throw RuntimeDownloaderError.downloadFailed(
                        "Could not clear stale partial download file."
                    )
                }
                guard fm.createFile(
                    atPath: destination.path,
                    contents: nil,
                    attributes: [.posixPermissions: 0o600]
                ) else {
                    throw RuntimeDownloaderError.downloadFailed(
                        "Could not create temporary download file."
                    )
                }
                let handle = try FileHandle(forWritingTo: destination)
                let now = DispatchTime.now().uptimeNanoseconds

                lock.lock()
                self.fileHandle = handle
                self.bytesWritten = 0
                self.transferStartBytes = 0
                self.transferStartUptime = now
                self.lastProgressUptime = now
                self.responseETag = etag
                lock.unlock()

                progress(RuntimeDownloadProgress(
                    bytesWritten: 0,
                    expectedBytes: expectedBytes,
                    bytesPerSecond: 0,
                    estimatedRemainingSeconds: nil
                ))
                completionHandler(.allow)
                return
            }

            if status == 206 && requestedResumeOffset == 0 {
                throw RuntimeDownloaderError.unexpectedResponse(
                    "Server returned partial content without a Range request."
                )
            }

            throw RuntimeDownloaderError.httpStatus(status)
        } catch {
            recordErrorAndCancel(error, task: dataTask)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var progressSnapshot: RuntimeDownloadProgress?
        var writeFailed = false

        lock.lock()
        if cancelled || capturedError != nil {
            lock.unlock()
            return
        }

        let delta = Int64(data.count)
        let (nextTotal, overflow) = bytesWritten.addingReportingOverflow(delta)
        if overflow || nextTotal > expectedBytes {
            capturedError = RuntimeDownloaderError.sizeMismatch(
                expected: expectedBytes,
                actual: overflow ? Int64.max : nextTotal
            )
            lock.unlock()
            dataTask.cancel()
            return
        }

        guard let handle = fileHandle else {
            lock.unlock()
            return
        }

        do {
            try handle.write(contentsOf: data)
            bytesWritten = nextTotal

            let now = DispatchTime.now().uptimeNanoseconds
            let elapsed = now >= transferStartUptime
                ? Double(now - transferStartUptime) / 1_000_000_000.0
                : 0
            let transferredSinceStart = Double(max(0, nextTotal - transferStartBytes))
            let bytesPerSecond: Double
            if elapsed > 0 {
                let rate = transferredSinceStart / elapsed
                bytesPerSecond = rate.isFinite && rate > 0 ? rate : 0
            } else {
                bytesPerSecond = 0
            }

            let remaining = max(0, expectedBytes - nextTotal)
            let estimatedRemainingSeconds: Double?
            if remaining == 0 {
                estimatedRemainingSeconds = 0
            } else if bytesPerSecond > 0 {
                let eta = Double(remaining) / bytesPerSecond
                estimatedRemainingSeconds = eta.isFinite ? eta : nil
            } else {
                estimatedRemainingSeconds = nil
            }

            let sampleInterval = now >= lastProgressUptime
                ? Double(now - lastProgressUptime) / 1_000_000_000.0
                : 0
            if nextTotal == expectedBytes || sampleInterval >= 0.1 {
                lastProgressUptime = now
                progressSnapshot = RuntimeDownloadProgress(
                    bytesWritten: nextTotal,
                    expectedBytes: expectedBytes,
                    bytesPerSecond: bytesPerSecond,
                    estimatedRemainingSeconds: estimatedRemainingSeconds
                )
            }
        } catch {
            capturedError = RuntimeDownloaderError.downloadFailed(
                "Failed writing downloaded data: \(error.localizedDescription)"
            )
            writeFailed = true
        }
        lock.unlock()

        if writeFailed {
            dataTask.cancel()
        } else if let progressSnapshot {
            progress(progressSnapshot)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let pendingContinuation = continuation
        continuation = nil
        let recordedError = capturedError
        let wasCancelled = cancelled
        let etag = responseETag
        let finalBytes = bytesWritten
        lock.unlock()

        try? handle?.close()

        guard let pendingContinuation else { return }

        if let recordedError {
            pendingContinuation.resume(throwing: recordedError)
        } else if wasCancelled {
            pendingContinuation.resume(throwing: CancellationError())
        } else if let error {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                pendingContinuation.resume(throwing: CancellationError())
            } else {
                pendingContinuation.resume(throwing: error)
            }
        } else if finalBytes != expectedBytes {
            pendingContinuation.resume(
                throwing: RuntimeDownloaderError.sizeMismatch(
                    expected: expectedBytes,
                    actual: finalBytes
                )
            )
        } else {
            pendingContinuation.resume(
                returning: RuntimeDownloader.DownloadAttemptResult(etag: etag)
            )
        }
    }

    private func validateContentEncoding(_ response: HTTPURLResponse) throws {
        if let encoding = response.value(forHTTPHeaderField: "Content-Encoding") {
            let normalized = encoding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !normalized.isEmpty && normalized != "identity" {
                throw RuntimeDownloaderError.unexpectedResponse(
                    "Unexpected Content-Encoding '\(encoding)'."
                )
            }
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

    private func pathEntryExistsAt(_ url: URL) -> Bool {
        var statBuffer = stat()
        return lstat(url.path, &statBuffer) == 0
    }
}
