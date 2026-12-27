import Foundation

enum MigrationService {
    static let legacyDirectoryName = "TurtleSilicon"
    static let currentDirectoryName = AppIdentity.supportDirectoryName
    static let isLegacyMigrationEnabled = AppIdentity.legacyMigrationEnabled

    static func legacyDirectoryExists(
        supportDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> Bool {
        guard isLegacyMigrationEnabled else { return false }
        guard let support = supportDirectory ?? applicationSupportURL(fileManager: fileManager) else { return false }
        let legacy = support.appendingPathComponent(legacyDirectoryName, isDirectory: true)
        return fileManager.fileExists(atPath: legacy.path)
    }

    /// Disabled on Tortoise Silicon Mod (TS-03 / ADR-003).
    /// Previously this method moved colliding entries out of `TurtleSilicon` into `WoWSilicon`
    /// and deleted the legacy directory, which could destroy colliding user files.
    static func migrate(
        supportDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) throws {
        guard isLegacyMigrationEnabled else { return }
        throw MigrationError.disabledOnFork
    }

    private static func applicationSupportURL(fileManager: FileManager) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }
}

enum MigrationError: Error {
    case unableToLocateSupportDirectory
    case disabledOnFork
}
