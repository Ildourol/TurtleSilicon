import CryptoKit
import Foundation

/// Read-only client build identification for Turtle WoW 1.18.1 (1.12.1-based) clients.
///
/// Both verified builds share the exact same `WoW.exe` byte size (4,907,008 bytes) and PE
/// FileVersion (`1, 12, 1, 5875`), so size AND SHA-256 must both match.
enum TurtleClientBuild: Equatable, Sendable {
    case turtleWoW1181Build7272
    case turtleWoW1181Build7979
    case unknown

    var displayName: String {
        switch self {
        case .turtleWoW1181Build7272:
            return "Turtle WoW 1.18.1 (build 7272)"
        case .turtleWoW1181Build7979:
            return "Turtle WoW 1.18.1 (build 7979)"
        case .unknown:
            return "Unknown client build"
        }
    }
}

enum TurtleClientFingerprint {
    struct Signature: Equatable, Sendable {
        let build: TurtleClientBuild
        let byteSize: UInt64
        let sha256: String
    }

    static let knownSignatures: [Signature] = [
        Signature(
            build: .turtleWoW1181Build7272,
            byteSize: 4_907_008,
            sha256: "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577"
        ),
        Signature(
            build: .turtleWoW1181Build7979,
            byteSize: 4_907_008,
            sha256: "4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1"
        )
    ]

    /// Classifies a `(byteSize, sha256)` pair without touching the filesystem.
    static func match(byteSize: UInt64, sha256: String) -> TurtleClientBuild {
        let normalizedHash = sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for signature in knownSignatures where signature.byteSize == byteSize && signature.sha256 == normalizedHash {
            return signature.build
        }
        return .unknown
    }

    /// Reads and hashes `executableURL` strictly read-only. Never modifies the file.
    static func identify(executableURL: URL) -> TurtleClientBuild {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: executableURL.path),
              let fileSize = (attributes[.size] as? NSNumber)?.uint64Value else {
            return .unknown
        }

        // Fast fail when size matches no known signature so we don't hash arbitrary binaries.
        guard knownSignatures.contains(where: { $0.byteSize == fileSize }) else {
            return .unknown
        }

        guard let digest = sha256Hex(of: executableURL) else {
            return .unknown
        }

        return match(byteSize: fileSize, sha256: digest)
    }

    private static func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }

        var hasher = SHA256()
        do {
            while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
