import XCTest
@testable import WoWSiliconSwift

final class CompanionTrialTests: XCTestCase {
    func testPlanKeepsOrderCommentsAndLegacyBytes() throws {
        let original = Data([35, 32, 233, 13, 10]) + Data("mods\\A.dll\r\nVanillaHelpers.dll # pinned\r\nB.dll".utf8)
        let planned = try CompanionTrial.planned(original)
        XCTAssertEqual(planned, original + Data("\r\nTortoiseCamera.dll\r\n".utf8))
        XCTAssertEqual(try CompanionTrial.planned(planned), planned)
        XCTAssertEqual(try CompanionTrial.entries(planned), ["mods/A.dll", "VanillaHelpers.dll", "B.dll", "TortoiseCamera.dll"])
    }

    func testAmbiguousAndUnsafeListsAreRejected() {
        for text in ["../bad.dll", "/bad.dll", "C:\\bad.dll", "a.dll\nmods/A.dll", "mods/VanillaHelpers.dll", "x\u{0}.dll"] {
            XCTAssertThrowsError(try CompanionTrial.planned(Data(text.utf8)), text)
        }
    }

    func testRestoreRejectsStaleListThenRestoresOriginalBytes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backup = try CompanionTrial.location(root, storage: root)
        try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let url = root.appendingPathComponent("dlls.txt")
        let before = Data("client.dll\r\n".utf8)
        let after = try CompanionTrial.planned(before)
        let saved = CompanionTrial.Snapshot(before: before, prepared: after)
        try JSONEncoder().encode(saved).write(to: backup)
        try Data("external.dll".utf8).write(to: url)
        XCTAssertThrowsError(try CompanionTrial.apply(root, restore: true, storage: root))
        XCTAssertEqual(try Data(contentsOf: url), Data("external.dll".utf8))
        try after.write(to: url)
        try CompanionTrial.apply(root, restore: true, storage: root)
        XCTAssertEqual(try Data(contentsOf: url), before)
        XCTAssertFalse(fm.fileExists(atPath: backup.path))
    }

    func testUnknownHelperDoesNotTouchList() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let list = root.appendingPathComponent("dlls.txt")
        try Data().write(to: list)
        for (name, _, _, _) in LoaderDiagnostics.pins {
            try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
        }
        XCTAssertThrowsError(try CompanionTrial.apply(root, restore: false, storage: root))
        XCTAssertEqual(try Data(contentsOf: list), Data())
        let backup = try CompanionTrial.location(root, storage: root)
        XCTAssertFalse(fm.fileExists(atPath: backup.path))
    }

    func testNineDLLOrderIsStableAndKeepsOtherEntries() throws {
        let header = Data([35, 32, 233, 13, 10])
        let original = header + Data("TortoiseCamera.dll # camera\r\nmods/other.dll\r\nNAMPOWER.DLL # first".utf8)
        let result = try CompanionTrial.planned(original, fullSet: true)
        let expected = ["NAMPOWER.DLL # first", "mods/other.dll", "SuperWoWhook.dll",
                        "UnitXP_SP3.dll", "VanillaHelpers.dll", "comfyatmos.dll",
                        "transmogfix.dll", "twow-voice-bridge.dll", "ClassicAPI.dll",
                        "TortoiseCamera.dll # camera", ""]
        XCTAssertEqual(result, header + Data(expected.joined(separator: "\r\n").utf8))
        XCTAssertEqual(try CompanionTrial.planned(result, fullSet: true), result)
    }

    func testNineDLLPlanPreservesCompleteListWithoutFinalNewline() throws {
        let original = Data(CompanionTrial.required.joined(separator: "\n").utf8)
        XCTAssertEqual(try CompanionTrial.planned(original, fullSet: true), original)
        XCTAssertEqual(try CompanionTrial.planned(Data(), fullSet: true), original + Data([10]))
    }

    func testNineDLLPlanRejectsAmbiguousPathsAndDuplicates() {
        for line in ["mods/UnitXP_SP3.dll", "nampower.dll\nNAMPOWER.dll", "a.dll\rb.dll"] {
            XCTAssertThrowsError(try CompanionTrial.planned(Data(line.utf8), fullSet: true))
        }
    }

    func testNineDLLRestoreFromReorderedSnapshot() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backup = try CompanionTrial.location(root, storage: root)
        try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let url = root.appendingPathComponent("dlls.txt")
        let before = Data("ClassicAPI.dll\nnampower.dll".utf8)
        let after = try CompanionTrial.planned(before, fullSet: true)
        let saved = CompanionTrial.Snapshot(before: before, prepared: after, fullSet: true)
        try JSONEncoder().encode(saved).write(to: backup)
        try after.write(to: url)
        try CompanionTrial.apply(root, restore: true, storage: root)
        XCTAssertEqual(try Data(contentsOf: url), before)
    }
}
