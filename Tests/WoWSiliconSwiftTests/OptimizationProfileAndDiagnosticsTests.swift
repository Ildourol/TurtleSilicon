import XCTest
@testable import WoWSiliconSwift

final class OptimizationProfileAndDiagnosticsTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testFEXProviderExposesUpstreamLaunchEnvironmentDefaults() {
        let env = RuntimeProviders.fex.extraLaunchEnvironment()
        XCTAssertEqual(env["FEX_HOSTFEATURES"], "disableafp")
        XCTAssertEqual(env["FEX_STRICTINPROCESSSPLITLOCKS"], "0")
        XCTAssertEqual(env["FEX_SILENTLOG"], "1")
        XCTAssertEqual(env["WINEDEBUG"], "-all")
    }

    func testRosettaProviderExposesUpstreamLaunchEnvironmentDefaults() {
        let env = RuntimeProviders.rosetta.extraLaunchEnvironment()
        XCTAssertEqual(env["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"], "1")
        XCTAssertEqual(env["DXVK_ASYNC"], "1")
    }

    func testCrossRuntimeEnvironmentStrippingPreventsLeakage() {
        let mixed: [String: String] = [
            "FEX_HOSTFEATURES": "disableafp",
            "FEX_DISKCACHE": "1",
            "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS": "1",
            "DXVK_ASYNC": "1",
            "ROSETTA_X87_PATH": "/tmp/rosettax87",
            "X87_SIDECAR_PATH": "/tmp/x87sidecar",
            "CUSTOM_USER_VAR": "keep"
        ]

        let forFEX = PerformanceProfile.stripCrossRuntimeEnvironment(mixed, for: .fex)
        XCTAssertNil(forFEX["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"])
        XCTAssertNil(forFEX["DXVK_ASYNC"])
        XCTAssertNil(forFEX["ROSETTA_X87_PATH"])
        XCTAssertNil(forFEX["X87_SIDECAR_PATH"])
        XCTAssertEqual(forFEX["FEX_HOSTFEATURES"], "disableafp")
        XCTAssertEqual(forFEX["CUSTOM_USER_VAR"], "keep")

        let forRosetta = PerformanceProfile.stripCrossRuntimeEnvironment(mixed, for: .rosetta)
        XCTAssertNil(forRosetta["FEX_HOSTFEATURES"])
        XCTAssertNil(forRosetta["FEX_DISKCACHE"])
        XCTAssertEqual(forRosetta["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"], "1")
        XCTAssertEqual(forRosetta["DXVK_ASYNC"], "1")
        XCTAssertEqual(forRosetta["CUSTOM_USER_VAR"], "keep")
    }

    func testPerformanceProfileResolutionMatchesSpec() {
        var version = GameVersion(
            id: "test",
            displayName: "Tortoise WoW",
            wowVersion: "1.12.1",
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true,
            settings: VersionSettings(enableVanillaTweaks: true, x87Backend: .rosettaX87)
        )

        version.performanceProfile = .upstreamReference
        let fexRef = PerformanceProfile.resolve(for: version, engine: .fex)
        XCTAssertEqual(fexRef.effectiveX87, .disabled)
        XCTAssertFalse(fexRef.allowsOptionalUserDLLs)
        XCTAssertTrue(fexRef.excludesOptionalDLLsForSession)

        let rosRef = PerformanceProfile.resolve(for: version, engine: .rosetta)
        XCTAssertEqual(rosRef.effectiveX87, .rosettaX87)
        XCTAssertFalse(rosRef.allowsOptionalUserDLLs)

        version.performanceProfile = .safeMode
        let rosSafe = PerformanceProfile.resolve(for: version, engine: .rosetta)
        XCTAssertEqual(rosSafe.effectiveX87, .disabled)
        XCTAssertFalse(rosSafe.allowsVanillaTweaks)
        XCTAssertFalse(rosSafe.allowsOptionalUserDLLs)

        version.performanceProfile = .enhanced
        let rosEnhanced = PerformanceProfile.resolve(for: version, engine: .rosetta)
        XCTAssertTrue(rosEnhanced.allowsOptionalUserDLLs)
        XCTAssertTrue(rosEnhanced.allowsVanillaTweaks)
    }

    func testGameVersionDecodesWithoutPerformanceProfileField() throws {
        let json = """
        {
          "id": "vanillasilicon",
          "display_name": "Tortoise WoW (1.12.1)",
          "wow_version": "1.12.1",
          "executableName": "WoW.exe"
        }
        """
        let decoded = try JSONDecoder().decode(GameVersion.self, from: Data(json.utf8))
        XCTAssertNil(decoded.performanceProfile)
        let resolved = PerformanceProfile.resolve(for: decoded, engine: .fex)
        XCTAssertEqual(resolved.profile, .enhanced)
    }

    func testParseLoadedDXVKVersionDetectsStaleAndPreviewBanners() {
        let staleLog = """
        info:  Game: WoW.exe
        info:  DXVK: v1.10.3-20230507-async (macOS)
        err:   Required Vulkan extension VK_KHR_surface not supported
        """
        XCTAssertEqual(
            OptimizationDiagnostics.parseLoadedDXVKVersion(from: staleLog),
            "v1.10.3-20230507-async (macOS)"
        )

        let previewLog = """
        info:  DXVK: v3.1.1
        info:  Vulkan: Found vkGetInstanceProcAddr
        """
        XCTAssertEqual(
            OptimizationDiagnostics.parseLoadedDXVKVersion(from: previewLog),
            "v3.1.1"
        )
        XCTAssertNil(OptimizationDiagnostics.parseLoadedDXVKVersion(from: "no banner here"))
    }

    func testDiagnosticsReportFlagsDXVK1103AndCrossRuntimeEnvLeakOnFEX() throws {
        let gameDir = try makeTempDir()
        let bottleDir = try makeTempDir()
        let wtfDir = gameDir.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfDir, withIntermediateDirectories: true)
        try """
        SET gxResolution "1920x1080"
        SET gxMaximize "1"
        SET gxVSync "1"
        SET gxRefresh "60"
        """.write(to: wtfDir.appendingPathComponent("Config.wtf"), atomically: true, encoding: .utf8)
        try "mods/libSiliconPatch.dll\nmods/nampower.dll\n".write(
            to: gameDir.appendingPathComponent("dlls.txt"), atomically: true, encoding: .utf8
        )
        try """
        [Software\\Wine\\Mac Driver]
        "RetinaMode"="Y"
        "UseGCMouse"="N"
        """.write(to: bottleDir.appendingPathComponent("user.reg"), atomically: true, encoding: .utf8)

        let version = GameVersion(
            id: "test",
            displayName: "Tortoise WoW",
            wowVersion: "1.12.1",
            gamePath: gameDir.path,
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true,
            settings: VersionSettings(environmentVariables: "DXVK_ASYNC=1\nCUSTOM=ok")
        )
        let report = OptimizationDiagnostics.buildReport(
            version: version,
            bottleURL: bottleDir,
            latestLaunchLogText: "info:  DXVK: v1.10.3-20230507-async (macOS)",
            isFEX: true
        )
        XCTAssertEqual(report.d3d9Status, .mismatch)
        XCTAssertEqual(report.observedLogDXVKVersion, "v1.10.3-20230507-async (macOS)")
        XCTAssertTrue(report.retinaModeEnabled)
        XCTAssertEqual(report.useGCMouseValue, "N")
        XCTAssertEqual(report.configResolution, "1920x1080")
        XCTAssertEqual(report.configVSync, "1")
        XCTAssertEqual(report.crossRuntimeLeaksDetected, ["DXVK_ASYNC"])
        XCTAssertEqual(report.managedDLLs, ["mods/libsiliconpatch.dll"])
        XCTAssertEqual(report.optionalDLLs, ["mods/nampower.dll"])
        XCTAssertTrue(report.warnings.contains { $0.contains("1.10.3") })
        XCTAssertTrue(report.formattedText().contains("Performance Profile:"))
    }

    func testFEXLoaderAllowsRosettaX87AndSidecarEntries() throws {
        let gameDir = try makeTempDir()
        try "mods/rosettax87.dll\n".write(
            to: gameDir.appendingPathComponent("dlls.txt"), atomically: true, encoding: .utf8
        )
        XCTAssertNoThrow(try PatchService.checkFEXLoader(in: gameDir))

        try "mods/x87sidecar.dll\n".write(
            to: gameDir.appendingPathComponent("dlls.txt"), atomically: true, encoding: .utf8
        )
        XCTAssertNoThrow(try PatchService.checkFEXLoader(in: gameDir))
    }

    @MainActor
    func testPollingIntervalsBackOffWhenGameRunningOrIdle() {
        XCTAssertEqual(MainDashboardViewModel.wineProcessPollingIntervalSeconds(processCount: 0, isLaunchOrShutdownActive: true), 1)
        XCTAssertEqual(MainDashboardViewModel.wineProcessPollingIntervalSeconds(processCount: 1, isLaunchOrShutdownActive: false), 5)
        XCTAssertEqual(MainDashboardViewModel.wineProcessPollingIntervalSeconds(processCount: 0, isLaunchOrShutdownActive: false), 15)
    }

    func testRuntimeVerificationCacheInvalidationDoesNotThrow() {
        RuntimeSession.invalidateVerificationCache(for: StandardRuntime.fex.id)
        RuntimeSession.invalidateVerificationCache()
    }

    func testTemporaryOptionalDLLExclusionRoundTripsByteForByteOnIsolatedClient() throws {
        let managedHome = try makeTempDir()
        let isolatedClient = managedHome.appendingPathComponent("Clients/rosetta-v3.2.2-r17/test", isDirectory: true)
        let modsDir = isolatedClient.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsDir, withIntermediateDirectories: true)

        let originalBytes = Data([0xef, 0xbb, 0xbf]) + Data("# keep header\r\nmods/winerosetta.dll # req\r\nmods/libSiliconPatch.dll\r\nmods/nampower.dll # opt\r\n\r\nSuperWoWhook.dll\r\n".utf8)
        let dllsURL = isolatedClient.appendingPathComponent("dlls.txt")
        try originalBytes.write(to: dllsURL)
        let optDll = modsDir.appendingPathComponent("nampower.dll")
        try Data("keep-me".utf8).write(to: optDll)

        // Upstream Reference on Rosetta keeps winerosetta + libSiliconPatch, comments out optional DLLs.
        let applied = try TemporaryOptionalDLLExclusion.apply(
            in: isolatedClient,
            profile: .upstreamReference,
            engine: .rosetta,
            keepLibSiliconPatch: true,
            managedHome: managedHome
        )
        XCTAssertTrue(applied)
        let excludedText = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(excludedText.contains("mods/winerosetta.dll # req"))
        XCTAssertTrue(excludedText.contains("mods/libSiliconPatch.dll"))
        XCTAssertTrue(excludedText.contains("# [profile-excluded] mods/nampower.dll # opt"))
        XCTAssertTrue(excludedText.contains("# [profile-excluded] SuperWoWhook.dll"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: optDll.path))

        // Restore recovers the exact original bytes (BOM, CRLF, inline comments, order) and removes backup.
        let restored = try TemporaryOptionalDLLExclusion.restoreIfNeeded(in: isolatedClient, managedHome: managedHome)
        XCTAssertTrue(restored)
        XCTAssertEqual(try Data(contentsOf: dllsURL), originalBytes)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: isolatedClient.appendingPathComponent(TemporaryOptionalDLLExclusion.backupFilename).path
        ))
    }

    func testTemporaryOptionalDLLExclusionSafeModeExcludesLibSiliconPatch() throws {
        let managedHome = try makeTempDir()
        let isolatedClient = managedHome.appendingPathComponent("Clients/fex/test", isDirectory: true)
        try FileManager.default.createDirectory(at: isolatedClient, withIntermediateDirectories: true)
        let original = Data("mods/libSiliconPatch.dll\nmods/nampower.dll\n".utf8)
        let dllsURL = isolatedClient.appendingPathComponent("dlls.txt")
        try original.write(to: dllsURL)

        let applied = try TemporaryOptionalDLLExclusion.apply(
            in: isolatedClient,
            profile: .safeMode,
            engine: .fex,
            keepLibSiliconPatch: false,
            managedHome: managedHome
        )
        XCTAssertTrue(applied)
        let excludedText = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(excludedText.contains("# [profile-excluded] mods/libSiliconPatch.dll"))
        XCTAssertTrue(excludedText.contains("# [profile-excluded] mods/nampower.dll"))

        try TemporaryOptionalDLLExclusion.restore(in: isolatedClient, managedHome: managedHome)
        XCTAssertEqual(try Data(contentsOf: dllsURL), original)
    }

    func testTemporaryOptionalDLLExclusionRefusesNonIsolatedClientAndSymlink() throws {
        let managedHome = try makeTempDir()
        let userClient = try makeTempDir()
        let original = Data("mods/nampower.dll\n".utf8)
        let dllsURL = userClient.appendingPathComponent("dlls.txt")
        try original.write(to: dllsURL)

        XCTAssertThrowsError(try TemporaryOptionalDLLExclusion.apply(
            in: userClient,
            profile: .upstreamReference,
            engine: .rosetta,
            keepLibSiliconPatch: true,
            managedHome: managedHome
        ))
        // Original user file must remain byte-for-byte untouched.
        XCTAssertEqual(try Data(contentsOf: dllsURL), original)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: userClient.appendingPathComponent(TemporaryOptionalDLLExclusion.backupFilename).path
        ))

        let isolated = managedHome.appendingPathComponent("Clients/symlink-test", isDirectory: true)
        try FileManager.default.createDirectory(at: isolated, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: isolated.appendingPathComponent("dlls.txt"), withDestinationURL: dllsURL)
        XCTAssertThrowsError(try TemporaryOptionalDLLExclusion.apply(
            in: isolated,
            profile: .safeMode,
            engine: .fex,
            keepLibSiliconPatch: false,
            managedHome: managedHome
        ))
    }

    func testTemporaryOptionalDLLExclusionRecoversFromInterruptedSessionBackup() throws {
        let managedHome = try makeTempDir()
        let isolated = managedHome.appendingPathComponent("Clients/crash-recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: isolated, withIntermediateDirectories: true)
        let original = Data("mods/winerosetta.dll\nmods/UnitXP_SP3.dll\n".utf8)
        let dllsURL = isolated.appendingPathComponent("dlls.txt")
        let backupURL = isolated.appendingPathComponent(TemporaryOptionalDLLExclusion.backupFilename)
        try original.write(to: backupURL)
        try Data("mods/winerosetta.dll\n# [profile-excluded] mods/UnitXP_SP3.dll\n".utf8).write(to: dllsURL)

        let restored = try TemporaryOptionalDLLExclusion.restoreIfNeeded(in: isolated, managedHome: managedHome)
        XCTAssertTrue(restored)
        XCTAssertEqual(try Data(contentsOf: dllsURL), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testPerformanceProfilePersistsInGameVersionJSON() throws {
        var version = GameVersion(
            id: "persist",
            displayName: "Tortoise WoW",
            wowVersion: "1.12.1",
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )
        version.performanceProfile = .upstreamReference
        let encoded = try JSONEncoder().encode(version)
        let decoded = try JSONDecoder().decode(GameVersion.self, from: encoded)
        XCTAssertEqual(decoded.performanceProfile, .upstreamReference)
    }

    func testReadMacDriverRegistryValuesSinglePassAndLatestValueWins() throws {
        let bottleDir = try makeTempDir()
        let userRegURL = bottleDir.appendingPathComponent("user.reg")
        try """
        [Software\\Other\\Section]
        "RetinaMode"="N"

        [Software\\Wine\\Mac Driver]
        "RetinaMode"="N"
        "UseGCMouse"="Y"
        "RetinaMode"="Y"
        "CustomKey"="a=b"

        [Software\\Wine\\Fonts]
        "UseGCMouse"="INVALID"
        """.write(to: userRegURL, atomically: true, encoding: .utf8)

        let values = OptimizationDiagnostics.readMacDriverRegistryValues(
            named: ["RetinaMode", "UseGCMouse", "CustomKey", "MissingKey"],
            userRegURL: userRegURL
        )
        XCTAssertEqual(values["RetinaMode"], "Y")
        XCTAssertEqual(values["UseGCMouse"], "Y")
        XCTAssertEqual(values["CustomKey"], "a=b")
        XCTAssertNil(values["MissingKey"])
        XCTAssertEqual(
            OptimizationDiagnostics.readMacDriverRegistryValue(named: "RetinaMode", userRegURL: userRegURL),
            "Y"
        )
    }

    func testReadFileTailReturnsOnlyTrailingBytesAndHandlesEmptyFile() throws {
        let dir = try makeTempDir()
        let emptyURL = dir.appendingPathComponent("empty.log")
        try Data().write(to: emptyURL)
        XCTAssertEqual(OptimizationDiagnostics.readFileTail(at: emptyURL, maxBytes: 16), "")

        let largeURL = dir.appendingPathComponent("large.log")
        let payload = String(repeating: "A", count: 100) + "DXVK: v3.1.1"
        try Data(payload.utf8).write(to: largeURL)
        XCTAssertEqual(OptimizationDiagnostics.readFileTail(at: largeURL, maxBytes: 12), "DXVK: v3.1.1")
        XCTAssertEqual(OptimizationDiagnostics.readFileTail(at: largeURL, maxBytes: 1024), payload)
        XCTAssertNil(OptimizationDiagnostics.readFileTail(at: dir.appendingPathComponent("missing.log"), maxBytes: 16))
    }

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OptDiagTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
