import Foundation

enum RetinaModeServiceError: LocalizedError {
    case wineMissing
    case commandFailed(String)
    case registryWriteFailed(String)

    var errorDescription: String? {
        switch self {
        case .wineMissing:
            return "Bundled Wine executable not found. Reinstall \(AppIdentity.displayName) and try again."
        case .commandFailed(let output):
            return output.isEmpty ? "Failed to update Wine registry." : output
        case .registryWriteFailed(let reason):
            return reason
        }
    }
}

enum RetinaModeService {
    private static let retinaLineY = #""RetinaMode"="Y""#

    static func setRetinaMode(enabled: Bool, customVariables: String = "") throws {
        guard let wineExecutable = WineRegistrySupport.wineExecutablePath() else {
            throw RetinaModeServiceError.wineMissing
        }

        let prefixURL = WineRegistrySupport.winePrefixURL()
        guard let running = WineProcessMonitor.processIDs(inBottle: prefixURL) else {
            throw RetinaModeServiceError.registryWriteFailed("Could not verify whether Wine processes are running in this bottle. High Resolution Mode was not changed.")
        }
        if !running.isEmpty {
            throw RetinaModeServiceError.registryWriteFailed("Close the game and Wine processes in this bottle before changing High Resolution Mode.")
        }
        try FileManager.default.createDirectory(at: prefixURL, withIntermediateDirectories: true)

        try runBatch(
            prefixURL: prefixURL,
            wineExecutable: wineExecutable,
            enabled: enabled,
            customVariables: customVariables
        )
        if let postBatchRunning = WineProcessMonitor.processIDs(inBottle: prefixURL), postBatchRunning.isEmpty {
            try setRegistryValueFast(enabled: enabled)
        }
    }

    static func isRetinaModeEnabled() -> Bool {
        isRetinaModeEnabledFast()
    }

    static func isRetinaModeEnabledFast() -> Bool {
        let regURL = WineRegistrySupport.userRegURL()
        guard let content = try? String(contentsOf: regURL, encoding: .utf8) else {
            return false
        }

        return isRetinaModeEnabled(in: content)
    }

    static func isRetinaModeEnabled(in content: String) -> Bool {
        let lines = content.components(separatedBy: "\n")
        var inSection = false
        var lastValue: String? = nil

        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("[") {
                inSection = WineRegistrySupport.isMacDriverSection(trimmed)
                continue
            }

            if inSection, let value = parseRetinaModeEntry(from: trimmed) {
                lastValue = value
            }
        }

        return lastValue == "Y"
    }

    static func isRetinaModeKeyLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix(";"),
              !trimmed.hasPrefix("#"),
              let equalsIndex = trimmed.firstIndex(of: "=") else {
            return false
        }

        let key = trimmed[..<equalsIndex].trimmingCharacters(in: .whitespaces)
        return key.caseInsensitiveCompare(#""RetinaMode""#) == .orderedSame
    }

    private static func parseRetinaModeEntry(from line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix(";"),
              !trimmed.hasPrefix("#"),
              let equalsIndex = trimmed.firstIndex(of: "=") else {
            return nil
        }

        let key = trimmed[..<equalsIndex].trimmingCharacters(in: .whitespaces)
        guard key.caseInsensitiveCompare(#""RetinaMode""#) == .orderedSame else {
            return nil
        }

        let rawValue = trimmed[trimmed.index(after: equalsIndex)...].trimmingCharacters(in: .whitespaces)
        if rawValue.caseInsensitiveCompare(#""Y""#) == .orderedSame {
            return "Y"
        }
        if rawValue.caseInsensitiveCompare(#""N""#) == .orderedSame {
            return "N"
        }
        return nil
    }

    private static func runBatch(
        prefixURL: URL,
        wineExecutable: String,
        enabled: Bool,
        customVariables: String
    ) throws {
        let batchContent = makeBatchScript(enable: enabled)
        let batchURL = FileManager.default.temporaryDirectory.appendingPathComponent("wine_retina_mode-\(UUID().uuidString).bat")
        try batchContent.write(to: batchURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: batchURL) }

        let result = try ProcessRunner.run(
            executablePath: wineExecutable,
            arguments: ["cmd", "/c", batchURL.path],
            environment: WineRegistrySupport.makeWineEnvironment(
                prefixURL: prefixURL,
                wineExecutable: wineExecutable,
                customVariables: customVariables
            ),
            timeout: 60
        )

        if result.exitCode != 0 {
            throw RetinaModeServiceError.commandFailed(result.combinedOutput)
        }
    }

    private static func makeBatchScript(enable: Bool) -> String {
        if enable {
            return """
            @echo off
            reg add "\(WineRegistrySupport.macDriverRegistryKey)" /v "RetinaMode" /t REG_SZ /d "Y" /f
            """
        } else {
            return """
            @echo off
            reg delete "\(WineRegistrySupport.macDriverRegistryKey)" /v "RetinaMode" /f 2>nul
            """
        }
    }

    private static func setRegistryValueFast(enabled: Bool) throws {
        let regURL = WineRegistrySupport.userRegURL()
        try FileManager.default.createDirectory(at: regURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        var lines: [String]
        if FileManager.default.fileExists(atPath: regURL.path) {
            let content = try String(contentsOf: regURL, encoding: .utf8)
            lines = content.components(separatedBy: "\n")
        } else {
            lines = "WINE REGISTRY Version 2\n;; All keys relative to \\User\n\n".components(separatedBy: "\n")
        }

        let updated = upsertRetinaMode(lines: lines, enabled: enabled)
        do {
            try updated.joined(separator: "\n").write(to: regURL, atomically: true, encoding: .utf8)
        } catch {
            throw RetinaModeServiceError.registryWriteFailed("Failed to update Wine registry file: \(error.localizedDescription)")
        }
    }

    static func upsertRetinaMode(lines: [String], enabled: Bool) -> [String] {
        var lines = lines
        let desiredLine = enabled ? retinaLineY : nil

        if let sectionIndex = lines.firstIndex(where: { WineRegistrySupport.isMacDriverSection($0) }) {
            let sectionHeader = lines[sectionIndex].trimmingCharacters(in: .whitespacesAndNewlines)

            // Remove all existing RetinaMode entries within the section to avoid duplicates
            var index = sectionIndex + 1
            while index < lines.count {
                let trimmed = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("[") && trimmed != sectionHeader { break }
                if isRetinaModeKeyLine(trimmed) {
                    lines.remove(at: index)
                    continue
                }
                index += 1
            }

            var insertIndex = sectionIndex + 1

            var timestampExists = false
            var probeIndex = sectionIndex + 1
            while probeIndex < lines.count {
                let trimmed = lines[probeIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("[") && trimmed != sectionHeader { break }
                if trimmed.hasPrefix("#time=") { timestampExists = true; break }
                probeIndex += 1
            }

            if !timestampExists {
                lines.insert(WineRegistrySupport.timestampLine, at: insertIndex)
                insertIndex += 1
            }

            if let desiredLine {
                lines.insert(desiredLine, at: insertIndex)
            }
            return lines
        } else {
            var updated = lines
            if !(updated.last?.isEmpty ?? true) { updated.append("") }
            updated.append(WineRegistrySupport.macDriverSection)
            updated.append(WineRegistrySupport.timestampLine)
            if let desiredLine { updated.append(desiredLine) }
            return updated
        }
    }
}
