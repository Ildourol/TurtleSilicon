import Foundation

/// Pinned starter Turtle WoW 1.12.1 addon catalog (metadata only; no auto-install).
///
/// Ported from MIT-licensed `tortoise-mac` `Sources/TortoiseCore/Community.swift`
/// (`Copyright (c) 2026 Project Contributors`). Exact GitHub repository URLs, revisions,
/// sizes, and SHA-256 digests are preserved for fail-closed verification when a download
/// UI is wired in Stage 3 (TS-11).
struct StarterAddonEntry: Identifiable, Equatable, Sendable {
    let name: String
    let revision: String
    let version: String
    let summary: String
    let sha256: String
    let sizeBytes: Int64

    var id: String { name }
    var repositoryURL: String { "https://github.com/shagu/\(name)" }
    var archiveURL: URL? { URL(string: "https://codeload.github.com/shagu/\(name)/zip/\(revision)") }
}

enum StarterAddonCatalog {
    static let all: [StarterAddonEntry] = [
        StarterAddonEntry(
            name: "ShaguDPS",
            revision: "79c25e60f9ab3f314d69bec3d3edcbf965b7c312",
            version: "3.0.1",
            summary: "A simple and lightweight DPS and damage meter.",
            sha256: "7edc3d52f90376c3e03ab4e064e548542759b8479ece0c04a08c251c027cbf20",
            sizeBytes: 132_108
        ),
        StarterAddonEntry(
            name: "ShaguPlates",
            revision: "9b2ebdf486864fea61a0bb8a5506cc88983ce37b",
            version: "5.4.21",
            summary: "Nameplate addon featuring castbars, class colors and much more. Type /splates to show the settings.",
            sha256: "3c073e49f5178b7b13deb217d323823da6a0a271e411d2bf6c0ab6a19ce8f202",
            sizeBytes: 2_148_015
        ),
        StarterAddonEntry(
            name: "ShaguTweaks",
            revision: "7d670218a9b1e0a6a9a9062c0f458508398f2e48",
            version: "GIT",
            summary: "A collection of tweaks and enhancements to the Default UI.",
            sha256: "867182aff015ce14de46f8152f8b4fc79e4e58bc65d0c6ac10a3559a4ee14295",
            sizeBytes: 1_512_768
        ),
        StarterAddonEntry(
            name: "pfQuest",
            revision: "104f35678ca39ab1fb78b655f815cc7016f5e0c8",
            version: "7.0.1",
            summary: "A Questhelper and Database.",
            sha256: "19b5267ad6cb529d2198d7494a9d679ecf5445eb0b5b5f9db91b7ce16ba032d7",
            sizeBytes: 26_515_998
        ),
        StarterAddonEntry(
            name: "pfUI",
            revision: "b2f6df84a93a4ce6adbe1fd8f0372454795151f1",
            version: "5.5.4",
            summary: "A complete user interface replacement.",
            sha256: "52b4d816eb0bff6ec034a7076a7838a4b86e30724250209b3c7b90e7e4fef120",
            sizeBytes: 2_189_251
        )
    ]

    /// Matches an HTTPS GitHub URL (with optional `.git` suffix or trailing slashes) against the pinned catalog.
    /// Rejects non-empty branch overrides so pinned digests cannot be bypassed.
    static func match(url: String, branch: String? = nil) -> StarterAddonEntry? {
        guard branch?.isEmpty != false else { return nil }
        var normalized = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return all.first { entry in
            let addr = entry.repositoryURL.lowercased()
            return normalized == addr || normalized == addr + ".git"
        }
    }
}
