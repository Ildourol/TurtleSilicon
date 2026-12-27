import Foundation
import XCTest
@testable import WoWSiliconSwift

final class IsolationAndIdentityTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testIdentityAvoidsUpstreamAndLegacyTurtleSiliconNames() {
        XCTAssertEqual(AppIdentity.bundleIdentifier, "com.tortoisesilicon.mod")
        XCTAssertEqual(AppIdentity.supportDirectoryName, "TortoiseSiliconMod")
        XCTAssertEqual(AppIdentity.defaultBottleDirectoryName, "TortoiseSiliconMod")
        XCTAssertNotEqual(AppIdentity.supportDirectoryName, "WoWSilicon")
        XCTAssertNotEqual(AppIdentity.supportDirectoryName, "TurtleSilicon")
        XCTAssertNotEqual(AppIdentity.defaultBottleDirectoryName, "WoWSilicon")
        XCTAssertNotEqual(AppIdentity.defaultBottleDirectoryName, "TurtleSilicon")
        XCTAssertNil(AppIdentity.telemetryEndpointURL)
        XCTAssertFalse(AppIdentity.legacyMigrationEnabled)
    }

    func testMigrationServiceIsDisabledNoOpAndPreservesSentinels() throws {
        let support = try makeTemporaryDirectory()
        let turtle = support.appendingPathComponent("TurtleSilicon", isDirectory: true)
        let wowsilicon = support.appendingPathComponent("WoWSilicon", isDirectory: true)
        try FileManager.default.createDirectory(at: turtle, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wowsilicon, withIntermediateDirectories: true)

        let turtleSentinel = turtle.appendingPathComponent("prefs.json")
        let wowsiliconSentinel = wowsilicon.appendingPathComponent("prefs.json")
        try Data("turtle-sentinel".utf8).write(to: turtleSentinel)
        try Data("wowsilicon-sentinel".utf8).write(to: wowsiliconSentinel)

        XCTAssertFalse(MigrationService.isLegacyMigrationEnabled)
        XCTAssertFalse(MigrationService.legacyDirectoryExists(supportDirectory: support))
        try MigrationService.migrate(supportDirectory: support)

        XCTAssertEqual(try Data(contentsOf: turtleSentinel), Data("turtle-sentinel".utf8))
        XCTAssertEqual(try Data(contentsOf: wowsiliconSentinel), Data("wowsilicon-sentinel".utf8))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: support.appendingPathComponent(AppIdentity.supportDirectoryName).path
        ))
    }

    func testAudioControlURLsResolveUnderIsolatedSupportDirectory() {
        let support = URL(fileURLWithPath: "/tmp/test-support", isDirectory: true)
        XCTAssertEqual(
            SpatialAudioService.controlURL(applicationSupportURL: support).path,
            "/tmp/test-support/TortoiseSiliconMod/spatial-audio-mode"
        )
        XCTAssertEqual(
            SpatialAudioService.normalizeAudioControlURL(applicationSupportURL: support).path,
            "/tmp/test-support/TortoiseSiliconMod/normalize-audio"
        )
    }

    @MainActor
    func testTelemetryWithNilEndpointPerformsNoNetworkRequests() async {
        let counter = RequestCounter()
        let service = TelemetryService(
            baseURL: nil,
            httpClient: { _ in
                await counter.increment()
                return TelemetryHTTPResult(data: Data(), statusCode: 200, retryAfter: nil)
            },
            randomSample: { 0 }
        )
        service.setClientTelemetryEnabled(true)

        let prefs = UserPrefs(
            telemetryEnabled: true,
            telemetryConsentAsked: true,
            telemetryInstallID: "test-install"
        )
        let context = TelemetryEventContext(version: nil)

        XCTAssertNil(service.recordLaunch(prefs: prefs, context: context))
        XCTAssertNil(service.recordWowStart(prefs: prefs, context: context))
        XCTAssertNil(service.updateGameRunning(true))
        let count = await counter.value()
        XCTAssertEqual(count, 0)
    }

    @MainActor
    func testUpdaterIsUnconfiguredWhenFeedAndKeyAreEmpty() {
        XCTAssertFalse(UpdaterService.isConfigured)
    }

    func testPackagingInfoPlistIsolatesIdentityAndDisablesUpstreamSparkle() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistURL = packageRoot.appendingPathComponent("Packaging/Info.plist")
        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )

        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, AppIdentity.bundleIdentifier)
        XCTAssertEqual(plist["CFBundleDisplayName"] as? String, AppIdentity.displayName)
        XCTAssertEqual(plist["CFBundleName"] as? String, AppIdentity.displayName)
        XCTAssertEqual(plist["SUEnableAutomaticChecks"] as? Bool, false)
        XCTAssertEqual(plist["SUFeedURL"] as? String, "")
        XCTAssertEqual(plist["SUPublicEDKey"] as? String, "")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseSiliconIsolationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}

private actor RequestCounter {
    private var count = 0
    func increment() { count += 1 }
    func value() -> Int { count }
}
