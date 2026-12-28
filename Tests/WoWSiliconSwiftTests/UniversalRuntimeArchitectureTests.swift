import Foundation
import XCTest
@testable import WoWSiliconSwift

final class UniversalRuntimeArchitectureTests: XCTestCase {
    func testBothReleaseManifestsDecodeAndMatchDescriptors() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manifestsDir = repoRoot.appendingPathComponent("Packaging/RuntimeManifests", isDirectory: true)
        let files: [(String, StandardRuntime.RuntimeDescriptor)] = [
            ("fex-preview-3.3.0-r18.json", .fex),
            ("rosetta-v3.2.2-r17.json", .rosetta),
        ]

        for (filename, descriptor) in files {
            let url = manifestsDir.appendingPathComponent(filename)
            let data = try Data(contentsOf: url)
            let manifest = try JSONDecoder().decode(RuntimeReleaseManifest.self, from: data)
            XCTAssertEqual(manifest.schemaVersion, 2)
            XCTAssertEqual(manifest.id, descriptor.id)
            XCTAssertEqual(manifest.family, descriptor.engine)
            XCTAssertEqual(manifest.expectedArchiveBytes, descriptor.bytes)
            XCTAssertEqual(manifest.archiveSHA256, descriptor.sha256)
            XCTAssertEqual(manifest.minimumMacOSVersion, descriptor.minimumMacOSVersion)
            XCTAssertEqual(manifest.downloadURL, descriptor.url)
        }
    }

    func testFEXBinWineWrapperPinRegression() {
        let fex = StandardRuntime.fex
        let wrapperPin = fex.requiredWineFiles.first { $0.relativePath == "bin/wine" }
        XCTAssertNotNil(wrapperPin)
        XCTAssertNil(wrapperPin?.requiredArch, "Preview 3.3.0 bin/wine is a 240-byte bash wrapper, not a Mach-O binary.")
        XCTAssertEqual(wrapperPin?.bytes, 240)
        XCTAssertEqual(wrapperPin?.sha256, "5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427")

        let innerWinePin = fex.requiredWineFiles.first { $0.relativePath == "lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine" }
        XCTAssertNotNil(innerWinePin)
        XCTAssertEqual(innerWinePin?.requiredArch, .arm64)
        XCTAssertEqual(innerWinePin?.bytes, 71_408)
        XCTAssertEqual(innerWinePin?.sha256, "e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad")
    }

    func testConservativeHostCompatibilityGates() {
        let mac14 = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
        let mac26_2 = OperatingSystemVersion(majorVersion: 26, minorVersion: 2, patchVersion: 0)
        let mac26_5 = OperatingSystemVersion(majorVersion: 26, minorVersion: 5, patchVersion: 0)

        // Launcher targets macOS 14.0, but r17 Wine Mach-O minos is 26.2 (KosmicKrisp 26.5).
        let rosetta14 = RuntimeProviders.rosetta.checkHostCompatibility(currentMacOS: mac14, isARM64Host: true, isAppleRosettaInstalled: true)
        XCTAssertFalse(rosetta14.isSupported)
        XCTAssertEqual(rosetta14.requiredMacOSVersion, "26.2")

        let rosetta26_2 = RuntimeProviders.rosetta.checkHostCompatibility(currentMacOS: mac26_2, isARM64Host: true, isAppleRosettaInstalled: false)
        XCTAssertTrue(rosetta26_2.isSupported)
        XCTAssertTrue(rosetta26_2.isRecommended)
        XCTAssertTrue(rosetta26_2.missingSystemDependencies.contains("Apple Rosetta 2"))
        XCTAssertTrue(rosetta26_2.notes.contains { $0.contains("26.5") })

        let fex26_2 = RuntimeProviders.fex.checkHostCompatibility(currentMacOS: mac26_2, isARM64Host: true, isAppleRosettaInstalled: false)
        XCTAssertFalse(fex26_2.isSupported)

        let fex26_5 = RuntimeProviders.fex.checkHostCompatibility(currentMacOS: mac26_5, isARM64Host: true, isAppleRosettaInstalled: false)
        XCTAssertTrue(fex26_5.isSupported)
        XCTAssertFalse(fex26_5.isRecommended)

        let fexIntel = RuntimeProviders.fex.checkHostCompatibility(currentMacOS: mac26_5, isARM64Host: false, isAppleRosettaInstalled: false)
        XCTAssertFalse(fexIntel.isSupported)
    }

    func testLifecycleStateMachineRejectsUnverifiedActivation() {
        XCTAssertFalse(RuntimeLifecycleState.notInstalled.canTransition(to: .downloading))
        XCTAssertFalse(RuntimeLifecycleState.downloading.canTransition(to: .active))
        XCTAssertFalse(RuntimeLifecycleState.extracting.canTransition(to: .installed))
        XCTAssertTrue(RuntimeLifecycleState.downloading.canTransition(to: .downloaded))
        XCTAssertTrue(RuntimeLifecycleState.downloaded.canTransition(to: .verifyingArchive))
        XCTAssertTrue(RuntimeLifecycleState.verifyingArchive.canTransition(to: .extracting))
        XCTAssertTrue(RuntimeLifecycleState.extracting.canTransition(to: .verifyingComponents))
        XCTAssertTrue(RuntimeLifecycleState.verifyingComponents.canTransition(to: .installing))
        XCTAssertTrue(RuntimeLifecycleState.installing.canTransition(to: .installed))
        XCTAssertTrue(RuntimeLifecycleState.installed.canTransition(to: .active))
        XCTAssertTrue(RuntimeLifecycleState.downloading.canTransition(to: .downloadCancelled))
        XCTAssertTrue(RuntimeLifecycleState.downloadPaused.canTransition(to: .downloading))
    }

    func testLaunchContextRejectsCrossRuntimeContamination() {
        let root = URL(fileURLWithPath: "/tmp/runtimes/fex-preview-3.3.0-r18/current", isDirectory: true)
        let compat = RuntimeHostCompatibility(
            runtimeID: StandardRuntime.fex.id,
            isSupported: true,
            isRecommended: true,
            hostArchitectureOK: true,
            macOSVersionOK: true,
            requiredMacOSVersion: "26.5",
            currentMacOSVersion: "26.5.0",
            missingSystemDependencies: [],
            reasons: [],
            notes: []
        )
        let valid = RuntimeLaunchContext(
            runtimeID: StandardRuntime.fex.id,
            family: .fex,
            runtimeVersion: "Preview3.3.0",
            runtimeInstallRoot: root,
            wineRoot: root.appendingPathComponent("Wine", isDirectory: true),
            patchingRoot: root.appendingPathComponent("Patching", isDirectory: true),
            wineExecutable: root.appendingPathComponent("Wine/bin/wine"),
            wineserverExecutable: root.appendingPathComponent("Wine/bin/wineserver"),
            winePrefix: URL(fileURLWithPath: "/tmp/Bottles/fex-preview-3.3.0-r18"),
            graphicsBackend: .d9vk,
            vulkanDriver: .kosmicKrisp,
            vulkanManifestURL: root.appendingPathComponent("Wine/lib/vulkan/icd.d/KosmicKrisp_icd.json"),
            d3d9SourceURL: root.appendingPathComponent("Patching/dxvk-kosmickrisp/d3d9.dll"),
            expectedD3D9SHA256: GraphicsRuntime.previewHash,
            dllLoaderURL: root.appendingPathComponent("Patching/DllLoader/libDllLdr.dll"),
            libSiliconPatchURL: root.appendingPathComponent("Patching/libSiliconPatch/vanilla/libSiliconPatch.dll"),
            x87Backend: .disabled,
            cacheDirectory: URL(fileURLWithPath: "/tmp/Bottles/fex-preview-3.3.0-r18/graphics-cache"),
            gameExecutableURL: URL(fileURLWithPath: "/tmp/Game/WoW.exe"),
            provenanceRevision: 18,
            hostCompatibility: compat
        )
        XCTAssertNoThrow(try valid.validate())

        let mixedBottle = RuntimeLaunchContext(
            runtimeID: valid.runtimeID,
            family: .fex,
            runtimeVersion: valid.runtimeVersion,
            runtimeInstallRoot: valid.runtimeInstallRoot,
            wineRoot: valid.wineRoot,
            patchingRoot: valid.patchingRoot,
            wineExecutable: valid.wineExecutable,
            wineserverExecutable: valid.wineserverExecutable,
            winePrefix: URL(fileURLWithPath: "/tmp/Bottles/rosetta-v3.2.2-r17"),
            graphicsBackend: .d9vk,
            vulkanDriver: .kosmicKrisp,
            vulkanManifestURL: valid.vulkanManifestURL,
            d3d9SourceURL: valid.d3d9SourceURL,
            expectedD3D9SHA256: valid.expectedD3D9SHA256,
            dllLoaderURL: valid.dllLoaderURL,
            libSiliconPatchURL: valid.libSiliconPatchURL,
            x87Backend: .disabled,
            cacheDirectory: valid.cacheDirectory,
            gameExecutableURL: valid.gameExecutableURL,
            provenanceRevision: 18,
            hostCompatibility: compat
        )
        XCTAssertThrowsError(try mixedBottle.validate())
    }

    func testFailureClassificationCoversKeyErrors() {
        XCTAssertEqual(UniversalRuntimeManager.classifyFailure(RosettaInstallerError.appleRosettaMissing), .missingAppleRosetta)
        XCTAssertEqual(UniversalRuntimeManager.classifyFailure(StandardRuntimeError.notInstalled("missing")), .missingRuntime)
        XCTAssertEqual(UniversalRuntimeManager.classifyFailure(StandardRuntimeError.checksumMismatch(path: "a", expected: "b", actual: "c")), .invalidRuntime)
        XCTAssertEqual(UniversalRuntimeManager.classifyFailure(NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "VK_KHR_surface not supported"])), .missingVulkanExtension)
        XCTAssertEqual(UniversalRuntimeManager.classifyFailure(NSError(domain: "test", code: 2, userInfo: [NSLocalizedDescriptionKey: "Client d3d9.dll does not match"])), .graphicsVersionMismatch)
    }

    func testDownloaderAndExtractorURLRules() {
        XCTAssertNoThrow(try RuntimeDownloader.validateDownloadURL(StandardRuntime.fex.url, descriptor: .fex, isRedirect: false))
        XCTAssertNoThrow(try RuntimeDownloader.validateDownloadURL(StandardRuntime.rosetta.url, descriptor: .rosetta, isRedirect: false))
        XCTAssertThrowsError(try RuntimeDownloader.validateDownloadURL(StandardRuntime.fex.url, descriptor: .rosetta, isRedirect: false))
        XCTAssertThrowsError(try RuntimeDownloader.validateDownloadURL(
            URL(string: "http://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip")!,
            descriptor: .fex,
            isRedirect: false
        ))
    }
}
