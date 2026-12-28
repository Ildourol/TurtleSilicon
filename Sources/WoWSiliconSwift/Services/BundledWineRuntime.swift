import Foundation

enum BundledWineRuntime {
    static let environmentOverride = "WOWSILICON_WINE_RUNTIME"

    static func rootURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        if RuntimeSession.universal, resourceURL == Bundle.main.resourceURL {
            guard RuntimeSession.isActiveRuntimeInstalled() else { return nil }
            return RuntimeSession.activeInstalledWine
        }
        if RuntimeSession.legacyStandard, resourceURL == Bundle.main.resourceURL {
            if RuntimeSession.downloaded {
                guard StandardRuntime.installed else { return nil }
                return RuntimeSession.installedWine
            }
            return resourceURL?.appendingPathComponent("Wine", isDirectory: true)
        }
        if let override = environment[environmentOverride]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return resourceURL?.appendingPathComponent("Wine", isDirectory: true)
    }

    static func wineExecutableURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let rootURL = rootURL(resourceURL: resourceURL, environment: environment) else {
            return nil
        }
        guard resourceURL != Bundle.main.resourceURL || RuntimeSession.allowExecutable() else { return nil }
        let executableURL = rootURL
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("wine", isDirectory: false)
        return fileManager.isExecutableFile(atPath: executableURL.path) ? executableURL : nil
    }

    static func wineserverExecutableURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let rootURL = rootURL(resourceURL: resourceURL, environment: environment) else {
            return nil
        }
        guard resourceURL != Bundle.main.resourceURL || RuntimeSession.allowExecutable() else { return nil }
        let executableURL = rootURL
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("wineserver", isDirectory: false)
        return fileManager.isExecutableFile(atPath: executableURL.path) ? executableURL : nil
    }

    static func externalLibraryDirectoryURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        rootURL(resourceURL: resourceURL, environment: environment)?
            .appendingPathComponent("lib", isDirectory: true)
            .appendingPathComponent("external", isDirectory: true)
    }

    static func vulkanDriverManifestURL(
        for driver: VulkanDriver,
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let rootURL = rootURL(resourceURL: resourceURL, environment: environment) else {
            return nil
        }
        let manifestURL = rootURL
            .appendingPathComponent("lib/vulkan/icd.d", isDirectory: true)
            .appendingPathComponent(driver.manifestFileName, isDirectory: false)
        return fileManager.fileExists(atPath: manifestURL.path) ? manifestURL : nil
    }

    static func vulkanDriverShellAssignment(for driver: VulkanDriver) -> String? {
        guard let manifestURL = vulkanDriverManifestURL(for: driver) else { return nil }
        return driverAssignments(manifestURL, fex: usesFEX())
    }

    static func driverAssignments(_ manifest: URL, fex: Bool) -> String {
        let keys = fex ? ["VK_ICD_FILENAMES", "VK_DRIVER_FILES"] : ["VK_DRIVER_FILES"]
        return keys.map { shellEnvironmentAssignment(key: $0, value: manifest.path) }.joined(separator: " ")
    }

    static func makeEnvironment(
        customVariables: String = "",
        winePrefixURL: URL = WineBottleService.currentBottleURL(),
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var result = environment
        result.merge(parseEnvironmentVariables(customVariables)) { _, custom in custom }
        result = BundledX87Runtime.removingWineEnvironmentKeys(from: result)
        for key in graphicsEnvironmentKeys { result.removeValue(forKey: key) }
        result["WINEPREFIX"] = winePrefixURL.path
        if RuntimeSession.standard {
            let cache = winePrefixURL.appendingPathComponent("graphics-cache")
            result["DXVK_STATE_CACHE_PATH"] = cache.path
            result["MESA_SHADER_CACHE_DIR"] = cache.path
        }
        guard let rootURL = rootURL(
            resourceURL: resourceURL,
            environment: environment
        ) else {
            return result
        }

        let activeEngine: StandardRuntime.RuntimeEngine = usesFEX(root: rootURL) ? .fex : .rosetta
        result = PerformanceProfile.stripCrossRuntimeEnvironment(result, for: activeEngine)
        for (key, value) in RuntimeProviders.provider(for: activeEngine).extraLaunchEnvironment() where result[key] == nil {
            result[key] = value
        }

        var searchPaths: [String] = []
        // Preview 3.3.0 ARM64/FEX runtimes place host arm64 dylibs in lib/aarch64.
        let arm64LibURL = rootURL.appendingPathComponent("lib/aarch64", isDirectory: true)
        if FileManager.default.fileExists(atPath: arm64LibURL.path) {
            searchPaths.append(arm64LibURL.path)
        }
        let externalURL = rootURL.appendingPathComponent("lib/external", isDirectory: true)
        searchPaths.append(externalURL.path)

        let existing = environment["DYLD_LIBRARY_PATH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing, !existing.isEmpty {
            for component in existing.split(separator: ":").map(String.init) where !component.isEmpty && !searchPaths.contains(component) {
                searchPaths.append(component)
            }
        }
        result["DYLD_LIBRARY_PATH"] = searchPaths.joined(separator: ":")
        return result
    }

    static func parseEnvironmentVariables(_ rawValue: String) -> [String: String] {
        let normalized = rawValue.replacingOccurrences(of: ";", with: "\n")
        var result: [String: String] = [:]

        for rawLine in normalized.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"),
                  let separator = line.firstIndex(of: "=") else {
                continue
            }

            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            guard isValidEnvironmentKey(key) else { continue }
            result[key] = value
        }

        return result
    }

    /// Environment keys managed exclusively by the launcher so user overrides cannot redirect
    /// bottle isolation, audio control files, or dynamic library loading.
    static let graphicsEnvironmentKeys: Set<String> = [
        "VK_ICD_FILENAMES", "VK_DRIVER_FILES", "VK_ADD_DRIVER_FILES",
        "VK_LOADER_DRIVERS_SELECT", "VK_LOADER_DRIVERS_DISABLE"
    ]

    static let protectedEnvironmentKeys: Set<String> = [
        "WINEPREFIX", "DXVK_STATE_CACHE_PATH", "MESA_SHADER_CACHE_DIR", "WINEDLLOVERRIDES",
        "DYLD_LIBRARY_PATH",
        "WOWSILICON_SPATIAL_AUDIO_CONTROL",
        "WOWSILICON_NORMALIZE_AUDIO_CONTROL"
    ]

    static func shellEnvironmentAssignments(_ rawValue: String) -> String {
        let activeEngine: StandardRuntime.RuntimeEngine = usesFEX() ? .fex : .rosetta
        var variables = BundledX87Runtime.removingWineEnvironmentKeys(
            from: parseEnvironmentVariables(rawValue)
        )
        variables = PerformanceProfile.stripCrossRuntimeEnvironment(variables, for: activeEngine)
        for key in protectedEnvironmentKeys.union(graphicsEnvironmentKeys) {
            variables.removeValue(forKey: key)
        }
        return variables.sorted { $0.key < $1.key }
            .map { "\($0.key)=\(shellQuote($0.value))" }
            .joined(separator: " ")
    }

    static func shellEnvironmentAssignment(key: String, value: String) -> String {
        "\(key)=\(shellQuote(value))"
    }

    private static func isValidEnvironmentKey(_ key: String) -> Bool {
        guard let first = key.utf8.first,
              first == 95 || (65...90).contains(first) || (97...122).contains(first) else {
            return false
        }
        return key.utf8.dropFirst().allSatisfy {
            $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func mtld3dConfigurationURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let rootURL = rootURL(resourceURL: resourceURL, environment: environment) else {
            return nil
        }
        let configurationURL = rootURL
            .appendingPathComponent("lib", isDirectory: true)
            .appendingPathComponent("mtld3d.conf", isDirectory: false)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: configurationURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }
        return configurationURL
    }

    static func usesFEX(root: URL? = BundledWineRuntime.rootURL()) -> Bool {
        guard let root else { return false }
        return FileManager.default.fileExists(atPath: root.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json").path)
    }

    static func effectiveX87(_ saved: X87Backend, root: URL? = BundledWineRuntime.rootURL()) -> X87Backend {
        usesFEX(root: root) ? .disabled : saved
    }

    struct RuntimeProvenanceReport: Equatable, Sendable {
        let runtimeRevision: String?
        let wineVersion: String?
        let mtld3dVersion: String?
        let isARM64FEX: Bool
        let minimumMacOSVersion: String?
        let fexCommit: String?
        let issues: [String]

        var isValid: Bool { issues.isEmpty }
    }

    /// Read-only, fail-closed integrity check for a bundled Wine runtime directory (TS-04).
    /// Supports both x86_64 Rosetta (`r17`) and ARM64 FEX (`r18` / Preview 3.3.0) layouts
    /// without executing binaries or modifying the runtime.
    static func validateProvenance(
        rootURL: URL,
        fileManager: FileManager = .default
    ) -> RuntimeProvenanceReport {
        var issues: [String] = []
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: rootURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return RuntimeProvenanceReport(
                runtimeRevision: nil,
                wineVersion: nil,
                mtld3dVersion: nil,
                isARM64FEX: false,
                minimumMacOSVersion: nil,
                fexCommit: nil,
                issues: ["Runtime directory missing at \(rootURL.path)."]
            )
        }

        let wineURL = rootURL.appendingPathComponent("bin/wine", isDirectory: false)
        if !fileManager.isExecutableFile(atPath: wineURL.path) {
            issues.append("Missing or non-executable bin/wine.")
        }

        let wineserverURL = rootURL.appendingPathComponent("bin/wineserver", isDirectory: false)
        if !fileManager.isExecutableFile(atPath: wineserverURL.path) {
            issues.append("Missing or non-executable bin/wineserver.")
        }

        let mtld3dConfigURL = rootURL.appendingPathComponent("lib/mtld3d.conf", isDirectory: false)
        var isConfigDir: ObjCBool = false
        if !fileManager.fileExists(atPath: mtld3dConfigURL.path, isDirectory: &isConfigDir) || isConfigDir.boolValue {
            issues.append("Missing lib/mtld3d.conf.")
        }

        let arm64LockURL = rootURL.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json", isDirectory: false)
        var isARM64FEX = false
        var minMacOS: String?
        var fexCommit: String?
        if let arm64Data = try? Data(contentsOf: arm64LockURL),
           let arm64Lock = try? JSONSerialization.jsonObject(with: arm64Data) as? [String: Any] {
            isARM64FEX = true
            minMacOS = (arm64Lock["macOSMinimumVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            fexCommit = ((arm64Lock["fex"] as? [String: Any])?["sourceCommit"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lockURL = rootURL.appendingPathComponent("share/wowsilicon/runtime-lock.json", isDirectory: false)
        guard let lockData = try? Data(contentsOf: lockURL),
              let lock = try? JSONSerialization.jsonObject(with: lockData) as? [String: Any] else {
            issues.append("Missing or unreadable share/wowsilicon/runtime-lock.json.")
            return RuntimeProvenanceReport(
                runtimeRevision: nil,
                wineVersion: nil,
                mtld3dVersion: nil,
                isARM64FEX: isARM64FEX,
                minimumMacOSVersion: minMacOS,
                fexCommit: fexCommit,
                issues: issues
            )
        }

        let revision: String?
        if let str = lock["runtimeRevision"] as? String {
            revision = str.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let num = lock["runtimeRevision"] as? Int {
            revision = "r\(num)"
        } else {
            revision = nil
        }
        let wineVersion = ((lock["wine"] as? [String: Any])?["version"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let mtld3dVersion = ((lock["mtld3d"] as? [String: Any])?["version"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if revision?.isEmpty != false {
            issues.append("runtime-lock.json missing runtimeRevision.")
        }
        if wineVersion?.isEmpty != false {
            issues.append("runtime-lock.json missing wine.version.")
        }
        if mtld3dVersion?.isEmpty != false {
            issues.append("runtime-lock.json missing mtld3d.version.")
        }

        return RuntimeProvenanceReport(
            runtimeRevision: revision,
            wineVersion: wineVersion,
            mtld3dVersion: mtld3dVersion,
            isARM64FEX: isARM64FEX,
            minimumMacOSVersion: minMacOS,
            fexCommit: fexCommit,
            issues: issues
        )
    }
}
