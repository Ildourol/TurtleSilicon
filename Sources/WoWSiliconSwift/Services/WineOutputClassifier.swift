import Foundation

/// A known way for an integrated Wine launch to fail, with an actionable user message.
enum WineLaunchFailure: Equatable, Sendable {
    case executableNotFound
    case vulkanSurfaceMissing
    case vulkanUnavailable
    case clientCrashed
    case runtimeFault
    case unhandledException
    case terminatedBySignal(Int32)
    case exitedAtStartup(code: Int32)

    func userMessage(logPath: String?) -> String {
        let logLine = logPath.map { "\n\nFull output: \($0)" } ?? ""
        switch self {
        case .executableNotFound:
            return "Wine could not find the game executable. Check the game path and executable name for this profile." + logLine
        case .vulkanSurfaceMissing:
            return "DXVK could not start because Vulkan did not expose VK_KHR_surface. Close the game and use Repair Graphics. FEX needs KosmicKrisp. If the error persists, confirm MTLD3D in Graphics." + logLine
        case .vulkanUnavailable:
            return "The game could not create a Vulkan instance, so the graphics driver is unavailable. Check your Graphics settings and ensure the Wine runtime is complete." + logLine
        case .clientCrashed:
            return "The game client reported a fatal exception. Check the game?s Errors folder for a crash report." + logLine
        case .runtimeFault:
            return "Wine or its translation runtime reported a fatal error. Check the launch log for details." + logLine
        case .unhandledException:
            return "The game crashed with an unhandled exception." + logLine
        case .terminatedBySignal(let signal):
            return "The game terminated unexpectedly (signal \(signal))." + logLine
        case .exitedAtStartup(let code):
            return "The game stopped at startup (exit code \(code))." + logLine
        }
    }
}

enum WineOutputClassifier {
    /// A run that fails faster than this without a known cause is reported as a startup failure.
    static let startupWindow: TimeInterval = 10

    static let error132Markers = [
        "Fatal exception!", // izo/WoWSilicon-silo 51fb6b597, including clean exits
        "ERROR #132",
        "ACCESS_VIOLATION"
    ]

    static func containsClientCrash(_ text: String) -> Bool {
        error132Markers.contains { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// Returns `nil` for a clean exit with no detected fatal client crash.
    static func classify(
        exitCode: Int32,
        terminationReason: Process.TerminationReason = .exit,
        duration: TimeInterval,
        outputTail: String,
        sawClientCrash: Bool = false
    ) -> WineLaunchFailure? {
        if sawClientCrash || containsClientCrash(outputTail) {
            return .clientCrashed
        }

        if (exitCode != 0 || terminationReason == .uncaughtSignal),
           outputTail.localizedCaseInsensitiveContains("VK_KHR_surface not supported") {
            return .vulkanSurfaceMissing
        }
        if terminationReason == .uncaughtSignal {
            return .terminatedBySignal(exitCode)
        }

        guard exitCode != 0 else { return nil }

        let text = outputTail
        func has(_ needles: String...) -> Bool {
            needles.contains { text.range(of: $0, options: .caseInsensitive) != nil }
        }

        if has("wine: cannot find") {
            return .executableNotFound
        }
        if has("vkCreateInstance", "Failed to create Vulkan instance", "VK_ERROR_INCOMPATIBLE_DRIVER", "VK_ERROR_INITIALIZATION_FAILED") {
            return .vulkanUnavailable
        }
        // Adapted from m4chin3/WoWSilicon a0ff803e1. Never echo raw log lines in alerts.
        if has("wine: Unhandled ", "rosetta error: ", "assertion failed [") && !has("Unhandled exception") {
            return .runtimeFault
        }
        if has("Unhandled exception", "page fault on") {
            return .unhandledException
        }
        if duration < startupWindow {
            return .exitedAtStartup(code: exitCode)
        }
        return nil
    }
}

/// Keeps the last `maxLines` lines (and at most `maxBytes` of text) of a process output stream.
struct BoundedOutputTail: Sendable {
    let maxLines: Int
    let maxBytes: Int
    private let maxLineLength = 4096
    private(set) var lines: [String] = []
    private var partial = ""
    private var byteCount = 0

    init(maxLines: Int = 50, maxBytes: Int = 64 * 1024) {
        self.maxLines = maxLines
        self.maxBytes = maxBytes
    }

    mutating func append(_ chunk: String) {
        partial += chunk
        while let newline = partial.firstIndex(where: \.isNewline) {
            push(String(partial[partial.startIndex..<newline]))
            partial = String(partial[partial.index(after: newline)...])
        }
        if partial.count > maxLineLength {
            push(String(partial.prefix(maxLineLength)))
            partial = ""
        }
    }

    var text: String {
        (partial.isEmpty ? lines : lines + [partial]).joined(separator: "\n")
    }

    private mutating func push(_ line: String) {
        let clipped = String(line.prefix(maxLineLength))
        lines.append(clipped)
        byteCount += clipped.utf8.count + 1
        while lines.count > maxLines || (byteCount > maxBytes && lines.count > 1) {
            byteCount -= lines.removeFirst().utf8.count + 1
        }
    }
}

/// Captures a Wine process's output: a bounded tail in memory for classification and a capped log file.
final class WineOutputCapture: @unchecked Sendable {
    static let maxLogBytes = 20 * 1024 * 1024

    let logURL: URL?
    private let lock = NSLock()
    private var tail = BoundedOutputTail()
    private var handle: FileHandle?
    private var written = 0
    private var sawClientCrash = false
    private var markerOverlap = ""

    // Limit only the launcher's own generated session files, including older captures.
    static func trimLogs(in folder: URL, preserving current: URL) {
        let fm = FileManager.default
        guard folder.resolvingSymlinksInPath().standardizedFileURL == folder.standardizedFileURL,
              let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        let logs = urls.compactMap { url -> (URL, Date)? in
            guard url.lastPathComponent != current.lastPathComponent,
                  url.lastPathComponent.range(of: #"^launch-[\p{L}\p{N}_-]{1,40}-[0-9]{8}-[0-9]{6}-[A-F0-9]{8}\.log\z"#, options: .regularExpression) != nil,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false,
                  let date = info.contentModificationDate else { return nil }
            return (url, date)
        }
        for (url, _) in logs.sorted(by: { $0.1 > $1.1 }).dropFirst(9) {
            try? fm.removeItem(at: url)
        }
    }

    init(logURL: URL?) {
        if let logURL {
            let fm = FileManager.default
            try? fm.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) {
                handle = try? FileHandle(forWritingTo: logURL)
            }
        }
        self.logURL = handle == nil ? nil : logURL
        if let current = self.logURL {
            Self.trimLogs(in: current.deletingLastPathComponent(), preserving: current)
        }
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        defer { lock.unlock() }
        tail.append(text)
        if !sawClientCrash {
            // A pipe read can split the marker. Remember the result even after tail eviction.
            let combined = markerOverlap + text
            sawClientCrash = WineOutputClassifier.containsClientCrash(combined)
            let overlap = (WineOutputClassifier.error132Markers.map { $0.count }.max() ?? 1) - 1
            markerOverlap = String(combined.suffix(overlap))
        }
        if let handle, written < Self.maxLogBytes {
            let remaining = Self.maxLogBytes - written
            if data.count <= remaining {
                written += data.count
                try? handle.write(contentsOf: data)
            } else {
                let slice = data.prefix(remaining)
                written = Self.maxLogBytes
                try? handle.write(contentsOf: slice)
                try? handle.write(contentsOf: Data("\n[log truncated at \(Self.maxLogBytes) bytes]\n".utf8))
            }
        }
    }

    var tailText: String {
        lock.lock()
        defer { lock.unlock() }
        return tail.text
    }

    var detectedClientCrash: Bool {
        lock.lock()
        defer { lock.unlock() }
        return sawClientCrash
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        try? handle?.close()
        handle = nil
    }

    static func defaultLogURL(profileID: String, now: Date = Date(), fileManager: FileManager = .default) -> URL? {
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let safeID = String(profileID.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }.prefix(40))
        let uniqueSuffix = String(UUID().uuidString.prefix(8))
        return support
            .appendingPathComponent(AppIdentity.supportDirectoryName, isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
            .appendingPathComponent("launch-\(safeID)-\(formatter.string(from: now))-\(uniqueSuffix).log", isDirectory: false)
    }
}
