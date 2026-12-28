import Foundation
import CryptoKit

extension GraphicsSettings {
    var runtimeDriver: VulkanDriver {
        GraphicsRuntime.driver(vulkanDriver, fex: BundledWineRuntime.usesFEX())
    }
}

enum GraphicsRuntime {
    static let previewHash = "2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab"

    static func driver(_ saved: VulkanDriver, fex: Bool) -> VulkanDriver {
        fex ? .kosmicKrisp : saved
    }

    private static func fail(_ message: String) -> PatchServiceError { .fileOperationFailed(message) }

    static func validateRuntime(root: URL, backend: GraphicsBackend) throws {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let lock = root.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json")
        guard lock.resolvingSymlinksInPath().path.hasPrefix(base),
              TurtleClientFingerprint.sha256Hex(of: lock) == "4b47fbc1d15730e6df73f8726e7731558610e1695cb0d7f115e056c3598219ca" else {
            throw fail("Expected the Preview r18 runtime lock. Reinstall the matching FEX package.")
        }
        let paths: [String]
        if backend == .mtld3d {
            paths = ["lib/wine/i386-windows/d3d9.dll", "lib/wine/i386-windows/mtld3d.dll",
                     "lib/wine/aarch64-unix/mtld3d.so", "lib/mtld3d.conf"]
        } else {
            let manifest = root.appendingPathComponent("lib/vulkan/icd.d/KosmicKrisp_icd.json")
            guard manifest.resolvingSymlinksInPath().path.hasPrefix(base),
                  (try? manifest.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let data = try? Data(contentsOf: manifest),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let icd = json["ICD"] as? [String: Any],
                  icd["library_path"] as? String == "../../external/libvulkan_kosmickrisp.dylib" else {
                throw fail("Missing or invalid KosmicKrisp Vulkan manifest. Reinstall the FEX app or confirm MTLD3D in Graphics.")
            }
            paths = ["lib/wine/aarch64-unix/libvulkan.1.dylib", "lib/external/libvulkan.1.dylib", "lib/external/libvulkan_kosmickrisp.dylib"]
        }
        for path in paths {
            let file = root.appendingPathComponent(path).resolvingSymlinksInPath()
            guard file.path.hasPrefix(base), let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, (info.fileSize ?? 0) > 0 else {
                throw fail("Incomplete FEX graphics runtime: missing or empty \(path). Reinstall the app.")
            }
        }
    }

    static func expectedHash(_ driver: VulkanDriver, fex: Bool) -> String {
        if fex { return previewHash }
        switch driver {
        case .moltenVK: return "033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e"
        case .kosmicKrisp: return "61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa"
        }
    }

    static func source(_ driver: VulkanDriver, fex: Bool) throws -> URL {
        guard let url = PatchService.resourceURL(named: "d3d9", extension: "dll",
            subdirectory: PatchService.d3d9ResourceSubdirectory(for: driver)),
            let hash = TurtleClientFingerprint.sha256Hex(of: url),
            (!fex || driver == .kosmicKrisp), hash == expectedHash(driver, fex: fex) else {
            throw fail("Incorrect bundled d3d9.dll for \(driver.displayName). Reinstall the matching app.")
        }
        return url
    }

    static func check(_ version: GameVersion) throws {
        let settings = version.settings.graphicsSettings
        let fex = BundledWineRuntime.usesFEX()
        if fex, let root = BundledWineRuntime.rootURL() {
            try validateRuntime(root: root, backend: settings.backend)
        }
        guard settings.backend == .d9vk, let game = version.gameDirectoryURL else { return }
        _ = try source(settings.runtimeDriver, fex: fex)
        let client = game.appendingPathComponent("d3d9.dll")
        guard let info = try? client.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let hash = TurtleClientFingerprint.sha256Hex(of: client),
              hash == expectedHash(settings.runtimeDriver, fex: fex) else {
            throw fail("Client d3d9.dll does not match \(settings.runtimeDriver.displayName). Close the game and use Repair Graphics in Graphics settings.")
        }
    }

    static func install(source: URL, destination: URL, expected: String) throws {
        let fm = FileManager.default
        let bytes = try Data(contentsOf: source)
        guard !bytes.isEmpty, SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == expected else {
            throw fail("Graphics DLL integrity check failed before installation.")
        }
        if (try? fm.destinationOfSymbolicLink(atPath: destination.path)) != nil {
            throw fail("Refusing to replace a linked graphics DLL.")
        }
        if fm.fileExists(atPath: destination.path) {
            guard try destination.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw fail("Expected a regular graphics DLL.")
            }
            let original = try Data(contentsOf: destination)
            if original == bytes { return }
            let backup = destination.appendingPathExtension("backup-" + UUID().uuidString)
            try original.write(to: backup, options: .withoutOverwriting)
            guard try Data(contentsOf: backup) == original, try Data(contentsOf: destination) == original else {
                throw fail("Graphics backup or original changed. Repair stopped.")
            }
            try bytes.write(to: destination, options: .atomic)
        } else {
            try bytes.write(to: destination, options: .withoutOverwriting)
        }
        guard TurtleClientFingerprint.sha256Hex(of: destination) == expected else {
            throw fail("Installed graphics DLL failed verification. Restore the saved backup.")
        }
    }
}
