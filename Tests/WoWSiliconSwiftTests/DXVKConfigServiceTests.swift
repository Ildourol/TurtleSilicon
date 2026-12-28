import XCTest
@testable import WoWSiliconSwift

final class DXVKConfigServiceTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testSetCursorSizeMultiplierCreatesConfig() throws {
        let gameURL = try makeTemporaryDirectory()

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)

        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        let content = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertEqual(content, "d3d9.enlargeHardwareCursor = 4\n")
        XCTAssertEqual(DXVKConfigService.cursorSizeMultiplier(gamePath: gameURL.path), 4)
    }

    func testSetCursorSizeMultiplierUpdatesExistingLine() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        let mtld3dURL = gameURL.appendingPathComponent("mtld3d.conf")
        try """
        dxvk.enableAsync = True
          d3d9.enlargeHardwareCursor = 2
        d3d9.presentInterval = 1
        """.write(to: configURL, atomically: true, encoding: .utf8)
        try """
        # mtld3d configuration
        # cursor.scale = auto
        """.write(to: mtld3dURL, atomically: true, encoding: .utf8)

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)

        let content = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(content.contains("dxvk.enableAsync = True"))
        XCTAssertTrue(content.contains("d3d9.enlargeHardwareCursor = 4"))
        XCTAssertTrue(content.contains("d3d9.presentInterval = 1"))
        XCTAssertFalse(content.contains("d3d9.enlargeHardwareCursor = 2"))

        let mtld3dContent = try String(contentsOf: mtld3dURL, encoding: .utf8)
        XCTAssertTrue(mtld3dContent.contains("cursor.scale = 4"))
        XCTAssertFalse(mtld3dContent.contains("# cursor.scale = auto"))
    }

    func testSetCursorSizeMultiplierRemovesLineForDefaultSize() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        let mtld3dURL = gameURL.appendingPathComponent("mtld3d.conf")
        try """
        dxvk.enableAsync = True
        d3d9.enlargeHardwareCursor = 4
        d3d9.presentInterval = 1
        """.write(to: configURL, atomically: true, encoding: .utf8)
        try "cursor.scale = 4\n".write(to: mtld3dURL, atomically: true, encoding: .utf8)

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 1)

        let content = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertFalse(content.contains("d3d9.enlargeHardwareCursor"))
        XCTAssertTrue(content.contains("dxvk.enableAsync = True"))
        XCTAssertTrue(content.contains("d3d9.presentInterval = 1"))

        let mtld3dContent = try String(contentsOf: mtld3dURL, encoding: .utf8)
        XCTAssertEqual(mtld3dContent, "cursor.scale = 1\n")
    }

    func testCursorSizeMultiplierIgnoresCommentsAndPartialKeyMatches() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        try """
        # d3d9.enlargeHardwareCursor = 8
        ; d3d9.enlargeHardwareCursor = 6
        d3d9.enlargeHardwareCursorExtra = 5
        d3d9.enlargeHardwareCursor = 3
        """.write(to: configURL, atomically: true, encoding: .utf8)

        XCTAssertEqual(DXVKConfigService.cursorSizeMultiplier(gamePath: gameURL.path), 3)
    }

    func testSetCursorSizeMultiplierPreservesCommentsAndCRLFAcrossRepeatedSaves() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        let original = "# cursor settings\r\ndxvk.enableAsync = True\r\nd3d9.presentInterval = 1\r\n"
        try original.data(using: .utf8)!.write(to: configURL)

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)
        let afterSet = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(afterSet.contains("# cursor settings\r\n"))
        XCTAssertTrue(afterSet.contains("d3d9.enlargeHardwareCursor = 4\r\n"))
        XCTAssertFalse(afterSet.replacingOccurrences(of: "\r\n", with: "").contains("\n"))

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 1)
        let afterReset = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertEqual(afterReset, original)
    }

    func testSetCursorSizeMultiplierRefusesToOverwriteUnreadableConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        try FileManager.default.createDirectory(at: configURL, withIntermediateDirectories: true)

        XCTAssertThrowsError(try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 2)) { error in
            guard case DXVKConfigServiceError.readFailed = error else {
                return XCTFail("Expected readFailed, got \(error)")
            }
        }
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    func testSetCursorSizeMultiplierRollsBackDXVKWhenMtld3dUpdateFails() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        let mtld3dURL = gameURL.appendingPathComponent("mtld3d.conf")
        let original = "dxvk.enableAsync = True\n"
        try original.write(to: configURL, atomically: true, encoding: .utf8)
        // Directory standing in for mtld3d.conf forces the secondary write to fail.
        try FileManager.default.createDirectory(at: mtld3dURL, withIntermediateDirectories: true)

        XCTAssertThrowsError(try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 3))
        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), original)
    }

    func testSetCursorSizeMultiplierRejectsSymlinkedDXVKConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let externalConfig = externalURL.appendingPathComponent("dxvk.conf")
        let original = "d3d9.enlargeHardwareCursor = 2\n"
        try original.write(to: externalConfig, atomically: true, encoding: .utf8)

        let symlinkURL = gameURL.appendingPathComponent("dxvk.conf")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: externalConfig)

        XCTAssertNil(DXVKConfigService.cursorSizeMultiplier(gamePath: gameURL.path))
        XCTAssertThrowsError(try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)) { error in
            guard case DXVKConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertEqual(try String(contentsOf: externalConfig, encoding: .utf8), original)
    }

    func testSetCursorSizeMultiplierRejectsDanglingSymlinkedDXVKConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let missingTarget = externalURL.appendingPathComponent("missing-dxvk.conf")
        let symlinkURL = gameURL.appendingPathComponent("dxvk.conf")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: missingTarget)

        XCTAssertThrowsError(try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)) { error in
            guard case DXVKConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingTarget.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: symlinkURL.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeSymbolicLink)
    }

    func testSetCursorSizeMultiplierRejectsSymlinkedMtld3dConfig() throws {
        let gameURL = try makeTemporaryDirectory()
        let externalURL = try makeTemporaryDirectory()
        let externalMtld3d = externalURL.appendingPathComponent("mtld3d.conf")
        let original = "cursor.scale = 1\n"
        try original.write(to: externalMtld3d, atomically: true, encoding: .utf8)

        let symlinkURL = gameURL.appendingPathComponent("mtld3d.conf")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: externalMtld3d)

        XCTAssertThrowsError(try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 4)) { error in
            guard case DXVKConfigServiceError.writeFailed = error else {
                return XCTFail("Expected writeFailed, got \(error)")
            }
        }
        XCTAssertEqual(try String(contentsOf: externalMtld3d, encoding: .utf8), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameURL.appendingPathComponent("dxvk.conf").path))
    }

    func testRemoveCursorSizeLineFromCRLFWithoutTrailingNewlineDoesNotProduceDoubleCR() throws {
        let gameURL = try makeTemporaryDirectory()
        let configURL = gameURL.appendingPathComponent("dxvk.conf")
        try "dxvk.enableAsync = True\r\nd3d9.enlargeHardwareCursor = 4"
            .data(using: .utf8)!
            .write(to: configURL)

        try DXVKConfigService.setCursorSizeMultiplier(gamePath: gameURL.path, multiplier: 1)

        let result = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(result.contains("dxvk.enableAsync = True"))
        XCTAssertFalse(result.contains("enlargeHardwareCursor"))
        XCTAssertFalse(result.contains("\r\r\n"))
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WoWSiliconSwiftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
