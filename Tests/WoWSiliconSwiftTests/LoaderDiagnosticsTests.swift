import XCTest
@testable import WoWSiliconSwift

final class LoaderDiagnosticsTests: XCTestCase {
    func testRootCompanionsStayInPlaceAndCustomINIIsPrivate() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let list = root.appendingPathComponent("dlls.txt")
        let bytes = Data("TortoiseCamera.dll\nVanillaHelpers.dll\n".utf8)
        try bytes.write(to: list)
        for name in ["TortoiseCamera.dll", "VanillaHelpers.dll"] {
            try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
        }
        XCTAssertTrue(LoaderDiagnostics.companionSummary(in: root).contains { $0.contains("not found beside") })
        try Data("private-setting".utf8).write(to: root.appendingPathComponent("TortoiseCamera.ini"))
        try PatchService.normalizeRootDllMods(in: root)
        XCTAssertEqual(try Data(contentsOf: list), bytes)
        let lines = LoaderDiagnostics.companionSummary(in: root)
        XCTAssertEqual(lines, ["VanillaHelpers.dll: unrecognized build", "TortoiseCamera.dll: unrecognized build",
                               "TortoiseCamera.ini: custom or unknown preset"])
    }

    func testDetectsBOMDuplicatesUnsafePathsAndVanillaHelpersFEXBlocker() throws {
        let gameURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseLoaderDiag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: gameURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: gameURL) }

        try Data("dll".utf8).write(to: gameURL.appendingPathComponent("nampower.dll"))
        try Data("exe".utf8).write(to: gameURL.appendingPathComponent("VanillaFixes.exe"))
        let content = "# Comment\r\nnampower.dll\r\nNAMPOWER.DLL\r\n../evil.dll\r\nVanillaHelpers.dll\r\nmissing.dll\r\n"
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(content.utf8))
        let dllsURL = gameURL.appendingPathComponent("dlls.txt")
        try data.write(to: dllsURL)

        let report = LoaderDiagnostics.inspect(gameURL: gameURL, isARM64FEX: true)

        XCTAssertTrue(report.hasBOM)
        XCTAssertTrue(report.hasVanillaFixesExe)
        XCTAssertFalse(report.hasVfPatcherDLL)
        XCTAssertTrue(report.hasVanillaHelpersListed)
        XCTAssertEqual(report.commentedEntries, ["# Comment"])
        XCTAssertEqual(report.duplicateEntries.count, 1)
        XCTAssertEqual(report.unsafeEntries.count, 1)
        XCTAssertEqual(report.missingListedEntries.map(\.normalizedPath), ["vanillahelpers.dll", "missing.dll"])
        XCTAssertTrue(report.warnings.contains(where: { $0.contains("BOM") }))
        XCTAssertTrue(report.warnings.contains(where: { $0.contains("VanillaHelpers.dll") }))
        XCTAssertTrue(report.warnings.contains(where: { $0.contains("VanillaFixes") }))
        // Confirm strictly read-only.
        XCTAssertEqual(try Data(contentsOf: dllsURL), data)
    }

    func testCleanClientReportsNoWarnings() throws {
        let gameURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseLoaderDiagClean-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: gameURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: gameURL) }

        try Data("dll".utf8).write(to: gameURL.appendingPathComponent("twdiscord.dll"))
        try Data("twdiscord.dll\n".utf8).write(to: gameURL.appendingPathComponent("dlls.txt"))

        let report = LoaderDiagnostics.inspect(gameURL: gameURL, isARM64FEX: true)

        XCTAssertFalse(report.hasBOM)
        XCTAssertFalse(report.hasVanillaHelpersListed)
        XCTAssertTrue(report.warnings.isEmpty)
        XCTAssertEqual(report.entries.count, 1)
        XCTAssertTrue(report.entries[0].fileExists)
    }
}
