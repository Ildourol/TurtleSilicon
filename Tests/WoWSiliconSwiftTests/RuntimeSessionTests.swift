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
}
