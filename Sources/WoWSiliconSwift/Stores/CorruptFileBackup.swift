import Foundation

/// Sets aside a JSON file that no longer decodes, so a later save can never overwrite it.
enum CorruptFileBackup {
    /// Renames `url` to `<name>.corrupt-<yyyyMMdd-HHmmss>` (adding a numeric suffix if taken).
    /// Falls back to copying when moving fails. Returns `nil` when neither succeeds: callers
    /// must then refuse to overwrite the original file.
    static func preserve(
        _ url: URL,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let base = url.lastPathComponent + ".corrupt-" + stamp

        var target = url.deletingLastPathComponent().appendingPathComponent(base)
        var counter = 1
        while fileManager.fileExists(atPath: target.path) {
            target = url.deletingLastPathComponent().appendingPathComponent("\(base)-\(counter)")
            counter += 1
        }

        if (try? fileManager.moveItem(at: url, to: target)) != nil {
            return target
        }
        // Best-effort copy for recovery, but return nil so callers block overwriting the original.
        _ = try? fileManager.copyItem(at: url, to: target)
        return nil
    }
}
