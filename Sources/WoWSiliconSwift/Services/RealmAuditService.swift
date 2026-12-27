import Foundation

/// Read-only audit comparing `realmlist.wtf` and `WTF/Config.wtf` (TS-10).
///
/// Adapted cleanly from MIT `tortoise-mac` `RealmlistManager.swift` / `ServerProfile.swift` concepts.
/// Never modifies either file and preserves user-configured `patchlist` entries.
enum RealmAuditStatus: Equatable, Sendable {
    case aligned(realm: String)
    case mismatch(realmlistValue: String, configValue: String)
    case missingRealmlist(configValue: String?)
    case missingConfigRealm(realmlistValue: String)
    case multipleRealmlists(count: Int)
}

struct RealmAuditReport: Equatable, Sendable {
    let status: RealmAuditStatus
    let realmlistValue: String?
    let configRealmList: String?
    let configPatchlist: String?

    var hasConflict: Bool {
        if case .mismatch = status { return true }
        if case .multipleRealmlists = status { return true }
        return false
    }
}

enum RealmAuditService {
    static func audit(gameURL: URL) -> RealmAuditReport {
        let realmlistResult = RealmlistService.find(gamePath: gameURL.path)
        let configURL = gameURL
            .appendingPathComponent("WTF", isDirectory: true)
            .appendingPathComponent("Config.wtf", isDirectory: false)
            .resolvingSymlinksInPath()

        let configText = readLosslessText(at: configURL)
        let configRealm = configText.flatMap { extractConfigValue(in: $0, key: "realmList") }
        let configPatchlist = configText.flatMap { extractConfigValue(in: $0, key: "patchlist") }

        switch realmlistResult {
        case .multiple(let urls):
            return RealmAuditReport(
                status: .multipleRealmlists(count: urls.count),
                realmlistValue: nil,
                configRealmList: configRealm,
                configPatchlist: configPatchlist
            )
        case .none:
            return RealmAuditReport(
                status: .missingRealmlist(configValue: configRealm),
                realmlistValue: nil,
                configRealmList: configRealm,
                configPatchlist: configPatchlist
            )
        case .single(_, let content):
            let activeRealm = extractActiveRealmlist(in: content)
            guard let activeRealm else {
                return RealmAuditReport(
                    status: .missingRealmlist(configValue: configRealm),
                    realmlistValue: nil,
                    configRealmList: configRealm,
                    configPatchlist: configPatchlist
                )
            }
            guard let configRealm else {
                return RealmAuditReport(
                    status: .missingConfigRealm(realmlistValue: activeRealm),
                    realmlistValue: activeRealm,
                    configRealmList: nil,
                    configPatchlist: configPatchlist
                )
            }
            if activeRealm.caseInsensitiveCompare(configRealm) == .orderedSame {
                return RealmAuditReport(
                    status: .aligned(realm: activeRealm),
                    realmlistValue: activeRealm,
                    configRealmList: configRealm,
                    configPatchlist: configPatchlist
                )
            }
            return RealmAuditReport(
                status: .mismatch(realmlistValue: activeRealm, configValue: configRealm),
                realmlistValue: activeRealm,
                configRealmList: configRealm,
                configPatchlist: configPatchlist
            )
        }
    }

    private static func readLosslessText(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func extractActiveRealmlist(in content: String) -> String? {
        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.utf8.last == 0x0D ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("#") else { continue }
            guard let range = trimmed.range(of: #"^set[ \t]+realmlist[ \t]+"#, options: [.regularExpression, .caseInsensitive]) else {
                continue
            }
            let value = trimmed[range.upperBound...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func extractConfigValue(in content: String, key: String) -> String? {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let pattern = #"^[ \t]*set[ \t]+"# + escapedKey + #"[ \t]+"([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.utf8.last == 0x0D ? String(rawLine.dropLast()) : rawLine
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: nsRange),
                  match.numberOfRanges > 1,
                  let valueRange = Range(match.range(at: 1), in: line) else {
                continue
            }
            let value = String(line[valueRange]).trimmingCharacters(in: .whitespaces)
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
