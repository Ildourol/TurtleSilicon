import XCTest
@testable import WoWSiliconSwift

final class RuntimeSessionTests: XCTestCase {
    func testLegacyProfileRoundTrip() throws {
        let initial = VersionManager.makeDefault()
        var manager = try JSONDecoder().decode(VersionManager.self, from: JSONEncoder().encode(initial))
        XCTAssertFalse(manager.usesDownloadedRuntime)
        let original = try XCTUnwrap(manager.currentVersion)
        var clone = original
        clone.gamePath = "/fixture/isolated/WoW.exe"
        try manager.switchRuntime(toRosetta: true, target: clone)
        manager = try JSONDecoder().decode(VersionManager.self, from: JSONEncoder().encode(manager))
        XCTAssertTrue(manager.usesDownloadedRuntime)
        XCTAssertEqual(manager.currentVersion, clone)
        XCTAssertThrowsError(try manager.switchRuntime(toRosetta: true, target: original))
        let saved = try XCTUnwrap(manager.alternateProfiles?[original.id])
        try manager.switchRuntime(toRosetta: false, target: saved)
        XCTAssertEqual(manager.currentVersion, original)
        XCTAssertEqual(manager.alternateProfiles?[original.id], clone)
    }

    func testPathAndProfileIsolation() throws {
        var manager = VersionManager.makeDefault()
        var wrong = try XCTUnwrap(manager.currentVersion)
        wrong.id = "different"
        XCTAssertThrowsError(try manager.switchRuntime(toRosetta: true, target: wrong))
        XCTAssertFalse(manager.usesDownloadedRuntime)
        XCTAssertNotEqual(RuntimeSession.bottle, RuntimeSession.fexBottle)
        XCTAssertThrowsError(try RuntimeSession.validateManaged(RuntimeSession.home.appendingPathComponent("../other")))
        XCTAssertNotEqual(RuntimeSession.overlay(for: "../client"), RuntimeSession.overlay(for: "client"))
    }

    func testSyncClientFilesTogglesWineRosettaWithoutTouchingOtherEntries() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RuntimeSessionSync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dllsURL = dir.appendingPathComponent("dlls.txt")
        let original = Data("# keep comment\r\nnampower.dll\r\nmods/winerosetta.dll\r\n".utf8)
        try original.write(to: dllsURL)

        let version = GameVersion(
            id: "sync-test",
            displayName: "Sync Test",
            wowVersion: "1.12.1",
            gamePath: dir.path,
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true,
            settings: VersionSettings(graphicsSettings: GraphicsSettings(backend: .mtld3d))
        )

        // Switching to FEX disables winerosetta.dll while keeping comments and other DLLs.
        _ = try RuntimeSession.syncClientFiles(for: version, toRosetta: false)
        let afterFEX = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(afterFEX.contains("# keep comment"))
        XCTAssertTrue(afterFEX.contains("nampower.dll"))
        XCTAssertFalse(afterFEX.lowercased().contains("winerosetta.dll"))

        // Switching back to Rosetta enables mods/winerosetta.dll again.
        _ = try RuntimeSession.syncClientFiles(for: version, toRosetta: true)
        let afterRosetta = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(afterRosetta.contains("# keep comment"))
        XCTAssertTrue(afterRosetta.contains("nampower.dll"))
        XCTAssertTrue(afterRosetta.lowercased().contains("mods/winerosetta.dll"))
    }
}
