import XCTest
@testable import WoWSiliconSwift

final class ModServiceTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testRootCameraToggleLeavesSettingsAndOtherEntriesUntouched() throws {
        let root = try makeTemporaryDirectory()
        let dll = root.appendingPathComponent("TortoiseCamera.dll")
        let ini = root.appendingPathComponent("TortoiseCamera.ini")
        let list = root.appendingPathComponent("dlls.txt")
        let original = Data("a.dll\r\nTortoiseCamera.dll # keep\r\nb.dll\r\n".utf8)
        try original.write(to: list)
        try Data("fixture".utf8).write(to: dll)
        let version = makeVersion(gameURL: root)
        let camera = try XCTUnwrap(ModService.scanMods(version: version, supportsDLL: true).first { $0.isCamera })
        XCTAssertTrue(camera.enabled)
        let off = try ModService.setMod(camera, enabled: false, version: version)
        XCTAssertThrowsError(try ModService.setMod(off, enabled: true, version: version))
        try Data("custom".utf8).write(to: ini)
        _ = try ModService.setMod(off, enabled: true, version: version)
        XCTAssertThrowsError(try ModService.delete(mod: camera, version: version))
        XCTAssertEqual(try Data(contentsOf: list), original)
        XCTAssertEqual(try Data(contentsOf: ini), Data("custom".utf8))
        XCTAssertEqual(try Data(contentsOf: dll), Data("fixture".utf8))
    }

    func testInstallModCopiesDLLAndEnablesIt() throws {
        let gameURL = try makeTemporaryDirectory()
        let sourceURL = try makeTemporaryDirectory().appendingPathComponent("example.dll")
        try Data([0xde, 0xad, 0xbe, 0xef]).write(to: sourceURL)
        let version = makeVersion(gameURL: gameURL)

        let mod = try ModService.installMod(from: sourceURL, version: version, supportsDLL: true)

        let installedURL = gameURL.appendingPathComponent("mods", isDirectory: true).appendingPathComponent("example.dll")
        XCTAssertTrue(FileManager.default.fileExists(atPath: installedURL.path))
        XCTAssertEqual(try Data(contentsOf: installedURL), Data([0xde, 0xad, 0xbe, 0xef]))
        XCTAssertEqual(mod.name, "example.dll")
        XCTAssertTrue(mod.enabled)

        let dlls = try String(contentsOf: gameURL.appendingPathComponent("dlls.txt"), encoding: .utf8)
        XCTAssertTrue(dlls.contains("mods/example.dll"))
        XCTAssertTrue(dlls.contains("mods/winerosetta.dll"))
    }

    func testLoaderOrderAndCompanionProtection() throws {
        let root = try makeTemporaryDirectory()
        let list = root.appendingPathComponent("dlls.txt")
        let bytes = Data("# off.dll\r\nVanillaHelpers.dll\r\nTortoiseCamera.dll\r\nUnitXP_SP3.dll\r\n".utf8)
        try bytes.write(to: list)
        let lines = ModService.loaderSummary(in: root, fex: true)
        XCTAssertEqual(lines.first, "1. vanillahelpers.dll - missing")
        XCTAssertTrue(lines.contains { $0.contains("respect_unitxp_offsets") })
        XCTAssertNil(ModService.activationBlock("VanillaHelpers.dll", fex: false))
        XCTAssertNil(ModService.activationBlock("WINEROSETTA.DLL", fex: true))
        for name in ["VanillaHelpers.dll", "TortoiseCamera.dll"] {
            let file = root.appendingPathComponent(name)
            try Data("fixture".utf8).write(to: file)
            XCTAssertNoThrow(try ModService.installMod(from: file, version: makeVersion(gameURL: root), supportsDLL: true))
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("mods/" + name).path))
        }
    }

    func testInstallModRejectsNonDLLFile() throws {
        let gameURL = try makeTemporaryDirectory()
        let sourceURL = try makeTemporaryDirectory().appendingPathComponent("readme.txt")
        try "not a dll".write(to: sourceURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try ModService.installMod(from: sourceURL, version: makeVersion(gameURL: gameURL), supportsDLL: true))
    }

    func testInstallModDoesNotReplaceRequiredDLL() throws {
        let gameURL = try makeTemporaryDirectory()
        let sourceURL = try makeTemporaryDirectory().appendingPathComponent("winerosetta.dll")
        try Data([0x01]).write(to: sourceURL)

        XCTAssertThrowsError(try ModService.installMod(from: sourceURL, version: makeVersion(gameURL: gameURL), supportsDLL: true))
    }

    func testSetModPreservesCommentsAndLoadOrder() throws {
        let gameURL = try makeTemporaryDirectory()
        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsURL, withIntermediateDirectories: true)
        let dllsURL = gameURL.appendingPathComponent("dlls.txt")
        let initial = """
        # Ordered loader list
        #nampower.dll
        mods/winerosetta.dll
        mods/zeta.dll
        mods/alpha.dll
        """
        try (initial + "\n").write(to: dllsURL, atomically: true, encoding: .utf8)
        let betaURL = modsURL.appendingPathComponent("beta.dll")
        try Data([0x01]).write(to: betaURL)
        let version = makeVersion(gameURL: gameURL)

        let betaMod = ModInfo(
            id: betaURL.path,
            name: "beta.dll",
            path: betaURL.path,
            enabled: false,
            required: false,
            size: 1,
            lastModified: Date(),
            description: ""
        )
        _ = try ModService.setMod(betaMod, enabled: true, version: version)

        let updated = try String(contentsOf: dllsURL, encoding: .utf8)
        XCTAssertEqual(updated, """
        # Ordered loader list
        #nampower.dll
        mods/winerosetta.dll
        mods/zeta.dll
        mods/alpha.dll
        mods/beta.dll
        """ + "\n")
    }

    func testSetModHandlesCaseInsensitiveDisableCRLFAndInlineComments() throws {
        let gameURL = try makeTemporaryDirectory()
        let modsURL = gameURL.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsURL, withIntermediateDirectories: true)
        let dllsURL = gameURL.appendingPathComponent("dlls.txt")
        let initial = "# Header\r\nmods/winerosetta.dll\r\nmods/Zeta.dll # keep note\r\nmods/Alpha.dll\r\n"
        try initial.write(to: dllsURL, atomically: true, encoding: .utf8)
        let alphaURL = modsURL.appendingPathComponent("alpha.dll")
        try Data([0x01]).write(to: alphaURL)
        let version = makeVersion(gameURL: gameURL)

        let alphaMod = ModInfo(
            id: alphaURL.path,
            name: "alpha.dll",
            path: alphaURL.path,
            enabled: true,
            required: false,
            size: 1,
            lastModified: Date(),
            description: ""
        )
        _ = try ModService.setMod(alphaMod, enabled: false, version: version)

        let updated = try String(contentsOf: dllsURL, encoding: .utf8)
        XCTAssertEqual(updated, "# Header\r\nmods/winerosetta.dll\r\nmods/Zeta.dll # keep note\r\n")
    }

    func testScanAndToggleRootDLLsIgnoresGameSystemDLLs() throws {
        let root = try makeTemporaryDirectory()
        for name in ["actioncamera.dll", "twow-voice-bridge.dll", "fmod.dll", "DivxDecoder.dll", "d3d9.dll"] {
            try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
        }
        let version = makeVersion(gameURL: root)
        let mods = try ModService.scanMods(version: version, supportsDLL: true)
        let names = Set(mods.map { $0.name.lowercased() })
        XCTAssertTrue(names.contains("actioncamera.dll"))
        XCTAssertTrue(names.contains("twow-voice-bridge.dll"))
        XCTAssertFalse(names.contains("fmod.dll"))
        XCTAssertFalse(names.contains("divxdecoder.dll"))
        XCTAssertFalse(names.contains("d3d9.dll"))

        let actionCam = try XCTUnwrap(mods.first { $0.name.lowercased() == "actioncamera.dll" })
        XCTAssertTrue(actionCam.description.hasPrefix("Client root."))
        _ = try ModService.setMod(actionCam, enabled: true, version: version)

        let voiceBridge = try XCTUnwrap(mods.first { $0.name.lowercased() == "twow-voice-bridge.dll" })
        _ = try ModService.setMod(voiceBridge, enabled: true, version: version)

        let dllsText = try String(contentsOf: root.appendingPathComponent("dlls.txt"), encoding: .utf8)
        XCTAssertTrue(dllsText.contains("actioncamera.dll"))
        XCTAssertTrue(dllsText.contains("twow-voice-bridge.dll"))
        XCTAssertFalse(dllsText.contains("mods/actioncamera.dll"))
        XCTAssertFalse(dllsText.contains("mods/twow-voice-bridge.dll"))

        _ = try ModService.setMod(actionCam, enabled: false, version: version)
        let updated = try String(contentsOf: root.appendingPathComponent("dlls.txt"), encoding: .utf8)
        XCTAssertFalse(updated.contains("actioncamera.dll"))
        XCTAssertTrue(updated.contains("twow-voice-bridge.dll"))
    }

    private func makeVersion(gameURL: URL) -> GameVersion {
        GameVersion(
            id: "test",
            displayName: "Test",
            wowVersion: "1.12.1",
            gamePath: gameURL.path,
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WoWSiliconSwiftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
