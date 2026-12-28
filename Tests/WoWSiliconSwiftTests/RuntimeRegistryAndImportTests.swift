import Foundation
import XCTest
@testable import WoWSiliconSwift

final class RuntimeRegistryAndImportTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDownWithError() throws {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        try super.tearDownWithError()
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ts-registry-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    func testRegistryRoundTripAndCorruptBackupProtection() throws {
        let base = try makeTempDir()
        var registry = RuntimeRegistry.makeDefault()
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .checkingCompatibility)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .available)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .downloading)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .downloaded)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .verifyingArchive)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .extracting)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .verifyingComponents)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .installing)
        try registry.recordTransition(id: StandardRuntime.fex.id, to: .installed, installedPath: base.path, installedBytes: 1234)
        try RuntimeRegistry.save(registry, storageBase: base)

        let reloaded = RuntimeRegistry.load(storageBase: base)
        XCTAssertFalse(reloaded.decodeFailed)
        XCTAssertEqual(reloaded.registry.records[StandardRuntime.fex.id]?.state, .installed)
        XCTAssertEqual(reloaded.registry.records[StandardRuntime.fex.id]?.installedBytes, 1234)

        // Corrupt JSON is preserved rather than silently overwritten.
        let fileURL = RuntimeRegistry.registryFileURL(storageBase: base)
        try Data("{corrupt".utf8).write(to: fileURL)
        let corruptLoad = RuntimeRegistry.load(storageBase: base)
        XCTAssertTrue(corruptLoad.decodeFailed)
        XCTAssertNotNil(corruptLoad.backupURL)
        if let backup = corruptLoad.backupURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
        }
    }

    func testRegistryRejectsIllegalTransition() {
        var registry = RuntimeRegistry.makeDefault()
        XCTAssertThrowsError(try registry.recordTransition(id: StandardRuntime.rosetta.id, to: .active))
    }

    func testLegacyMigrationIsIdempotentAndNonDestructive() throws {
        let base = try makeTempDir()
        var manager = VersionManager.makeDefault()
        manager.rosettaProfiles = [VersionManager.defaultCurrentVersionID]
        var registry = RuntimeRegistry.makeDefault()
        let first = registry.migrateLegacySelection(from: manager, storageBase: base)
        XCTAssertTrue(first)
        XCTAssertTrue(registry.migratedFromLegacy)
        let second = registry.migrateLegacySelection(from: manager, storageBase: base)
        XCTAssertFalse(second)
    }

    func testOperationCoordinatorSerializesConflictingOperations() async throws {
        let coordinator = RuntimeOperationCoordinator()
        let lease = try await coordinator.acquire(.install, runtimeID: StandardRuntime.fex.id)
        let busy = await coordinator.isBusy(runtimeID: StandardRuntime.fex.id)
        XCTAssertTrue(busy)
        do {
            _ = try await coordinator.acquire(.repair, runtimeID: StandardRuntime.fex.id)
            XCTFail("Expected operationInProgress error")
        } catch let error as RuntimeOperationCoordinator.CoordinationError {
            if case .operationInProgress = error {
                // expected
            } else {
                XCTFail("Unexpected coordination error: \(error)")
            }
        }
        await coordinator.release(lease)
        let stillBusy = await coordinator.isBusy(runtimeID: StandardRuntime.fex.id)
        XCTAssertFalse(stillBusy)
    }

    func testStorageCleanupNeverDeletesBottlesOrActiveRuntime() throws {
        let base = try makeTempDir()
        let stagingFile = base.appendingPathComponent("Staging/abandoned.tmp")
        try FileManager.default.createDirectory(at: stagingFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 64).write(to: stagingFile)

        let bottleFile = base.appendingPathComponent("Bottles/fex-preview-3.3.0-r18/system.reg")
        try FileManager.default.createDirectory(at: bottleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("REG".utf8).write(to: bottleFile)

        let summaryBefore = RuntimeRegistry.storageSummary(storageBase: base, launcherAppURL: nil)
        XCTAssertEqual(summaryBefore.stagingBytes, 64)
        XCTAssertEqual(summaryBefore.fexBottleBytes, 3)

        let freed = RuntimeRegistry.cleanAbandonedStaging(storageBase: base)
        XCTAssertGreaterThanOrEqual(freed, 64)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bottleFile.path))
    }

    func testImportRejectsSourceInsideManagedStorage() throws {
        let base = try makeTempDir()
        let inside = StandardRuntime.installedRoot(descriptor: .fex, storageBase: base)
        let wine = inside.appendingPathComponent("Wine", isDirectory: true)
        let patching = inside.appendingPathComponent("Patching", isDirectory: true)
        try FileManager.default.createDirectory(at: wine, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: patching, withIntermediateDirectories: true)
        let candidate = RuntimeImportService.ImportCandidate(
            id: "test-inside",
            descriptorID: StandardRuntime.fex.id,
            sourceKind: .importedBundle,
            sourceURL: inside,
            wineRoot: wine,
            patchingRoot: patching,
            displayLabel: "Test",
            estimatedBytes: 1024,
            isVerified: false,
            notes: []
        )
        XCTAssertThrowsError(try RuntimeImportService.importCandidate(candidate, storageBase: base, availableDiskBytes: 10_000_000_000))
    }
}
