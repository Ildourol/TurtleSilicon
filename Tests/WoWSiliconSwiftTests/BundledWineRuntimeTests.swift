import XCTest
@testable import WoWSiliconSwift

final class BundledWineRuntimeTests: XCTestCase {
    func testRootUsesBundledResourceByDefault() {
        let resources = URL(fileURLWithPath: "/Applications/WoWSilicon.app/Contents/Resources", isDirectory: true)

        let result = BundledWineRuntime.rootURL(resourceURL: resources, environment: [:])

        XCTAssertEqual(result?.path, "/Applications/WoWSilicon.app/Contents/Resources/Wine")
    }

    func testEnvironmentOverrideTakesPrecedence() {
        let resources = URL(fileURLWithPath: "/Applications/WoWSilicon.app/Contents/Resources", isDirectory: true)

        let result = BundledWineRuntime.rootURL(
            resourceURL: resources,
            environment: [BundledWineRuntime.environmentOverride: "/tmp/custom-wine"]
        )

        XCTAssertEqual(result?.path, "/tmp/custom-wine")
    }

    func testEnvironmentIncludesBundledExternalLibrariesAndPreservesExistingPath() {
        let environment = BundledWineRuntime.makeEnvironment(
            resourceURL: nil,
            environment: [
                BundledWineRuntime.environmentOverride: "/tmp/custom-wine",
                "DYLD_LIBRARY_PATH": "/tmp/existing"
            ]
        )

        XCTAssertEqual(
            environment["DYLD_LIBRARY_PATH"],
            "/tmp/custom-wine/lib/external:/tmp/existing"
        )
    }

    func testVulkanDriverManifestRequiresInstalledFile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let manifests = root.appendingPathComponent("lib/vulkan/icd.d", isDirectory: true)
        try FileManager.default.createDirectory(at: manifests, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = [BundledWineRuntime.environmentOverride: root.path]

        XCTAssertNil(BundledWineRuntime.vulkanDriverManifestURL(
            for: .kosmicKrisp,
            resourceURL: nil,
            environment: environment
        ))

        let manifest = manifests.appendingPathComponent(VulkanDriver.kosmicKrisp.manifestFileName)
        XCTAssertTrue(FileManager.default.createFile(atPath: manifest.path, contents: Data()))
        XCTAssertEqual(
            BundledWineRuntime.vulkanDriverManifestURL(
                for: .kosmicKrisp,
                resourceURL: nil,
                environment: environment
            ),
            manifest
        )
    }

    func testEnvironmentRemovesX87TranslationFromHelperProcesses() {
        let environment = BundledWineRuntime.makeEnvironment(
            resourceURL: nil,
            environment: [
                "ROSETTA_X87_PATH": "/tmp/rosettax87",
                "X87_SIDECAR_PATH": "/tmp/x87sidecar",
                "PRESERVED": "value",
            ]
        )

        XCTAssertNil(environment["ROSETTA_X87_PATH"])
        XCTAssertNil(environment["X87_SIDECAR_PATH"])
        XCTAssertEqual(environment["PRESERVED"], "value")
    }

    func testEnvironmentIncludesCustomLocaleVariables() {
        let environment = BundledWineRuntime.makeEnvironment(
            customVariables: "LANG=ru_RU.UTF-8\nLC_ALL=ru_RU.UTF-8",
            resourceURL: nil,
            environment: [BundledWineRuntime.environmentOverride: "/tmp/custom-wine"]
        )

        XCTAssertEqual(environment["LANG"], "ru_RU.UTF-8")
        XCTAssertEqual(environment["LC_ALL"], "ru_RU.UTF-8")
    }

    func testEnvironmentUsesSelectedWineBottleOverCustomVariable() {
        let environment = BundledWineRuntime.makeEnvironment(
            customVariables: "WINEPREFIX=/tmp/ignored",
            winePrefixURL: URL(fileURLWithPath: "/tmp/selected-bottle", isDirectory: true),
            resourceURL: nil,
            environment: [:]
        )

        XCTAssertEqual(environment["WINEPREFIX"], "/tmp/selected-bottle")
        XCTAssertEqual(
            BundledWineRuntime.shellEnvironmentAssignments("WINEPREFIX=/tmp/ignored\nLANG=en_US.UTF-8"),
            "LANG='en_US.UTF-8'"
        )
    }

    func testCustomEnvironmentParserSupportsDocumentedAndLegacySeparators() {
        let environment = BundledWineRuntime.parseEnvironmentVariables("""
        LANG=ru_RU.UTF-8
        TOKEN=value=with=equals;LC_ALL=ru_RU.UTF-8
        # COMMENTED=value
        INVALID KEY=value
        """)

        XCTAssertEqual(environment["LANG"], "ru_RU.UTF-8")
        XCTAssertEqual(environment["LC_ALL"], "ru_RU.UTF-8")
        XCTAssertEqual(environment["TOKEN"], "value=with=equals")
        XCTAssertNil(environment["COMMENTED"])
        XCTAssertNil(environment["INVALID KEY"])
    }

    func testCustomEnvironmentCannotEnableX87ForHelperProcesses() {
        let environment = BundledWineRuntime.makeEnvironment(
            customVariables: "ROSETTA_X87_PATH=/tmp/rosettax87\nLANG=ru_RU.UTF-8",
            resourceURL: nil,
            environment: [:]
        )

        XCTAssertNil(environment["ROSETTA_X87_PATH"])
        XCTAssertEqual(environment["LANG"], "ru_RU.UTF-8")
    }

    func testShellEnvironmentAssignmentsQuoteValues() {
        let assignments = BundledWineRuntime.shellEnvironmentAssignments("""
        LANG=ru_RU.UTF-8
        MESSAGE=it's safe
        ROSETTA_X87_PATH=/tmp/rosettax87
        """)

        XCTAssertEqual(assignments, "LANG='ru_RU.UTF-8' MESSAGE='it'\\''s safe'")
        XCTAssertEqual(
            BundledWineRuntime.shellEnvironmentAssignment(
                key: "WINEPREFIX",
                value: "/Users/tester/Wine/It's Mine"
            ),
            "WINEPREFIX='/Users/tester/Wine/It'\\''s Mine'"
        )
    }

    func testWineExecutableRequiresExecutableFile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let wine = bin.appendingPathComponent("wine", isDirectory: false)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data().write(to: wine)
        defer { try? FileManager.default.removeItem(at: root) }

        XCTAssertNil(BundledWineRuntime.wineExecutableURL(
            resourceURL: nil,
            environment: [BundledWineRuntime.environmentOverride: root.path]
        ))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wine.path)

        XCTAssertEqual(
            BundledWineRuntime.wineExecutableURL(
                resourceURL: nil,
                environment: [BundledWineRuntime.environmentOverride: root.path]
            )?.path,
            wine.path
        )
    }

    func testWineserverExecutableRequiresExecutableFile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let wineserver = bin.appendingPathComponent("wineserver", isDirectory: false)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data().write(to: wineserver)
        defer { try? FileManager.default.removeItem(at: root) }

        let environment = [BundledWineRuntime.environmentOverride: root.path]
        XCTAssertNil(BundledWineRuntime.wineserverExecutableURL(
            resourceURL: nil,
            environment: environment
        ))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wineserver.path)

        XCTAssertEqual(
            BundledWineRuntime.wineserverExecutableURL(
                resourceURL: nil,
                environment: environment
            )?.path,
            wineserver.path
        )
    }

    func testMtld3dConfigurationUsesRuntimeLibDirectory() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let lib = root.appendingPathComponent("lib", isDirectory: true)
        try FileManager.default.createDirectory(at: lib, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = lib.appendingPathComponent("mtld3d.conf")
        XCTAssertTrue(FileManager.default.createFile(atPath: configuration.path, contents: Data()))

        let environment = [BundledWineRuntime.environmentOverride: root.path]
        XCTAssertEqual(
            BundledWineRuntime.mtld3dConfigurationURL(resourceURL: nil, environment: environment),
            configuration
        )
    }

    func testValidateProvenanceAcceptsCompleteRuntimeLayout() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseRuntimeProv-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("share/wowsilicon"), withIntermediateDirectories: true)

        for name in ["wine", "wineserver"] {
            let exe = root.appendingPathComponent("bin/\(name)")
            try Data("#!/bin/sh\n".utf8).write(to: exe)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        }
        try Data("# mtld3d\n".utf8).write(to: root.appendingPathComponent("lib/mtld3d.conf"))
        try Data(#"{"runtimeRevision":"r17","wine":{"version":"11.13"},"mtld3d":{"version":"v0.7.0"}}"#.utf8)
            .write(to: root.appendingPathComponent("share/wowsilicon/runtime-lock.json"))

        let report = BundledWineRuntime.validateProvenance(rootURL: root)
        XCTAssertTrue(report.isValid, report.issues.joined(separator: "; "))
        XCTAssertEqual(report.runtimeRevision, "r17")
        XCTAssertEqual(BundledWineRuntime.effectiveX87(.rosettaX87, root: root), .rosettaX87)
        XCTAssertEqual(report.wineVersion, "11.13")
        XCTAssertEqual(report.mtld3dVersion, "v0.7.0")
    }

    func testValidateProvenanceFailsClosedOnMissingLockOrExecutables() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseRuntimeProvFail-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let report = BundledWineRuntime.validateProvenance(rootURL: root)
        XCTAssertFalse(report.isValid)
        XCTAssertTrue(report.issues.contains(where: { $0.contains("bin/wine") }))
        XCTAssertTrue(report.issues.contains(where: { $0.contains("bin/wineserver") }))
        XCTAssertTrue(report.issues.contains(where: { $0.contains("mtld3d.conf") }))
        XCTAssertTrue(report.issues.contains(where: { $0.contains("runtime-lock.json") }))
    }

    func testValidateProvenanceAcceptsPreview330ARM64FEXRuntime() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseRuntimeProvFEX-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("lib/aarch64"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("share/wowsilicon"), withIntermediateDirectories: true)

        for name in ["wine", "wineserver"] {
            let exe = root.appendingPathComponent("bin/\(name)")
            try Data("#!/bin/sh\n".utf8).write(to: exe)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        }
        try Data("# mtld3d\n".utf8).write(to: root.appendingPathComponent("lib/mtld3d.conf"))
        // Preview 3.3.0 stores runtimeRevision as integer 18.
        try Data(#"{"runtimeRevision":18,"wine":{"version":"11.13"},"mtld3d":{"version":"v0.13.0"}}"#.utf8)
            .write(to: root.appendingPathComponent("share/wowsilicon/runtime-lock.json"))
        try Data(#"{"macOSMinimumVersion":"26.5","fex":{"sourceCommit":"e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6"}}"#.utf8)
            .write(to: root.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json"))

        let report = BundledWineRuntime.validateProvenance(rootURL: root)
        XCTAssertTrue(report.isValid, report.issues.joined(separator: "; "))
        XCTAssertEqual(report.runtimeRevision, "r18")
        XCTAssertEqual(BundledWineRuntime.effectiveX87(.rosettaX87, root: root), .disabled)
        XCTAssertEqual(report.mtld3dVersion, "v0.13.0")
        XCTAssertTrue(report.isARM64FEX)
        XCTAssertEqual(report.minimumMacOSVersion, "26.5")
        XCTAssertEqual(report.fexCommit, "e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6")

        let env = BundledWineRuntime.makeEnvironment(
            resourceURL: nil,
            environment: [BundledWineRuntime.environmentOverride: root.path]
        )
        XCTAssertTrue(env["DYLD_LIBRARY_PATH"]?.hasPrefix(root.appendingPathComponent("lib/aarch64").path) == true)
    }
}
