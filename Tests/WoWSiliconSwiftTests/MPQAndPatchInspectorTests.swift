import XCTest
@testable import WoWSiliconSwift

final class MPQAndPatchInspectorTests: XCTestCase {
    func testParseValidMPQV1Header() {
        var bytes = Data(repeating: 0, count: 64)
        bytes[0] = 0x4D; bytes[1] = 0x50; bytes[2] = 0x51; bytes[3] = 0x1A // "MPQ\x1A"
        bytes[4] = 0x20 // headerSize = 32
        bytes[8] = 0x00; bytes[9] = 0x04 // archiveSize = 1024
        bytes[12] = 0x00 // formatVersion = 0 (v1)
        bytes[14] = 0x03 // sectorSizeShift = 3
        bytes[24] = 0x10 // hashTableEntries = 16
        bytes[28] = 0x08 // blockTableEntries = 8

        let info = MPQAndPatchInspector.parseMPQHeaderBytes(filename: "patch.mpq", fileSizeBytes: 1024, data: bytes)
        XCTAssertTrue(info.isValidHeader)
        XCTAssertFalse(info.isUserDataHeader)
        XCTAssertEqual(info.formatVersion, 0)
        XCTAssertEqual(info.headerSize, 32)
        XCTAssertEqual(info.archiveSize, 1024)
        XCTAssertEqual(info.sectorSizeShift, 3)
        XCTAssertEqual(info.hashTableEntries, 16)
        XCTAssertEqual(info.blockTableEntries, 8)
    }

    func testParseTruncatedAndInvalidMPQRejected() {
        let shortInfo = MPQAndPatchInspector.parseMPQHeaderBytes(filename: "bad.mpq", fileSizeBytes: 10, data: Data(repeating: 0, count: 10))
        XCTAssertFalse(shortInfo.isValidHeader)
        XCTAssertNotNil(shortInfo.errorMessage)

        var badMagic = Data(repeating: 0, count: 32)
        badMagic[0] = 0x58
        let invalid = MPQAndPatchInspector.parseMPQHeaderBytes(filename: "bad.mpq", fileSizeBytes: 32, data: badMagic)
        XCTAssertFalse(invalid.isValidHeader)
        XCTAssertEqual(invalid.errorMessage, "Invalid MPQ magic")
    }

    func testInspectIsReadOnlyAndDoesNotModifyClient() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mpq-inspect-\(UUID().uuidString)")
        let dataDir = root.appendingPathComponent("Data", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let mpqURL = dataDir.appendingPathComponent("test.mpq")
        var header = Data(repeating: 0, count: 32)
        header[0] = 0x4D; header[1] = 0x50; header[2] = 0x51; header[3] = 0x1A
        header[4] = 0x20
        try header.write(to: mpqURL)

        let version = GameVersion(
            id: "test",
            displayName: "Test",
            wowVersion: "1.12.1",
            gamePath: root.path,
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )
        let report = MPQAndPatchInspector.inspect(version: version, isARM64FEX: false)
        XCTAssertTrue(report.isReadOnly)
        XCTAssertEqual(report.mpqArchives.count, 1)
        XCTAssertTrue(report.mpqArchives[0].isValidHeader)
        XCTAssertEqual(try Data(contentsOf: mpqURL), header)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("mods").path))
    }
}
