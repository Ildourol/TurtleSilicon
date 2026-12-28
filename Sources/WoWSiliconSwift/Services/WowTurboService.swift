import Foundation
import CryptoKit

/// Pinned provenance and compatibility policy for optional `wow_turbo.dll` integration
/// (`athei/wow-mods`, MIT License). Never integrates `wow_translate`, never modifies
/// runtime/Wine/graphics settings, never disables `VanillaHelpers.dll`, and always
/// fails closed on unverified clients or builds.
enum WowTurboService {
    static let moduleFilename = "wow_turbo.dll"
    static let relativeEntry = "mods/wow_turbo.dll"
    static let upstreamRepository = "https://github.com/athei/wow-mods"
    static let upstreamTag = "v1.13.3"
    static let upstreamCommitSHA = "fa1274f23f2033d5f83f9ccbc790bd6d533b2043"
    static let upstreamLicense = "MIT"
    static let officialSSEArchiveName = "wow_turbo-v1.13.3-sse.zip"
    static let officialSSEArchiveBytes: Int64 = 852_025
    static let officialSSEArchiveSHA256 = "1410c36439c82caf4b7fcb8549092d618f98c6f81258376b084fb904a1858afb"
    static let officialSSEDLLBytes: Int64 = 2_304_512
    static let officialSSEDLLSHA256 = "1a3ca6006f65ec59680825776dedda448cc5f6e4fcb4903fca770bb5f805645a"
    static let upstreamDefaultHookCount = 383 // 378 manifest + 5 FMOD detours
    static let upstreamPerfHookCount = 389    // +6 armed_only PERF entries
    static let upstreamBytePatchCount = 2     // transmog.rs 0x254b5c & 0x254b6a
    static let backupSubdirectory = "Backups/WowTurbo"
    static let maxReportLines = 64

    /// Explicit compatibility state for a target client executable.
    enum ClientCompatibilityStatus: String, Codable, Equatable, Sendable {
        case runtimeVerified = "runtime_verified"
        case signatureMatchedPendingRuntime = "signature_matched_pending_runtime"
        case unverified = "unverified"
        case unsupported = "unsupported"

        var allowsAutoEnable: Bool { false }
        var allowsManualEnable: Bool { self == .runtimeVerified }
    }

    /// Profile binding an exact client executable SHA-256 and size to its verification state.
    struct ClientProfile: Equatable, Sendable {
        let id: String
        let executableBytes: Int64
        let sha256: String
        let status: ClientCompatibilityStatus
        let matchedSignatures: Int
        let totalSignatures: Int
        let note: String
    }

    /// Static client profile catalog.
    /// No profile is `.runtimeVerified` until tested on macOS (Rosetta r17 and FEX r18).
    /// Build `4cbd65eb...` matched 444/444 static signatures (384 symbols.toml + 60 auxiliary)
    /// but remains fail-closed pending FMOD unpacked verification and multi-DLL runtime tests.
    static let knownClientProfiles: [ClientProfile] = [
        ClientProfile(
            id: "turtle-1.18.1-7979-4cbd65eb",
            executableBytes: 4_907_008,
            sha256: "4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1",
            status: .signatureMatchedPendingRuntime,
            matchedSignatures: 444,
            totalSignatures: 444,
            note: "PE version resource reports 1.12.1.5875; embedded strings report 1.18.1 / 7272 (Mar 20 2026). Static signature gate passed 444/444; fmod.dll unpacked RVAs and multi-DLL runtime compatibility remain unverified."
        ),
        ClientProfile(
            id: "turtle-1.18.1-7272-23c3aa49",
            executableBytes: 4_907_008,
            sha256: "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577",
            status: .unverified,
            matchedSignatures: 0,
            totalSignatures: 444,
            note: "Not yet signature-audited against wow_turbo v1.13.3 symbols.toml."
        )
    ]

    /// Known DLL conflict/coexistence policy entry.
    struct ConflictFinding: Equatable, Sendable {
        enum Severity: String, Equatable, Sendable {
            case blocking
            case warning
            case loadOrder
            case informational
        }

        let dllName: String
        let severity: Severity
        let message: String
    }

    /// Read-only inspection snapshot (never creates `mods/` or writes to client directory).
    struct InspectionReport: Equatable, Sendable {
        let clientProfileID: String?
        let clientSHA256: String?
        let compatibility: ClientCompatibilityStatus
        let installed: Bool
        let installedPath: String?
        let installedSHA256: String?
        let enabledInDllsTxt: Bool
        let isLoadedLast: Bool
        let duplicateCount: Int
        let peArchitectureValid: Bool?
        let conflicts: [ConflictFinding]
        let hasPendingBackup: Bool
        let notes: [String]

        var canEnableSafely: Bool {
            let expectedPath = (installedPath as NSString?)?.lastPathComponent == moduleFilename
                && (installedPath?.replacingOccurrences(of: "\\", with: "/").hasSuffix("/mods/\(moduleFilename)") == true)
            return compatibility.allowsManualEnable
                && installed
                && expectedPath
                && peArchitectureValid == true
                && installedSHA256 != nil
                && duplicateCount <= 1
                && isLoadedLast
                && !conflicts.contains(where: { $0.severity == .blocking })
        }

        func formattedSummary() -> String {
            var lines: [String] = []
            lines.append("wow_turbo: \(upstreamTag) (\(upstreamCommitSHA.prefix(8)), \(upstreamLicense), SSE i386)")
            lines.append("Client compatibility: \(compatibility.rawValue) (\(clientProfileID ?? "unknown"))")
            lines.append("Installed: \(installed ? "yes" : "no") | Enabled: \(enabledInDllsTxt ? "yes" : "no") | Loaded last: \(isLoadedLast ? "yes" : "no")")
            if let installedSHA256 {
                lines.append("Installed SHA-256: \(installedSHA256)")
            }
            for conflict in conflicts.prefix(16) {
                lines.append("[\(conflict.severity.rawValue)] \(conflict.dllName): \(conflict.message)")
            }
            for note in notes.prefix(8) {
                lines.append("note: \(note)")
            }
            return lines.prefix(maxReportLines).joined(separator: "\n")
        }
    }

    /// Persisted backup record stored strictly outside the game executable.
    struct BackupRecord: Codable, Equatable, Sendable {
        let version: Int
        let clientPath: String
        let clientSHA256: String
        let originalDllsTxtBase64: String?
        let installedDLLOwnedByUs: Bool
        let previousDLLBase64: String?
        let expectedInstalledDLLSHA256: String
        let createdAt: Date
    }

    enum WowTurboError: LocalizedError, Equatable {
        case unsupportedClient(String)
        case invalidArtifact(String)
        case symlinkRefused(String)
        case blockingConflict(String)
        case unsafeLoadOrder(String)
        case lockedByExternalState(String)
        case userOwnedBinaryPresent
        case backupError(String)
        case verificationFailed(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedClient(let reason):
                return "wow_turbo cannot be enabled on this client: \(reason)"
            case .invalidArtifact(let reason):
                return "Invalid wow_turbo.dll artifact: \(reason)"
            case .symlinkRefused(let name):
                return "Refusing to modify symlinked path: \(name)"
            case .blockingConflict(let reason):
                return "wow_turbo conflict detected: \(reason)"
            case .unsafeLoadOrder(let reason):
                return "wow_turbo load-order check failed: \(reason)"
            case .lockedByExternalState(let reason):
                return "wow_turbo operation blocked: \(reason)"
            case .userOwnedBinaryPresent:
                return "An existing unrecognized wow_turbo.dll is present. Refusing to overwrite it without explicit approval."
            case .backupError(let reason):
                return "wow_turbo backup/rollback failed: \(reason)"
            case .verificationFailed(let reason):
                return "wow_turbo verification failed: \(reason)"
            }
        }
    }

    // MARK: - PE32 i386 validation (pure read-only)

    /// Verifies that `data` is a PE32 (`0x010b`) `IMAGE_FILE_MACHINE_I386` (`0x014c`) DLL.
    static func validatePE32I386DLL(_ data: Data) -> Bool {
        // Copy to zero-based storage so Data slices index reliably.
        let bytes = data.startIndex == 0 ? data : Data(data)
        guard bytes.count >= 0x40,
              bytes[0] == 0x4D,
              bytes[1] == 0x5A else {
            return false
        }
        let peOffset = Int(readUInt32LE(bytes, at: 0x3C))
        guard peOffset >= 0x40, peOffset + 24 + 2 <= bytes.count else {
            return false
        }
        guard bytes[peOffset] == 0x50,
              bytes[peOffset + 1] == 0x45,
              bytes[peOffset + 2] == 0x00,
              bytes[peOffset + 3] == 0x00 else {
            return false
        }
        let machine = readUInt16LE(bytes, at: peOffset + 4)
        let characteristics = readUInt16LE(bytes, at: peOffset + 22)
        let optionalMagic = readUInt16LE(bytes, at: peOffset + 24)
        let isDLL = (characteristics & 0x2000) != 0
        return machine == 0x014C && optionalMagic == 0x010B && isDLL
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    // MARK: - Client profile & conflict checks (pure read-only)

    static func matchClientProfile(
        executableURL: URL?,
        profiles: [ClientProfile] = knownClientProfiles,
        fileManager: FileManager = .default
    ) -> (profile: ClientProfile?, sha256: String?) {
        guard let executableURL,
              fileManager.fileExists(atPath: executableURL.path),
              let attrs = try? fileManager.attributesOfItem(atPath: executableURL.path),
              let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
              let sha = TurtleClientFingerprint.sha256Hex(of: executableURL) else {
            return (nil, nil)
        }
        let match = profiles.first {
            $0.executableBytes == fileSize && $0.sha256.caseInsensitiveCompare(sha) == .orderedSame
        }
        return (match, sha)
    }

    /// Evaluates active `dlls.txt` entries for known overlaps and load-order rules.
    /// Never disables or alters `VanillaHelpers.dll` or any other third-party DLL.
    static func evaluateConflicts(
        activeEntries: [String],
        vanillaHelpersPresent: Bool = false
    ) -> (findings: [ConflictFinding], isLoadedLast: Bool, duplicateCount: Int) {
        var findings: [ConflictFinding] = []
        let normalized = activeEntries.map { normalizeEntry($0) }
        let names = normalized.map { ($0 as NSString).lastPathComponent }

        let turboIndices = names.enumerated().compactMap { $0.element == moduleFilename ? $0.offset : nil }
        let isLast = turboIndices.isEmpty || (turboIndices.count == 1 && turboIndices[0] == names.count - 1)

        if turboIndices.count > 1 {
            findings.append(ConflictFinding(
                dllName: moduleFilename,
                severity: .loadOrder,
                message: "Duplicate wow_turbo.dll entries detected in dlls.txt."
            ))
        }
        if !isLast && !turboIndices.isEmpty {
            findings.append(ConflictFinding(
                dllName: moduleFilename,
                severity: .loadOrder,
                message: "wow_turbo.dll must be listed LAST in dlls.txt so it yields on hooks owned by earlier mods."
            ))
        }

        let nameSet = Set(names)
        if nameSet.contains("unitxp_sp3.dll") {
            findings.append(ConflictFinding(
                dllName: "UnitXP_SP3.dll",
                severity: .blocking,
                message: "wow_turbo replaces Script_UnitXP natively; simultaneous use with UnitXP_SP3.dll is unsupported until verified."
            ))
        }
        if nameSet.contains("libsiliconpatch.dll") {
            findings.append(ConflictFinding(
                dllName: "libSiliconPatch.dll",
                severity: .blocking,
                message: "wow_turbo overlaps libSiliconPatch.dll x87-to-SSE hooks; keep only one active after testing."
            ))
        }
        if nameSet.contains("transmogfix.dll") {
            findings.append(ConflictFinding(
                dllName: "transmogfix.dll",
                severity: .blocking,
                message: "wow_turbo duplicates transmogfix.dll / WeirdUtils coalescing and disk-lookup byte patches."
            ))
        }
        if nameSet.contains("weirdperformance.dll") {
            findings.append(ConflictFinding(
                dllName: "weirdperformance.dll",
                severity: .blocking,
                message: "Upstream advises keeping weirdperformance.dll unloaded alongside wow_turbo due to overlapping hooks."
            ))
        }
        if nameSet.contains("vanillahelpers.dll") || vanillaHelpersPresent {
            findings.append(ConflictFinding(
                dllName: "VanillaHelpers.dll",
                severity: .warning,
                message: "VanillaHelpers.dll has zero compatibility handling in wow_turbo upstream source. VanillaHelpers.dll is ALWAYS preserved and never disabled automatically."
            ))
        }
        if nameSet.contains("superwowhook.dll") {
            findings.append(ConflictFinding(
                dllName: "SuperWoWhook.dll",
                severity: .informational,
                message: "Must load BEFORE wow_turbo.dll (verified offsets 0x3da0/0x36a0 recognized for GetName delegation)."
            ))
        }
        if nameSet.contains("nampower.dll") {
            findings.append(ConflictFinding(
                dllName: "nampower.dll",
                severity: .informational,
                message: "Must load BEFORE wow_turbo.dll (verified offset 0x72990 recognized for GetName delegation)."
            ))
        }
        if nameSet.contains("comfyatmos.dll") {
            findings.append(ConflictFinding(
                dllName: "comfyatmos.dll",
                severity: .warning,
                message: "D3D9/render-prep interactions with wow_turbo are unverified on Turtle WoW 1.18.1."
            ))
        }
        if nameSet.contains("twow-voice-bridge.dll") {
            findings.append(ConflictFinding(
                dllName: "twow-voice-bridge.dll",
                severity: .warning,
                message: "Audio/FMOD/Lua coexistence with wow_turbo (including unpacked fmod.dll hooks) is unverified."
            ))
        }
        if nameSet.contains("tortoisecamera.dll") {
            findings.append(ConflictFinding(
                dllName: "TortoiseCamera.dll",
                severity: .warning,
                message: "Camera/UnitXP interaction with wow_turbo is unverified."
            ))
        }
        if nameSet.contains("classicapi.dll") || nameSet.contains("lexara.dll") || nameSet.contains("lexara112.dll") || nameSet.contains("vanillamultimonitorfix.dll") {
            findings.append(ConflictFinding(
                dllName: "companion-dlls",
                severity: .informational,
                message: "Additional companion DLLs detected; preserve existing load order and verify in isolated testing."
            ))
        }

        return (findings, isLast, turboIndices.count)
    }

    /// Strictly read-only inspection (never creates `mods/` or writes to `gameURL`).
    static func inspect(
        gameURL: URL,
        executableURL: URL? = nil,
        profiles: [ClientProfile] = knownClientProfiles,
        backupBase: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) -> InspectionReport {
        let exe = executableURL ?? gameURL.appendingPathComponent("WoW.exe")
        let (profile, clientSHA) = matchClientProfile(executableURL: exe, profiles: profiles, fileManager: fileManager)
        let compat = profile?.status ?? .unsupported

        let modURL = gameURL.appendingPathComponent("mods/\(moduleFilename)")
        let rootURL = gameURL.appendingPathComponent(moduleFilename)
        let installedURL: URL? = fileManager.fileExists(atPath: modURL.path) ? modURL : (fileManager.fileExists(atPath: rootURL.path) ? rootURL : nil)
        let installedSHA = installedURL.flatMap { TurtleClientFingerprint.sha256Hex(of: $0) }
        let peValid = installedURL.flatMap { (try? Data(contentsOf: $0)).map { validatePE32I386DLL($0) } }

        let activeEntries = readActiveDllEntries(in: gameURL, fileManager: fileManager)
        let vanillaHelpersPresent = fileManager.fileExists(atPath: gameURL.appendingPathComponent("VanillaHelpers.dll").path)
            || fileManager.fileExists(atPath: gameURL.appendingPathComponent("mods/VanillaHelpers.dll").path)
        let (conflicts, isLast, dupCount) = evaluateConflicts(activeEntries: activeEntries, vanillaHelpersPresent: vanillaHelpersPresent)
        let enabled = activeEntries.contains { (normalizeEntry($0) as NSString).lastPathComponent == moduleFilename }

        var notes: [String] = []
        if let profile {
            notes.append(profile.note)
        } else {
            notes.append("Unrecognized WoW.exe fingerprint; wow_turbo fails closed.")
        }
        notes.append("wow_turbo does not support safe in-process unloading; enable/disable takes effect on next launch.")
        notes.append("wow_translate is intentionally excluded from this integration.")

        let backupExists = fileManager.fileExists(atPath: backupRecordURL(for: gameURL, base: backupBase).path)

        return InspectionReport(
            clientProfileID: profile?.id,
            clientSHA256: clientSHA,
            compatibility: compat,
            installed: installedURL != nil,
            installedPath: installedURL?.path,
            installedSHA256: installedSHA,
            enabledInDllsTxt: enabled,
            isLoadedLast: isLast,
            duplicateCount: dupCount,
            peArchitectureValid: peValid,
            conflicts: conflicts,
            hasPendingBackup: backupExists,
            notes: notes
        )
    }

    // MARK: - Transactional install (disabled by default) / enable / disable / rollback / uninstall

    /// Installs a verified PE32 i386 `wow_turbo.dll` into `mods/wow_turbo.dll` **disabled by default**.
    /// Never modifies `dlls.txt`, never overwrites an unrecognized user-owned `wow_turbo.dll`,
    /// and never disables `VanillaHelpers.dll`.
    @discardableResult
    static func installDisabled(
        from sourceURL: URL,
        expectedSHA256: String,
        into gameURL: URL,
        executableURL: URL? = nil,
        profiles: [ClientProfile] = knownClientProfiles,
        backupBase: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws -> BackupRecord {
        try ensureUnlocked(gameURL: gameURL, fileManager: fileManager)
        try rejectSymlink(sourceURL, name: sourceURL.lastPathComponent, fileManager: fileManager)
        try rejectSymlink(gameURL.appendingPathComponent("mods"), name: "mods", fileManager: fileManager)

        let exe = executableURL ?? gameURL.appendingPathComponent("WoW.exe")
        let (_, clientSHA) = matchClientProfile(executableURL: exe, profiles: profiles, fileManager: fileManager)
        guard let clientSHA else {
            throw WowTurboError.unsupportedClient("Game executable is missing or unreadable.")
        }

        let bytes = try Data(contentsOf: sourceURL)
        guard validatePE32I386DLL(bytes) else {
            throw WowTurboError.invalidArtifact("Expected a PE32 i386 DLL (AVX/x64/ARM64/non-DLL rejected).")
        }
        let actualSHA = sha256Hex(bytes)
        guard actualSHA.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
            throw WowTurboError.invalidArtifact("SHA-256 mismatch (expected \(expectedSHA256), got \(actualSHA)).")
        }

        let modsDir = gameURL.appendingPathComponent("mods", isDirectory: true)
        let destURL = modsDir.appendingPathComponent(moduleFilename, isDirectory: false)
        try rejectSymlink(destURL, name: relativeEntry, fileManager: fileManager)

        let backupURL = backupRecordURL(for: gameURL, base: backupBase)
        var previousDLLBytes: Data?
        if fileManager.fileExists(atPath: destURL.path) {
            let existingBytes = try Data(contentsOf: destURL)
            let existingSHA = sha256Hex(existingBytes)
            // Idempotent if the exact same artifact is already installed.
            if existingSHA == actualSHA, let existingRecord = try? loadBackupRecord(at: backupURL) {
                return existingRecord
            }
            guard existingSHA == officialSSEDLLSHA256 else {
                throw WowTurboError.userOwnedBinaryPresent
            }
            previousDLLBytes = existingBytes
        }

        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        try rejectSymlink(dllsURL, name: "dlls.txt", fileManager: fileManager)
        let originalDllsData = fileManager.fileExists(atPath: dllsURL.path) ? try Data(contentsOf: dllsURL) : nil

        let existingRecordData = fileManager.fileExists(atPath: backupURL.path) ? (try? Data(contentsOf: backupURL)) : nil
        let record = BackupRecord(
            version: 1,
            clientPath: gameURL.standardizedFileURL.path,
            clientSHA256: clientSHA,
            originalDllsTxtBase64: originalDllsData?.base64EncodedString(),
            installedDLLOwnedByUs: previousDLLBytes == nil,
            previousDLLBase64: previousDLLBytes?.base64EncodedString(),
            expectedInstalledDLLSHA256: actualSHA,
            createdAt: Date()
        )

        var createdModsDir = false
        if !fileManager.fileExists(atPath: modsDir.path) {
            try fileManager.createDirectory(at: modsDir, withIntermediateDirectories: true)
            createdModsDir = true
        }
        let stageURL = modsDir.appendingPathComponent(".wow_turbo-\(UUID().uuidString).stage", isDirectory: false)
        defer { try? fileManager.removeItem(at: stageURL) }
        do {
            try bytes.write(to: stageURL, options: .withoutOverwriting)
            guard sha256Hex(try Data(contentsOf: stageURL)) == actualSHA else {
                throw WowTurboError.verificationFailed("Staged wow_turbo.dll SHA-256 verification failed.")
            }
            if fileManager.fileExists(atPath: destURL.path) {
                try fileManager.removeItem(at: destURL)
            }
            try fileManager.moveItem(at: stageURL, to: destURL)
            guard sha256Hex(try Data(contentsOf: destURL)) == actualSHA else {
                throw WowTurboError.verificationFailed("Installed wow_turbo.dll SHA-256 verification failed.")
            }
            // Write backup record atomically only after the DLL swap succeeds.
            try saveBackupRecord(record, to: backupURL, fileManager: fileManager)
        } catch {
            // Roll back DLL and prior backup record on partial failure without altering dlls.txt.
            if let prev = previousDLLBytes {
                try? prev.write(to: destURL, options: .atomic)
            } else {
                try? fileManager.removeItem(at: destURL)
            }
            if createdModsDir {
                try? fileManager.removeItem(at: modsDir)
            }
            if let prevRecord = existingRecordData {
                try? prevRecord.write(to: backupURL, options: .atomic)
            } else {
                try? fileManager.removeItem(at: backupURL)
            }
            throw error
        }
        return record
    }

    /// Enables `mods/wow_turbo.dll` as the LAST entry in `dlls.txt` ONLY when the client
    /// profile is `.runtimeVerified` and zero blocking conflicts exist.
    static func enable(
        in gameURL: URL,
        executableURL: URL? = nil,
        profiles: [ClientProfile] = knownClientProfiles,
        backupBase: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws {
        try ensureUnlocked(gameURL: gameURL, fileManager: fileManager)
        let report = inspect(gameURL: gameURL, executableURL: executableURL, profiles: profiles, backupBase: backupBase, fileManager: fileManager)
        guard report.compatibility.allowsManualEnable else {
            throw WowTurboError.unsupportedClient("Profile '\(report.clientProfileID ?? "unknown")' has status '\(report.compatibility.rawValue)' (runtime validation required before enabling).")
        }
        try rejectSymlink(gameURL.appendingPathComponent("mods"), name: "mods", fileManager: fileManager)
        let modsDestURL = gameURL.appendingPathComponent("mods/\(moduleFilename)", isDirectory: false)
        try rejectSymlink(modsDestURL, name: relativeEntry, fileManager: fileManager)
        guard fileManager.fileExists(atPath: modsDestURL.path) else {
            throw WowTurboError.invalidArtifact("Install a verified wow_turbo.dll into mods/wow_turbo.dll before enabling.")
        }
        let installedSHA = sha256Hex(try Data(contentsOf: modsDestURL))
        let backupRecord = try? loadBackupRecord(at: backupRecordURL(for: gameURL, base: backupBase))
        let shaRecognized = installedSHA.caseInsensitiveCompare(officialSSEDLLSHA256) == .orderedSame
            || backupRecord?.expectedInstalledDLLSHA256.caseInsensitiveCompare(installedSHA) == .orderedSame
        guard shaRecognized else {
            throw WowTurboError.invalidArtifact("Installed mods/wow_turbo.dll SHA-256 (\(installedSHA)) is neither the official v1.13.3 SSE pin nor recorded in Backups/WowTurbo.")
        }
        guard report.peArchitectureValid == true else {
            throw WowTurboError.invalidArtifact("Installed wow_turbo.dll is not a valid PE32 i386 DLL.")
        }
        if let blocker = report.conflicts.first(where: { $0.severity == .blocking }) {
            throw WowTurboError.blockingConflict("\(blocker.dllName): \(blocker.message)")
        }
        if report.duplicateCount > 1 {
            throw WowTurboError.unsafeLoadOrder("Multiple wow_turbo.dll entries exist in dlls.txt.")
        }

        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        try rejectSymlink(dllsURL, name: "dlls.txt", fileManager: fileManager)
        let original = fileManager.fileExists(atPath: dllsURL.path) ? try Data(contentsOf: dllsURL) : Data()
        let updated = upsertLastEntry(original, entry: relativeEntry)
        if updated != original {
            try updated.write(to: dllsURL, options: .atomic)
        }
    }

    /// Disables `wow_turbo.dll` cleanly in `dlls.txt` while preserving every comment,
    /// blank line, CRLF/LF, BOM, encoding byte, and all other DLL entries untouched.
    static func disable(
        in gameURL: URL,
        fileManager: FileManager = .default
    ) throws {
        try ensureUnlocked(gameURL: gameURL, fileManager: fileManager)
        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        try rejectSymlink(dllsURL, name: "dlls.txt", fileManager: fileManager)
        guard fileManager.fileExists(atPath: dllsURL.path) else { return }
        let original = try Data(contentsOf: dllsURL)
        let updated = removeEntryPreservingBytes(original, targetBasename: moduleFilename)
        if updated != original {
            try updated.write(to: dllsURL, options: .atomic)
        }
    }

    /// Rolls back an installation owned by `WowTurboService`, refusing if `wow_turbo.dll`
    /// was externally replaced since installation.
    static func rollback(
        in gameURL: URL,
        backupBase: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws {
        try ensureUnlocked(gameURL: gameURL, fileManager: fileManager)
        let backupURL = backupRecordURL(for: gameURL, base: backupBase)
        let record = try loadBackupRecord(at: backupURL)

        // Verify persisted client identity matches this directory and executable.
        guard record.clientPath == gameURL.standardizedFileURL.path else {
            throw WowTurboError.backupError("Backup record belongs to a different client path.")
        }
        let exeURL = gameURL.appendingPathComponent("WoW.exe")
        if let currentClientSHA = TurtleClientFingerprint.sha256Hex(of: exeURL),
           currentClientSHA.caseInsensitiveCompare(record.clientSHA256) != .orderedSame {
            throw WowTurboError.backupError("WoW.exe changed since wow_turbo backup was created; refusing automatic rollback.")
        }

        try rejectSymlink(gameURL.appendingPathComponent("mods"), name: "mods", fileManager: fileManager)
        let destURL = gameURL.appendingPathComponent("mods/\(moduleFilename)", isDirectory: false)
        try rejectSymlink(destURL, name: relativeEntry, fileManager: fileManager)
        if fileManager.fileExists(atPath: destURL.path) {
            let currentSHA = sha256Hex(try Data(contentsOf: destURL))
            guard currentSHA == record.expectedInstalledDLLSHA256 else {
                throw WowTurboError.backupError("wow_turbo.dll changed externally since install; refusing to overwrite.")
            }
        }

        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        try rejectSymlink(dllsURL, name: "dlls.txt", fileManager: fileManager)

        // Decode backup payloads strictly before mutating any file on disk.
        let previousDLLData: Data?
        if let prevB64 = record.previousDLLBase64 {
            guard let decoded = Data(base64Encoded: prevB64) else {
                throw WowTurboError.backupError("Backup previousDLLBase64 is corrupt.")
            }
            previousDLLData = decoded
        } else {
            previousDLLData = nil
        }

        let originalDllsData: Data?
        if let origB64 = record.originalDllsTxtBase64 {
            guard let decoded = Data(base64Encoded: origB64) else {
                throw WowTurboError.backupError("Backup originalDllsTxtBase64 is corrupt.")
            }
            originalDllsData = decoded
        } else {
            originalDllsData = nil
        }

        // Guard against clobbering external edits made to dlls.txt after install/enable.
        if fileManager.fileExists(atPath: dllsURL.path) {
            let currentDlls = try Data(contentsOf: dllsURL)
            let base = originalDllsData ?? Data()
            let matchesOriginal = currentDlls == base
            let matchesEnabled = currentDlls == upsertLastEntry(base, entry: relativeEntry)
            let matchesDisabled = currentDlls == removeEntryPreservingBytes(base, targetBasename: moduleFilename)
            guard matchesOriginal || matchesEnabled || matchesDisabled else {
                throw WowTurboError.backupError("dlls.txt was modified externally since wow_turbo install; refusing to overwrite user edits.")
            }
        }

        if let prevData = previousDLLData {
            try prevData.write(to: destURL, options: .atomic)
        } else if record.installedDLLOwnedByUs && fileManager.fileExists(atPath: destURL.path) {
            try fileManager.removeItem(at: destURL)
        }

        if let origData = originalDllsData {
            try origData.write(to: dllsURL, options: .atomic)
        } else if fileManager.fileExists(atPath: dllsURL.path) {
            // No dlls.txt existed before install; remove only the file created by enable.
            try fileManager.removeItem(at: dllsURL)
        }
        try fileManager.removeItem(at: backupURL)
    }

    // MARK: - Byte-preserving dlls.txt helpers

    static func upsertLastEntry(_ original: Data, entry: String) -> Data {
        // If already present as the sole active last entry, leave exact bytes untouched.
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = original.starts(with: bom) ? bom : Data()
        let body = original.dropFirst(prefix.count)
        let targetBase = (entry as NSString).lastPathComponent.lowercased()
        var activeEntries: [String] = []
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let clean = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "\\", with: "/")
            if !clean.isEmpty { activeEntries.append(clean) }
            start = end
        }
        let matchingCount = activeEntries.filter { ($0 as NSString).lastPathComponent == targetBase }.count
        if matchingCount == 1, activeEntries.last == entry.lowercased() {
            return original
        }

        let newline = body.range(of: Data([13, 10])) == nil ? "\n" : "\r\n"
        var kept = removeEntryPreservingBytes(original, targetBasename: targetBase)
        let hadTrailingNL = kept.last == 10
        if !kept.dropFirst(prefix.count).isEmpty && !hadTrailingNL {
            kept.append(contentsOf: newline.utf8)
        }
        kept.append(contentsOf: (entry + newline).utf8)
        return kept
    }

    static func removeEntryPreservingBytes(_ original: Data, targetBasename: String) -> Data {
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = original.starts(with: bom) ? bom : Data()
        let body = original.dropFirst(prefix.count)
        var output = prefix
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let entry = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "\\", with: "/")
            let base = (entry as NSString).lastPathComponent
            if entry.isEmpty || base != targetBasename.lowercased() {
                output.append(contentsOf: line)
            }
            start = end
        }
        return output
    }

    // MARK: - Private helpers

    private static func readActiveDllEntries(in gameURL: URL, fileManager: FileManager) -> [String] {
        let dllsURL = gameURL.appendingPathComponent("dlls.txt")
        guard fileManager.fileExists(atPath: dllsURL.path),
              let data = try? Data(contentsOf: dllsURL) else {
            return []
        }
        let bom = Data([0xef, 0xbb, 0xbf])
        let body = data.starts(with: bom) ? data.dropFirst(3) : data[...]
        var entries: [String] = []
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let clean = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                entries.append(clean)
            }
            start = end
        }
        return entries
    }

    private static func ensureUnlocked(gameURL: URL, fileManager: FileManager) throws {
        if try CompanionTrial.active(gameURL) {
            throw WowTurboError.lockedByExternalState("Restore the active Companion Trial first.")
        }
        let profileBackup = gameURL.appendingPathComponent(TemporaryOptionalDLLExclusion.backupFilename)
        if fileManager.fileExists(atPath: profileBackup.path) {
            throw WowTurboError.lockedByExternalState("Restore the active profile optional-DLL backup first.")
        }
    }

    private static func rejectSymlink(_ url: URL, name: String, fileManager: FileManager) throws {
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw WowTurboError.symlinkRefused(name)
        }
    }

    private static func normalizeEntry(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .lowercased()
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func backupRecordURL(for gameURL: URL, base: URL) -> URL {
        let key = sha256Hex(Data(gameURL.resolvingSymlinksInPath().standardizedFileURL.path.utf8))
        return base
            .appendingPathComponent(backupSubdirectory, isDirectory: true)
            .appendingPathComponent("\(key).json", isDirectory: false)
    }

    private static func saveBackupRecord(_ record: BackupRecord, to url: URL, fileManager: FileManager) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(record)
        try data.write(to: url, options: .atomic)
    }

    private static func loadBackupRecord(at url: URL) throws -> BackupRecord {
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(BackupRecord.self, from: data) else {
            throw WowTurboError.backupError("Missing or unreadable wow_turbo backup record.")
        }
        return record
    }
}
