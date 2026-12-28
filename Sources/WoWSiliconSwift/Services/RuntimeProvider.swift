import Darwin
import Foundation

/// Provider-specific contract encapsulating FEX and Rosetta differences so the shared
/// launcher never scatters engine conditionals across services.
protocol RuntimeProvider: Sendable {
    var descriptor: StandardRuntime.RuntimeDescriptor { get }
    var channel: RuntimeChannel { get }
    var manifestFilename: String { get }
    var requiredSystemDependencies: [String] { get }
    var availableGraphicsBackends: [GraphicsBackend] { get }
    var availableVulkanDrivers: [VulkanDriver] { get }
    var supportedX87Strategies: [X87Backend] { get }
    var bottleDirectoryName: String { get }
    var dllLoaderSubdirectory: String { get }
    var usesWineRosettaDLL: Bool { get }
    var requiresIsolatedClientOverlay: Bool { get }

    func checkHostCompatibility(
        currentMacOS: OperatingSystemVersion,
        isARM64Host: Bool,
        isAppleRosettaInstalled: Bool
    ) -> RuntimeHostCompatibility

    func effectiveVulkanDriver(saved: VulkanDriver) -> VulkanDriver
    func effectiveX87Backend(saved: X87Backend) -> X87Backend
    func expectedD3D9SHA256(for driver: VulkanDriver) -> String
    func extraLaunchEnvironment() -> [String: String]
    func verify(stageURL: URL, fileManager: FileManager) throws
    func verifyGraphics(wineRoot: URL, backend: GraphicsBackend) throws
    func loadManifest(from bundle: Bundle) -> RuntimeReleaseManifest?
    func validateManifestParity(_ manifest: RuntimeReleaseManifest) -> [String]
    func diagnosticsNotes(currentMacOS: OperatingSystemVersion) -> [String]
}

extension RuntimeProvider {
    var id: String { descriptor.id }
    var family: StandardRuntime.RuntimeEngine { descriptor.engine }
    var displayName: String { descriptor.displayName }
    var releaseTag: String { descriptor.releaseTag }
    var archiveFormat: StandardRuntime.RuntimeArchiveFormat { descriptor.archiveFormat }

    func validateManifestParity(_ manifest: RuntimeReleaseManifest) -> [String] {
        var issues: [String] = []
        if manifest.schemaVersion != 2 { issues.append("schemaVersion \(manifest.schemaVersion) != 2") }
        if manifest.id != descriptor.id { issues.append("id \(manifest.id) != \(descriptor.id)") }
        if manifest.family != descriptor.engine { issues.append("family mismatch") }
        if manifest.upstreamTag != descriptor.releaseTag { issues.append("upstreamTag mismatch") }
        if manifest.upstreamCommitSHA != descriptor.upstreamCommit { issues.append("upstreamCommitSHA mismatch") }
        if manifest.runtimeRevision != descriptor.runtimeRevision { issues.append("runtimeRevision mismatch") }
        if manifest.wineVersion != descriptor.wineVersion { issues.append("wineVersion mismatch") }
        if manifest.wineCommitSHA != descriptor.wineCommit { issues.append("wineCommitSHA mismatch") }
        if manifest.fexCommitSHA != descriptor.fexCommit { issues.append("fexCommitSHA mismatch") }
        if manifest.downloadURL != descriptor.url { issues.append("downloadURL mismatch") }
        if manifest.archiveFormat != descriptor.archiveFormat { issues.append("archiveFormat mismatch") }
        if manifest.expectedArchiveBytes != descriptor.bytes { issues.append("expectedArchiveBytes mismatch") }
        if manifest.archiveSHA256.lowercased() != descriptor.sha256.lowercased() { issues.append("archiveSHA256 mismatch") }
        if manifest.minimumMacOSVersion != descriptor.minimumMacOSVersion { issues.append("minimumMacOSVersion mismatch") }
        if Set(manifest.forbiddenPatchingEntries) != Set(descriptor.forbiddenPatchingEntries) {
            issues.append("forbiddenPatchingEntries mismatch")
        }
        let manifestWine = Dictionary(uniqueKeysWithValues: manifest.requiredWineFiles.map { ($0.relativePath, $0.sha256?.lowercased()) })
        let descWine = Dictionary(uniqueKeysWithValues: descriptor.requiredWineFiles.map { ($0.relativePath, $0.sha256?.lowercased()) })
        if manifestWine != descWine {
            issues.append("requiredWineFiles pin set mismatch")
        }
        let manifestPatch = Dictionary(uniqueKeysWithValues: manifest.requiredPatchingFiles.map { ($0.relativePath, $0.sha256?.lowercased()) })
        let descPatchAll = descriptor.requiredPatchingFiles + (descriptor.id == StandardRuntime.rosetta.id ? descriptor.optionalX87Files : [])
        let descPatch = Dictionary(uniqueKeysWithValues: descPatchAll.map { ($0.relativePath, $0.sha256?.lowercased()) })
        if manifestPatch != descPatch {
            issues.append("requiredPatchingFiles pin set mismatch")
        }
        if let manifestLinks = manifest.pinnedSymlinkTargets, manifestLinks != descriptor.pinnedSymlinkTargets {
            issues.append("pinnedSymlinkTargets mismatch")
        }
        return issues
    }

    func loadManifest(from bundle: Bundle = .main) -> RuntimeReleaseManifest? {
        guard let resourceURL = bundle.resourceURL else { return nil }
        let candidates = [
            resourceURL
                .appendingPathComponent("RuntimeManifests", isDirectory: true)
                .appendingPathComponent(manifestFilename, isDirectory: false),
            resourceURL
                .appendingPathComponent(manifestFilename, isDirectory: false),
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let manifest = try? JSONDecoder().decode(RuntimeReleaseManifest.self, from: data),
               manifest.id == descriptor.id {
                return manifest
            }
        }
        return nil
    }

    func verify(stageURL: URL, fileManager: FileManager = .default) throws {
        try StandardRuntime.verifyStage(stageURL, descriptor: descriptor, fileManager: fileManager)
    }

    func installedRoot(storageBase: URL) -> URL {
        StandardRuntime.installedRoot(descriptor: descriptor, storageBase: storageBase)
    }

    func rollbackRoot(storageBase: URL) -> URL {
        StandardRuntime.rollbackRoot(descriptor: descriptor, storageBase: storageBase)
    }
}

/// Native ARM64 Wine 11.13 r18 + FEX (WoWSilicon Preview 3.3.0 ZIP).
struct FEXRuntimeProvider: RuntimeProvider {
    let descriptor: StandardRuntime.RuntimeDescriptor = StandardRuntime.fex
    let channel: RuntimeChannel = .fexPreview
    let manifestFilename = "fex-preview-3.3.0-r18.json"
    let requiredSystemDependencies: [String] = []
    let availableGraphicsBackends: [GraphicsBackend] = [.d9vk, .mtld3d]
    let availableVulkanDrivers: [VulkanDriver] = [.kosmicKrisp]
    let supportedX87Strategies: [X87Backend] = [.disabled]
    let bottleDirectoryName = "fex-preview-3.3.0-r18"
    let dllLoaderSubdirectory = "Patching/DllLoader"
    let usesWineRosettaDLL = false
    let requiresIsolatedClientOverlay = false

    func checkHostCompatibility(
        currentMacOS: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        isARM64Host: Bool = RuntimeHostProbe.isARM64Host(),
        isAppleRosettaInstalled: Bool = false
    ) -> RuntimeHostCompatibility {
        let minVer = RuntimeSemanticVersion(parsing: descriptor.minimumMacOSVersion) ?? RuntimeSemanticVersion(major: 26, minor: 5)
        let current = RuntimeSemanticVersion(
            major: currentMacOS.majorVersion,
            minor: currentMacOS.minorVersion,
            patch: currentMacOS.patchVersion
        )
        let osOK = current >= minVer
        var reasons: [String] = []
        if !isARM64Host { reasons.append("FEX requires an Apple Silicon (arm64) Mac.") }
        if !osOK { reasons.append("FEX Preview 3.3.0 requires macOS \(descriptor.minimumMacOSVersion) or later.") }
        let supported = isARM64Host && osOK
        return RuntimeHostCompatibility(
            runtimeID: descriptor.id,
            isSupported: supported,
            isRecommended: false,
            hostArchitectureOK: isARM64Host,
            macOSVersionOK: osOK,
            requiredMacOSVersion: descriptor.minimumMacOSVersion,
            currentMacOSVersion: "\(current.major).\(current.minor).\(current.patch)",
            missingSystemDependencies: [],
            reasons: reasons,
            notes: [
                "Preview release status. Native ARM64 Wine 11.13 r18 with FEX.",
                "bin/wine is a bash wrapper launching wine.app/Contents/MacOS/wine (arm64).",
                "Uses DXVK 3.1.1 / KosmicKrisp or MTLD3D v0.13.0."
            ]
        )
    }

    func effectiveVulkanDriver(saved: VulkanDriver) -> VulkanDriver { .kosmicKrisp }
    func effectiveX87Backend(saved: X87Backend) -> X87Backend { .disabled }

    func expectedD3D9SHA256(for driver: VulkanDriver) -> String {
        GraphicsRuntime.previewHash
    }

    func extraLaunchEnvironment() -> [String: String] {
        // Matches upstream Preview 3.3.0 bin/wowsilicon-launch defaults observed in the archive.
        [
            "FEX_HOSTFEATURES": "disableafp",
            "FEX_STRICTINPROCESSSPLITLOCKS": "0",
            "FEX_SILENTLOG": "1",
            "WINEDEBUG": "-all"
        ]
    }

    func verifyGraphics(wineRoot: URL, backend: GraphicsBackend) throws {
        try GraphicsRuntime.validateRuntime(root: wineRoot, backend: backend)
    }

    func diagnosticsNotes(currentMacOS: OperatingSystemVersion) -> [String] {
        [
            "Runtime: FEX Preview 3.3.0 (r18, Wine 11.13, FEX \(descriptor.fexCommit ?? "unknown"))",
            "Graphics: DXVK 3.1.1 (2a8f5f76...) + KosmicKrisp ICD, or MTLD3D v0.13.0",
            "x87 helpers: disabled on FEX (handled natively by FEX)"
        ]
    }
}

/// Rosetta 2 x86_64 Wine 11.13 r17 (WoWSilicon v3.2.2 DMG).
/// Verified Mach-O LC_BUILD_VERSION minos in v3.2.2 DMG:
///   - bin/wine & bin/wineserver: 26.2
///   - lib/wine/x86_64-unix/mtld3d.so: 15.0
///   - lib/external/libMoltenVK.dylib: 11.0
///   - lib/external/libvulkan_kosmickrisp.dylib: 26.5
struct RosettaRuntimeProvider: RuntimeProvider {
    static let minimumWineMacOSVersion = "26.2"
    static let minimumKosmicKrispMacOSVersion = "26.5"

    let descriptor: StandardRuntime.RuntimeDescriptor = StandardRuntime.rosetta
    let channel: RuntimeChannel = .rosettaCompatibility
    let manifestFilename = "rosetta-v3.2.2-r17.json"
    let requiredSystemDependencies: [String] = ["apple-rosetta-2"]
    let availableGraphicsBackends: [GraphicsBackend] = [.d9vk, .mtld3d]
    let availableVulkanDrivers: [VulkanDriver] = [.moltenVK, .kosmicKrisp]
    let supportedX87Strategies: [X87Backend] = [.disabled, .rosettaX87, .x87Sidecar]
    let bottleDirectoryName = "rosetta-v3.2.2-r17"
    let dllLoaderSubdirectory = "Patching/winerosetta"
    let usesWineRosettaDLL = true
    let requiresIsolatedClientOverlay = true

    func checkHostCompatibility(
        currentMacOS: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        isARM64Host: Bool = RuntimeHostProbe.isARM64Host(),
        isAppleRosettaInstalled: Bool = false
    ) -> RuntimeHostCompatibility {
        let minVer = RuntimeSemanticVersion(parsing: Self.minimumWineMacOSVersion) ?? RuntimeSemanticVersion(major: 26, minor: 2)
        let current = RuntimeSemanticVersion(
            major: currentMacOS.majorVersion,
            minor: currentMacOS.minorVersion,
            patch: currentMacOS.patchVersion
        )
        let osOK = current >= minVer
        var reasons: [String] = []
        var missingDeps: [String] = []
        var notes: [String] = [
            "Verified v3.2.2 DMG Mach-O minos: bin/wine & wineserver 26.2, mtld3d.so 15.0, libMoltenVK.dylib 11.0, libvulkan_kosmickrisp.dylib 26.5.",
            "Launcher deployment target macOS 14.0 does NOT imply r17 Wine runs on macOS 14–26.1."
        ]
        if !isARM64Host { reasons.append("Rosetta compatibility runtime requires an Apple Silicon (arm64) Mac.") }
        if !osOK { reasons.append("WoWSilicon v3.2.2 Wine binaries require macOS \(Self.minimumWineMacOSVersion) or later.") }
        if osOK && !isAppleRosettaInstalled {
            missingDeps.append("Apple Rosetta 2")
        }
        let kosmicMin = RuntimeSemanticVersion(major: 26, minor: 5)
        if osOK && current < kosmicMin {
            notes.append("KosmicKrisp driver inside r17 requires macOS 26.5+; use MoltenVK or MTLD3D on macOS 26.2–26.4.")
        }
        let supported = isARM64Host && osOK
        return RuntimeHostCompatibility(
            runtimeID: descriptor.id,
            isSupported: supported,
            isRecommended: supported,
            hostArchitectureOK: isARM64Host,
            macOSVersionOK: osOK,
            requiredMacOSVersion: Self.minimumWineMacOSVersion,
            currentMacOSVersion: "\(current.major).\(current.minor).\(current.patch)",
            missingSystemDependencies: missingDeps,
            reasons: reasons,
            notes: notes
        )
    }

    func effectiveVulkanDriver(saved: VulkanDriver) -> VulkanDriver { saved }
    func effectiveX87Backend(saved: X87Backend) -> X87Backend { saved }

    func expectedD3D9SHA256(for driver: VulkanDriver) -> String {
        GraphicsRuntime.expectedHash(driver, fex: false)
    }

    func extraLaunchEnvironment() -> [String: String] {
        [
            "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS": "1",
            "DXVK_ASYNC": "1"
        ]
    }

    func verifyGraphics(wineRoot: URL, backend: GraphicsBackend) throws {
        // Rosetta r17 verifies its pinned graphics files through StandardRuntime.verifyStage.
        _ = backend
        let base = wineRoot.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let required = [
            "lib/wine/i386-windows/d3d9.dll",
            "lib/wine/i386-windows/mtld3d.dll",
            "lib/wine/x86_64-unix/mtld3d.so",
            "lib/external/libMoltenVK.dylib",
        ]
        for path in required {
            let file = wineRoot.appendingPathComponent(path).resolvingSymlinksInPath()
            guard file.path.hasPrefix(base),
                  let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, (info.fileSize ?? 0) > 0 else {
                throw StandardRuntimeError.missingComponent("Wine/\(path)")
            }
        }
    }

    func diagnosticsNotes(currentMacOS: OperatingSystemVersion) -> [String] {
        let current = RuntimeSemanticVersion(
            major: currentMacOS.majorVersion,
            minor: currentMacOS.minorVersion,
            patch: currentMacOS.patchVersion
        )
        let kkStatus = current >= RuntimeSemanticVersion(major: 26, minor: 5) ? "available" : "requires macOS 26.5+"
        return [
            "Runtime: Rosetta Compatibility v3.2.2 (r17, Wine 11.13, x86_64)",
            "Mach-O minos: bin/wine & wineserver 26.2, mtld3d.so 15.0, libMoltenVK 11.0, KosmicKrisp 26.5 (\(kkStatus))",
            "Apple Rosetta 2: separate macOS system dependency (never redistributed)"
        ]
    }
}

/// Central registry of compiled runtime providers (FEX + Rosetta).
enum RuntimeProviders {
    static let fex: any RuntimeProvider = FEXRuntimeProvider()
    static let rosetta: any RuntimeProvider = RosettaRuntimeProvider()
    static let all: [any RuntimeProvider] = [fex, rosetta]

    static func provider(id: String) -> (any RuntimeProvider)? {
        all.first { $0.id == id }
    }

    static func provider(for engine: StandardRuntime.RuntimeEngine) -> any RuntimeProvider {
        engine == .fex ? fex : rosetta
    }
}

/// Lightweight host probe avoiding subprocesses where possible.
enum RuntimeHostProbe {
    static func isARM64Host() -> Bool {
        #if arch(arm64)
        return true
        #else
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
        #endif
    }
}
