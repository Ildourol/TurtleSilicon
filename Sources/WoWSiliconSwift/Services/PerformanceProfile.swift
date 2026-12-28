import Foundation

/// Named performance profiles controlling runtime defaults, optional DLL policy,
/// and experimental feature gating without ever mutating user files or preferences.
enum PerformanceProfile: String, Codable, CaseIterable, Sendable, Identifiable {
    case upstreamReference = "upstream_reference"
    case enhanced = "enhanced"
    case safeMode = "safe_mode"
    case experimental = "experimental"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .upstreamReference: return "Upstream Reference"
        case .enhanced: return "TurtleSilicon Enhanced"
        case .safeMode: return "Safe Mode"
        case .experimental: return "Experimental"
        }
    }

    var summary: String {
        switch self {
        case .upstreamReference:
            return "Matches WoWSilicon v3.2.2 (Rosetta) or Preview 3.3.0 (FEX) launch behavior. Optional third-party DLLs and experiments are temporarily excluded without modifying your files."
        case .enhanced:
            return "Default profile preserving all verified upstream optimizations plus your configured DLLs, graphics settings, and launcher improvements."
        case .safeMode:
            return "Minimal verified runtime launch. Temporarily disables optional DLLs and tweaks without deleting files or changing saved preferences."
        case .experimental:
            return "Opt-in profile for testing candidate optimizations. Never enabled by default; requires manual review and M4 benchmarking."
        }
    }

    /// Whether optional user-installed third-party DLLs may be loaded under this profile.
    var allowsOptionalUserDLLs: Bool {
        switch self {
        case .enhanced, .experimental: return true
        case .upstreamReference, .safeMode: return false
        }
    }

    /// Whether experimental features are permitted under this profile.
    var allowsExperimentalFeatures: Bool {
        self == .experimental
    }

    /// Whether Vanilla Tweaks (`WoW_tweaked.exe`) may be used for launch under this profile.
    var allowsVanillaTweaks: Bool {
        self != .safeMode
    }

    /// Effective profile-specific view of a launch configuration.
    /// Does not mutate the persisted `GameVersion`.
    struct EffectiveLaunchConfig: Equatable, Sendable {
        let profile: PerformanceProfile
        let engine: StandardRuntime.RuntimeEngine
        let effectiveX87: X87Backend
        let effectiveVulkanDriver: VulkanDriver
        let allowsVanillaTweaks: Bool
        let allowsOptionalUserDLLs: Bool
        let excludesOptionalDLLsForSession: Bool
        let providerEnvironment: [String: String]
        let forbiddenEnvironmentKeys: Set<String>
    }

    static func resolve(
        for version: GameVersion,
        engine: StandardRuntime.RuntimeEngine
    ) -> EffectiveLaunchConfig {
        let profile = version.performanceProfile ?? .enhanced
        let provider = RuntimeProviders.provider(for: engine)
        let effectiveX87: X87Backend = {
            if engine == .fex { return .disabled }
            // Safe Mode falls back to stock Rosetta (no x87 helper).
            if profile == .safeMode { return .disabled }
            return provider.effectiveX87Backend(saved: version.settings.x87Backend)
        }()
        let effectiveDriver = provider.effectiveVulkanDriver(saved: version.settings.graphicsSettings.vulkanDriver)
        let excludesOptional = !profile.allowsOptionalUserDLLs
        return EffectiveLaunchConfig(
            profile: profile,
            engine: engine,
            effectiveX87: effectiveX87,
            effectiveVulkanDriver: effectiveDriver,
            allowsVanillaTweaks: profile.allowsVanillaTweaks && version.settings.enableVanillaTweaks,
            allowsOptionalUserDLLs: profile.allowsOptionalUserDLLs,
            excludesOptionalDLLsForSession: excludesOptional,
            providerEnvironment: provider.extraLaunchEnvironment(),
            forbiddenEnvironmentKeys: crossRuntimeForbiddenEnvKeys(for: engine)
        )
    }

    /// Environment variable keys that must never leak from the opposite runtime or host environment.
    static func crossRuntimeForbiddenEnvKeys(for engine: StandardRuntime.RuntimeEngine) -> Set<String> {
        switch engine {
        case .fex:
            return [
                "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS",
                "DXVK_ASYNC",
                "ROSETTA_X87_PATH",
                "X87_SIDECAR_PATH",
                "X87_SIDECAR_BOOTSTRAP",
            ]
        case .rosetta:
            return [
                "FEX_HOSTFEATURES",
                "FEX_STRICTINPROCESSSPLITLOCKS",
                "FEX_SILENTLOG",
                "FEX_DISKCACHE",
                "FEX_DISKCACHEPATH",
                "FEX_TSOENABLED",
                "FEX_VECTORTSOENABLED",
                "FEX_MEMCPYSETTSOENABLED",
                "FEX_HALFBARRIERTSOENABLED",
                "FEX_X87REDUCEDPRECISION",
                "FEX_MULTIBLOCK",
                "FEX_MAXINST",
            ]
        }
    }

    /// Removes keys belonging to the opposite runtime (and any `FEX_*` prefix on Rosetta).
    static func stripCrossRuntimeEnvironment(
        _ environment: [String: String],
        for engine: StandardRuntime.RuntimeEngine
    ) -> [String: String] {
        let forbidden = crossRuntimeForbiddenEnvKeys(for: engine)
        var cleaned = environment
        for key in Array(cleaned.keys) {
            if forbidden.contains(key) {
                cleaned.removeValue(forKey: key)
            } else if engine == .rosetta && key.hasPrefix("FEX_") {
                cleaned.removeValue(forKey: key)
            }
        }
        return cleaned
    }
}

/// Errors thrown when temporary optional-DLL exclusion refuses to mutate a client folder.
enum TemporaryOptionalDLLExclusionError: LocalizedError, Equatable {
    case nonIsolatedClientRefused(String)
    case symlinkRefused(String)
    case backupVerificationFailed(String)

    var errorDescription: String? {
        switch self {
        case .nonIsolatedClientRefused(let profileName):
            return "\(profileName) temporarily excludes optional DLLs only on isolated client copies under \(AppIdentity.supportDirectoryName)/. Switch to TurtleSilicon Enhanced or use an isolated client copy so your original game folder is never modified."
        case .symlinkRefused(let name):
            return "Refusing to modify linked \(name) for temporary optional DLL exclusion."
        case .backupVerificationFailed(let reason):
            return "Temporary optional DLL backup verification failed: \(reason)"
        }
    }
}

/// Safely and reversibly comments out optional third-party entries in `dlls.txt`
/// ONLY inside isolated managed client copies, restoring exact original bytes on exit.
/// Never deletes DLL files and never touches original user client folders.
enum TemporaryOptionalDLLExclusion {
    static let backupFilename = "dlls.txt.tortoise-profile-backup"
    static let exclusionPrefix = "# [profile-excluded] "

    /// True only when `gameURL` is strictly contained within `managedHome` without symlink escape.
    static func isIsolatedManagedClient(
        _ gameURL: URL,
        managedHome: URL = RuntimeSession.home
    ) -> Bool {
        let base = managedHome.resolvingSymlinksInPath().standardizedFileURL.path
        let candidate = gameURL.resolvingSymlinksInPath().standardizedFileURL.path
        guard candidate != base, candidate.hasPrefix(base + "/") else {
            return false
        }
        return gameURL.standardizedFileURL.path == candidate
    }

    /// Temporarily excludes optional entries in `dlls.txt` on an isolated client copy.
    /// Returns `true` if a backup was written and restoration is required on exit.
    @discardableResult
    static func apply(
        in gameURL: URL,
        profile: PerformanceProfile,
        engine: StandardRuntime.RuntimeEngine,
        keepLibSiliconPatch: Bool,
        managedHome: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws -> Bool {
        guard !profile.allowsOptionalUserDLLs else { return false }
        guard isIsolatedManagedClient(gameURL, managedHome: managedHome) else {
            throw TemporaryOptionalDLLExclusionError.nonIsolatedClientRefused(profile.displayName)
        }

        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        let backupURL = gameURL.appendingPathComponent(backupFilename, isDirectory: false)

        try rejectSymlink(at: dllsURL, name: "dlls.txt", fileManager: fileManager)
        try rejectSymlink(at: backupURL, name: backupFilename, fileManager: fileManager)

        guard fileManager.fileExists(atPath: dllsURL.path) else {
            return false
        }

        // Recover any prior interrupted session before taking a fresh backup.
        if fileManager.fileExists(atPath: backupURL.path) {
            try restore(in: gameURL, managedHome: managedHome, fileManager: fileManager)
        }

        let original = try Data(contentsOf: dllsURL)
        let filtered = filterDllsBytes(
            original,
            engine: engine,
            keepLibSiliconPatch: keepLibSiliconPatch
        )
        guard filtered != original else {
            return false
        }

        try original.write(to: backupURL, options: .withoutOverwriting)
        let verifyBackup = try Data(contentsOf: backupURL)
        guard verifyBackup == original else {
            try? fileManager.removeItem(at: backupURL)
            throw TemporaryOptionalDLLExclusionError.backupVerificationFailed("Backup bytes did not match original dlls.txt.")
        }

        do {
            try filtered.write(to: dllsURL, options: .atomic)
        } catch {
            try? fileManager.removeItem(at: backupURL)
            throw error
        }
        return true
    }

    /// Restores `dlls.txt` byte-for-byte from backup when present (safe on isolated clients only).
    @discardableResult
    static func restoreIfNeeded(
        in gameURL: URL,
        managedHome: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws -> Bool {
        let backupURL = gameURL.appendingPathComponent(backupFilename, isDirectory: false)
        guard fileManager.fileExists(atPath: backupURL.path) else {
            return false
        }
        return try restore(in: gameURL, managedHome: managedHome, fileManager: fileManager)
    }

    @discardableResult
    static func restore(
        in gameURL: URL,
        managedHome: URL = RuntimeSession.home,
        fileManager: FileManager = .default
    ) throws -> Bool {
        guard isIsolatedManagedClient(gameURL, managedHome: managedHome) else {
            throw TemporaryOptionalDLLExclusionError.nonIsolatedClientRefused("Restore")
        }
        let dllsURL = gameURL.appendingPathComponent("dlls.txt", isDirectory: false)
        let backupURL = gameURL.appendingPathComponent(backupFilename, isDirectory: false)
        try rejectSymlink(at: dllsURL, name: "dlls.txt", fileManager: fileManager)
        try rejectSymlink(at: backupURL, name: backupFilename, fileManager: fileManager)

        guard fileManager.fileExists(atPath: backupURL.path) else {
            return false
        }
        let original = try Data(contentsOf: backupURL)
        try original.write(to: dllsURL, options: .atomic)
        let check = try Data(contentsOf: dllsURL)
        guard check == original else {
            throw TemporaryOptionalDLLExclusionError.backupVerificationFailed("Restored dlls.txt did not match saved backup.")
        }
        try fileManager.removeItem(at: backupURL)
        return true
    }

    /// Filters active optional DLL lines by prefixing `# [profile-excluded] `, preserving
    /// BOM, CRLF/LF, comments, inline comments, blank lines, and load order byte-for-byte.
    static func filterDllsBytes(
        _ original: Data,
        engine: StandardRuntime.RuntimeEngine,
        keepLibSiliconPatch: Bool
    ) -> Data {
        let bom = Data([0xef, 0xbb, 0xbf])
        let prefix = original.starts(with: bom) ? bom : Data()
        let body = original.dropFirst(prefix.count)
        var allowed: Set<String> = []
        if engine == .rosetta {
            allowed.insert("mods/winerosetta.dll")
            allowed.insert("winerosetta.dll")
        }
        if keepLibSiliconPatch {
            allowed.insert("mods/libsiliconpatch.dll")
            allowed.insert("libsiliconpatch.dll")
        }

        var output = prefix
        var start = body.startIndex
        while start < body.endIndex {
            let end = body[start...].firstIndex(of: 10).map { $0 + 1 } ?? body.endIndex
            let line = body[start..<end]
            let decoded = String(decoding: line, as: UTF8.self)
            let stripped = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if stripped.isEmpty || stripped.hasPrefix("#") {
                output.append(contentsOf: line)
            } else {
                let entry = String(decoding: line.prefix { $0 != 35 }, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .replacingOccurrences(of: "\\", with: "/")
                if allowed.contains(entry) {
                    output.append(contentsOf: line)
                } else {
                    output.append(contentsOf: exclusionPrefix.utf8)
                    output.append(contentsOf: line)
                }
            }
            start = end
        }
        return output
    }

    private static func rejectSymlink(at url: URL, name: String, fileManager: FileManager) throws {
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw TemporaryOptionalDLLExclusionError.symlinkRefused(name)
        }
    }
}
