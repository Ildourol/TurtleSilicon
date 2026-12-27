import Foundation

/// Zero-network diagnostic log redactor (adapted from MIT `tortoise-mac` `LogRedactor.swift`, TS-06).
///
/// Strips account/password/token values, bearer/API tokens, email addresses, IPv4 addresses,
/// and optionally macOS usernames/home paths before a user copies or shares debug output.
enum LogRedactor {
    static let maxCrashReportBytes: Int64 = 8 << 20

    static func redact(_ text: String, macUserName: String? = nil) -> String {
        var out = text

        // 1. Saved account / password / token Config.wtf lines (preserves CRLF)
        out = replaceRegex(#"(?im)^([ \t]*SET[ \t]+(?:account\w*|password|token))[ \t]+[^\r\n]*"#, in: out, with: "$1 \"[REDACTED]\"")

        // 2. Auth headers and API keys
        out = replaceRegex(#"(?i)(Bearer[ \t]+)[A-Za-z0-9._\-]{8,}"#, in: out, with: "$1[REDACTED]")
        out = replaceRegex(#"(?i)(PRIVATE-TOKEN|Authorization|api[_-]?key)([ \t]*[:=][ \t]*)[^\s"']+"#, in: out, with: "$1$2[REDACTED]")

        // 3. Email addresses
        out = replaceRegex(#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, in: out, with: "<EMAIL>")

        // 4. IPv4 addresses
        out = replaceRegex(#"\b(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}\b"#, in: out, with: "<IP>")

        // 5. Optional macOS home path / username redaction
        if let userName = macUserName?.trimmingCharacters(in: .whitespacesAndNewlines), !userName.isEmpty {
            out = out.replacingOccurrences(of: "/Users/\(userName)", with: "/Users/[REDACTED]")
            out = out.replacingOccurrences(of: "Z:\\\\Users\\\\\(userName)", with: "Z:\\\\Users\\\\[REDACTED]")
            out = out.replacingOccurrences(of: "Z:\\Users\\\(userName)", with: "Z:\\Users\\[REDACTED]")
        }

        return out
    }

    private static func replaceRegex(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
