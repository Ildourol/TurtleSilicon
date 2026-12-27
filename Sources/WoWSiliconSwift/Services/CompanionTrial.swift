import Foundation
import CryptoKit

/// An opt-in loader snapshot, not evidence that the game loaded any DLL.
enum CompanionTrial {
    struct Snapshot: Codable {
        let before: Data
        let prepared: Data
        var fullSet: Bool? = nil
    }

    private static func fail(_ text: String) -> ModServiceError { .writeFailed(text) }

    static func location(_ root: URL, storage: URL? = nil) throws -> URL {
        let home = try storage ?? FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent(AppIdentity.supportDirectoryName)
        let key = SHA256.hash(data: Data(root.resolvingSymlinksInPath().standardizedFileURL.path.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return home.appendingPathComponent("Backups/Companions/\(key).json")
    }

    private static func regular(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false else {
            throw fail("Expected a regular, unlinked \(url.lastPathComponent).")
        }
    }

    private static func read(_ url: URL) throws -> Data {
        try regular(url)
        return try Data(contentsOf: url)
    }

    static func entries(_ data: Data) throws -> [String] {
        guard !data.starts(with: [239,187,191]), !data.contains(0),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { throw fail("Check dlls.txt encoding before the trial.") }
        var names = Set<String>()
        var paths = [String]()
        for line in text.split(whereSeparator: \.isNewline) {
            let path = String(line.prefix { $0 != "#" }).trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "\\", with: "/")
            if path.isEmpty { continue }
            let name = (path as NSString).lastPathComponent.lowercased()
            guard name.hasSuffix(".dll"), !path.contains(":"), !LoaderDiagnostics.isUnsafeRelativePath(path),
                  names.insert(name).inserted else { throw fail("Unsafe or duplicate DLL entry: \(path)") }
            if ["vanillahelpers.dll", "tortoisecamera.dll"].contains(name), path.lowercased() != name {
                throw fail("The trial requires \(name) beside WoW.exe.")
            }
            paths.append(path)
        }
        return paths
    }

    // Explicit isolated-client trial only. Relative order is a test hypothesis.
    static let required = [
        "nampower.dll", "SuperWoWhook.dll", "UnitXP_SP3.dll", "VanillaHelpers.dll",
        "comfyatmos.dll", "transmogfix.dll", "twow-voice-bridge.dll", "ClassicAPI.dll",
        "TortoiseCamera.dll"
    ]

    private static func fullPlan(_ original: Data) throws -> Data {
        let keys = required.map { $0.lowercased() }
        let paths = try entries(original)
        for path in paths {
            let name = (path as NSString).lastPathComponent.lowercased()
            if keys.contains(name), path.lowercased() != name {
                throw fail("Place \(name) beside WoW.exe for the nine-DLL trial.")
            }
        }
        let newline = original.range(of: Data([13, 10])) == nil ? Data([10]) : Data([13, 10])
        var lines = Array(original).split(separator: UInt8(10), omittingEmptySubsequences: false).map { Data($0) }
        var slots = [Int]()
        var existing = [String: Data]()
        for (index, line) in lines.enumerated() {
            let body = line.last == 13 ? Data(line.dropLast()) : line
            let parsed = try entries(body)
            guard !body.contains(13), parsed.count <= 1, line.last != 13 || index < lines.count - 1 else {
                throw fail("Use LF or CRLF line endings for the nine-DLL trial.")
            }
            if let key = parsed.first?.lowercased(), keys.contains(key) {
                slots.append(index)
                existing[key] = body
            }
        }
        // Move each inline comment with its DLL. Keep other lines in their slots.
        for (offset, index) in slots.enumerated() {
            let suffix = lines[index].last == 13 ? Data([13]) : Data()
            lines[index] = (existing[keys[offset]] ?? Data(required[offset].utf8)) + suffix
        }
        var output = Data(lines.joined(separator: Data([10])))
        for index in slots.count..<required.count {
            if !output.isEmpty && output.last != 10 { output.append(newline) }
            output.append(existing[keys[index]] ?? Data(required[index].utf8))
            output.append(newline)
        }
        let result = try entries(output).map { $0.lowercased() }
        guard result.filter({ keys.contains($0) }) == keys else {
            throw fail("Cannot safely prepare the nine-DLL order.")
        }
        return output
    }

    static func planned(_ original: Data, fullSet: Bool = false) throws -> Data {
        if fullSet { return try fullPlan(original) }
        let active = try entries(original).map { $0.lowercased() }
        let eol = original.range(of: Data([13, 10])) == nil ? "\n" : "\r\n"
        var result = original
        for name in ["VanillaHelpers.dll", "TortoiseCamera.dll"] where !active.contains(name.lowercased()) {
            if !result.isEmpty && result.last != 10 { result.append(contentsOf: eol.utf8) }
            result.append(contentsOf: (name + eol).utf8)
        }
        return result
    }

    private static func checkFiles(_ root: URL, _ list: Data) throws {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        for path in try entries(list) {
            let file = root.appendingPathComponent(path)
            guard file.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base),
                  !(BundledWineRuntime.usesFEX() && file.lastPathComponent.lowercased() == "winerosetta.dll") else {
                throw fail("Check the DLL path and runtime for \(path).")
            }
            try regular(file)
            guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
                throw fail("Empty DLL: \(path)")
            }
        }
        for (name, size, hash, _) in LoaderDiagnostics.pins {
            let file = root.appendingPathComponent(name)
            try regular(file)
            if name.hasSuffix(".dll") {
                guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size,
                      TurtleClientFingerprint.sha256Hex(of: file) == hash else {
                    throw fail("Unrecognized \(name). The required build must match the pinned DLL.")
                }
            }
        }
    }

    static func active(_ root: URL) throws -> Bool {
        let url = try location(root)
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func validate(_ root: URL) throws {
        let saved = try JSONDecoder().decode(Snapshot.self, from: read(location(root)))
        let data = try read(root.appendingPathComponent("dlls.txt"))
        guard data == saved.prepared, try planned(data, fullSet: saved.fullSet == true) == data else {
            throw fail("The trial list changed. Review dlls.txt before launching.")
        }
        try checkFiles(root, data)
    }

    static func apply(_ root: URL, restore: Bool, fullSet: Bool = false, storage: URL? = nil) throws {
        let fm = FileManager.default
        let backup = try location(root, storage: storage)
        let list = root.appendingPathComponent("dlls.txt")
        let current = try read(list)
        if restore {
            let saved = try JSONDecoder().decode(Snapshot.self, from: read(backup))
            guard try planned(saved.before, fullSet: saved.fullSet == true) == saved.prepared,
                  current == saved.prepared || current == saved.before else {
                throw fail("External loader edits detected. Restore refused to protect your changes.")
            }
            if current != saved.before { try saved.before.write(to: list, options: .atomic) }
            guard try read(list) == saved.before else { throw fail("Restore verification failed. Backup retained.") }
            try fm.removeItem(at: backup)
            return
        }
        let prepared = try planned(current, fullSet: fullSet)
        try checkFiles(root, prepared)
        try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Snapshot(before: current, prepared: prepared, fullSet: fullSet))
        try data.write(to: backup, options: .withoutOverwriting)
        guard try read(backup) == data, try read(list) == current else { throw fail("Backup or loader changed during preparation.") }
        if prepared != current { try prepared.write(to: list, options: .atomic) }
        guard try read(list) == prepared else { throw fail("Loader verification failed. Backup retained.") }
    }
}
