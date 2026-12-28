import Foundation

/// Verification state for each reported optimization item.
/// Never claims an item is "Verified Active" solely because its setting is enabled.
enum DiagnosticVerificationState: String, Equatable, Sendable {
    case configured = "Configured"
    case installed = "Installed"
    case expected = "Expected"
    case verifiedActive = "Verified Active"
    case unknown = "Unknown"
    case mismatch = "Mismatch"
    case disabled = "Disabled"
}

/// Structured, zero-network snapshot of effective runtime and optimization state.
struct OptimizationReport: Equatable, Sendable {
    let profile: PerformanceProfile
    let runtimeID: String
    let runtimeEngine: String
    let runtimeVersion: String
    let cpuTranslation: String
    let graphicsBackend: String
    let vulkanDriver: String
    let expectedD3D9SHA256: String
    let installedD3D9SHA256: String?
    let d3d9Status: DiagnosticVerificationState
    let observedLogDXVKVersion: String?
    let executablePath: String?
    let executableSHA256: String?
    let clientBuildLabel: String
    let vanillaTweaksPresent: Bool
    let x87Saved: String
    let x87Effective: String
    let retinaModeEnabled: Bool
    let useGCMouseValue: String
    let configResolution: String
    let configWindowMode: String
    let configVSync: String
    let configRefreshRate: String
    let configMultisampling: String
    let cacheDirectory: String
    let effectiveEnvKeys: [String]
    let crossRuntimeLeaksDetected: [String]
    let managedDLLs: [String]
    let optionalDLLs: [String]
    let warnings: [String]

    func formattedText() -> String {
        var lines: [String] = []
        lines.append("=== Effective Optimization Diagnostics ===")
        lines.append("Performance Profile: \(profile.displayName) (\(profile.rawValue))")
        lines.append("Runtime: \(runtimeID) [\(runtimeEngine), \(runtimeVersion)]")
        lines.append("CPU Translation: \(cpuTranslation)")
        lines.append("x87 Translation: effective=\(x87Effective) (saved=\(x87Saved))")
        lines.append("Graphics Backend: \(graphicsBackend) / Vulkan Driver: \(vulkanDriver)")
        lines.append("Expected d3d9.dll SHA-256: \(expectedD3D9SHA256)")
        lines.append("Installed d3d9.dll SHA-256: \(installedD3D9SHA256 ?? "missing/unavailable") [\(d3d9Status.rawValue)]")
        lines.append("Observed DXVK Version (latest launch log): \(observedLogDXVKVersion ?? "Unknown (no DXVK banner in recent log)")")
        lines.append("Client Build: \(clientBuildLabel)")
        lines.append("Executable SHA-256: \(executableSHA256 ?? "unavailable")")
        lines.append("Executable Path: \(executablePath ?? "not set")")
        lines.append("WoW_tweaked.exe Present: \(vanillaTweaksPresent ? "Yes" : "No")")
        lines.append("Wine Registry RetinaMode: \(retinaModeEnabled ? "Y" : "N/absent")")
        lines.append("Wine Registry UseGCMouse: \(useGCMouseValue)")
        lines.append("Config.wtf Display: resolution=\(configResolution) maximize=\(configWindowMode) vsync=\(configVSync) refresh=\(configRefreshRate) msaa=\(configMultisampling)")
        lines.append("Shader Cache Directory: \(cacheDirectory)")
        lines.append("Effective Launcher Env Keys: \(effectiveEnvKeys.isEmpty ? "none" : effectiveEnvKeys.joined(separator: ", "))")
        lines.append("Cross-Runtime Env Leaks Detected: \(crossRuntimeLeaksDetected.isEmpty ? "none" : crossRuntimeLeaksDetected.joined(separator: ", "))")
        lines.append("Managed DLL Entries: \(managedDLLs.isEmpty ? "none" : managedDLLs.joined(separator: ", "))")
        lines.append("Optional DLL Entries: \(optionalDLLs.isEmpty ? "none" : optionalDLLs.joined(separator: ", "))")
        if !warnings.isEmpty {
            lines.append("Warnings:")
            for warning in warnings {
                lines.append("  - \(warning)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

enum OptimizationDiagnostics {
    private static let dxvkBannerRegex = try? NSRegularExpression(
        pattern: #"(?i)DXVK:\s*([^\r\n]+)"#
    )

    /// Parses the most recent `DXVK: <version>` banner from a Wine launch log so
    /// diagnostics distinguish the *actually loaded* DXVK build from the installed file.
    static func parseLoadedDXVKVersion(from logText: String) -> String? {
        guard let regex = dxvkBannerRegex else { return nil }
        let range = NSRange(logText.startIndex..., in: logText)
        let matches = regex.matches(in: logText, options: [], range: range)
        guard let last = matches.last,
              last.numberOfRanges > 1,
              let valueRange = Range(last.range(at: 1), in: logText) else {
            return nil
        }
        let value = String(logText[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Reads multiple keys from `[Software\\Wine\\Mac Driver]` in `user.reg` in a single pass.
    static func readMacDriverRegistryValues(named keys: Set<String>, userRegURL: URL) -> [String: String] {
        guard !keys.isEmpty,
              let content = try? String(contentsOf: userRegURL, encoding: .utf8) else {
            return [:]
        }
        let targetsByLower = Dictionary(
            keys.map { ("\"\($0)\"".lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var inSection = false
        var values: [String: String] = [:]
        for raw in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("[") {
                inSection = WineRegistrySupport.isMacDriverSection(trimmed)
                continue
            }
            guard inSection, let equalsIndex = trimmed.firstIndex(of: "=") else { continue }
            let keyToken = trimmed[..<equalsIndex].trimmingCharacters(in: .whitespaces).lowercased()
            guard let originalKey = targetsByLower[keyToken] else { continue }
            let valuePart = trimmed[trimmed.index(after: equalsIndex)...]
            values[originalKey] = String(valuePart).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return values
    }

    /// Reads a key from `[Software\\Wine\\Mac Driver]` in `user.reg` without mutating it.
    static func readMacDriverRegistryValue(named key: String, userRegURL: URL) -> String? {
        readMacDriverRegistryValues(named: [key], userRegURL: userRegURL)[key]
    }

    /// Parses `SET <key> "<value>"` entries from `WTF/Config.wtf` text without touching disk.
    static func parseConfigWTFValues(from content: String) -> [String: String] {
        var values: [String: String] = [:]
        guard let regex = try? NSRegularExpression(
            pattern: #"(?im)^[ \t]*SET[ \t]+([A-Za-z0-9_]+)[ \t]+"([^"]*)""#
        ) else {
            return [:]
        }
        let range = NSRange(content.startIndex..., in: content)
        for match in regex.matches(in: content, options: [], range: range) {
            guard match.numberOfRanges > 2,
                  let keyRange = Range(match.range(at: 1), in: content),
                  let valRange = Range(match.range(at: 2), in: content) else {
                continue
            }
            values[String(content[keyRange]).lowercased()] = String(content[valRange])
        }
        return values
    }

    /// Reads raw `SET <key> "<value>"` entries from `WTF/Config.wtf` without writing.
    static func readConfigWTFValues(gameURL: URL) -> [String: String] {
        let configURL = gameURL
            .appendingPathComponent("WTF", isDirectory: true)
            .appendingPathComponent("Config.wtf", isDirectory: false)
        guard let data = try? Data(contentsOf: configURL) else { return [:] }
        let content = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return parseConfigWTFValues(from: content)
    }

    /// Builds a complete read-only effective optimization report.
    static func buildReport(
        version: GameVersion,
        bottleURL: URL = WineRegistrySupport.winePrefixURL(),
        latestLaunchLogText: String? = nil,
        isFEX: Bool = BundledWineRuntime.usesFEX(),
        precomputedConfigValues: [String: String]? = nil,
        precomputedLoaderReport: LoaderDiagnosticsReport? = nil
    ) -> OptimizationReport {
        let engine: StandardRuntime.RuntimeEngine = isFEX ? .fex : .rosetta
        let descriptor = engine == .fex ? StandardRuntime.fex : StandardRuntime.rosetta
        let resolved = PerformanceProfile.resolve(for: version, engine: engine)
        let provider = RuntimeProviders.provider(for: engine)
        let expectedD3D9 = provider.expectedD3D9SHA256(for: resolved.effectiveVulkanDriver)

        var warnings: [String] = []
        var installedD3D9: String?
        var d3d9Status: DiagnosticVerificationState = .unknown
        var exePath: String?
        var exeSHA: String?
        var clientLabel = "Unknown"
        var tweakedPresent = false
        var configValues: [String: String] = [:]
        var managedDLLs: [String] = []
        var optionalDLLs: [String] = []

        if let gameURL = version.gameDirectoryURL {
            let d3d9URL = gameURL.appendingPathComponent("d3d9.dll")
            if let sha = TurtleClientFingerprint.sha256Hex(of: d3d9URL) {
                installedD3D9 = sha
                if version.settings.graphicsSettings.backend == .mtld3d {
                    d3d9Status = .installed
                } else {
                    d3d9Status = (sha.lowercased() == expectedD3D9.lowercased()) ? .installed : .mismatch
                    if d3d9Status == .mismatch {
                        warnings.append("Installed d3d9.dll SHA-256 does not match expected \(descriptor.id) pin.")
                    }
                }
            } else {
                d3d9Status = version.settings.graphicsSettings.backend == .mtld3d ? .disabled : .unknown
            }

            if let exeURL = version.gameExecutableURL {
                exePath = exeURL.path
                exeSHA = TurtleClientFingerprint.sha256Hex(of: exeURL)
                clientLabel = TurtleClientFingerprint.identify(executableURL: exeURL).displayName
            }
            tweakedPresent = FileManager.default.fileExists(
                atPath: gameURL.appendingPathComponent("WoW_tweaked.exe").path
            )
            configValues = precomputedConfigValues ?? readConfigWTFValues(gameURL: gameURL)

            let loader = precomputedLoaderReport ?? LoaderDiagnostics.inspect(gameURL: gameURL, isARM64FEX: isFEX)
            let managedNames: Set<String> = [
                "winerosetta.dll", "libsiliconpatch.dll", "libdllldr.dll", "d3d9.dll"
            ]
            for entry in loader.entries {
                let base = (entry.normalizedPath as NSString).lastPathComponent
                if managedNames.contains(base) {
                    managedDLLs.append(entry.normalizedPath)
                } else {
                    optionalDLLs.append(entry.normalizedPath)
                }
            }
            warnings.append(contentsOf: loader.warnings)
        }

        let observedDXVK = latestLaunchLogText.flatMap { parseLoadedDXVKVersion(from: $0) }
        if isFEX, let observedDXVK, observedDXVK.contains("1.10.3") {
            warnings.append("CRITICAL: Recent launch log loaded DXVK 1.10.3 on FEX instead of Preview DXVK 3.1.1.")
            d3d9Status = .mismatch
        }

        let userRegURL = bottleURL.appendingPathComponent("user.reg")
        let macDriverValues = readMacDriverRegistryValues(
            named: ["RetinaMode", "UseGCMouse"],
            userRegURL: userRegURL
        )
        let retina = macDriverValues["RetinaMode"] == "Y"
        let useGCMouse = macDriverValues["UseGCMouse"] ?? "default (patch 0012: Y)"

        let customVars = BundledWineRuntime.parseEnvironmentVariables(version.settings.environmentVariables)
        let leaks = customVars.keys.filter { key in
            resolved.forbiddenEnvironmentKeys.contains(key)
                || (engine == .rosetta && key.hasPrefix("FEX_"))
        }.sorted()
        if !leaks.isEmpty {
            warnings.append("Custom env contains cross-runtime key(s) stripped at launch: \(leaks.joined(separator: ", ")).")
        }

        var effectiveKeys = Set(resolved.providerEnvironment.keys)
        effectiveKeys.formUnion(["WINEPREFIX", "WINE_LARGE_ADDRESS_AWARE", "WINEDLLOVERRIDES", "DYLD_LIBRARY_PATH", "DXVK_STATE_CACHE_PATH", "MESA_SHADER_CACHE_DIR", "MTL_HUD_ENABLED"])
        if resolved.effectiveX87 == .rosettaX87 { effectiveKeys.insert("ROSETTA_X87_PATH") }
        if resolved.effectiveX87 == .x87Sidecar { effectiveKeys.insert("X87_SIDECAR_PATH") }
        if version.settings.graphicsSettings.backend == .d9vk {
            effectiveKeys.insert("VK_DRIVER_FILES")
            if isFEX { effectiveKeys.insert("VK_ICD_FILENAMES") }
        }

        return OptimizationReport(
            profile: resolved.profile,
            runtimeID: descriptor.id,
            runtimeEngine: engine.rawValue,
            runtimeVersion: descriptor.releaseTag,
            cpuTranslation: isFEX ? "FEX (xtajit.dll in ARM64 Wine 11.13 r18)" : "Apple Rosetta 2 (x86_64 Wine 11.13 r17)",
            graphicsBackend: version.settings.graphicsSettings.backend.displayName,
            vulkanDriver: resolved.effectiveVulkanDriver.displayName,
            expectedD3D9SHA256: expectedD3D9,
            installedD3D9SHA256: installedD3D9,
            d3d9Status: d3d9Status,
            observedLogDXVKVersion: observedDXVK,
            executablePath: exePath,
            executableSHA256: exeSHA,
            clientBuildLabel: clientLabel,
            vanillaTweaksPresent: tweakedPresent,
            x87Saved: version.settings.x87Backend.rawValue,
            x87Effective: resolved.effectiveX87.rawValue,
            retinaModeEnabled: retina,
            useGCMouseValue: useGCMouse,
            configResolution: configValues["gxresolution"] ?? "unset (default)",
            configWindowMode: configValues["gxmaximize"] ?? "unset",
            configVSync: configValues["gxvsync"] ?? "unset",
            configRefreshRate: configValues["gxrefresh"] ?? "unset",
            configMultisampling: configValues["gxmultisample"] ?? "unset",
            cacheDirectory: bottleURL.appendingPathComponent("graphics-cache").path,
            effectiveEnvKeys: effectiveKeys.sorted(),
            crossRuntimeLeaksDetected: leaks,
            managedDLLs: managedDLLs,
            optionalDLLs: optionalDLLs,
            warnings: warnings
        )
    }

    /// Reads the tail of the newest launcher log for this profile (read-only, capped to 256 KiB).
    static func latestLaunchLogTail(profileID: String, fileManager: FileManager = .default) -> String? {
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let logsDir = support
            .appendingPathComponent(AppIdentity.supportDirectoryName, isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
        guard let entries = try? fileManager.contentsOfDirectory(
            at: logsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let safePrefix = "launch-" + String(profileID.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }.prefix(40)) + "-"
        let newest = entries
            .filter { $0.lastPathComponent.hasPrefix(safePrefix) && $0.pathExtension == "log" }
            .compactMap { url -> (URL, Date)? in
                guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true,
                      let date = values.contentModificationDate else { return nil }
                return (url, date)
            }
            .sorted { $0.1 > $1.1 }
            .first?.0
        guard let newest else {
            return nil
        }
        return readFileTail(at: newest, maxBytes: 262_144)
    }

    /// Reads at most the trailing `maxBytes` bytes of a file by seeking directly to the tail.
    static func readFileTail(at url: URL, maxBytes: Int = 262_144) -> String? {
        guard maxBytes > 0,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        do {
            let fileLength = try handle.seekToEnd()
            let readLength = min(fileLength, UInt64(maxBytes))
            guard readLength > 0 else { return "" }
            try handle.seek(toOffset: fileLength - readLength)
            guard let data = try handle.read(upToCount: Int(readLength)) else {
                return nil
            }
            return String(decoding: data, as: UTF8.self)
        } catch {
            return nil
        }
    }
}
