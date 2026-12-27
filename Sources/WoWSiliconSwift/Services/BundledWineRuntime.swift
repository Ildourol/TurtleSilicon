import Foundation

enum BundledWineRuntime {
    static let environmentOverride = "WOWSILICON_WINE_RUNTIME"

    static func rootURL(
        resourceURL: URL? = Bundle.main.resourceURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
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
        return shellEnvironmentAssignment(key: "VK_DRIVER_FILES", value: manifestURL.path)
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
        result["WINEPREFIX"] = winePrefixURL.path
        guard let externalURL = externalLibraryDirectoryURL(
            resourceURL: resourceURL,
            environment: environment
        ) else {
            return result
        }

        let existing = environment["DYLD_LIBRARY_PATH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing, !existing.isEmpty {
            result["DYLD_LIBRARY_PATH"] = "\(externalURL.path):\(existing)"
        } else {
            result["DYLD_LIBRARY_PATH"] = externalURL.path
        }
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
    static let protectedEnvironmentKeys: Set<String> = [
        "WINEPREFIX",
        "DYLD_LIBRARY_PATH",
        "WOWSILICON_SPATIAL_AUDIO_CONTROL",
        "WOWSILICON_NORMALIZE_AUDIO_CONTROL"
    ]

    static func shellEnvironmentAssignments(_ rawValue: String) -> String {
        var variables = BundledX87Runtime.removingWineEnvironmentKeys(
            from: parseEnvironmentVariables(rawValue)
        )
        for key in protectedEnvironmentKeys {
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

    struct RuntimeProvenanceReport: Equatable, Sendable {
        let runtimeRevision: String?
        let wineVersion: String?
        let mtld3dVersion: String?
        let issues: [String]

        var isValid: Bool { issues.isEmpty }
    }

    /// Read-only, fail-closed integrity check for a bundled Wine runtime directory (TS-04).
    /// Verifies executable entry points, `mtld3d.conf`, and `runtime-lock.json` metadata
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

        let lockURL = rootURL.appendingPathComponent("share/wowsilicon/runtime-lock.json", isDirectory: false)
        guard let lockData = try? Data(contentsOf: lockURL),
              let lock = try? JSONSerialization.jsonObject(with: lockData) as? [String: Any] else {
            issues.append("Missing or unreadable share/wowsilicon/runtime-lock.json.")
            return RuntimeProvenanceReport(
                runtimeRevision: nil,
                wineVersion: nil,
                mtld3dVersion: nil,
                issues: issues
            )
        }

        let revision = (lock["runtimeRevision"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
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
            issues: issues
        )
    }
}
