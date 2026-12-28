import Foundation

enum DXVKConfigServiceError: LocalizedError {
    case gamePathMissing
    case readFailed(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .gamePathMissing:
            return "Game path is not set. Configure it before adjusting the cursor size."
        case .readFailed(let details):
            return "Failed to read cursor configuration: \(details)"
        case .writeFailed(let details):
            return "Failed to update cursor configuration: \(details)"
        }
    }
}

enum DXVKConfigService {
    private static func gameDirectoryURL(from gamePath: String) -> URL? {
        let trimmed = gamePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDir) {
            return isDir.boolValue ? URL(fileURLWithPath: trimmed, isDirectory: true) : URL(fileURLWithPath: trimmed).deletingLastPathComponent()
        }
        let url = URL(fileURLWithPath: trimmed)
        return url.pathExtension.lowercased() == "exe" ? url.deletingLastPathComponent() : url
    }

    static func cursorSizeMultiplier(gamePath: String) -> Int? {
        guard let gameDirURL = gameDirectoryURL(from: gamePath) else { return nil }
        let url = gameDirURL.appendingPathComponent("dxvk.conf", isDirectory: false).resolvingSymlinksInPath()
        guard let (content, _) = try? readTextPreservingEncoding(from: url, label: "dxvk.conf") else { return nil }
        let lines = content.split(whereSeparator: { $0.isNewline })
        for rawLine in lines {
            let trimmedLine = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine.isEmpty || trimmedLine.hasPrefix("#") || trimmedLine.hasPrefix(";") {
                continue
            }
            let components = trimmedLine.split(separator: "=", maxSplits: 1)
            guard components.count == 2 else { continue }
            let key = components[0].trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "d3d9.enlargehardwarecursor" else { continue }
            let numberString = components[1].trimmingCharacters(in: .whitespaces)
            if let value = Int(numberString) {
                return value
            }
        }
        return nil
    }

    static func setCursorSizeMultiplier(gamePath: String, multiplier: Int) throws {
        guard let gameDirURL = gameDirectoryURL(from: gamePath) else { throw DXVKConfigServiceError.gamePathMissing }
        let url = gameDirURL.appendingPathComponent("dxvk.conf", isDirectory: false).resolvingSymlinksInPath()
        let existedBefore = FileManager.default.fileExists(atPath: url.path)
        let originalData: Data?
        let content: String
        let encoding: String.Encoding

        if existedBefore {
            let loaded = try readConfigPreservingEncoding(from: url, label: "dxvk.conf")
            originalData = loaded.data
            content = loaded.text
            encoding = loaded.encoding
        } else {
            originalData = nil
            content = ""
            encoding = .utf8
        }

        let updatedContent = updateCursorSizeLine(content: content, multiplier: multiplier)
        guard let outputData = updatedContent.data(using: encoding) else {
            throw DXVKConfigServiceError.writeFailed("dxvk.conf at \(url.path) was left untouched: the new cursor setting cannot be saved in its text encoding.")
        }

        do {
            try outputData.write(to: url, options: .atomic)
        } catch {
            throw DXVKConfigServiceError.writeFailed(error.localizedDescription)
        }

        do {
            try updateMtld3dCursorSize(gameURL: gameDirURL, multiplier: multiplier)
        } catch {
            if let originalData {
                try? originalData.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
            if let serviceError = error as? DXVKConfigServiceError {
                throw serviceError
            }
            throw DXVKConfigServiceError.writeFailed(error.localizedDescription)
        }
    }

    private static func updateMtld3dCursorSize(gameURL: URL, multiplier: Int) throws {
        let configURL = gameURL.appendingPathComponent("mtld3d.conf", isDirectory: false).resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: configURL.path) else { return }

        let loaded = try readConfigPreservingEncoding(from: configURL, label: "mtld3d.conf")
        let updated = ConfigService.updateMtld3dSetting(
            content: loaded.text,
            key: "cursor.scale",
            value: String(max(1, multiplier))
        )
        guard let outputData = updated.data(using: loaded.encoding) else {
            throw DXVKConfigServiceError.writeFailed("mtld3d.conf at \(configURL.path) was left untouched: the new cursor setting cannot be saved in its text encoding.")
        }
        try outputData.write(to: configURL, options: .atomic)
    }

    private static func readTextPreservingEncoding(from url: URL, label: String) throws -> (String, String.Encoding) {
        let loaded = try readConfigPreservingEncoding(from: url, label: label)
        return (loaded.text, loaded.encoding)
    }

    private static func readConfigPreservingEncoding(from url: URL, label: String) throws -> (data: Data, text: String, encoding: String.Encoding) {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DXVKConfigServiceError.readFailed("Could not read \(label) at \(url.path), so it was left untouched. \(error.localizedDescription)")
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return (data, utf8, .utf8)
        }
        guard let latin1 = String(data: data, encoding: .isoLatin1) else {
            throw DXVKConfigServiceError.readFailed("\(label) at \(url.path) uses an unsupported text encoding and was left untouched.")
        }
        return (data, latin1, .isoLatin1)
    }

    private static func updateCursorSizeLine(content: String, multiplier: Int) -> String {
        if multiplier <= 1 {
            return removeCursorSizeLine(content: content)
        }

        let eol = content.contains("\r\n") ? "\r\n" : "\n"
        let pattern = "(?im)^[ \\t]*d3d9\\.enlargeHardwareCursor[ \\t]*=[ \\t]*\\d+[ \\t]*\\r?$"
        let replacement = "d3d9.enlargeHardwareCursor = \(multiplier)"
        var lines = content.components(separatedBy: "\n")
        var found = false

        for index in lines.indices {
            let line = lines[index]
            let hasCR = line.utf8.last == 0x0D
            let body = hasCR ? String(line.dropLast()) : line
            if body.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                lines[index] = hasCR ? replacement + "\r" : replacement
                found = true
            }
        }

        if found {
            return lines.joined(separator: "\n")
        }

        var newContent = content
        if !newContent.isEmpty && newContent.utf8.last != 0x0A {
            newContent += eol
        }
        newContent += replacement + eol
        return newContent
    }

    private static func removeCursorSizeLine(content: String) -> String {
        let pattern = "(?im)^[ \\t]*d3d9\\.enlargeHardwareCursor[ \\t]*=[ \\t]*\\d+[ \\t]*$"
        let hadTrailingNewline = content.utf8.last == 0x0A
        let eol = content.contains("\r\n") ? "\r\n" : "\n"
        var lines = content.components(separatedBy: "\n")
        if hadTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        lines.removeAll { line in
            let body = line.utf8.last == 0x0D ? String(line.dropLast()) : line
            return body.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }

        guard !lines.isEmpty else { return "" }
        return lines.joined(separator: "\n") + (hadTrailingNewline ? "\n" : (content.contains("\r\n") ? eol : ""))
    }
}
