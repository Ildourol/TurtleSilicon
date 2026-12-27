import XCTest
@testable import WoWSiliconSwift

final class RealmAuditServiceTests: XCTestCase {
    func testReportsMismatchWithoutModifyingEitherFile() throws {
        let gameURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseRealmAudit-\(UUID().uuidString)", isDirectory: true)
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: gameURL) }

        let realmlistData = Data("set realmlist logon.a.example\r\n".utf8)
        let configData = Data("SET\trealmList \"logon.b.example\"\r\nSET patchlist \"patch.example\"\r\n".utf8)
        let realmlistURL = gameURL.appendingPathComponent("realmlist.wtf")
        let configURL = wtfURL.appendingPathComponent("Config.wtf")
        try realmlistData.write(to: realmlistURL)
        try configData.write(to: configURL)

        let report = RealmAuditService.audit(gameURL: gameURL)

        XCTAssertTrue(report.hasConflict)
        XCTAssertEqual(report.status, .mismatch(realmlistValue: "logon.a.example", configValue: "logon.b.example"))
        XCTAssertEqual(report.configPatchlist, "patch.example")
        XCTAssertEqual(try Data(contentsOf: realmlistURL), realmlistData)
        XCTAssertEqual(try Data(contentsOf: configURL), configData)
    }

    func testReportsAlignedCaseInsensitively() throws {
        let gameURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseRealmAuditAligned-\(UUID().uuidString)", isDirectory: true)
        let wtfURL = gameURL.appendingPathComponent("WTF", isDirectory: true)
        try FileManager.default.createDirectory(at: wtfURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: gameURL) }

        try Data("set realmlist Logon.Example\n".utf8).write(to: gameURL.appendingPathComponent("realmlist.wtf"))
        try Data("SET realmList \"logon.example\"\n".utf8).write(to: wtfURL.appendingPathComponent("Config.wtf"))

        let report = RealmAuditService.audit(gameURL: gameURL)

        XCTAssertFalse(report.hasConflict)
        XCTAssertEqual(report.status, .aligned(realm: "Logon.Example"))
    }
}
