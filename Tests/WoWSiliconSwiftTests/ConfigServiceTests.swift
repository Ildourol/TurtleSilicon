import XCTest
@testable import WoWSiliconSwift

final class ConfigServiceTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testApplyGraphicsSettingsWritesVanillaSpecificKeys() throws {
        let gameURL = try makeTemporaryDirectory()
        let settings = GraphicsSettings(
            windowMode: .fullscreen,
            resolution: "1920x1080",
            refreshRate: 120,
            vsync: true,
            multisampling: .x4,
            textureFiltering: .anisotropicX16,
            specular: false,
            projectedTextures: true,
            viewDistance: 377,
            groundEffectDensity: 1,
            weatherDensity: 2,
            particleDensity: 0.5,
            shadowQuality: .low
        )
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)

        try ConfigService.applyGraphicsSettings(for: version)

        let content = try configContent(in: gameURL)
        XCTAssertTrue(content.contains(#"SET gxWindow "1""#))
        XCTAssertTrue(content.contains(#"SET gxMaximize "1""#))
        XCTAssertTrue(content.contains(#"SET gxResolution "1920x1080""#))
        XCTAssertTrue(content.contains(#"SET gxRefresh "120""#))
        XCTAssertTrue(content.contains(#"SET gxVSync "1""#))
        XCTAssertTrue(content.contains(#"SET gxMultisample "4""#))
        XCTAssertTrue(content.contains(#"SET trilinear "1""#))
        XCTAssertTrue(content.contains(#"SET anisotropic "16""#))
        XCTAssertTrue(content.contains(#"SET frillDensity "16""#))
        XCTAssertTrue(content.contains(#"SET shadowlod "1""#))
        XCTAssertFalse(content.contains("projectedTextures"))
    }

    func testApplyGraphicsSettingsPreservesLatin1EncodingAndCRLF() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        let configURL = wtfURL.appendingPathComponent("Config.wtf")
        let original = "SET\tgxWindow \"1\"\r\nSET realmName \"Royaume d\u{E9}j\u{E0}\"\r\n  set   specular\t\"1\"\r\nSET gxMultisample \"4\"\r\nSET gxMultisampleQuality \"0.000000\"\r\n"
        let bytes = try XCTUnwrap(original.data(using: .isoLatin1))
        XCTAssertNil(String(data: bytes, encoding: .utf8), "fixture must not be valid UTF-8")
        try bytes.write(to: configURL)

        var settings = GraphicsSettings()
        settings.specular = false
        settings.multisampling = .off
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)
        try ConfigService.applyGraphicsSettings(for: version)

        let written = try Data(contentsOf: configURL)
        let text = try XCTUnwrap(String(data: written, encoding: .isoLatin1))
        XCTAssertTrue(text.contains("SET realmName \"Royaume d\u{E9}j\u{E0}\"\r\n"))
        XCTAssertTrue(text.contains("SET specular \"0\"\r\n"))
        XCTAssertTrue(text.contains("SET gxWindow \"1\"\r\n"))
        XCTAssertFalse(text.contains("gxMultisample"))
        // Ensure appended keys also use CRLF rather than mixing LF and CRLF.
        let nonCRLF = text.replacingOccurrences(of: "\r\n", with: "")
        XCTAssertFalse(nonCRLF.contains("\n"), "Expected consistent CRLF line endings")
    }

    func testApplyGraphicsSettingsRejectsUnknownProfileKind() throws {
        let gameURL = try makeTemporaryDirectory()
        var version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)
        version.profileKind = .unknown("future_kind")

        XCTAssertThrowsError(try ConfigService.applyGraphicsSettings(for: version))
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameURL.appendingPathComponent("WTF/Config.wtf").path))
    }

    func testApplyGraphicsSettingsRefusesToOverwriteUnreadableConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        // Directory standing in for Config.wtf: exists on disk, cannot be read as a file.
        let configURL = gameURL.appendingPathComponent("WTF/Config.wtf")
        try FileManager.default.createDirectory(at: configURL, withIntermediateDirectories: true)
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        XCTAssertThrowsError(try ConfigService.applyGraphicsSettings(for: version)) { error in
            guard case ConfigServiceError.readFailed = error else {
                return XCTFail("Expected readFailed, got \(error)")
            }
        }
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    func testReadGraphicsSettingsReadsExistingConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        try """
        SET gxMaximize "1"
        SET gxResolution "2560x1440"
        SET gxRefresh "144"
        SET gxVSync "1"
        SET gxMultisample "8"
        SET trilinear "1"
        SET anisotropic "16"
        SET specular "0"
        SET farclip "1277"
        SET frillDensity "32"
        SET weatherDensity "1"
        SET particleDensity "0.7"
        SET shadowlod "1"
        """.write(to: wtfURL.appendingPathComponent("Config.wtf"), atomically: true, encoding: .utf8)
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        let settings = ConfigService.readGraphicsSettings(for: version)

        XCTAssertEqual(settings.windowMode, .fullscreen)
        XCTAssertEqual(settings.resolution, "2560x1440")
        XCTAssertEqual(settings.refreshRate, 144)
        XCTAssertTrue(settings.vsync)
        XCTAssertEqual(settings.multisampling, .x8)
        XCTAssertEqual(settings.textureFiltering, .anisotropicX16)
        XCTAssertFalse(settings.specular)
        XCTAssertEqual(settings.viewDistance, 1277)
        XCTAssertEqual(settings.groundEffectDensity, 2)
        XCTAssertEqual(settings.weatherDensity, 1)
        XCTAssertEqual(settings.particleDensity, 0.7)
        XCTAssertEqual(settings.shadowQuality, .low)
    }

    func testReadGraphicsSettingsDoesNotCreateWTFDirectory() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        let settings = ConfigService.readGraphicsSettings(for: version)

        XCTAssertEqual(settings, GraphicsSettings())
        XCTAssertFalse(FileManager.default.fileExists(atPath: wtfURL.path), "Read-only inspection must not create WTF/")
    }

    func testReadGraphicsSettingsIgnoresCommentedLinesAndReadsLatin1() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        let original = "SET realmName \"Royaume d\u{E9}j\u{E0}\"\r\n# SET gxResolution \"800x600\"\r\nSET gxResolution \"1920x1080\"\r\nSET gxVSync \"1\"\r\n"
        let bytes = try XCTUnwrap(original.data(using: .isoLatin1))
        XCTAssertNil(String(data: bytes, encoding: .utf8), "fixture must not be valid UTF-8")
        try bytes.write(to: wtfURL.appendingPathComponent("Config.wtf"))
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        let settings = ConfigService.readGraphicsSettings(for: version)

        XCTAssertEqual(settings.resolution, "1920x1080")
        XCTAssertTrue(settings.vsync)
    }

    func testUpdateMtld3dSettingPreservesCRLFAndComments() {
        let content = "# Header comment\r\n# color.hdr.enable = false\r\ncursor.scale = 2\r\n"
        let updated = ConfigService.updateMtld3dSetting(
            content: content,
            key: "color.hdr.enable",
            value: "true"
        )

        XCTAssertEqual(updated, "# Header comment\r\ncolor.hdr.enable = true\r\ncursor.scale = 2\r\n")
        let nonCRLF = updated.replacingOccurrences(of: "\r\n", with: "")
        XCTAssertFalse(nonCRLF.contains("\n"), "Expected consistent CRLF line endings")
    }

    func testApplyGraphicsSettingsPreservesCommentsAndCRLFAcrossRepeatedSaves() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        let configURL = wtfURL.appendingPathComponent("Config.wtf")
        let mtld3dURL = gameURL.appendingPathComponent("mtld3d.conf")

        try "# user comment\r\nSET realmName \"Turtle\"\r\nSET gxVSync \"0\"\r\n"
            .data(using: .utf8)!
            .write(to: configURL)
        try "# mtld3d comment\r\ncolor.hdr.enable = false\r\nother.key = 1\r\n"
            .data(using: .utf8)!
            .write(to: mtld3dURL)

        var settings = GraphicsSettings()
        settings.backend = .mtld3d
        settings.hdrEnabled = true
        settings.vsync = true
        let version1 = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)
        try ConfigService.applyGraphicsSettings(for: version1)

        settings.backend = .d9vk
        settings.hdrEnabled = false
        settings.vsync = false
        let version2 = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)
        try ConfigService.applyGraphicsSettings(for: version2)

        let finalConfig = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(finalConfig.contains("# user comment\r\n"))
        XCTAssertTrue(finalConfig.contains("SET realmName \"Turtle\"\r\n"))
        XCTAssertTrue(finalConfig.contains("SET gxVSync \"0\"\r\n"))
        XCTAssertFalse(finalConfig.replacingOccurrences(of: "\r\n", with: "").contains("\n"))

        let finalMtld3d = try String(contentsOf: mtld3dURL, encoding: .utf8)
        XCTAssertEqual(finalMtld3d, "# mtld3d comment\r\ncolor.hdr.enable = false\r\nother.key = 1\r\n")
    }

    func testApplyGraphicsSettingsRejectsSymlinkedWTFDirectory() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let wtfSymlink = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: wtfSymlink, withDestinationURL: externalURL)
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        XCTAssertEqual(ConfigService.readGraphicsSettings(for: version), GraphicsSettings())
        XCTAssertThrowsError(try ConfigService.applyGraphicsSettings(for: version)) { error in
            guard case ConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: externalURL.appendingPathComponent("Config.wtf").path))
    }

    func testApplyGraphicsSettingsRejectsDanglingSymlinkedConfigWTF() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        let missingTarget = externalURL.appendingPathComponent("missing-Config.wtf")
        let configSymlink = wtfURL.appendingPathComponent("Config.wtf")
        try FileManager.default.createSymbolicLink(at: configSymlink, withDestinationURL: missingTarget)
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path)

        XCTAssertThrowsError(try ConfigService.applyGraphicsSettings(for: version)) { error in
            guard case ConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingTarget.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: configSymlink.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeSymbolicLink)
    }

    func testApplyMtld3dSettingsRejectsSymlinkedMtld3dConf() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let externalMtld3d = externalURL.appendingPathComponent("mtld3d.conf")
        let original = "color.hdr.enable = false\n"
        try original.write(to: externalMtld3d, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: gameURL.appendingPathComponent("mtld3d.conf"),
            withDestinationURL: externalMtld3d
        )
        var settings = GraphicsSettings()
        settings.backend = .mtld3d
        settings.hdrEnabled = true
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)

        XCTAssertThrowsError(try ConfigService.applyMtld3dSettings(for: version)) { error in
            guard case ConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertEqual(try String(contentsOf: externalMtld3d, encoding: .utf8), original)
    }

    func testRemoveSettingFromCRLFWithoutTrailingNewlineDoesNotProduceDoubleCR() throws {
        let gameURL = try makeTemporaryDirectory()
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        let configURL = wtfURL.appendingPathComponent("Config.wtf")
        try "SET gxWindow \"1\"\r\nSET gxMultisample \"4\""
            .data(using: .utf8)!
            .write(to: configURL)

        var settings = GraphicsSettings()
        settings.multisampling = .off
        let version = makeVersion(wowVersion: "1.12.1", gamePath: gameURL.path, settings: settings)
        try ConfigService.applyGraphicsSettings(for: version)

        let result = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertFalse(result.contains("gxMultisample"))
        XCTAssertFalse(result.contains("\r\r\n"))
    }

    func testUpdateMtld3dSettingAppendsCleanlyToCRLFAndLFWithTrailingNewline() {
        XCTAssertEqual(
            ConfigService.updateMtld3dSetting(content: "other.key = 1\r\n", key: "color.hdr.enable", value: "true"),
            "other.key = 1\r\ncolor.hdr.enable = true\r\n"
        )
        XCTAssertEqual(
            ConfigService.updateMtld3dSetting(content: "other.key = 1\n", key: "color.hdr.enable", value: "true"),
            "other.key = 1\ncolor.hdr.enable = true\n"
        )
        XCTAssertEqual(
            ConfigService.updateMtld3dSetting(content: "", key: "color.hdr.enable", value: "true"),
            "color.hdr.enable = true\n"
        )
    }

    private func makeVersion(
        wowVersion: String,
        gamePath: String,
        settings: GraphicsSettings = GraphicsSettings()
    ) -> GameVersion {
        GameVersion(
            id: "test",
            displayName: "Test",
            wowVersion: wowVersion,
            gamePath: gamePath,
            executableName: "WoW.exe",
            supportsVanillaTweaks: wowVersion == "1.12.1",
            supportsDLLLoading: true,
            usesRosettaPatching: true,
            settings: VersionSettings(graphicsSettings: settings)
        )
    }

    private func configContent(in gameURL: URL) throws -> String {
        try String(contentsOf: gameURL.appendingPathComponent("WTF/Config.wtf"), encoding: .utf8)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WoWSiliconSwiftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
