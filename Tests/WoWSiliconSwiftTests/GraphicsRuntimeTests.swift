import XCTest
@testable import WoWSiliconSwift

final class GraphicsRuntimeTests: XCTestCase {
    func testMTLD3DConfigEnvironmentValueRespectsBackendAndCustomOverride() {
        var gs = GraphicsSettings(backend: .mtld3d, mtld3dColorSpace: "accurate", mtld3dMaxFPS: 120)
        XCTAssertEqual(gs.mtld3dConfigEnvironmentValue(customEnvironment: ""), "color.space=accurate;present.maxFps=120")
        XCTAssertNil(gs.mtld3dConfigEnvironmentValue(customEnvironment: "MTLD3D_CONFIG=color.space=passthrough"))

        gs.backend = .d9vk
        XCTAssertNil(gs.mtld3dConfigEnvironmentValue(customEnvironment: ""))

        var empty = GraphicsSettings(backend: .mtld3d)
        XCTAssertNil(empty.mtld3dConfigEnvironmentValue(customEnvironment: ""))
        empty.mtld3dColorSpace = "passthrough"
        XCTAssertEqual(empty.mtld3dConfigEnvironmentValue(customEnvironment: ""), "color.space=passthrough")
    }

    func testGraphicsSettingsDecodesLegacyJSONWithoutMTLD3DFields() throws {
        let json = Data(#"{"backend":"mtld3d","hdrEnabled":false,"windowMode":"windowed","resolution":"1920x1080","refreshRate":60,"vsync":false}"#.utf8)
        let decoded = try JSONDecoder().decode(GraphicsSettings.self, from: json)
        XCTAssertEqual(decoded.backend, .mtld3d)
        XCTAssertNil(decoded.mtld3dColorSpace)
        XCTAssertNil(decoded.mtld3dMaxFPS)
    }

    func testSwitchPreservesRosettaPreferenceButFEXUsesPreview() {
        for saved in VulkanDriver.allCases {
            XCTAssertEqual(GraphicsRuntime.driver(saved, fex: true), .kosmicKrisp)
            XCTAssertEqual(GraphicsRuntime.driver(saved, fex: false), saved)
            XCTAssertNotEqual(GraphicsRuntime.expectedHash(saved, fex: false), GraphicsRuntime.previewHash)
        }
    }

    func testSurfaceFailureIsSpecific() {
        let log = "DXVK: v1.10.3-20230507-async (macOS)\nRequired Vulkan extension VK_KHR_surface not supported\nterminate called after throwing an instance of 'dxvk::DxvkError'"
        XCTAssertEqual(WineOutputClassifier.classify(exitCode: 3, duration: 2, outputTail: log), .vulkanSurfaceMissing)
        XCTAssertEqual(WineOutputClassifier.classify(exitCode: 3, duration: 2, outputTail: ""), .exitedAtStartup(code: 3))
    }

    func testBothVulkanSelectorsUseOneQuotedPath() {
        let manifest = URL(fileURLWithPath: "/Test App/driver.json")
        let pair = BundledWineRuntime.driverAssignments(manifest, fex: true)
        XCTAssertEqual(pair, "VK_ICD_FILENAMES='/Test App/driver.json' VK_DRIVER_FILES='/Test App/driver.json'")
        let custom = "VK_ICD_FILENAMES=stale;VK_DRIVER_FILES=wrong"
        XCTAssertEqual(BundledWineRuntime.shellEnvironmentAssignments(custom), "")
        let env = BundledWineRuntime.makeEnvironment(customVariables: custom, winePrefixURL: manifest,
            resourceURL: nil, environment: ["VK_ADD_DRIVER_FILES": "old"])
        for key in BundledWineRuntime.graphicsEnvironmentKeys { XCTAssertNil(env[key]) }
    }

    func testRepairBacksUpOnceRejectsWrongHashAndLinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let target = root.appendingPathComponent("d3d9.dll")
        let original = Data("custom".utf8)
        try original.write(to: target)
        try Data("preview".utf8).write(to: source)
        let hash = try XCTUnwrap(TurtleClientFingerprint.sha256Hex(of: source))
        XCTAssertThrowsError(try GraphicsRuntime.install(source: source, destination: target, expected: "wrong"))
        XCTAssertEqual(try Data(contentsOf: target), original)
        for _ in 0..<2 { try GraphicsRuntime.install(source: source, destination: target, expected: hash) }
        let backups = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("d3d9.dll.backup-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(backups.first)), original)
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try GraphicsRuntime.install(source: source, destination: link, expected: hash))
        XCTAssertThrowsError(try GraphicsRuntime.validateRuntime(root: root, backend: .mtld3d))
        XCTAssertThrowsError(try GraphicsRuntime.validateRuntime(root: root, backend: .d9vk))
    }
}
