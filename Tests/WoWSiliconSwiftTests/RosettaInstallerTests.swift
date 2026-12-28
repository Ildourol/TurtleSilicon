import CryptoKit
import Foundation
import XCTest
@testable import WoWSiliconSwift

final class RosettaInstallerTests: XCTestCase {
    private let officialURL = URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg")!
    private let officialSHA256 = "53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c"
    private let officialBytes: Int64 = 160_097_681

    // MARK: - Spec & URL Security Tests

    func testValidateArchiveSpecAcceptsOfficialV322DMG() throws {
        let spec = RosettaInstaller.ArchiveSpec(
            url: officialURL,
            sha256: officialSHA256.uppercased(),
            bytes: officialBytes
        )
        let validated = try RosettaInstaller.validateArchiveSpec(spec)
        XCTAssertEqual(validated.url, officialURL)
        XCTAssertEqual(validated.sha256, officialSHA256)
        XCTAssertEqual(validated.bytes, officialBytes)
    }

    func testValidateArchiveSpecRejectsInsecureAndUntrustedURLs() {
        let badURLs = [
            "http://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg",
            "https://evil.example/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg",
            "https://user:pass@github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg",
            "https://github.com/other/repo/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg",
            "https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.zip",
            "file:///tmp/WoWSilicon-3.2.2.dmg"
        ]

        for raw in badURLs {
            let spec = RosettaInstaller.ArchiveSpec(
                url: URL(string: raw)!,
                sha256: officialSHA256,
                bytes: officialBytes
            )
            XCTAssertThrowsError(try RosettaInstaller.validateArchiveSpec(spec), "Expected rejection for \(raw)")
        }
    }

    func testValidateRedirectAllowsOnlyGitHubHTTPSHosts() {
        XCTAssertNoThrow(try RosettaInstaller.validateDownloadURL(
            URL(string: "https://objects.githubusercontent.com/github-production-release-asset/12345")!,
            isRedirect: true
        ))
        XCTAssertNoThrow(try RosettaInstaller.validateDownloadURL(
            URL(string: "https://release-assets.githubusercontent.com/asset/12345")!,
            isRedirect: true
        ))
        XCTAssertThrowsError(try RosettaInstaller.validateDownloadURL(
            URL(string: "http://objects.githubusercontent.com/asset")!,
            isRedirect: true
        ))
        XCTAssertThrowsError(try RosettaInstaller.validateDownloadURL(
            URL(string: "https://objects.githubusercontent.com.evil.example/asset")!,
            isRedirect: true
        ))
    }

    func testValidateArchiveSpecRejectsMalformedHashOrSize() {
        XCTAssertThrowsError(try RosettaInstaller.validateArchiveSpec(
            RosettaInstaller.ArchiveSpec(url: officialURL, sha256: "not-a-hash", bytes: officialBytes)
        ))
        XCTAssertThrowsError(try RosettaInstaller.validateArchiveSpec(
            RosettaInstaller.ArchiveSpec(url: officialURL, sha256: officialSHA256, bytes: 0)
        ))
        XCTAssertThrowsError(try RosettaInstaller.validateArchiveSpec(
            RosettaInstaller.ArchiveSpec(url: officialURL, sha256: officialSHA256, bytes: -10)
        ))
    }

    func testRequiredFreeBytesIncludesSafetyHeadroom() {
        let required = RosettaInstaller.requiredFreeBytes(forArchiveBytes: officialBytes)
        XCTAssertGreaterThan(required, officialBytes * 5)
    }

    func testParseContentRangeValidatesOffsetAndTotal() {
        XCTAssertTrue(RosettaInstaller.parseContentRange("bytes 100-999/1000", expectedOffset: 100, expectedTotalBytes: 1000))
        XCTAssertTrue(RosettaInstaller.parseContentRange("bytes 100-999/*", expectedOffset: 100, expectedTotalBytes: 1000))
        XCTAssertFalse(RosettaInstaller.parseContentRange("bytes 0-999/1000", expectedOffset: 100, expectedTotalBytes: 1000))
        XCTAssertFalse(RosettaInstaller.parseContentRange("bytes 100-999/2000", expectedOffset: 100, expectedTotalBytes: 1000))
        XCTAssertFalse(RosettaInstaller.parseContentRange("bytes 100-1000/1000", expectedOffset: 100, expectedTotalBytes: 1000))
        XCTAssertFalse(RosettaInstaller.parseContentRange("items 100-999/1000", expectedOffset: 100, expectedTotalBytes: 1000))
    }

    // MARK: - DMG Plist & Symlink Security Tests

    func testParseAttachedDeviceEntityMatchesMountPoint() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>system-entities</key>
            <array>
                <dict>
                    <key>dev-entry</key>
                    <string>/dev/disk4</string>
                </dict>
                <dict>
                    <key>dev-entry</key>
                    <string>/dev/disk4s1</string>
                    <key>mount-point</key>
                    <string>/tmp/staging/mount</string>
                </dict>
            </array>
        </dict>
        </plist>
        """
        XCTAssertEqual(
            RosettaInstaller.parseAttachedDeviceEntity(plistOutput: plist, expectedMountPoint: "/tmp/staging/mount"),
            "/dev/disk4s1"
        )
        XCTAssertNil(
            RosettaInstaller.parseAttachedDeviceEntity(plistOutput: plist, expectedMountPoint: "/tmp/other")
        )
    }

    func testSymlinkValidationBlocksAbsoluteAndEscapingTargets() throws {
        XCTAssertEqual(
            try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/libfoo.dylib", target: "libfoo.1.dylib"),
            "lib/libfoo.1.dylib"
        )
        XCTAssertEqual(
            try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/sub/libfoo.dylib", target: "../external/libbar.dylib"),
            "lib/external/libbar.dylib"
        )
        XCTAssertThrowsError(try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/link", target: "/etc/passwd"))
        XCTAssertThrowsError(try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/link", target: "../../outside"))
        XCTAssertThrowsError(try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/link", target: ".."))
        XCTAssertThrowsError(try RosettaInstaller.resolveRelativeSymlinkTarget(from: "lib/link", target: ""))
    }

    func testMachOArchitectureParserDetectsX86_64AndRejectsARM64Only() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let x86URL = dir.appendingPathComponent("x86_64")
        try makeThinMachO(cpuType: RosettaInstaller.machOCPUTypeX86_64).write(to: x86URL)
        XCTAssertTrue(RosettaInstaller.machOContainsX86_64(at: x86URL))

        let armURL = dir.appendingPathComponent("arm64")
        try makeThinMachO(cpuType: RosettaInstaller.machOCPUTypeARM64).write(to: armURL)
        XCTAssertFalse(RosettaInstaller.machOContainsX86_64(at: armURL))

        let universalURL = dir.appendingPathComponent("universal")
        try makeFatMachO(cpuTypes: [RosettaInstaller.machOCPUTypeARM64, RosettaInstaller.machOCPUTypeX86_64])
            .write(to: universalURL)
        XCTAssertTrue(RosettaInstaller.machOContainsX86_64(at: universalURL))

        let textURL = dir.appendingPathComponent("not-macho")
        try Data("#!/bin/sh\n".utf8).write(to: textURL)
        XCTAssertFalse(RosettaInstaller.machOContainsX86_64(at: textURL))
    }

    func testCopyDirectorySafelyRejectsEscapingAndDanglingSymlinks() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("src", isDirectory: true)
        let destEscaping = dir.appendingPathComponent("dst-escape", isDirectory: true)
        let destDangling = dir.appendingPathComponent("dst-dangling", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)

        try FileManager.default.createSymbolicLink(
            atPath: source.appendingPathComponent("escape").path,
            withDestinationPath: "../../etc/passwd"
        )
        XCTAssertThrowsError(try RosettaInstaller.copyDirectorySafely(from: source, to: destEscaping) { _ in })

        try FileManager.default.removeItem(at: source.appendingPathComponent("escape"))
        try FileManager.default.createSymbolicLink(
            atPath: source.appendingPathComponent("dangling").path,
            withDestinationPath: "missing-target"
        )
        XCTAssertThrowsError(try RosettaInstaller.copyDirectorySafely(from: source, to: destDangling) { _ in })
    }

    // MARK: - Transactional Pipeline Tests

    func testInstallPipelineExtractsOnlyRequiredComponentsValidatesActivatesAndCleansUp() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let stagingRoot = dir.appendingPathComponent("staging", isDirectory: true)
        let fakeMount = dir.appendingPathComponent("fake-mount", isDirectory: true)
        try populateFakeV322AppBundle(at: fakeMount, includeOptionalX87: false)

        let dmgPayload = Data("synthetic-v322-dmg-payload".utf8)
        let dmgHash = sha256Hex(dmgPayload)
        let spec = RosettaInstaller.ArchiveSpec(
            url: officialURL,
            sha256: dmgHash,
            bytes: Int64(dmgPayload.count)
        )

        let recorder = PipelineRecorder()
        let deps = RosettaInstaller.Dependencies(
            host: RosettaInstaller.HostEnvironment(
                isARM64Host: { true },
                isSupportedMacOS: { true },
                availableDiskBytes: { _ in 10 * 1024 * 1024 * 1024 }
            ),
            appleAvailable: { true },
            download: { _, destination, progress in
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try dmgPayload.write(to: destination)
                progress(1.0)
            },
            mount: { _, _ in
                await recorder.markMounted()
                return RosettaInstaller.MountedVolume(mountPoint: fakeMount, deviceEntity: "/dev/disk99s1")
            },
            unmount: { _ in
                await recorder.markUnmounted()
            },
            activate: { stageURL in
                let topLevel = (try? FileManager.default.contentsOfDirectory(atPath: stageURL.path).sorted()) ?? []
                let hasWine = FileManager.default.fileExists(atPath: stageURL.appendingPathComponent("Wine/bin/wine").path)
                let hasPatching = FileManager.default.fileExists(atPath: stageURL.appendingPathComponent("Patching/winerosetta/winerosetta.dll").path)
                let hasX87 = FileManager.default.fileExists(atPath: stageURL.appendingPathComponent("X87/x87sidecar/x87sidecar").path)
                let hasLauncherBinary = FileManager.default.fileExists(atPath: stageURL.appendingPathComponent("MacOS/WoWSilicon").path)
                recorder.recordActivation(
                    topLevel: topLevel,
                    hasWine: hasWine,
                    hasPatching: hasPatching,
                    hasX87: hasX87,
                    hasLauncherBinary: hasLauncherBinary
                )
            }
        )

        let progressRecorder = ProgressRecorder()
        try await RosettaInstaller.install(
            spec: spec,
            stagingRoot: stagingRoot,
            dependencies: deps,
            progress: { progressRecorder.append($0) }
        )

        let summary = await recorder.summary()
        XCTAssertTrue(summary.mounted)
        XCTAssertTrue(summary.unmounted)
        XCTAssertTrue(summary.activated)
        XCTAssertEqual(summary.topLevel, ["Patching", "Wine", "X87"])
        XCTAssertTrue(summary.hasWine)
        XCTAssertTrue(summary.hasPatching)
        XCTAssertFalse(summary.hasX87)
        XCTAssertFalse(summary.hasLauncherBinary)

        // Staging root must be completely cleaned up after activation.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)
        XCTAssertTrue(leftovers.isEmpty, "Expected empty staging root, found: \(leftovers)")

        // Progress must be monotone and end at 1.0.
        let values = progressRecorder.values
        XCTAssertEqual(values.first, 0.0)
        XCTAssertEqual(values.last, 1.0)
        XCTAssertEqual(values, values.sorted())
    }

    func testInstallFailsClosedOnChecksumMismatchWithoutMountingOrActivating() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let stagingRoot = dir.appendingPathComponent("staging", isDirectory: true)
        let dmgPayload = Data("corrupted-dmg-bytes".utf8)
        let spec = RosettaInstaller.ArchiveSpec(
            url: officialURL,
            sha256: String(repeating: "a", count: 64),
            bytes: Int64(dmgPayload.count)
        )

        let recorder = PipelineRecorder()
        let deps = RosettaInstaller.Dependencies(
            host: RosettaInstaller.HostEnvironment(
                isARM64Host: { true },
                isSupportedMacOS: { true },
                availableDiskBytes: { _ in 10 * 1024 * 1024 * 1024 }
            ),
            appleAvailable: { true },
            download: { _, destination, _ in
                try dmgPayload.write(to: destination)
            },
            mount: { _, _ in
                await recorder.markMounted()
                throw RosettaInstallerError.mountFailed("should not mount")
            },
            unmount: { _ in await recorder.markUnmounted() },
            activate: { _ in recorder.recordActivation(topLevel: [], hasWine: false, hasPatching: false, hasX87: false, hasLauncherBinary: false) }
        )

        do {
            try await RosettaInstaller.install(spec: spec, stagingRoot: stagingRoot, dependencies: deps) { _ in }
            XCTFail("Expected checksum mismatch error")
        } catch let error as RosettaInstallerError {
            guard case .checksumMismatch = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        let summary = await recorder.summary()
        XCTAssertFalse(summary.mounted)
        XCTAssertFalse(summary.activated)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testInstallFailsWhenAppleRosettaMissingOrDiskSpaceInsufficient() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let spec = RosettaInstaller.ArchiveSpec(url: officialURL, sha256: officialSHA256, bytes: officialBytes)

        let missingRosettaDeps = RosettaInstaller.Dependencies(
            host: RosettaInstaller.HostEnvironment(
                isARM64Host: { true },
                isSupportedMacOS: { true },
                availableDiskBytes: { _ in 10 * 1024 * 1024 * 1024 }
            ),
            appleAvailable: { false },
            download: { _, _, _ in XCTFail("Must not download before Apple Rosetta check") },
            mount: { _, _ in XCTFail("Must not mount"); throw RosettaInstallerError.mountFailed("unreachable") },
            unmount: { _ in },
            activate: { _ in XCTFail("Must not activate") }
        )

        do {
            try await RosettaInstaller.install(
                spec: spec,
                stagingRoot: dir.appendingPathComponent("staging1"),
                dependencies: missingRosettaDeps
            ) { _ in }
            XCTFail("Expected appleRosettaMissing")
        } catch let error as RosettaInstallerError {
            XCTAssertEqual(error, .appleRosettaMissing)
        }

        let lowDiskDeps = RosettaInstaller.Dependencies(
            host: RosettaInstaller.HostEnvironment(
                isARM64Host: { true },
                isSupportedMacOS: { true },
                availableDiskBytes: { _ in 1_024 }
            ),
            appleAvailable: { true },
            download: { _, _, _ in XCTFail("Must not download with insufficient disk space") },
            mount: { _, _ in XCTFail("Must not mount"); throw RosettaInstallerError.mountFailed("unreachable") },
            unmount: { _ in },
            activate: { _ in XCTFail("Must not activate") }
        )

        do {
            try await RosettaInstaller.install(
                spec: spec,
                stagingRoot: dir.appendingPathComponent("staging2"),
                dependencies: lowDiskDeps
            ) { _ in }
            XCTFail("Expected insufficientDiskSpace")
        } catch let error as RosettaInstallerError {
            guard case .insufficientDiskSpace = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testInstallUnmountsAndCleansUpWhenActivationFails() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let stagingRoot = dir.appendingPathComponent("staging", isDirectory: true)
        let fakeMount = dir.appendingPathComponent("fake-mount", isDirectory: true)
        try populateFakeV322AppBundle(at: fakeMount, includeOptionalX87: false)

        let dmgPayload = Data("synthetic-v322-dmg-payload".utf8)
        let spec = RosettaInstaller.ArchiveSpec(url: officialURL, sha256: sha256Hex(dmgPayload), bytes: Int64(dmgPayload.count))

        let recorder = PipelineRecorder()
        let deps = RosettaInstaller.Dependencies(
            host: RosettaInstaller.HostEnvironment(
                isARM64Host: { true },
                isSupportedMacOS: { true },
                availableDiskBytes: { _ in 10 * 1024 * 1024 * 1024 }
            ),
            appleAvailable: { true },
            download: { _, destination, _ in try dmgPayload.write(to: destination) },
            mount: { _, _ in
                await recorder.markMounted()
                return RosettaInstaller.MountedVolume(mountPoint: fakeMount, deviceEntity: "/dev/disk98s1")
            },
            unmount: { _ in await recorder.markUnmounted() },
            activate: { _ in throw RosettaInstallerError.activationFailed("simulated failure") }
        )

        do {
            try await RosettaInstaller.install(spec: spec, stagingRoot: stagingRoot, dependencies: deps) { _ in }
            XCTFail("Expected activationFailed")
        } catch let error as RosettaInstallerError {
            XCTAssertEqual(error, .activationFailed("simulated failure"))
        }

        let summary = await recorder.summary()
        XCTAssertTrue(summary.mounted)
        XCTAssertTrue(summary.unmounted)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testValidateStagedRuntimeRejectsFEXRuntimeLock() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        try populateFakeV322AppBundle(at: dir, includeOptionalX87: false)
        let resources = dir.appendingPathComponent("WoWSilicon.app/Contents/Resources", isDirectory: true)
        let stage = dir.appendingPathComponent("stage", isDirectory: true)
        try RosettaInstaller.copyDirectorySafely(
            from: resources.appendingPathComponent("Wine"),
            to: stage.appendingPathComponent("Wine")
        ) { _ in }
        try RosettaInstaller.copyDirectorySafely(
            from: resources.appendingPathComponent("WoWSilicon-swift_WoWSiliconSwift.bundle/Patching"),
            to: stage.appendingPathComponent("Patching")
        ) { _ in }

        try Data(#"{"macOSMinimumVersion":"26.5"}"#.utf8)
            .write(to: stage.appendingPathComponent("Wine/share/wowsilicon/arm64-runtime-lock.json"))

        XCTAssertThrowsError(try RosettaInstaller.validateStagedRuntime(stageURL: stage))
    }

    func testValidateStagedRuntimeRejectsWrongPatchingD3D9Hash() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        try populateFakeV322AppBundle(at: dir, includeOptionalX87: false)
        let resources = dir.appendingPathComponent("WoWSilicon.app/Contents/Resources", isDirectory: true)
        let stage = dir.appendingPathComponent("stage", isDirectory: true)
        try RosettaInstaller.copyDirectorySafely(
            from: resources.appendingPathComponent("Wine"),
            to: stage.appendingPathComponent("Wine")
        ) { _ in }
        try RosettaInstaller.copyDirectorySafely(
            from: resources.appendingPathComponent("WoWSilicon-swift_WoWSiliconSwift.bundle/Patching"),
            to: stage.appendingPathComponent("Patching")
        ) { _ in }

        try Data("wrong-d3d9-dll".utf8)
            .write(to: stage.appendingPathComponent("Patching/dxvk-kosmickrisp/d3d9.dll"))

        XCTAssertThrowsError(try RosettaInstaller.validateStagedRuntime(stageURL: stage))
    }

    // MARK: - Fixtures & Helpers

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RosettaInstallerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func makeThinMachO(cpuType: UInt32) -> Data {
        var bytes = Data()
        appendUInt32LE(&bytes, 0xFEED_FACF) // MH_MAGIC_64
        appendUInt32LE(&bytes, cpuType)
        bytes.append(Data(count: 24))
        return bytes
    }

    private func makeFatMachO(cpuTypes: [UInt32]) -> Data {
        var bytes = Data()
        appendUInt32BE(&bytes, 0xCAFE_BABE)
        appendUInt32BE(&bytes, UInt32(cpuTypes.count))
        var offset: UInt32 = 4096
        for cpuType in cpuTypes {
            appendUInt32BE(&bytes, cpuType)
            appendUInt32BE(&bytes, 0) // cpusubtype
            appendUInt32BE(&bytes, offset)
            appendUInt32BE(&bytes, 64)
            appendUInt32BE(&bytes, 12) // align
            offset += 64
        }
        if bytes.count < Int(offset) {
            bytes.append(Data(count: Int(offset) - bytes.count))
        }
        return bytes
    }

    private func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private func populateFakeV322AppBundle(at mountPoint: URL, includeOptionalX87: Bool) throws {
        let fm = FileManager.default
        let app = mountPoint.appendingPathComponent("WoWSilicon.app", isDirectory: true)
        let macOS = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        let wine = resources.appendingPathComponent("Wine", isDirectory: true)
        let patching = resources.appendingPathComponent("WoWSilicon-swift_WoWSiliconSwift.bundle/Patching", isDirectory: true)

        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data("upstream-launcher".utf8).write(to: macOS.appendingPathComponent("WoWSilicon"))

        let x86MachO = makeThinMachO(cpuType: RosettaInstaller.machOCPUTypeX86_64)
        for dir in [
            "bin",
            "lib/external",
            "lib/wine/i386-windows",
            "lib/wine/x86_64-windows",
            "lib/wine/x86_64-unix",
            "share/wowsilicon"
        ] {
            try fm.createDirectory(at: wine.appendingPathComponent(dir), withIntermediateDirectories: true)
        }

        for exe in ["bin/wine", "bin/wineserver"] {
            let url = wine.appendingPathComponent(exe)
            try x86MachO.write(to: url)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        try Data("mtld3d=1\n".utf8).write(to: wine.appendingPathComponent("lib/mtld3d.conf"))
        try Data("d3d9".utf8).write(to: wine.appendingPathComponent("lib/wine/i386-windows/d3d9.dll"))
        try Data("mtld3d".utf8).write(to: wine.appendingPathComponent("lib/wine/i386-windows/mtld3d.dll"))
        try Data("placeholder".utf8).write(to: wine.appendingPathComponent("lib/wine/x86_64-windows/kernel32.dll"))
        try x86MachO.write(to: wine.appendingPathComponent("lib/wine/x86_64-unix/mtld3d.so"))
        try x86MachO.write(to: wine.appendingPathComponent("lib/wine/x86_64-unix/secur32.so"))
        try x86MachO.write(to: wine.appendingPathComponent("lib/external/libMoltenVK.dylib"))
        try Data(#"{"runtimeRevision":17,"wine":{"version":"11.13"},"mtld3d":{"version":"v0.7.0"}}"#.utf8)
            .write(to: wine.appendingPathComponent("share/wowsilicon/runtime-lock.json"))

        // Copy real pinned d3d9.dll fixtures from repo resources so checksum validation passes truthfully.
        let repoPatchingRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/WoWSiliconSwift/Resources/Patching", isDirectory: true)

        for relative in [
            "d9vk/d3d9.dll",
            "dxvk-kosmickrisp/d3d9.dll",
            "winerosetta/winerosetta.dll",
            "winerosetta/libDllLdr.dll",
            "libSiliconPatch/vanilla/libSiliconPatch.dll"
        ] {
            let src = repoPatchingRoot.appendingPathComponent(relative)
            let dst = patching.appendingPathComponent(relative)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: src, to: dst)
        }

        if includeOptionalX87 {
            let x87Exe = resources.appendingPathComponent("X87/x87sidecar/x87sidecar")
            try fm.createDirectory(at: x87Exe.deletingLastPathComponent(), withIntermediateDirectories: true)
            try x86MachO.write(to: x87Exe)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: x87Exe.path)
        }
    }
}

private actor PipelineRecorder {
    struct Summary: Sendable {
        let mounted: Bool
        let unmounted: Bool
        let activated: Bool
        let topLevel: [String]
        let hasWine: Bool
        let hasPatching: Bool
        let hasX87: Bool
        let hasLauncherBinary: Bool
    }

    private var mounted = false
    private var unmounted = false
    private let activationBox = ActivationBox()

    func markMounted() {
        mounted = true
    }

    func markUnmounted() {
        unmounted = true
    }

    nonisolated func recordActivation(
        topLevel: [String],
        hasWine: Bool,
        hasPatching: Bool,
        hasX87: Bool,
        hasLauncherBinary: Bool
    ) {
        activationBox.store(
            topLevel: topLevel,
            hasWine: hasWine,
            hasPatching: hasPatching,
            hasX87: hasX87,
            hasLauncherBinary: hasLauncherBinary
        )
    }

    func summary() -> Summary {
        let snap = activationBox.load()
        return Summary(
            mounted: mounted,
            unmounted: unmounted,
            activated: snap.activated,
            topLevel: snap.topLevel,
            hasWine: snap.hasWine,
            hasPatching: snap.hasPatching,
            hasX87: snap.hasX87,
            hasLauncherBinary: snap.hasLauncherBinary
        )
    }
}

private final class ActivationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var activated = false
    private var topLevel: [String] = []
    private var hasWine = false
    private var hasPatching = false
    private var hasX87 = false
    private var hasLauncherBinary = false

    func store(
        topLevel: [String],
        hasWine: Bool,
        hasPatching: Bool,
        hasX87: Bool,
        hasLauncherBinary: Bool
    ) {
        lock.lock()
        self.activated = true
        self.topLevel = topLevel
        self.hasWine = hasWine
        self.hasPatching = hasPatching
        self.hasX87 = hasX87
        self.hasLauncherBinary = hasLauncherBinary
        lock.unlock()
    }

    func load() -> (activated: Bool, topLevel: [String], hasWine: Bool, hasPatching: Bool, hasX87: Bool, hasLauncherBinary: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (activated, topLevel, hasWine, hasPatching, hasX87, hasLauncherBinary)
    }
}

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Double] = []

    func append(_ value: Double) {
        lock.lock()
        recorded.append(value)
        lock.unlock()
    }

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}
