import XCTest
import CryptoKit
@testable import WoWSiliconSwift

final class WowTurboServiceTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testDefaultProfilesAllowManualEnableAndNeverAutoEnable() {
        XCTAssertFalse(WowTurboService.knownClientProfiles.isEmpty)
        for profile in WowTurboService.knownClientProfiles {
            XCTAssertFalse(profile.status.allowsAutoEnable)
            XCTAssertTrue(profile.status.allowsManualEnable)
        }
        let p7979 = WowTurboService.knownClientProfiles.first { $0.sha256.hasPrefix("4cbd65eb") }
        XCTAssertEqual(p7979?.status, .signatureMatchedPendingRuntime)
        XCTAssertEqual(p7979?.matchedSignatures, 444)
        XCTAssertEqual(p7979?.totalSignatures, 444)
    }

    func testInspectUnknownClientFailsClosedWithoutCreatingModsDir() throws {
        let gameDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        try Data("unknown-exe".utf8).write(to: exeURL)

        let report = WowTurboService.inspect(gameURL: gameDir, executableURL: exeURL)
        XCTAssertEqual(report.compatibility, .unsupported)
        XCTAssertFalse(report.installed)
        XCTAssertFalse(report.canEnableSafely)
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("mods").path))
        XCTAssertTrue(report.formattedSummary().contains("wow_translate is intentionally excluded"))
    }

    func testValidatePE32I386DLLAcceptsValidHeaderAndRejectsNonI386() {
        var valid = Data(repeating: 0, count: 0x80)
        valid[0] = 0x4D; valid[1] = 0x5A // MZ
        valid[0x3C] = 0x40               // e_lfanew = 0x40
        valid[0x40] = 0x50; valid[0x41] = 0x45 // PE\0\0
        valid[0x44] = 0x4C; valid[0x45] = 0x01 // MACHINE_I386
        valid[0x56] = 0x00; valid[0x57] = 0x20 // IMAGE_FILE_DLL
        valid[0x58] = 0x0B; valid[0x59] = 0x01 // PE32 magic
        XCTAssertTrue(WowTurboService.validatePE32I386DLL(valid))

        var x64 = valid
        x64[0x44] = 0x64; x64[0x45] = 0x86 // AMD64
        x64[0x58] = 0x0B; x64[0x59] = 0x02 // PE32+
        XCTAssertFalse(WowTurboService.validatePE32I386DLL(x64))

        var exeNotDll = valid
        exeNotDll[0x57] = 0x00
        XCTAssertFalse(WowTurboService.validatePE32I386DLL(exeNotDll))

        XCTAssertFalse(WowTurboService.validatePE32I386DLL(Data("not-a-pe".utf8)))
    }

    func testConflictChecksPreserveVanillaHelpersAndFlagOverlaps() {
        let active = [
            "nampower.dll",
            "SuperWoWhook.dll",
            "UnitXP_SP3.dll",
            "VanillaHelpers.dll",
            "comfyatmos.dll",
            "transmogfix.dll",
            "twow-voice-bridge.dll",
            "ClassicAPI.dll",
            "TortoiseCamera.dll",
            "mods/wow_turbo.dll",
        ]
        let (findings, isLast, dupCount) = WowTurboService.evaluateConflicts(activeEntries: active)
        XCTAssertTrue(isLast)
        XCTAssertEqual(dupCount, 1)
        XCTAssertTrue(findings.contains { $0.dllName == "UnitXP_SP3.dll" && $0.severity == .warning })
        XCTAssertTrue(findings.contains { $0.dllName == "transmogfix.dll" && $0.severity == .warning })
        XCTAssertTrue(findings.contains { $0.dllName == "VanillaHelpers.dll" && $0.severity == .warning && $0.message.contains("never disabled") })
        XCTAssertTrue(findings.contains { $0.dllName == "SuperWoWhook.dll" && $0.severity == .informational })
        XCTAssertTrue(findings.contains { $0.dllName == "nampower.dll" && $0.severity == .informational })

        let wrongOrder = WowTurboService.evaluateConflicts(activeEntries: ["mods/wow_turbo.dll", "SuperWoWhook.dll"])
        XCTAssertFalse(wrongOrder.isLoadedLast)
        XCTAssertTrue(wrongOrder.findings.contains { $0.severity == .loadOrder })
    }

    func testInstallDisabledEnableDisableAndRollbackPreserveExactBytes() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        let exeData = Data("synthetic-verified-exe".utf8)
        try exeData.write(to: exeURL)

        let dllData = makeSyntheticPE32DLL(payload: "turbo-fixture")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try dllData.write(to: sourceDLL)
        let dllSHA = sha256(dllData)

        let originalDlls = Data([0xef, 0xbb, 0xbf]) + Data("# header\r\nSuperWoWhook.dll # keep\r\n\r\n".utf8)
        let dllsURL = gameDir.appendingPathComponent("dlls.txt")
        try originalDlls.write(to: dllsURL)

        let verifiedProfile = WowTurboService.ClientProfile(
            id: "test-verified",
            executableBytes: Int64(exeData.count),
            sha256: sha256(exeData),
            status: .runtimeVerified,
            matchedSignatures: 444,
            totalSignatures: 444,
            note: "Synthetic verified profile"
        )

        // Install leaves dlls.txt completely untouched (disabled by default).
        _ = try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: dllSHA,
            into: gameDir,
            executableURL: exeURL,
            profiles: [verifiedProfile],
            backupBase: backupBase
        )
        XCTAssertEqual(try Data(contentsOf: dllsURL), originalDlls)
        XCTAssertTrue(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("mods/wow_turbo.dll").path))

        // Enable appends mods/wow_turbo.dll LAST while preserving BOM/CRLF/comments.
        try WowTurboService.enable(
            in: gameDir,
            executableURL: exeURL,
            profiles: [verifiedProfile],
            backupBase: backupBase
        )
        let enabledText = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(enabledText.contains("SuperWoWhook.dll # keep\r\n\r\nmods/wow_turbo.dll\r\n"))

        // Disable restores exact original content bytes.
        try WowTurboService.disable(in: gameDir)
        XCTAssertEqual(try Data(contentsOf: dllsURL), originalDlls)

        // Rollback removes owned DLL and restores original dlls.txt.
        try WowTurboService.rollback(in: gameDir, backupBase: backupBase)
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("mods/wow_turbo.dll").path))
        XCTAssertEqual(try Data(contentsOf: dllsURL), originalDlls)
    }

    func testRollbackRefusesExternallyModifiedBinary() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        try Data("exe".utf8).write(to: exeURL)
        let dllData = makeSyntheticPE32DLL(payload: "orig")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try dllData.write(to: sourceDLL)

        _ = try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: sha256(dllData),
            into: gameDir,
            executableURL: exeURL,
            profiles: [],
            backupBase: backupBase
        )
        // Simulate user replacing wow_turbo.dll externally.
        try makeSyntheticPE32DLL(payload: "modified").write(to: gameDir.appendingPathComponent("mods/wow_turbo.dll"))
        XCTAssertThrowsError(try WowTurboService.rollback(in: gameDir, backupBase: backupBase))
    }

    func testInstallRefusesUnrecognizedUserOwnedBinaryAndBadSHA() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        try Data("exe".utf8).write(to: exeURL)
        let modsDir = gameDir.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsDir, withIntermediateDirectories: true)
        try makeSyntheticPE32DLL(payload: "user-owned").write(to: modsDir.appendingPathComponent("wow_turbo.dll"))

        let candidate = makeSyntheticPE32DLL(payload: "candidate")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try candidate.write(to: sourceDLL)

        XCTAssertThrowsError(try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: "0000000000000000000000000000000000000000000000000000000000000000",
            into: gameDir,
            executableURL: exeURL,
            backupBase: backupBase
        ))
        XCTAssertThrowsError(try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: sha256(candidate),
            into: gameDir,
            executableURL: exeURL,
            backupBase: backupBase
        ))
    }

    func testEnableAllowsActiveUnitXPOverlapAndAppendsLast() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        let exeData = Data("exe-overlap".utf8)
        try exeData.write(to: exeURL)
        try Data("UnitXP_SP3.dll\n".utf8).write(to: gameDir.appendingPathComponent("dlls.txt"))
        let dllData = makeSyntheticPE32DLL(payload: "turbo")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try dllData.write(to: sourceDLL)

        let verified = WowTurboService.ClientProfile(
            id: "test-verified",
            executableBytes: Int64(exeData.count),
            sha256: sha256(exeData),
            status: .runtimeVerified,
            matchedSignatures: 444,
            totalSignatures: 444,
            note: "ok"
        )
        _ = try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: sha256(dllData),
            into: gameDir,
            executableURL: exeURL,
            profiles: [verified],
            backupBase: backupBase
        )
        XCTAssertNoThrow(try WowTurboService.enable(
            in: gameDir,
            executableURL: exeURL,
            profiles: [verified],
            backupBase: backupBase
        ))
        // Original UnitXP_SP3.dll line must stay preserved before mods/wow_turbo.dll.
        XCTAssertEqual(try Data(contentsOf: gameDir.appendingPathComponent("dlls.txt")), Data("UnitXP_SP3.dll\nmods/wow_turbo.dll\n".utf8))
    }

    func testModServiceAllowsGenericSingleFileInstallForWowTurbo() throws {
        let gameDir = try makeTempDir()
        let sourceDLL = gameDir.appendingPathComponent("wow_turbo.dll")
        try makeSyntheticPE32DLL(payload: "turbo").write(to: sourceDLL)
        let version = GameVersion(
            id: "test",
            displayName: "Test",
            wowVersion: "1.12.1",
            gamePath: gameDir.path,
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )
        XCTAssertNoThrow(try ModService.installMod(from: sourceDLL, version: version, supportsDLL: true))
    }

    func testDisableOverlappingDLLsPreservesVanillaHelpersAndFormatting() throws {
        let gameDir = try makeTempDir()
        let dllsURL = gameDir.appendingPathComponent("dlls.txt")
        let original = Data([0xef, 0xbb, 0xbf]) + Data("# keep\r\nVanillaHelpers.dll\r\nUnitXP_SP3.dll\r\ntransmogfix.dll\r\nmods/wow_turbo.dll\r\n".utf8)
        try original.write(to: dllsURL)

        let removed = try WowTurboService.disableOverlappingDLLs(in: gameDir)
        XCTAssertEqual(removed, ["unitxp_sp3.dll", "transmogfix.dll"])
        let updated = String(decoding: try Data(contentsOf: dllsURL), as: UTF8.self)
        XCTAssertTrue(updated.contains("# keep"))
        XCTAssertTrue(updated.contains("VanillaHelpers.dll"))
        XCTAssertTrue(updated.contains("mods/wow_turbo.dll"))
        XCTAssertFalse(updated.contains("UnitXP_SP3.dll"))
        XCTAssertFalse(updated.contains("transmogfix.dll"))
    }

    func testRollbackRemovesCreatedDllsTxtWhenAbsentBeforeInstall() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        let exeData = Data("exe-no-dlls-txt".utf8)
        try exeData.write(to: exeURL)
        let dllData = makeSyntheticPE32DLL(payload: "turbo")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try dllData.write(to: sourceDLL)
        let verified = WowTurboService.ClientProfile(
            id: "test-verified",
            executableBytes: Int64(exeData.count),
            sha256: sha256(exeData),
            status: .runtimeVerified,
            matchedSignatures: 444,
            totalSignatures: 444,
            note: "ok"
        )
        _ = try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: sha256(dllData),
            into: gameDir,
            executableURL: exeURL,
            profiles: [verified],
            backupBase: backupBase
        )
        try WowTurboService.enable(in: gameDir, executableURL: exeURL, profiles: [verified], backupBase: backupBase)
        XCTAssertTrue(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("dlls.txt").path))

        try WowTurboService.rollback(in: gameDir, backupBase: backupBase)
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("dlls.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: gameDir.appendingPathComponent("mods/wow_turbo.dll").path))
    }

    func testEnableRejectsRootOnlyAndUnverifiedSHADLLs() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        let exeData = Data("exe-unverified".utf8)
        try exeData.write(to: exeURL)
        let verified = WowTurboService.ClientProfile(
            id: "test-verified",
            executableBytes: Int64(exeData.count),
            sha256: sha256(exeData),
            status: .runtimeVerified,
            matchedSignatures: 444,
            totalSignatures: 444,
            note: "ok"
        )
        // Root-only wow_turbo.dll rejected because enable writes mods/wow_turbo.dll.
        try makeSyntheticPE32DLL(payload: "root-only").write(to: gameDir.appendingPathComponent("wow_turbo.dll"))
        XCTAssertThrowsError(try WowTurboService.enable(in: gameDir, executableURL: exeURL, profiles: [verified], backupBase: backupBase))

        // After commit 35bb594 (all DLLs unblocked), an installed mods/wow_turbo.dll can be enabled directly.
        let modsDir = gameDir.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsDir, withIntermediateDirectories: true)
        try makeSyntheticPE32DLL(payload: "unknown").write(to: modsDir.appendingPathComponent("wow_turbo.dll"))
        XCTAssertNoThrow(try WowTurboService.enable(in: gameDir, executableURL: exeURL, profiles: [verified], backupBase: backupBase))
        let dllsText = try String(contentsOf: gameDir.appendingPathComponent("dlls.txt"), encoding: .utf8)
        XCTAssertTrue(dllsText.contains("mods/wow_turbo.dll"))
    }

    func testRollbackRejectsSwappedClientAndLexaraNameRecognized() throws {
        let gameDir = try makeTempDir()
        let backupBase = try makeTempDir()
        let sourceDir = try makeTempDir()
        let exeURL = gameDir.appendingPathComponent("WoW.exe")
        try Data("orig-exe".utf8).write(to: exeURL)
        let dllData = makeSyntheticPE32DLL(payload: "turbo")
        let sourceDLL = sourceDir.appendingPathComponent("wow_turbo.dll")
        try dllData.write(to: sourceDLL)

        _ = try WowTurboService.installDisabled(
            from: sourceDLL,
            expectedSHA256: sha256(dllData),
            into: gameDir,
            executableURL: exeURL,
            profiles: [],
            backupBase: backupBase
        )
        try Data("swapped-exe".utf8).write(to: exeURL)
        XCTAssertThrowsError(try WowTurboService.rollback(in: gameDir, backupBase: backupBase))

        let (findings, _, _) = WowTurboService.evaluateConflicts(activeEntries: ["Lexara.dll"])
        XCTAssertTrue(findings.contains { $0.dllName == "companion-dlls" })
    }

    func testUpsertLastEntryPreservesInlineCommentAndNonZeroBasedPESlice() {
        let alreadyLast = Data("SuperWoWhook.dll\r\nmods/wow_turbo.dll # note".utf8)
        XCTAssertEqual(WowTurboService.upsertLastEntry(alreadyLast, entry: "mods/wow_turbo.dll"), alreadyLast)

        let padded = Data([0xAA, 0xBB]) + makeSyntheticPE32DLL(payload: "sliced")
        let slice = padded[2...]
        XCTAssertNotEqual(slice.startIndex, 0)
        XCTAssertTrue(WowTurboService.validatePE32I386DLL(slice))
    }

    private func makeSyntheticPE32DLL(payload: String) -> Data {
        var data = Data(repeating: 0, count: 0x80)
        data[0] = 0x4D; data[1] = 0x5A
        data[0x3C] = 0x40
        data[0x40] = 0x50; data[0x41] = 0x45
        data[0x44] = 0x4C; data[0x45] = 0x01
        data[0x56] = 0x00; data[0x57] = 0x20
        data[0x58] = 0x0B; data[0x59] = 0x01
        data.append(Data(payload.utf8))
        return data
    }

    private func sha256(_ data: Data) -> String {
        var hasher = CryptoKit.SHA256()
        hasher.update(data: data)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WowTurboTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
