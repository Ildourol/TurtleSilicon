import CryptoKit
import Foundation
import XCTest
@testable import WoWSiliconSwift

final class StandardRuntimeTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    // MARK: - Manifest & Isolation

    func testAuthoritativeManifestPinsRosettaV322AndFEXPreview330() throws {
        let rosetta = StandardRuntime.rosetta
        XCTAssertEqual(rosetta.schemaVersion, 1)
        XCTAssertEqual(rosetta.id, "rosetta-v3.2.2-r17")
        XCTAssertEqual(rosetta.engine, .rosetta)
        XCTAssertEqual(rosetta.architecture, .x86_64)
        XCTAssertEqual(rosetta.archiveFormat, .dmg)
        XCTAssertEqual(rosetta.releaseTag, "v3.2.2")
        XCTAssertEqual(rosetta.runtimeRevision, 17)
        XCTAssertEqual(rosetta.mtld3dVersion, "v0.7.0")
        XCTAssertEqual(
            rosetta.url.absoluteString,
            "https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg"
        )
        XCTAssertEqual(rosetta.sha256, "53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c")
        XCTAssertEqual(rosetta.bytes, 160_097_681)
        XCTAssertEqual(rosetta.url.scheme, "https")

        let fex = StandardRuntime.fex
        XCTAssertEqual(fex.schemaVersion, 1)
        XCTAssertEqual(fex.id, "fex-preview-3.3.0-r18")
        XCTAssertEqual(fex.engine, .fex)
        XCTAssertEqual(fex.architecture, .arm64)
        XCTAssertEqual(fex.archiveFormat, .zip)
        XCTAssertEqual(fex.releaseTag, "Preview3.3.0")
        XCTAssertEqual(fex.runtimeRevision, 18)
        XCTAssertEqual(fex.mtld3dVersion, "v0.13.0")
        XCTAssertEqual(fex.minimumMacOSVersion, "26.5")
        XCTAssertEqual(
            fex.url.absoluteString,
            "https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip"
        )
        XCTAssertEqual(fex.sha256, "b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a")
        XCTAssertEqual(fex.bytes, 199_199_827)
        XCTAssertEqual(fex.url.scheme, "https")

        // Round-trip Codable manifest serialization.
        let encoded = try JSONEncoder().encode(StandardRuntime.manifest)
        let decoded = try JSONDecoder().decode([StandardRuntime.RuntimeDescriptor].self, from: encoded)
        XCTAssertEqual(decoded, StandardRuntime.manifest)
        XCTAssertEqual(StandardRuntime.descriptor(id: rosetta.id), rosetta)
        XCTAssertEqual(StandardRuntime.descriptor(id: fex.id), fex)
        XCTAssertNil(StandardRuntime.descriptor(id: "unknown-runtime"))
    }

    func testStorageRootsStayInsideTortoiseSiliconModSupportDirectory() {
        XCTAssertTrue(StandardRuntime.stagingRoot.path.contains("/\(AppIdentity.supportDirectoryName)/Runtimes/staging"))
        XCTAssertTrue(StandardRuntime.installedRoot.path.contains("/\(AppIdentity.supportDirectoryName)/Runtimes/rosetta-v3.2.2-r17/current"))
        XCTAssertFalse(StandardRuntime.installedRoot.path.contains("/WoWSilicon/"))
        XCTAssertFalse(StandardRuntime.installedRoot.path.contains("/TurtleSilicon/"))
    }

    func testStandardRuntimeHasNoCircularReferenceToBundledWineRuntime() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/WoWSiliconSwift/Services/StandardRuntime.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        XCTAssertFalse(source.contains("BundledWineRuntime"))
    }

    func testRosettaPatchingPinsMatchCheckedInResources() throws {
        let patchingRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/WoWSiliconSwift/Resources/Patching", isDirectory: true)
        guard FileManager.default.fileExists(atPath: patchingRoot.path) else {
            throw XCTSkip("Resources/Patching not available relative to test file.")
        }

        for pin in StandardRuntime.rosetta.requiredPatchingFiles + StandardRuntime.rosetta.optionalX87Files {
            let fileURL = patchingRoot.appendingPathComponent(pin.relativePath)
            let data = try Data(contentsOf: fileURL)
            XCTAssertEqual(Int64(data.count), pin.bytes, "Byte size mismatch for \(pin.relativePath)")
            XCTAssertEqual(sha256Hex(data), pin.sha256, "SHA-256 mismatch for \(pin.relativePath)")
        }
    }

    // MARK: - Mach-O Parsing

    func testMachOParserRecognizesThinAndFatSlicesAndRejectsSpoofedHeaders() throws {
        let dir = try makeTempDir()

        let thinX86 = dir.appendingPathComponent("thin_x86_64")
        try makeMachO64(cpuType: 0x01000007, bigEndian: false).write(to: thinX86)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: thinX86), [.x86_64])

        let thinARM = dir.appendingPathComponent("thin_arm64")
        try makeMachO64(cpuType: 0x0100000c, bigEndian: true).write(to: thinARM)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: thinARM), [.arm64])

        let thinI386 = dir.appendingPathComponent("thin_i386")
        var i386Bytes: [UInt8] = [0xCE, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x00]
        i386Bytes.append(contentsOf: repeatElement(0, count: 24))
        try Data(i386Bytes).write(to: thinI386)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: thinI386), [])

        let fatUniversal = dir.appendingPathComponent("universal")
        try makeFatMachO(cpuTypes: [0x01000007, 0x0100000c]).write(to: fatUniversal)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: fatUniversal), [.x86_64, .arm64])

        // Java .class-like magic without valid Mach-O slice must be rejected.
        let fakeClass = dir.appendingPathComponent("Fake.class")
        try Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x3D] + Array(repeating: 0, count: 64)).write(to: fakeClass)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: fakeClass), [])

        // Truncated file.
        let truncated = dir.appendingPathComponent("truncated")
        try Data([0xCF, 0xFA, 0xED]).write(to: truncated)
        XCTAssertEqual(try StandardRuntime.parseMachOArchitectures(at: truncated), [])
    }

    // MARK: - Transactional Activate, Rollback & Uninstall

    func testTransactionalActivateRollbackAndUninstallLifecycle() throws {
        let storage = try makeTempDir()
        let stage1 = try makeTempDir()
        let stage2 = try makeTempDir()

        let d1 = try populateSyntheticStage(at: stage1, marker: "v1")
        let d2 = try populateSyntheticStage(at: stage2, marker: "v2")
        XCTAssertEqual(d1.id, d2.id)

        XCTAssertFalse(StandardRuntime.isInstalled(descriptor: d1, storageBase: storage))
        XCTAssertFalse(StandardRuntime.hasRollback(descriptor: d1, storageBase: storage))

        // Activate v1.
        try StandardRuntime.activate(stage: stage1, descriptor: d1, storageBase: storage)
        XCTAssertTrue(StandardRuntime.isInstalled(descriptor: d1, storageBase: storage))
        XCTAssertFalse(StandardRuntime.hasRollback(descriptor: d1, storageBase: storage))
        try StandardRuntime.verifyInstalled(descriptor: d1, storageBase: storage)

        // Failed activation of tampered v2 must leave v1 intact and hasRollback false.
        let d39 = stage2.appendingPathComponent("Patching/d9vk/d3d9.dll")
        let goodD39 = try Data(contentsOf: d39)
        try Data("corrupted".utf8).write(to: d39)
        XCTAssertThrowsError(try StandardRuntime.activate(stage: stage2, descriptor: d2, storageBase: storage))
        XCTAssertTrue(StandardRuntime.isInstalled(descriptor: d1, storageBase: storage))
        XCTAssertFalse(StandardRuntime.hasRollback(descriptor: d1, storageBase: storage))
        try StandardRuntime.verifyInstalled(descriptor: d1, storageBase: storage)

        // Restore v2 and activate over v1 -> rollback slot holds v1.
        try goodD39.write(to: d39)
        try StandardRuntime.activate(stage: stage2, descriptor: d2, storageBase: storage)
        XCTAssertTrue(StandardRuntime.isInstalled(descriptor: d2, storageBase: storage))
        XCTAssertTrue(StandardRuntime.hasRollback(descriptor: d2, storageBase: storage))
        try StandardRuntime.verifyInstalled(descriptor: d2, storageBase: storage)

        // Rollback restores v1 and clears rollback slot.
        try StandardRuntime.rollback(descriptor: d1, storageBase: storage)
        XCTAssertTrue(StandardRuntime.isInstalled(descriptor: d1, storageBase: storage))
        XCTAssertFalse(StandardRuntime.hasRollback(descriptor: d1, storageBase: storage))
        try StandardRuntime.verifyInstalled(descriptor: d1, storageBase: storage)

        // Uninstall removes current & previous, and is idempotent.
        try StandardRuntime.uninstall(descriptor: d1, storageBase: storage)
        XCTAssertFalse(StandardRuntime.isInstalled(descriptor: d1, storageBase: storage))
        XCTAssertFalse(StandardRuntime.hasRollback(descriptor: d1, storageBase: storage))
        try StandardRuntime.uninstall(descriptor: d1, storageBase: storage)
    }

    func testRollbackRefusesCorruptedPreviousSnapshot() throws {
        let storage = try makeTempDir()
        let stage1 = try makeTempDir()
        let stage2 = try makeTempDir()

        let d1 = try populateSyntheticStage(at: stage1, marker: "v1")
        let d2 = try populateSyntheticStage(at: stage2, marker: "v2")

        try StandardRuntime.activate(stage: stage1, descriptor: d1, storageBase: storage)
        try StandardRuntime.activate(stage: stage2, descriptor: d2, storageBase: storage)

        // Corrupt previous snapshot.
        let previousLock = StandardRuntime.rollbackRoot(descriptor: d1, storageBase: storage)
            .appendingPathComponent("Wine/share/wowsilicon/runtime-lock.json")
        try Data("broken".utf8).write(to: previousLock)

        XCTAssertThrowsError(try StandardRuntime.rollback(descriptor: d1, storageBase: storage))
        // Active v2 must remain intact and valid.
        try StandardRuntime.verifyInstalled(descriptor: d2, storageBase: storage)
    }

    // MARK: - Security & Contamination Rejections

    func testRejectsSymlinkEscapeAndPatchingSymlinkAndCrossRuntimeArtifacts() throws {
        let fm = FileManager.default
        let outside = try makeTempDir()
        let secret = outside.appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: secret)

        // Escaping symlink inside Wine/.
        let stageEscape = try makeTempDir()
        let descEscape = try populateSyntheticStage(at: stageEscape, marker: "esc")
        let escapeLink = stageEscape.appendingPathComponent("Wine/lib/escape")
        try fm.createSymbolicLink(atPath: escapeLink.path, withDestinationPath: "../../../secret.txt")
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageEscape, descriptor: descEscape))

        // Absolute symlink inside Wine/.
        let stageAbs = try makeTempDir()
        let descAbs = try populateSyntheticStage(at: stageAbs, marker: "abs")
        let absLink = stageAbs.appendingPathComponent("Wine/lib/abs")
        try fm.createSymbolicLink(atPath: absLink.path, withDestinationPath: secret.path)
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageAbs, descriptor: descAbs))

        // Contained relative symlink inside Wine/ is allowed.
        let stageContained = try makeTempDir()
        let descContained = try populateSyntheticStage(at: stageContained, marker: "ok")
        let goodLink = stageContained.appendingPathComponent("Wine/lib/alias.conf")
        try fm.createSymbolicLink(atPath: goodLink.path, withDestinationPath: "mtld3d.conf")
        XCTAssertNoThrow(try StandardRuntime.verifyStage(stageContained, descriptor: descContained))

        // Any symlink inside Patching/ is rejected.
        let stagePatchLink = try makeTempDir()
        let descPatchLink = try populateSyntheticStage(at: stagePatchLink, marker: "plink")
        let patchLink = stagePatchLink.appendingPathComponent("Patching/extra_link")
        try fm.createSymbolicLink(atPath: patchLink.path, withDestinationPath: "d9vk/d3d9.dll")
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stagePatchLink, descriptor: descPatchLink))

        // ARM64 lock inside Rosetta stage is rejected.
        let stageMixed = try makeTempDir()
        let descMixed = try populateSyntheticStage(at: stageMixed, marker: "mix")
        try Data("{}".utf8).write(
            to: stageMixed.appendingPathComponent("Wine/share/wowsilicon/arm64-runtime-lock.json")
        )
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageMixed, descriptor: descMixed))

        // Forbidden FEX DllLoader inside Rosetta Patching/ is rejected.
        let stageLoader = try makeTempDir()
        let descLoader = try populateSyntheticStage(at: stageLoader, marker: "ldr")
        try fm.createDirectory(
            at: stageLoader.appendingPathComponent("Patching/DllLoader"),
            withIntermediateDirectories: true
        )
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageLoader, descriptor: descLoader))

        // Unexpected top-level entry is rejected.
        let stageExtra = try makeTempDir()
        let descExtra = try populateSyntheticStage(at: stageExtra, marker: "extra")
        try Data("stray".utf8).write(to: stageExtra.appendingPathComponent("stray.bin"))
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageExtra, descriptor: descExtra))
    }

    func testRejectsWrongArchOptionalX87AndLockTampering() throws {
        let fm = FileManager.default

        // ARM64 bin/wine inside Rosetta x86_64 stage is rejected.
        let stageWrongArch = try makeTempDir()
        let descWrongArch = try populateSyntheticStage(at: stageWrongArch, marker: "arch", wineArch: 0x0100000c)
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageWrongArch, descriptor: descWrongArch))

        // Lock hash override mismatch is rejected even if file matches lock.
        let stageLockTamper = try makeTempDir()
        let descLockTamper = try populateSyntheticStage(at: stageLockTamper, marker: "tamper")
        let confURL = stageLockTamper.appendingPathComponent("Wine/lib/mtld3d.conf")
        let newConf = Data("tampered-conf".utf8)
        try newConf.write(to: confURL)
        let newConfHash = sha256Hex(newConf)
        let lockURL = stageLockTamper.appendingPathComponent("Wine/share/wowsilicon/runtime-lock.json")
        let lockText = try String(contentsOf: lockURL, encoding: .utf8)
            .replacingOccurrences(of: descLockTamper.requiredWineFiles.first { $0.relativePath == "lib/mtld3d.conf" }!.sha256!, with: newConfHash)
        try Data(lockText.utf8).write(to: lockURL)
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageLockTamper, descriptor: descLockTamper))

        // Optional X87 missing companion fails closed.
        let stageX87 = try makeTempDir()
        let descX87 = try populateSyntheticStage(at: stageX87, marker: "x87", includeX87: true)
        try fm.removeItem(at: stageX87.appendingPathComponent("X87/rosettax87/libRuntimeRosettax87"))
        XCTAssertThrowsError(try StandardRuntime.verifyStage(stageX87, descriptor: descX87))

        // Stage nested inside container fails closed.
        let storage = try makeTempDir()
        let nestedStage = StandardRuntime.runtimeContainerURL(descriptor: StandardRuntime.rosetta, storageBase: storage)
            .appendingPathComponent("nested", isDirectory: true)
        try fm.createDirectory(at: nestedStage, withIntermediateDirectories: true)
        XCTAssertThrowsError(try StandardRuntime.activate(stage: nestedStage, descriptor: StandardRuntime.rosetta, storageBase: storage))

        // Path traversal helper.
        XCTAssertFalse(StandardRuntime.isSafeRelativePath("../escape"))
        XCTAssertFalse(StandardRuntime.isSafeRelativePath("/etc/passwd"))
        XCTAssertFalse(StandardRuntime.isSafeRelativePath("a\\b"))
        XCTAssertFalse(StandardRuntime.isSafeRelativePath("a//b"))
        XCTAssertTrue(StandardRuntime.isSafeRelativePath("lib/wine/x86_64-unix/mtld3d.so"))
    }

    // MARK: - Synthetic Fixture Helpers

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("StandardRuntimeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func makeMachO64(cpuType: UInt32, bigEndian: Bool) -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        if bigEndian {
            bytes[0] = 0xFE; bytes[1] = 0xED; bytes[2] = 0xFA; bytes[3] = 0xCF
            bytes[4] = UInt8((cpuType >> 24) & 0xFF)
            bytes[5] = UInt8((cpuType >> 16) & 0xFF)
            bytes[6] = UInt8((cpuType >> 8) & 0xFF)
            bytes[7] = UInt8(cpuType & 0xFF)
        } else {
            bytes[0] = 0xCF; bytes[1] = 0xFA; bytes[2] = 0xED; bytes[3] = 0xFE
            bytes[4] = UInt8(cpuType & 0xFF)
            bytes[5] = UInt8((cpuType >> 8) & 0xFF)
            bytes[6] = UInt8((cpuType >> 16) & 0xFF)
            bytes[7] = UInt8((cpuType >> 24) & 0xFF)
        }
        return Data(bytes)
    }

    private func makeFatMachO(cpuTypes: [UInt32]) -> Data {
        let headerSize = 8 + cpuTypes.count * 20
        var header = [UInt8](repeating: 0, count: headerSize)
        header[0] = 0xCA; header[1] = 0xFE; header[2] = 0xBA; header[3] = 0xBE
        let count = UInt32(cpuTypes.count)
        header[4] = UInt8((count >> 24) & 0xFF)
        header[5] = UInt8((count >> 16) & 0xFF)
        header[6] = UInt8((count >> 8) & 0xFF)
        header[7] = UInt8(count & 0xFF)

        var payload = Data()
        for (idx, cpu) in cpuTypes.enumerated() {
            let entry = 8 + idx * 20
            let sliceOffset = UInt32(headerSize + payload.count)
            let slice = makeMachO64(cpuType: cpu, bigEndian: false)
            let sliceSize = UInt32(slice.count)
            writeBE32(&header, at: entry, cpu)
            writeBE32(&header, at: entry + 8, sliceOffset)
            writeBE32(&header, at: entry + 12, sliceSize)
            payload.append(slice)
        }
        return Data(header) + payload
    }

    private func writeBE32(_ bytes: inout [UInt8], at offset: Int, _ value: UInt32) {
        bytes[offset] = UInt8((value >> 24) & 0xFF)
        bytes[offset + 1] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 3] = UInt8(value & 0xFF)
    }

    private func populateSyntheticStage(
        at stage: URL,
        marker: String,
        wineArch: UInt32 = 0x01000007,
        includeX87: Bool = false
    ) throws -> StandardRuntime.RuntimeDescriptor {
        let fm = FileManager.default
        let wine = stage.appendingPathComponent("Wine", isDirectory: true)
        let patching = stage.appendingPathComponent("Patching", isDirectory: true)

        for rel in [
            "bin",
            "lib/wine/i386-windows",
            "lib/wine/x86_64-windows",
            "lib/wine/x86_64-unix",
            "lib/external",
            "share/wowsilicon",
        ] {
            try fm.createDirectory(at: wine.appendingPathComponent(rel), withIntermediateDirectories: true)
        }
        try Data("pe".utf8).write(to: wine.appendingPathComponent("lib/wine/x86_64-windows/kernel32.dll"))

        func writeFile(_ root: URL, _ rel: String, data: Data, executable: Bool = false, arch: StandardRuntime.RuntimeArchitecture? = nil) throws -> StandardRuntime.FilePin {
            let url = root.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            if executable {
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            return StandardRuntime.FilePin(
                relativePath: rel,
                sha256: sha256Hex(data),
                bytes: Int64(data.count),
                isExecutable: executable,
                requiredArch: arch
            )
        }

        let wineBin = try writeFile(wine, "bin/wine", data: makeMachO64(cpuType: wineArch, bigEndian: false), executable: true, arch: .x86_64)
        let serverBin = try writeFile(wine, "bin/wineserver", data: makeMachO64(cpuType: 0x01000007, bigEndian: false), executable: true, arch: .x86_64)
        let secur32 = try writeFile(wine, "lib/wine/x86_64-unix/secur32.so", data: makeMachO64(cpuType: 0x01000007, bigEndian: false), arch: .x86_64)
        let conf = try writeFile(wine, "lib/mtld3d.conf", data: Data("conf-\(marker)".utf8))
        let mtld3dD3D9 = try writeFile(wine, "lib/wine/i386-windows/d3d9.dll", data: Data("d3d9-\(marker)".utf8))
        let mtld3dSO = try writeFile(wine, "lib/wine/x86_64-unix/mtld3d.so", data: makeMachO64(cpuType: 0x01000007, bigEndian: false), arch: .x86_64)

        let lockObject: [String: Any] = [
            "schemaVersion": 1,
            "runtimeRevision": 17,
            "wine": [
                "version": "11.13",
                "commit": "37540b5d94ac1c86e2599ef55d7f3a15e3237ce8",
            ],
            "mtld3d": ["version": "v0.7.0"],
            "overlays": [
                "mtld3d": [
                    ["destination": conf.relativePath, "sha256": conf.sha256!],
                    ["destination": mtld3dD3D9.relativePath, "sha256": mtld3dD3D9.sha256!],
                    ["destination": mtld3dSO.relativePath, "sha256": mtld3dSO.sha256!],
                ],
            ],
        ]
        let lockData = try JSONSerialization.data(withJSONObject: lockObject, options: [.sortedKeys])
        try lockData.write(to: wine.appendingPathComponent("share/wowsilicon/runtime-lock.json"))

        let patchingPins = [
            try writeFile(patching, "d9vk/d3d9.dll", data: Data("d9vk-\(marker)".utf8)),
            try writeFile(patching, "dxvk-kosmickrisp/d3d9.dll", data: Data("kk-\(marker)".utf8)),
            try writeFile(patching, "winerosetta/libDllLdr.dll", data: Data("ldr-\(marker)".utf8)),
            try writeFile(patching, "winerosetta/winerosetta.dll", data: Data("wr-\(marker)".utf8)),
            try writeFile(patching, "libSiliconPatch/vanilla/libSiliconPatch.dll", data: Data("sp-\(marker)".utf8)),
        ]

        var x87Pins: [StandardRuntime.FilePin] = []
        if includeX87 {
            let x87 = stage.appendingPathComponent("X87", isDirectory: true)
            x87Pins = [
                try writeFile(x87, "rosettax87/rosettax87", data: Data("rx87-\(marker)".utf8), executable: true),
                try writeFile(x87, "rosettax87/libRuntimeRosettax87", data: Data("librx87-\(marker)".utf8), executable: true),
                try writeFile(x87, "x87sidecar/x87sidecar", data: Data("sc-\(marker)".utf8), executable: true),
            ]
        }

        return StandardRuntime.RuntimeDescriptor(
            schemaVersion: 1,
            id: "rosetta-v3.2.2-r17",
            displayName: "Synthetic Rosetta",
            engine: .rosetta,
            releaseTag: "v3.2.2",
            url: StandardRuntime.rosetta.url,
            sha256: StandardRuntime.rosetta.sha256,
            bytes: StandardRuntime.rosetta.bytes,
            runtimeRevision: 17,
            wineVersion: "11.13",
            wineCommit: "37540b5d94ac1c86e2599ef55d7f3a15e3237ce8",
            fexCommit: nil,
            mtld3dVersion: "v0.7.0",
            minimumMacOSVersion: "14.0",
            architecture: .x86_64,
            archiveFormat: .dmg,
            lockFileRelativePath: "share/wowsilicon/runtime-lock.json",
            arm64LockFileRelativePath: nil,
            requiredWineDirectories: [
                "lib/wine/i386-windows",
                "lib/wine/x86_64-windows",
                "lib/wine/x86_64-unix",
            ],
            requiredWineFiles: [wineBin, serverBin, secur32, conf, mtld3dD3D9, mtld3dSO],
            requiredPatchingFiles: patchingPins,
            optionalX87Files: x87Pins,
            forbiddenPatchingEntries: ["DllLoader"]
        )
    }
}
