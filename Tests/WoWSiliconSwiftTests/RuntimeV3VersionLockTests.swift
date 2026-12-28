import CryptoKit
import XCTest
@testable import WoWSiliconSwift

final class RuntimeV3VersionLockTests: XCTestCase {
    private func loadRepoManifest(named filename: String) throws -> RuntimeReleaseManifest {
        let testFile = URL(fileURLWithPath: #filePath)
        let repoRoot = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repoRoot
            .appendingPathComponent("Packaging/RuntimeManifests", isDirectory: true)
            .appendingPathComponent(filename, isDirectory: false)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(RuntimeReleaseManifest.self, from: data)
    }

    func testBothManifestsMatchStandardRuntimeDescriptorsExactly() throws {
        let fexManifest = try loadRepoManifest(named: "fex-preview-3.3.0-r18.json")
        let rosettaManifest = try loadRepoManifest(named: "rosetta-v3.2.2-r17.json")

        XCTAssertTrue(
            FEXRuntimeProvider().validateManifestParity(fexManifest).isEmpty,
            "FEX manifest must match StandardRuntime.fex 1:1"
        )
        XCTAssertTrue(
            RosettaRuntimeProvider().validateManifestParity(rosettaManifest).isEmpty,
            "Rosetta manifest must match StandardRuntime.rosetta 1:1"
        )
        XCTAssertFalse(fexManifest.pinnedSymlinkTargets?.isEmpty ?? true)
        XCTAssertFalse(rosettaManifest.pinnedSymlinkTargets?.isEmpty ?? true)
        XCTAssertEqual(fexManifest.extractedWineRegularBytes, 569_826_716)
        XCTAssertEqual(fexManifest.extractedWineSymlinkBytes, 127)
        XCTAssertEqual(rosettaManifest.extractedWineRegularBytes, 407_600_761)
        XCTAssertEqual(rosettaManifest.extractedPatchingBytes, 19_132_099)
    }

    func testWrongManifestVersionAndCrossRuntimeManifestAreRejected() throws {
        let fexManifest = try loadRepoManifest(named: "fex-preview-3.3.0-r18.json")
        let rosettaManifest = try loadRepoManifest(named: "rosetta-v3.2.2-r17.json")

        // Cross-runtime manifest must fail parity.
        XCTAssertFalse(FEXRuntimeProvider().validateManifestParity(rosettaManifest).isEmpty)
        XCTAssertFalse(RosettaRuntimeProvider().validateManifestParity(fexManifest).isEmpty)

        // Mutated runtimeRevision must fail parity.
        let testFile = URL(fileURLWithPath: #filePath)
        let url = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Packaging/RuntimeManifests/fex-preview-3.3.0-r18.json")
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        raw["runtimeRevision"] = 99
        let mutatedData = try JSONSerialization.data(withJSONObject: raw)
        let mutated = try JSONDecoder().decode(RuntimeReleaseManifest.self, from: mutatedData)
        XCTAssertTrue(
            FEXRuntimeProvider().validateManifestParity(mutated).contains("runtimeRevision mismatch")
        )
    }

    func testInstalledEquivalenceDetectsHashExecuteAndSymlinkDrift() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("v3-equiv-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let dirA = tempRoot.appendingPathComponent("a", isDirectory: true)
        let dirB = tempRoot.appendingPathComponent("b", isDirectory: true)

        let payload = Data("fake-binary".utf8)
        let payloadHash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let descriptor = StandardRuntime.RuntimeDescriptor(
            schemaVersion: 2,
            id: "synthetic-test-r1",
            displayName: "Synthetic",
            engine: .fex,
            releaseTag: "test",
            url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/test/test.zip")!,
            sha256: payloadHash,
            bytes: Int64(payload.count),
            runtimeRevision: 1,
            wineVersion: "11.13",
            wineCommit: "37540b5d94ac1c86e2599ef55d7f3a15e3237ce8",
            fexCommit: "e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6",
            mtld3dVersion: "v0.13.0",
            minimumMacOSVersion: "26.5",
            architecture: .arm64,
            archiveFormat: .zip,
            lockFileRelativePath: "share/wowsilicon/runtime-lock.json",
            arm64LockFileRelativePath: nil,
            requiredWineDirectories: [],
            requiredWineFiles: [
                StandardRuntime.FilePin(relativePath: "bin/wine", sha256: payloadHash, isExecutable: true)
            ],
            requiredPatchingFiles: [],
            optionalX87Files: [],
            forbiddenPatchingEntries: ["winerosetta"],
            pinnedSymlinkTargets: ["bin/winecfg": "wine"]
        )

        for root in [dirA, dirB] {
            let binDir = root.appendingPathComponent("Wine/bin", isDirectory: true)
            try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
            let wineFile = binDir.appendingPathComponent("wine")
            try payload.write(to: wineFile)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wineFile.path)
            try fm.createSymbolicLink(
                atPath: binDir.appendingPathComponent("winecfg").path,
                withDestinationPath: "wine"
            )
            try fm.createDirectory(at: root.appendingPathComponent("Patching", isDirectory: true), withIntermediateDirectories: true)
        }

        // Identical trees must be equivalent.
        let matching = StandardRuntime.verifyInstalledEquivalence(first: dirA, second: dirB, descriptor: descriptor)
        XCTAssertTrue(matching.isEquivalent, matching.mismatches.joined(separator: "; "))

        // Execute bit drift must be detected.
        let wineB = dirB.appendingPathComponent("Wine/bin/wine")
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: wineB.path)
        let execMismatch = StandardRuntime.verifyInstalledEquivalence(first: dirA, second: dirB, descriptor: descriptor)
        XCTAssertFalse(execMismatch.isEquivalent)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wineB.path)

        // Hash drift must be detected.
        try Data("tampered".utf8).write(to: wineB)
        let hashMismatch = StandardRuntime.verifyInstalledEquivalence(first: dirA, second: dirB, descriptor: descriptor)
        XCTAssertFalse(hashMismatch.isEquivalent)
        try payload.write(to: wineB)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wineB.path)

        // Symlink target drift must be detected.
        let linkB = dirB.appendingPathComponent("Wine/bin/winecfg")
        try fm.removeItem(at: linkB)
        try fm.createSymbolicLink(atPath: linkB.path, withDestinationPath: "wineserver")
        let linkMismatch = StandardRuntime.verifyInstalledEquivalence(first: dirA, second: dirB, descriptor: descriptor)
        XCTAssertFalse(linkMismatch.isEquivalent)
    }

    func testLifecycleTransitionsAndFailureClassification() {
        XCTAssertTrue(RuntimeLifecycleState.notInstalled.canTransition(to: .verifyingArchive))
        XCTAssertTrue(RuntimeLifecycleState.active.canTransition(to: .verifyingArchive))
        XCTAssertTrue(RuntimeLifecycleState.ready.canTransition(to: .installed))
        XCTAssertFalse(RuntimeLifecycleState.downloading.canTransition(to: .active))

        XCTAssertEqual(
            UniversalRuntimeManager.classifyFailure(RuntimeDownloaderError.checksumMismatch(expected: "a", actual: "b")),
            .invalidRuntime
        )
        XCTAssertEqual(
            UniversalRuntimeManager.classifyFailure(RuntimeArchiveExtractorError.unsafeArchiveEntry("escape")),
            .invalidRuntime
        )
        XCTAssertEqual(
            UniversalRuntimeManager.classifyFailure(RuntimeArchiveExtractorError.archiveMissing("/tmp/x.zip")),
            .missingRuntime
        )
    }

    func testLegacyMigrationRemainsDisabledAndPinnedSymlinksStayRelative() {
        XCTAssertFalse(AppIdentity.legacyMigrationEnabled)
        for (_, target) in StandardRuntime.fex.pinnedSymlinkTargets {
            XCTAssertFalse(target.hasPrefix("/"))
            XCTAssertFalse(target.contains("\\"))
        }
        for (_, target) in StandardRuntime.rosetta.pinnedSymlinkTargets {
            XCTAssertFalse(target.hasPrefix("/"))
            XCTAssertFalse(target.contains("\\"))
        }
    }
}
