import XCTest
@testable import WoWSiliconSwift

final class VersionStoreTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDownWithError() throws {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs.removeAll()
        try super.tearDownWithError()
    }

    func testSaveAndLoadRoundTripsCustomProfileAndDefaults() throws {
        let supportURL = try makeTemporaryDirectory()
        let store = VersionStore(supportDirectory: supportURL)
        let custom = GameVersion(
            id: "custom",
            displayName: "Custom",
            wowVersion: "1.12.1",
            gamePath: "/Games/WoW",
            executableName: "WoW.exe",
            supportsVanillaTweaks: true,
            supportsDLLLoading: true,
            usesRosettaPatching: true,
            settings: VersionSettings(enableMetalHud: true)
        )
        var manager = VersionManager.makeDefault()
        manager.currentVersionID = "custom"
        manager.versions["custom"] = custom

        try store.save(manager: manager)
        let result = store.loadVersionManager()

        XCTAssertFalse(result.decodeFailed)
        XCTAssertEqual(result.manager.currentVersionID, "custom")
        XCTAssertEqual(result.manager.versions["custom"]?.gamePath, "/Games/WoW")
        XCTAssertEqual(result.manager.versions["custom"]?.settings.enableMetalHud, true)
        XCTAssertNotNil(result.manager.versions["vanillasilicon"])
        XCTAssertNil(result.manager.versions["burningsilicon"])
        XCTAssertNil(result.manager.versions["wrathsilicon"])
    }

    func testUnknownProfileKindRoundTripsUnchanged() throws {
        let json = Data(#"{"id":"future","display_name":"Future","profile_kind":"future_kind","wow_version":"1.12.1"}"#.utf8)
        let decoded = try JSONDecoder().decode(GameVersion.self, from: json)
        XCTAssertEqual(decoded.profileKind, .unknown("future_kind"))
        XCTAssertTrue(decoded.profileKind.isUnknown)

        let reencoded = try JSONEncoder().encode(decoded)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: reencoded) as? [String: Any])
        XCTAssertEqual(object["profile_kind"] as? String, "future_kind")
    }

    func testEnsureDefaultsPreservesConfiguredLegacyProfile() {
        var manager = VersionManager.makeDefault()
        manager.versions["wrathsilicon"] = GameVersion(
            id: "wrathsilicon",
            displayName: "Custom Wrath",
            wowVersion: "3.3.5a",
            gamePath: "/Games/MyWrath",
            executableName: "WoW.exe",
            supportsVanillaTweaks: false,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )
        manager.versions["burningsilicon"] = GameVersion(
            id: "burningsilicon",
            displayName: "BurningSilicon (2.4.3)",
            wowVersion: "2.4.3",
            gamePath: "",
            executableName: "WoW.exe",
            supportsVanillaTweaks: false,
            supportsDLLLoading: true,
            usesRosettaPatching: true
        )

        manager.ensureDefaults()

        XCTAssertNotNil(manager.versions["wrathsilicon"], "Configured profile must not be deleted")
        XCTAssertNil(manager.versions["burningsilicon"], "Unconfigured legacy default is cleaned up")
    }

    func testLoadBacksUpCorruptVersionsFileBeforeReturningDefaults() throws {
        let supportURL = try makeTemporaryDirectory()
        let versionsURL = supportURL.appendingPathComponent("\(AppIdentity.supportDirectoryName)/versions.json")
        try FileManager.default.createDirectory(at: versionsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{ not json".write(to: versionsURL, atomically: true, encoding: .utf8)

        let result = VersionStore(supportDirectory: supportURL).loadVersionManager()

        XCTAssertTrue(result.decodeFailed)
        XCTAssertFalse(result.persistenceBlocked)
        let backupURL = try XCTUnwrap(result.corruptBackupURL)
        XCTAssertTrue(backupURL.lastPathComponent.hasPrefix("versions.json.corrupt-"))
        XCTAssertEqual(try String(contentsOf: backupURL, encoding: .utf8), "{ not json")
        XCTAssertFalse(FileManager.default.fileExists(atPath: versionsURL.path))
        XCTAssertEqual(result.manager.currentVersionID, VersionManager.defaultCurrentVersionID)
        XCTAssertEqual(Set(result.manager.versions.keys), Set(VersionManager.defaultVersions.keys))
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testLoadMergesLegacyVersionManagerWhenNewStoreHasNoPaths() throws {
        let supportURL = try makeTemporaryDirectory()
        let legacyURL = supportURL.appendingPathComponent("\(AppIdentity.supportDirectoryName)/version_manager.json")
        try FileManager.default.createDirectory(at: legacyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        {
          "current_version_id": "vanillasilicon",
          "versions": {
            "vanillasilicon": {
              "game_path": "/Games/TurtleWoW",
              "settings": {
                "environment_variables": "FOO=BAR",
                "auto_delete_wdb": false,
                "enable_metal_hud": true,
                "show_terminal_normally": true,
                "enable_lib_silicon_patch": true
              }
            }
          }
        }
        """.write(to: legacyURL, atomically: true, encoding: .utf8)

        let result = VersionStore(supportDirectory: supportURL).loadVersionManager()
        let vanilla = try XCTUnwrap(result.manager.versions["vanillasilicon"])

        XCTAssertEqual(result.manager.currentVersionID, "vanillasilicon")
        XCTAssertEqual(vanilla.gamePath, "/Games/TurtleWoW")
        XCTAssertEqual(vanilla.settings.environmentVariables, "FOO=BAR")
        XCTAssertFalse(vanilla.settings.autoDeleteWdb)
        XCTAssertTrue(vanilla.settings.enableMetalHud)
        XCTAssertTrue(vanilla.settings.showTerminalNormally)
    }

    func testProfileSelectionPreservesDistinctSettingsAcrossSaveAndLoad() throws {
        let supportURL = try makeTemporaryDirectory()
        let store = VersionStore(supportDirectory: supportURL)
        let firstSettings = VersionSettings(
            enableVanillaTweaks: true,
            autoDeleteWdb: true,
            enableMetalHud: true,
            showTerminalNormally: true,
            environmentVariables: "PROFILE=FIRST",
            vanillaTweaksParameters: "--first",
            graphicsSettings: GraphicsSettings(backend: .mtld3d, resolution: "1920x1080"),
            x87Backend: .x87Sidecar
        )
        let secondSettings = VersionSettings(
            enableVanillaTweaks: false,
            autoDeleteWdb: false,
            enableMetalHud: false,
            showTerminalNormally: false,
            environmentVariables: "PROFILE=SECOND",
            vanillaTweaksParameters: "--second",
            graphicsSettings: GraphicsSettings(backend: .d9vk, resolution: "2560x1440"),
            x87Backend: .disabled
        )
        var manager = VersionManager(
            currentVersionID: "first",
            versions: [
                "first": GameVersion(
                    id: "first",
                    displayName: "First",
                    wowVersion: "1.12.1",
                    executableName: "WoW.exe",
                    supportsVanillaTweaks: true,
                    supportsDLLLoading: true,
                    usesRosettaPatching: true,
                    settings: firstSettings
                ),
                "second": GameVersion(
                    id: "second",
                    displayName: "Second",
                    wowVersion: "1.12.1",
                    executableName: "WoW.exe",
                    supportsVanillaTweaks: true,
                    supportsDLLLoading: true,
                    usesRosettaPatching: true,
                    settings: secondSettings
                )
            ]
        )

        manager.setCurrentVersion(id: "second")
        manager.setCurrentVersion(id: "first")
        manager.setCurrentVersion(id: "second")

        XCTAssertEqual(manager.versions["first"]?.settings, firstSettings)
        XCTAssertEqual(manager.versions["second"]?.settings, secondSettings)

        try store.save(manager: manager)
        let reloaded = store.loadVersionManager()

        XCTAssertFalse(reloaded.requiresLegacyPrefsMigration)
        XCTAssertEqual(reloaded.manager.currentVersionID, "second")
        XCTAssertEqual(reloaded.manager.versions["first"]?.settings, firstSettings)
        XCTAssertEqual(reloaded.manager.versions["second"]?.settings, secondSettings)
    }

    func testMissingVersionStoreRequestsLegacyPreferencesMigrationOnlyOnce() throws {
        let supportURL = try makeTemporaryDirectory()
        let store = VersionStore(supportDirectory: supportURL)

        let initial = store.loadVersionManager()
        XCTAssertTrue(initial.requiresLegacyPrefsMigration)

        try store.save(manager: initial.manager)
        let reloaded = store.loadVersionManager()
        XCTAssertFalse(reloaded.requiresLegacyPrefsMigration)
    }

    func testSavingUnchangedManagerDoesNotRewriteFile() throws {
        let supportURL = try makeTemporaryDirectory()
        let store = VersionStore(supportDirectory: supportURL)
        let manager = VersionManager.makeDefault()
        let versionsURL = supportURL.appendingPathComponent("\(AppIdentity.supportDirectoryName)/versions.json")

        try store.save(manager: manager)
        let originalModificationDate = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: originalModificationDate],
            ofItemAtPath: versionsURL.path
        )

        try store.save(manager: manager)

        let attributes = try FileManager.default.attributesOfItem(atPath: versionsURL.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, originalModificationDate)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WoWSiliconSwiftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempURLs.append(url)
        return url
    }
}
