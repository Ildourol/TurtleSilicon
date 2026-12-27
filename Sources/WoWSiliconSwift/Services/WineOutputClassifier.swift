import Foundation

/// A known way for an integrated Wine launch to fail, with an actionable user message.
enum WineLaunchFailure: Equatable, Sendable {
    case executableNotFound
    case vulkanUnavailable
    case clientCrashed
    case unhandledException
    case terminatedBySignal(Int32)
    case exitedAtStartup(code: Int32)

    func userMessage(logPath: String?) -> String {
        let logLine = logPath.map { "\n\nFull output: \($0)" } ?? ""
        switch self {
        case .executableNotFound:
            return "Wine could not find the game executable. Check the game path and executable name for this profile." + logLine
        case .vulkanUnavailable:
            return "The game could not create a Vulkan instance, so the graphics driver is unavailable. Check your Graphics settings (MoltenVK is the safe choice) and ensure the Wine runtime is complete." + logLine
        case .clientCrashed:
            return "The game client reported a fatal crash (ERROR #132 / memory access violation)." + logLine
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
        while let newline = partial.firstIndex(of: "\n") {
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

    init(logURL: URL?) {
        if let logURL {
            let fm = FileManager.default
            try? fm.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.createFile(atPath: logURL.path, contents: nil) {
                handle = try? FileHandle(forWritingTo: logURL)
            }
        }
        self.logURL = handle == nil ? nil : logURL
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        let text = String(decoding: data, as: UTF8.self)
        lock.lock()
        defer { lock.unlock() }
        tail.append(text)
        if !sawClientCrash && WineOutputClassifier.containsClientCrash(text) {
            sawClientCrash = true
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
