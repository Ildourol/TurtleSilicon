import Foundation

/// Canonical product and isolation identity for Tortoise Silicon Mod.
///
/// Deliberately avoids both upstream `WoWSilicon` and legacy `TurtleSilicon`
/// (which `MigrationService` previously treated as a removable legacy folder).
enum AppIdentity {
    static let displayName = "Tortoise Silicon Mod"
    static let bundleIdentifier = "com.tortoisesilicon.mod"
    static let supportDirectoryName = "TortoiseSiliconMod"
    static let defaultBottleDirectoryName = "TortoiseSiliconMod"
    static let osLogSubsystem = "com.tortoisesilicon.mod"
    static let launchQueueLabel = "com.tortoisesilicon.mod.launchservice.processes"

    /// Upstream telemetry is neutralized until a fork-owned, opt-in policy exists (ADR-005).
    static let telemetryEndpointURL: URL? = nil

    /// Automatic legacy directory/bottle migration is disabled to protect existing installs (ADR-003).
    static let legacyMigrationEnabled = false
}
