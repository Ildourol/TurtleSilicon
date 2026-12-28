import CryptoKit
import Foundation

enum StandardRuntimeError: LocalizedError, Equatable, Sendable {
    case invalidStage(String)
    case unsafeSymlink(String)
    case pathEscape(String)
    case missingComponent(String)
    case invalidLock(String)
    case unexpectedComponent(String)
    case architectureMismatch(path: String, expected: String)
    case checksumMismatch(path: String, expected: String, actual: String)
    case sizeMismatch(path: String, expected: Int64, actual: Int64)
    case notExecutable(String)
    case notInstalled(String)
    case rollbackUnavailable
    case storageOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidStage(let reason):
            return "Invalid runtime stage: \(reason)"
        case .unsafeSymlink(let path):
            return "Refusing unsafe symlink in runtime directory: \(path)"
        case .pathEscape(let path):
            return "Refusing path outside runtime root: \(path)"
        case .missingComponent(let path):
            return "Missing required runtime component: \(path)"
        case .invalidLock(let reason):
            return "Runtime lock validation failed: \(reason)"
        case .unexpectedComponent(let path):
            return "Unexpected or cross-runtime component detected: \(path)"
        case .architectureMismatch(let path, let expected):
            return "Binary \(path) does not contain a valid \(expected) Mach-O slice."
        case .checksumMismatch(let path, let expected, let actual):
            return "SHA-256 mismatch for \(path) (expected \(expected), got \(actual))."
        case .sizeMismatch(let path, let expected, let actual):
            return "Size mismatch for \(path) (expected \(expected) bytes, got \(actual) bytes)."
        case .notExecutable(let path):
            return "Required runtime binary is not executable: \(path)"
        case .notInstalled(let reason):
            return "Runtime is not installed: \(reason)"
        case .rollbackUnavailable:
            return "No previous runtime snapshot is available for rollback."
        case .storageOperationFailed(let reason):
            return "Runtime storage operation failed: \(reason)"
        }
    }
}

enum StandardRuntime {
    static let manifestSchemaVersion = 1

    enum RuntimeEngine: String, Codable, Equatable, Sendable {
        case fex
        case rosetta
    }

    enum RuntimeArchitecture: String, Codable, Equatable, Sendable {
        case arm64
        case x86_64
    }

    enum RuntimeArchiveFormat: String, Codable, Equatable, Sendable {
        case zip
        case dmg
    }

    struct FilePin: Codable, Equatable, Sendable {
        let relativePath: String
        let sha256: String?
        let bytes: Int64?
        let isExecutable: Bool
        let requiredArch: RuntimeArchitecture?
        let allowRelativeSymlink: Bool

        init(
            relativePath: String,
            sha256: String?,
            bytes: Int64? = nil,
            isExecutable: Bool = false,
            requiredArch: RuntimeArchitecture? = nil,
            allowRelativeSymlink: Bool = false
        ) {
            self.relativePath = relativePath
            self.sha256 = sha256
            self.bytes = bytes
            self.isExecutable = isExecutable
            self.requiredArch = requiredArch
            self.allowRelativeSymlink = allowRelativeSymlink
        }
    }

    struct RuntimeDescriptor: Codable, Equatable, Sendable {
        static var fex: Self { StandardRuntime.fex }
        static var rosetta: Self { StandardRuntime.rosetta }

        var upstreamCommit: String {
            engine == .fex ? "2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e" : "5276d92627f26334f6580270eabadf22361d3717"
        }
        let schemaVersion: Int
        let id: String
        let displayName: String
        let engine: RuntimeEngine
        let releaseTag: String
        let url: URL
        let sha256: String
        let bytes: Int64
        let runtimeRevision: Int
        let wineVersion: String
        let wineCommit: String
        let fexCommit: String?
        let mtld3dVersion: String
        let minimumMacOSVersion: String
        let architecture: RuntimeArchitecture
        let archiveFormat: RuntimeArchiveFormat
        let lockFileRelativePath: String
        let arm64LockFileRelativePath: String?
        let requiredWineDirectories: [String]
        let requiredWineFiles: [FilePin]
        let requiredPatchingFiles: [FilePin]
        let optionalX87Files: [FilePin]
        let forbiddenPatchingEntries: [String]
        let pinnedSymlinkTargets: [String: String]

        init(
            schemaVersion: Int,
            id: String,
            displayName: String,
            engine: RuntimeEngine,
            releaseTag: String,
            url: URL,
            sha256: String,
            bytes: Int64,
            runtimeRevision: Int,
            wineVersion: String,
            wineCommit: String,
            fexCommit: String?,
            mtld3dVersion: String,
            minimumMacOSVersion: String,
            architecture: RuntimeArchitecture,
            archiveFormat: RuntimeArchiveFormat,
            lockFileRelativePath: String,
            arm64LockFileRelativePath: String?,
            requiredWineDirectories: [String],
            requiredWineFiles: [FilePin],
            requiredPatchingFiles: [FilePin],
            optionalX87Files: [FilePin],
            forbiddenPatchingEntries: [String],
            pinnedSymlinkTargets: [String: String] = [:]
        ) {
            self.schemaVersion = schemaVersion
            self.id = id
            self.displayName = displayName
            self.engine = engine
            self.releaseTag = releaseTag
            self.url = url
            self.sha256 = sha256
            self.bytes = bytes
            self.runtimeRevision = runtimeRevision
            self.wineVersion = wineVersion
            self.wineCommit = wineCommit
            self.fexCommit = fexCommit
            self.mtld3dVersion = mtld3dVersion
            self.minimumMacOSVersion = minimumMacOSVersion
            self.architecture = architecture
            self.archiveFormat = archiveFormat
            self.lockFileRelativePath = lockFileRelativePath
            self.arm64LockFileRelativePath = arm64LockFileRelativePath
            self.requiredWineDirectories = requiredWineDirectories
            self.requiredWineFiles = requiredWineFiles
            self.requiredPatchingFiles = requiredPatchingFiles
            self.optionalX87Files = optionalX87Files
            self.forbiddenPatchingEntries = forbiddenPatchingEntries
            self.pinnedSymlinkTargets = pinnedSymlinkTargets
        }
    }

    /// Authoritative pinned Rosetta compatibility runtime (WoWSilicon v3.2.2 DMG, standalone r17).
    /// Source reference: `WoWSilicon/WoWSilicon` tag `v3.2.2` (`5276d92627f26334f6580270eabadf22361d3717`),
    /// `Packaging/WineRuntime/runtime-lock.json`, and `Sources/WoWSiliconSwift/Resources/Patching/`.
    ///
    /// Verified Mach-O LC_BUILD_VERSION (platform 1) minos in the actual v3.2.2 DMG:
    /// `bin/wine` 26.2, `bin/wineserver` 26.2, `mtld3d.so` 15.0, `libMoltenVK.dylib` 11.0,
    /// `libvulkan_kosmickrisp.dylib` 26.5. Do not equate the launcher's `.macOS(.v14)` target
    /// with r17 Wine compatibility.
    static let rosetta = RuntimeDescriptor(
        schemaVersion: manifestSchemaVersion,
        id: "rosetta-v3.2.2-r17",
        displayName: "Rosetta 2 — Compatibility (WoWSilicon v3.2.2)",
        engine: .rosetta,
        releaseTag: "v3.2.2",
        url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg")!,
        sha256: "53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c",
        bytes: 160_097_681,
        runtimeRevision: 17,
        wineVersion: "11.13",
        wineCommit: "37540b5d94ac1c86e2599ef55d7f3a15e3237ce8",
        fexCommit: nil,
        mtld3dVersion: "v0.7.0",
        minimumMacOSVersion: "26.2",
        architecture: .x86_64,
        archiveFormat: .dmg,
        lockFileRelativePath: "share/wowsilicon/runtime-lock.json",
        arm64LockFileRelativePath: nil,
        requiredWineDirectories: [
            "lib/wine/i386-windows",
            "lib/wine/x86_64-windows",
            "lib/wine/x86_64-unix",
        ],
        requiredWineFiles: [
            FilePin(relativePath: "share/wowsilicon/runtime-lock.json", sha256: "b6762c1917f0d66421e3120e12ee6c79a3d9b1be6c6d8134d082e974c75d9c23"),
            FilePin(relativePath: "lib/vulkan/icd.d/MoltenVK_icd.json", sha256: "2ae0bb2cf23ac9da9128dd2ffc159858bec3176c16ec286bd91db679126efc86"),
            FilePin(relativePath: "lib/vulkan/icd.d/KosmicKrisp_icd.json", sha256: "d8ffd12d0310f38a07ab1a6dfe643889d62852a1707ff29668d2aac25bb4d94c"),
            FilePin(relativePath: "lib/external/libvulkan_kosmickrisp.dylib", sha256: "240fa2709c71c65b54d86bd794d3f9077bf25864e71ea83f70925f01bc04c415"),
            FilePin(relativePath: "lib/external/libvulkan.1.dylib", sha256: "028ae4b064efa4bef93ff421905fa1a30d6d994ec0d0a662459042201b72244f"),
            FilePin(relativePath: "bin/wine", sha256: "40a46b7eb1f2474c35ebff23c07fb00b282eda543c483a209c0023742978c007", isExecutable: true, requiredArch: .x86_64),
            FilePin(relativePath: "bin/wineserver", sha256: "eedd70702f29e5fa24fad647a045d1880768bab92ad10527b27c99302efc8aaa", isExecutable: true, requiredArch: .x86_64),
            FilePin(relativePath: "lib/wine/x86_64-unix/secur32.so", sha256: "d40df0e7b66094738d9f6dfb3163ca06656289675bc2a5ebfd650c382af85422", requiredArch: .x86_64),
            FilePin(
                relativePath: "lib/mtld3d.conf",
                sha256: "7d6292a82cecd8ee190f53aac444157f98822aa264d08329ba3344b57cf16917"
            ),
            FilePin(
                relativePath: "lib/wine/i386-windows/d3d9.dll",
                sha256: "daeb5f40f07ccf901a07947b44f5caac6206adeb8022058c7b90257e6d6bf4fd"
            ),
            FilePin(
                relativePath: "lib/wine/i386-windows/mtld3d.dll",
                sha256: "19ae5c0a90dba32c8faf1543c80e521737677b3401499282a090e26af27d24cd"
            ),
            FilePin(
                relativePath: "lib/wine/x86_64-unix/mtld3d.so",
                sha256: "6f7ec6e4d000c25000ac114c80d90dae86a75aeef3057c0d43590ee6c51de982",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libMoltenVK.dylib",
                sha256: "db1a839363fd92d0ca002b2c229469710fff105583594f03066e30a9b21926b7",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libSDL2-2.0.0.dylib",
                sha256: "443e677dccb485b427b5a2252461ca81aebaaf00f6ef3594b32acff5982913f4",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libfreetype.6.dylib",
                sha256: "2980d8899432e746602f6990bc57981d747ea5180bd7dc32e7221f1b46ee627f",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libgmp.10.dylib",
                sha256: "1c996fa58eac75de4022c1a324e36c7fb3d04e39012cdaa0210185a87b0a4377",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libgnutls.30.dylib",
                sha256: "ebf3fb20fe9ff0731c724e57710b891710d32fee521e6a52db8f2deb6e9cb2a5",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libhogweed.6.dylib",
                sha256: "0fc8f19aea5b6a1352ead2a000a4f89f5cb4f93c3ae5c7e4a86f637a8992a327",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libidn2.0.dylib",
                sha256: "8d588802b401059cc8d64d4845ca154806f98447990c5d6c1214decb0b3deb9a",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libintl.8.dylib",
                sha256: "8915ffc68ff111a56ac3c0da138823bf2fb898af09329c300447d8ecaf57efcf",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libnettle.8.dylib",
                sha256: "a34914a2829a6e7ac0aa64f4d908adc50428d6f76b997ada335b5a7f8627c703",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libp11-kit.0.dylib",
                sha256: "4ba447ce08b3287249c935ffbde40daf55af82c3bed5edfa5d58cf9334dc3f55",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libpng16.16.dylib",
                sha256: "130da76cce17abc7b75b73df49a3f433bb9fe731a5248305bf839ed8620b5ed2",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libtasn1.6.dylib",
                sha256: "f4afa379a06a14277e6496a15e423220dde7422460ad928f5ec9e6e2f3826e6c",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/external/libunistring.5.dylib",
                sha256: "1c6ad5ca707d27a1a87e0dd351898366bff69a43b4cb86e1c41d66299fc29f40",
                requiredArch: .x86_64
            ),
            FilePin(
                relativePath: "lib/wine/x86_64-unix/libvulkan.1.dylib",
                sha256: "028ae4b064efa4bef93ff421905fa1a30d6d994ec0d0a662459042201b72244f",
                requiredArch: .x86_64,
                allowRelativeSymlink: true
            ),
        ],
        requiredPatchingFiles: [
            FilePin(
                relativePath: "vanilla-tweaks/vanilla-tweaks.exe",
                sha256: "263126914eba9d921305173c0b512823611c71fb3d4a5d2c93a142a2bfcb7721",
                bytes: 5_920_384
            ),
            FilePin(
                relativePath: "d9vk/d3d9.dll",
                sha256: "033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e",
                bytes: 3_399_680
            ),
            FilePin(
                relativePath: "dxvk-kosmickrisp/d3d9.dll",
                sha256: "61fb0493fff3ece22496a905c7cf56e4b0ee8b04cb145b487aea51866068a7aa",
                bytes: 7_843_840
            ),
            FilePin(
                relativePath: "winerosetta/libDllLdr.dll",
                sha256: "ff9955bdd994c27afcca4d319d6a41c6a5bac6091eacae5fd86a58148a1492c3",
                bytes: 17_408
            ),
            FilePin(
                relativePath: "winerosetta/winerosetta.dll",
                sha256: "6178fac1e7b00ce67b3fa9868b577789bb8d2911d97836b2bd06168cb1b6ec29",
                bytes: 11_264
            ),
            FilePin(
                relativePath: "libSiliconPatch/vanilla/libSiliconPatch.dll",
                sha256: "1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592",
                bytes: 373_248
            ),
        ],
        optionalX87Files: [
            FilePin(
                relativePath: "rosettax87/rosettax87",
                sha256: "67cbdd70e2edb0866f9e8356c257eb3cad826205cbb729e59f8964b1858cd790",
                bytes: 343_984,
                isExecutable: true
            ),
            FilePin(
                relativePath: "rosettax87/libRuntimeRosettax87",
                sha256: "d5f065eb9c25481e060631d5681ed068db39d5365a4ad8fb1f9872839ea98cd2",
                bytes: 302_712,
                isExecutable: true
            ),
            FilePin(
                relativePath: "x87sidecar/x87sidecar",
                sha256: "30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f",
                bytes: 527_344,
                isExecutable: true
            ),
        ],
        forbiddenPatchingEntries: [
            "DllLoader",
        ],
        pinnedSymlinkTargets: [
            "bin/msidb": "wine",
            "bin/msiexec": "wine",
            "bin/notepad": "wine",
            "bin/regedit": "wine",
            "bin/regsvr32": "wine",
            "bin/wineboot": "wine",
            "bin/winecfg": "wine",
            "bin/wineconsole": "wine",
            "bin/winedbg": "wine",
            "bin/winefile": "wine",
            "bin/winemine": "wine",
            "bin/winepath": "wine",
            "lib/wine/x86_64-unix/libvulkan.1.dylib": "../../external/libvulkan.1.dylib",
        ]
    )

    /// Authoritative pinned FEX primary runtime (WoWSilicon Preview3.3.0 ZIP, ARM64 r18).
    /// Source reference: `Packaging/WineRuntime/preview-runtime-lock.json`.
    static let fex = RuntimeDescriptor(
        schemaVersion: manifestSchemaVersion,
        id: "fex-preview-3.3.0-r18",
        displayName: "FEX — Next Generation (WoWSilicon Preview 3.3.0)",
        engine: .fex,
        releaseTag: "Preview3.3.0",
        url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip")!,
        sha256: "b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a",
        bytes: 199_199_827,
        runtimeRevision: 18,
        wineVersion: "11.13",
        wineCommit: "37540b5d94ac1c86e2599ef55d7f3a15e3237ce8",
        fexCommit: "e9c103412a616ef3f8e2dddb10a0c114d0f9d9e6",
        mtld3dVersion: "v0.13.0",
        minimumMacOSVersion: "26.5",
        architecture: .arm64,
        archiveFormat: .zip,
        lockFileRelativePath: "share/wowsilicon/runtime-lock.json",
        arm64LockFileRelativePath: "share/wowsilicon/arm64-runtime-lock.json",
        requiredWineDirectories: [
            "lib/wine/aarch64-unix",
            "lib/wine/aarch64-windows",
            "lib/wine/i386-windows",
        ],
        requiredWineFiles: [
            // bin/wine in Preview 3.3.0 is a 240-byte bash wrapper script that execs
            // lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine (arm64 Mach-O).
            FilePin(
                relativePath: "bin/wine",
                sha256: "5df1faeee98b8b8cd1a8ca01c683466c352387c87e15aa4e79b13616865b0427",
                bytes: 240,
                isExecutable: true,
                requiredArch: nil
            ),
            FilePin(
                relativePath: "lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine",
                sha256: "e17ca748b1b8bf717d558b864d8b57068341c2f7195cc73067f48656ff372dad",
                bytes: 71_408,
                isExecutable: true,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "bin/wineserver",
                sha256: "a9eb4580aa43eb2a7b35caee8bbd012ca13fe5daf49c3d73efcf021e4dd69f64",
                isExecutable: true,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "bin/wowsilicon-launch",
                sha256: "d8f509d0d346adfa66e5b308ca99712cba96f3c5d232831b6d816857d5265afc",
                bytes: 34_880,
                isExecutable: true,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "share/wowsilicon/runtime-lock.json",
                sha256: "3f1a063abd52c16a0c098e3e40ea6c50773bc287d1ef4e5a62eab2439e1b03b6"
            ),
            FilePin(
                relativePath: "share/wowsilicon/arm64-runtime-lock.json",
                sha256: "4b47fbc1d15730e6df73f8726e7731558610e1695cb0d7f115e056c3598219ca",
                bytes: 187_181
            ),
            FilePin(
                relativePath: "share/wowsilicon/arm64-components.json",
                sha256: "6b1aa88ab40d231faded1038b877228f0f707d2dbb148882e7295ec6cd6aba8b",
                bytes: 6_982
            ),
            FilePin(
                relativePath: "share/wowsilicon/arm64-pe-layout.json",
                sha256: "9c50648be1299e4afb4b227be6b12640e08f777823acb312d7a35b1122d663e3",
                bytes: 83_575
            ),
            FilePin(
                relativePath: "lib/mtld3d.conf",
                sha256: "fdced27bd37d600669f07a33f642ad8a1d91c3c5a3dcb29e88f56c05947c59d5"
            ),
            FilePin(
                relativePath: "lib/wine/i386-windows/d3d9.dll",
                sha256: "d9c04787c9e7d1bddd25b340d363074f4d3071e5bac3735267bacde5ed7412a7"
            ),
            FilePin(
                relativePath: "lib/wine/i386-windows/mtld3d.dll",
                sha256: "ccbf14ed363442f0fb8dedb811b851b6e6e70d54d5c0aca2b5ec7977087581a3"
            ),
            FilePin(
                relativePath: "lib/wine/aarch64-unix/mtld3d.so",
                sha256: "f255e4cb6cf135419c0972296bfe344bd8a45799b4c08f4dbccaa2dc8bce9e70",
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/wine/aarch64-unix/libarm64ecfex_macos.so",
                sha256: "d586926ec93509f785212430185d7250bd8d383fe633b42b86516db1bb693f2e",
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/wine/aarch64-unix/libwow64fex_macos.so",
                sha256: "fe7ff2399a0d44c6209bba1ccb2db7c882153b025cc4a857219fd6f2edd1c424",
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/vulkan/icd.d/KosmicKrisp_icd.json",
                sha256: "1013f83cd326ae1570ef244d1bfb4c147287bd3f633a94ecdec1d064c9e79d7f",
                bytes: 146
            ),
            FilePin(
                relativePath: "lib/wine/aarch64-unix/libvulkan.1.dylib",
                sha256: "2f2bacd1f5d3dcc3b7103801bd9371b5b40fbe0cf68869ed419dc77ab380233c",
                bytes: 1_555_360,
                requiredArch: .arm64,
                allowRelativeSymlink: true
            ),
            FilePin(
                relativePath: "lib/external/libvulkan.1.dylib",
                sha256: "2f2bacd1f5d3dcc3b7103801bd9371b5b40fbe0cf68869ed419dc77ab380233c",
                bytes: 1_555_360,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/external/libvulkan_kosmickrisp.dylib",
                sha256: "52d7b68364e19d744882533d663d69b898bfd294f4248b3313785ad801e23e58",
                bytes: 15_453_184,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/aarch64/libSDL2-2.0.0.dylib",
                sha256: "f0266a223087f736ed95c723a5b4cbcf6b8d310e5d800f21758862411321f8b9",
                bytes: 1_252_816,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/aarch64/libfreetype.6.dylib",
                sha256: "375c531879dbacd2cf0426b29b5d3f8277c2a48ca80cec2fe4a4864ca05a649b",
                bytes: 691_600,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/aarch64/libgmp.10.dylib",
                sha256: "2c80c0a5b0458556e2816fffb9c669bfdf48d89ed511c11f25f2ecd1b94b1492",
                bytes: 462_336,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/aarch64/libgnutls.30.dylib",
                sha256: "195a685517d5900725e72f45f61a7a92c391794b6fe9f6354646e8d3943afdcd",
                bytes: 2_505_824,
                requiredArch: .arm64
            ),
            FilePin(
                relativePath: "lib/aarch64/libinotify.0.dylib",
                sha256: "0b91f2b25942aedccdddefe6120aa40bc2aa0198ed9f4040f005ff7dbb4cb68d",
                bytes: 87_632,
                requiredArch: .arm64
            ),
        ],
        requiredPatchingFiles: [
            FilePin(
                relativePath: "DllLoader/libDllLdr.dll",
                sha256: "f7ac6193767e092bd6c972cd6203a08bd969275a5c19df3e243b76a7c6007acd",
                bytes: 11_776
            ),
            FilePin(
                relativePath: "dxvk-kosmickrisp/d3d9.dll",
                sha256: "2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab",
                bytes: 20_064_716
            ),
            FilePin(
                relativePath: "libSiliconPatch/vanilla/libSiliconPatch.dll",
                sha256: "1ec2b165160b43249f5c1376eaf79f877f9ca11cc9854f1b830ae4dc20248592",
                bytes: 373_248
            ),
        ],
        optionalX87Files: [],
        forbiddenPatchingEntries: [
            "winerosetta",
            "d9vk",
            "rosettax87",
            "x87sidecar",
        ],
        pinnedSymlinkTargets: [
            "bin/msidb": "wine",
            "bin/msiexec": "wine",
            "bin/notepad": "wine",
            "bin/regedit": "wine",
            "bin/regsvr32": "wine",
            "bin/wineboot": "wine",
            "bin/winecfg": "wine",
            "bin/wineconsole": "wine",
            "bin/winedbg": "wine",
            "bin/winefile": "wine",
            "bin/winemine": "wine",
            "bin/winepath": "wine",
            "lib/aarch64/libfreetype.dylib": "libfreetype.6.dylib",
            "lib/wine/aarch64-unix/libvulkan.1.dylib": "../../external/libvulkan.1.dylib",
            "lib/wine/aarch64-unix/wine": "wine.app/Contents/MacOS/wine",
        ]
    )

    static let manifest: [RuntimeDescriptor] = [fex, rosetta]

    static func descriptor(id: String) -> RuntimeDescriptor? {
        manifest.first { $0.id == id }
    }

    // MARK: - Storage Locations

    private static let runtimesDirectoryName = "Runtimes"
    private static let stagingDirectoryName = "staging"
    private static let currentDirectoryName = "current"
    private static let previousDirectoryName = "previous"
    private static let resourceBundleNames = [
        "WoWSilicon-swift_WoWSiliconSwift",
        "WoWSilicon_WoWSiliconSwift",
        "WoWSiliconSwift_WoWSiliconSwift",
    ]

    static func defaultStorageBase(fileManager: FileManager = .default) -> URL {
        defaultApplicationSupportRoot(fileManager: fileManager)
    }

    private static func defaultApplicationSupportRoot(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL.applicationSupportDirectory
        return base.appendingPathComponent(AppIdentity.supportDirectoryName, isDirectory: true)
    }

    static var stagingRoot: URL {
        stagingRoot(storageBase: defaultApplicationSupportRoot())
    }

    static var installedRoot: URL {
        installedRoot(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    static var installed: Bool {
        isInstalled(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    static var hasRollback: Bool {
        hasRollback(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    static func stagingRoot(storageBase: URL) -> URL {
        storageBase
            .appendingPathComponent(runtimesDirectoryName, isDirectory: true)
            .appendingPathComponent(stagingDirectoryName, isDirectory: true)
    }

    static func runtimeContainerURL(descriptor: RuntimeDescriptor = rosetta, storageBase: URL) -> URL {
        storageBase
            .appendingPathComponent(runtimesDirectoryName, isDirectory: true)
            .appendingPathComponent(descriptor.id, isDirectory: true)
    }

    static func installedRoot(descriptor: RuntimeDescriptor = rosetta, storageBase: URL) -> URL {
        runtimeContainerURL(descriptor: descriptor, storageBase: storageBase)
            .appendingPathComponent(currentDirectoryName, isDirectory: true)
    }

    static func rollbackRoot(descriptor: RuntimeDescriptor = rosetta, storageBase: URL) -> URL {
        runtimeContainerURL(descriptor: descriptor, storageBase: storageBase)
            .appendingPathComponent(previousDirectoryName, isDirectory: true)
    }

    static func isInstalled(
        descriptor: RuntimeDescriptor = rosetta,
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        hasMinimalRuntimeLayout(
            at: installedRoot(descriptor: descriptor, storageBase: storageBase),
            descriptor: descriptor,
            fileManager: fileManager
        )
    }

    static func hasRollback(
        descriptor: RuntimeDescriptor = rosetta,
        storageBase: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        hasMinimalRuntimeLayout(
            at: rollbackRoot(descriptor: descriptor, storageBase: storageBase),
            descriptor: descriptor,
            fileManager: fileManager
        )
    }

    private static func hasMinimalRuntimeLayout(
        at root: URL,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager
    ) -> Bool {
        guard isRealDirectory(root, fileManager: fileManager) else { return false }
        let wine = root.appendingPathComponent("Wine", isDirectory: true)
        let patching = root.appendingPathComponent("Patching", isDirectory: true)
        guard isRealDirectory(wine, fileManager: fileManager),
              isRealDirectory(patching, fileManager: fileManager) else {
            return false
        }
        let wineBin = wine.appendingPathComponent("bin/wine", isDirectory: false)
        let lock = wine.appendingPathComponent(descriptor.lockFileRelativePath, isDirectory: false)
        guard isRealRegularFile(wineBin, fileManager: fileManager),
              isRealRegularFile(lock, fileManager: fileManager) else {
            return false
        }
        return descriptor.requiredPatchingFiles.allSatisfy { pin in
            isRealRegularFile(patching.appendingPathComponent(pin.relativePath, isDirectory: false), fileManager: fileManager)
        }
    }

    // MARK: - Public Lifecycle API

    static func activate(stage: URL) throws {
        try activate(stage: stage, descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    static func verifyRosetta() throws {
        try verifyInstalled(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    /// Verifies the FEX runtime from external managed storage first, falling back to
    /// `Bundle.main.resourceURL` only in legacy bundled-FEX builds.
    static func verifyFEX() throws {
        let managed = installedRoot(descriptor: fex, storageBase: defaultApplicationSupportRoot())
        if isRealDirectory(managed, fileManager: .default) {
            try verifyInstalled(descriptor: fex, storageBase: defaultApplicationSupportRoot())
            return
        }
        guard let resourceURL = Bundle.main.resourceURL else {
            throw StandardRuntimeError.missingComponent("Bundle.main.resourceURL")
        }
        let wineRoot = resourceURL.appendingPathComponent("Wine", isDirectory: true)
        guard let patchingRoot = locateBundledPatchingRoot(in: resourceURL) else {
            throw StandardRuntimeError.missingComponent("Patching")
        }
        try verifyFEX(wineRoot: wineRoot, patchingRoot: patchingRoot)
    }

    static func rollback() throws {
        try rollback(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    static func uninstall() throws {
        try uninstall(descriptor: rosetta, storageBase: defaultApplicationSupportRoot())
    }

    // MARK: - Testable Core Operations

    static func activate(
        stage: URL,
        descriptor: RuntimeDescriptor,
        storageBase: URL,
        fileManager: FileManager = .default
    ) throws {
        guard isRealDirectory(stage, fileManager: fileManager) else {
            if isSymbolicLink(stage, fileManager: fileManager) {
                throw StandardRuntimeError.unsafeSymlink(stage.path)
            }
            throw StandardRuntimeError.invalidStage("Stage directory missing at \(stage.path).")
        }

        let container = runtimeContainerURL(descriptor: descriptor, storageBase: storageBase)
        let current = installedRoot(descriptor: descriptor, storageBase: storageBase)
        let previous = rollbackRoot(descriptor: descriptor, storageBase: storageBase)

        let stageReal = stage.resolvingSymlinksInPath().standardizedFileURL.path
        let containerReal = container.resolvingSymlinksInPath().standardizedFileURL.path
        if stageReal == containerReal || stageReal.hasPrefix(containerReal + "/") {
            throw StandardRuntimeError.pathEscape("Stage must not be inside runtime install root.")
        }

        // Validate input stage before creating directories or mutating installed state.
        try verifyStage(stage, descriptor: descriptor, fileManager: fileManager)

        try ensureRealDirectoryChain(container, stopAt: storageBase, fileManager: fileManager)
        try rejectIfSymlink(current, fileManager: fileManager)
        try rejectIfSymlink(previous, fileManager: fileManager)

        let token = UUID().uuidString
        let pending = container.appendingPathComponent(".activating-\(token)", isDirectory: true)
        let backup = container.appendingPathComponent(".replaced-\(token)", isDirectory: true)
        let stalePrevious = container.appendingPathComponent(".stale-\(token)", isDirectory: true)

        var promoted = false
        var backedUpCurrent = false
        defer {
            if !promoted {
                try? fileManager.removeItem(at: pending)
            }
        }

        do {
            try fileManager.copyItem(at: stage, to: pending)
        } catch {
            throw StandardRuntimeError.storageOperationFailed(
                "Could not copy stage into runtime container: \(error.localizedDescription)"
            )
        }

        // Re-verify copied payload before swap to close TOCTOU window.
        try verifyStage(pending, descriptor: descriptor, fileManager: fileManager)

        if fileManager.fileExists(atPath: current.path) {
            do {
                try fileManager.moveItem(at: current, to: backup)
                backedUpCurrent = true
            } catch {
                throw StandardRuntimeError.storageOperationFailed(
                    "Could not preserve existing runtime for rollback: \(error.localizedDescription)"
                )
            }
        }

        do {
            try fileManager.moveItem(at: pending, to: current)
            promoted = true
        } catch {
            if backedUpCurrent {
                try? fileManager.moveItem(at: backup, to: current)
            }
            throw StandardRuntimeError.storageOperationFailed(
                "Could not promote verified runtime: \(error.localizedDescription)"
            )
        }

        if backedUpCurrent {
            var movedOldPrevious = false
            if fileManager.fileExists(atPath: previous.path) {
                do {
                    try fileManager.moveItem(at: previous, to: stalePrevious)
                    movedOldPrevious = true
                } catch {
                    throw StandardRuntimeError.storageOperationFailed(
                        "Activated new runtime, but could not rotate prior rollback snapshot: \(error.localizedDescription)"
                    )
                }
            }
            do {
                try fileManager.moveItem(at: backup, to: previous)
            } catch {
                if movedOldPrevious {
                    try? fileManager.moveItem(at: stalePrevious, to: previous)
                }
                throw StandardRuntimeError.storageOperationFailed(
                    "Activated new runtime, but could not save replaced runtime for rollback: \(error.localizedDescription)"
                )
            }
            if movedOldPrevious {
                try? fileManager.removeItem(at: stalePrevious)
            }
        }
    }

    static func verifyInstalled(
        descriptor: RuntimeDescriptor = rosetta,
        storageBase: URL,
        fileManager: FileManager = .default
    ) throws {
        let root = installedRoot(descriptor: descriptor, storageBase: storageBase)
        guard isRealDirectory(root, fileManager: fileManager) else {
            if isSymbolicLink(root, fileManager: fileManager) {
                throw StandardRuntimeError.unsafeSymlink(root.path)
            }
            throw StandardRuntimeError.notInstalled("No installed runtime found at \(root.path).")
        }
        try verifyStage(root, descriptor: descriptor, fileManager: fileManager)
    }

    static func verifyFEX(
        wineRoot: URL,
        patchingRoot: URL,
        descriptor: RuntimeDescriptor = fex,
        fileManager: FileManager = .default
    ) throws {
        try verifyWineAndPatching(
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            x87Root: nil,
            descriptor: descriptor,
            fileManager: fileManager
        )
    }

    static func verifyStage(
        _ stage: URL,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager = .default
    ) throws {
        guard isRealDirectory(stage, fileManager: fileManager) else {
            if isSymbolicLink(stage, fileManager: fileManager) {
                throw StandardRuntimeError.unsafeSymlink(stage.path)
            }
            throw StandardRuntimeError.invalidStage("Expected a real directory at \(stage.path).")
        }

        let entries = try listDirectoryEntries(at: stage, fileManager: fileManager)
        let allowedTopLevel: Set<String> = descriptor.optionalX87Files.isEmpty
            ? ["Wine", "Patching"]
            : ["Wine", "Patching", "X87"]
        for entry in entries {
            if !allowedTopLevel.contains(entry) {
                throw StandardRuntimeError.unexpectedComponent(entry)
            }
            let child = stage.appendingPathComponent(entry)
            try rejectIfSymlink(child, fileManager: fileManager)
            guard isRealDirectory(child, fileManager: fileManager) else {
                throw StandardRuntimeError.invalidStage("Top-level entry \(entry) must be a directory.")
            }
        }

        guard entries.contains("Wine") else {
            throw StandardRuntimeError.missingComponent("Wine/")
        }
        guard entries.contains("Patching") else {
            throw StandardRuntimeError.missingComponent("Patching/")
        }

        let wineRoot = stage.appendingPathComponent("Wine", isDirectory: true)
        let patchingRoot = stage.appendingPathComponent("Patching", isDirectory: true)
        let x87Root = entries.contains("X87") ? stage.appendingPathComponent("X87", isDirectory: true) : nil

        try verifyWineAndPatching(
            wineRoot: wineRoot,
            patchingRoot: patchingRoot,
            x87Root: x87Root,
            descriptor: descriptor,
            fileManager: fileManager
        )
    }

    static func rollback(
        descriptor: RuntimeDescriptor = rosetta,
        storageBase: URL,
        fileManager: FileManager = .default
    ) throws {
        let container = runtimeContainerURL(descriptor: descriptor, storageBase: storageBase)
        try rejectIfSymlink(container, fileManager: fileManager)
        let current = installedRoot(descriptor: descriptor, storageBase: storageBase)
        let previous = rollbackRoot(descriptor: descriptor, storageBase: storageBase)

        try rejectIfSymlink(current, fileManager: fileManager)
        try rejectIfSymlink(previous, fileManager: fileManager)

        guard isRealDirectory(previous, fileManager: fileManager) else {
            throw StandardRuntimeError.rollbackUnavailable
        }

        // Verify rollback target before touching the active installation.
        try verifyStage(previous, descriptor: descriptor, fileManager: fileManager)

        let backup = container.appendingPathComponent(".rollback-replaced-\(UUID().uuidString)", isDirectory: true)
        var movedCurrent = false
        if fileManager.fileExists(atPath: current.path) {
            do {
                try fileManager.moveItem(at: current, to: backup)
                movedCurrent = true
            } catch {
                throw StandardRuntimeError.storageOperationFailed(
                    "Could not move active runtime during rollback: \(error.localizedDescription)"
                )
            }
        }

        do {
            try fileManager.moveItem(at: previous, to: current)
        } catch {
            if movedCurrent {
                try? fileManager.moveItem(at: backup, to: current)
            }
            throw StandardRuntimeError.storageOperationFailed(
                "Could not restore previous runtime: \(error.localizedDescription)"
            )
        }

        if movedCurrent {
            try? fileManager.removeItem(at: backup)
        }
    }

    static func uninstall(
        descriptor: RuntimeDescriptor = rosetta,
        storageBase: URL,
        fileManager: FileManager = .default
    ) throws {
        let container = runtimeContainerURL(descriptor: descriptor, storageBase: storageBase)
        guard fileManager.fileExists(atPath: container.path) || isSymbolicLink(container, fileManager: fileManager) else {
            return
        }
        try rejectIfSymlink(container, fileManager: fileManager)

        let current = installedRoot(descriptor: descriptor, storageBase: storageBase)
        let previous = rollbackRoot(descriptor: descriptor, storageBase: storageBase)
        try rejectIfSymlink(current, fileManager: fileManager)
        try rejectIfSymlink(previous, fileManager: fileManager)

        let token = UUID().uuidString
        for (target, label) in [(current, "current"), (previous, "previous")] {
            guard fileManager.fileExists(atPath: target.path) else { continue }
            let trash = container.appendingPathComponent(".removing-\(label)-\(token)", isDirectory: true)
            do {
                try fileManager.moveItem(at: target, to: trash)
            } catch {
                throw StandardRuntimeError.storageOperationFailed(
                    "Could not detach \(label) runtime for uninstall: \(error.localizedDescription)"
                )
            }
            do {
                try fileManager.removeItem(at: trash)
            } catch {
                throw StandardRuntimeError.storageOperationFailed(
                    "Could not remove \(label) runtime: \(error.localizedDescription)"
                )
            }
        }

        if let remaining = try? listDirectoryEntries(at: container, fileManager: fileManager),
           remaining.isEmpty {
            try? fileManager.removeItem(at: container)
        }
    }

    // MARK: - Verification Internals

    private static func verifyWineAndPatching(
        wineRoot: URL,
        patchingRoot: URL,
        x87Root: URL?,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager
    ) throws {
        guard isRealDirectory(wineRoot, fileManager: fileManager) else {
            throw isSymbolicLink(wineRoot, fileManager: fileManager)
                ? StandardRuntimeError.unsafeSymlink(wineRoot.path)
                : StandardRuntimeError.missingComponent(wineRoot.path)
        }
        guard isRealDirectory(patchingRoot, fileManager: fileManager) else {
            throw isSymbolicLink(patchingRoot, fileManager: fileManager)
                ? StandardRuntimeError.unsafeSymlink(patchingRoot.path)
                : StandardRuntimeError.missingComponent(patchingRoot.path)
        }

        // Strict filesystem containment checks.
        try verifyTreeContainment(root: wineRoot, allowRelativeSymlinks: true, fileManager: fileManager)
        try verifyTreeContainment(root: patchingRoot, allowRelativeSymlinks: false, fileManager: fileManager)

        // Prevent cross-runtime contamination inside Wine/.
        if descriptor.engine == .rosetta {
            let arm64Lock = wineRoot.appendingPathComponent("share/wowsilicon/arm64-runtime-lock.json")
            if fileManager.fileExists(atPath: arm64Lock.path) || isSymbolicLink(arm64Lock, fileManager: fileManager) {
                throw StandardRuntimeError.unexpectedComponent("Wine/share/wowsilicon/arm64-runtime-lock.json")
            }
        }

        // Required Wine module directories must exist and contain at least one file.
        for dirPath in descriptor.requiredWineDirectories {
            guard isSafeRelativePath(dirPath) else {
                throw StandardRuntimeError.pathEscape("Wine/\(dirPath)")
            }
            let dirURL = wineRoot.appendingPathComponent(dirPath, isDirectory: true)
            guard isRealDirectory(dirURL, fileManager: fileManager) else {
                throw StandardRuntimeError.missingComponent("Wine/\(dirPath)")
            }
            let hasRegular = try directoryContainsRegularFile(dirURL, fileManager: fileManager)
            if !hasRegular {
                throw StandardRuntimeError.missingComponent("Wine/\(dirPath) (empty)")
            }
        }

        // Validate runtime-lock.json semantically and verify every overlay entry.
        try verifyRuntimeLock(in: wineRoot, descriptor: descriptor, fileManager: fileManager)

        // Validate pinned Wine files (executables, Mach-O architecture, SHA-256, byte size).
        for pin in descriptor.requiredWineFiles {
            try verifyFilePin(pin, under: wineRoot, labelPrefix: "Wine/", fileManager: fileManager)
        }

        // Validate pinned relative symlink targets when present.
        for (relativeLink, expectedTarget) in descriptor.pinnedSymlinkTargets.sorted(by: { $0.key < $1.key }) {
            let linkURL = wineRoot.appendingPathComponent(relativeLink, isDirectory: false)
            if isSymbolicLink(linkURL, fileManager: fileManager) {
                let actualTarget = try fileManager.destinationOfSymbolicLink(atPath: linkURL.path)
                guard actualTarget == expectedTarget else {
                    throw StandardRuntimeError.unsafeSymlink(
                        "Wine/\(relativeLink) target \(actualTarget) != expected \(expectedTarget)"
                    )
                }
            }
        }

        // FEX additionally requires a valid KosmicKrisp Vulkan ICD manifest.
        if descriptor.engine == .fex {
            try verifyKosmicKrispManifest(in: wineRoot, fileManager: fileManager)
        }

        // Prevent cross-runtime contamination inside Patching/.
        for forbidden in descriptor.forbiddenPatchingEntries {
            let candidate = patchingRoot.appendingPathComponent(forbidden)
            if fileManager.fileExists(atPath: candidate.path) || isSymbolicLink(candidate, fileManager: fileManager) {
                throw StandardRuntimeError.unexpectedComponent("Patching/\(forbidden)")
            }
        }

        // Validate required Patching/ files (d3d9, loader, libSiliconPatch, etc.).
        for pin in descriptor.requiredPatchingFiles + (descriptor == rosetta ? descriptor.optionalX87Files : []) {
            try verifyFilePin(pin, under: patchingRoot, labelPrefix: "Patching/", fileManager: fileManager)
        }

        // Validate optional X87/ directory if present.
        if let x87Root {
            try verifyOptionalX87(x87Root, descriptor: descriptor, fileManager: fileManager)
        }
    }

    private static func verifyRuntimeLock(
        in wineRoot: URL,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager
    ) throws {
        guard isSafeRelativePath(descriptor.lockFileRelativePath) else {
            throw StandardRuntimeError.pathEscape("Wine/\(descriptor.lockFileRelativePath)")
        }
        let lockURL = wineRoot.appendingPathComponent(descriptor.lockFileRelativePath, isDirectory: false)
        try rejectIfSymlink(lockURL, fileManager: fileManager)
        guard isRealRegularFile(lockURL, fileManager: fileManager) else {
            throw StandardRuntimeError.missingComponent("Wine/\(descriptor.lockFileRelativePath)")
        }
        guard let data = try? Data(contentsOf: lockURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StandardRuntimeError.invalidLock("Unreadable or non-object runtime-lock.json.")
        }

        guard let schemaVersion = json["schemaVersion"] as? Int, schemaVersion == 1 else {
            throw StandardRuntimeError.invalidLock("Unsupported runtime-lock.json schemaVersion.")
        }

        let revision: Int?
        if let num = json["runtimeRevision"] as? Int {
            revision = num
        } else if let str = json["runtimeRevision"] as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("r") {
                revision = Int(trimmed.dropFirst())
            } else {
                revision = Int(trimmed)
            }
        } else {
            revision = nil
        }
        guard revision == descriptor.runtimeRevision else {
            throw StandardRuntimeError.invalidLock(
                "Expected runtimeRevision \(descriptor.runtimeRevision), got \(String(describing: json["runtimeRevision"]))."
            )
        }

        let wine = json["wine"] as? [String: Any]
        guard (wine?["version"] as? String) == descriptor.wineVersion else {
            throw StandardRuntimeError.invalidLock("Unexpected wine.version in runtime-lock.json.")
        }
        guard (wine?["commit"] as? String) == descriptor.wineCommit else {
            throw StandardRuntimeError.invalidLock("Unexpected wine.commit in runtime-lock.json.")
        }

        let mtld3d = json["mtld3d"] as? [String: Any]
        guard (mtld3d?["version"] as? String) == descriptor.mtld3dVersion else {
            throw StandardRuntimeError.invalidLock("Unexpected mtld3d.version in runtime-lock.json.")
        }

        if descriptor.engine == .fex {
            // The common Preview lock includes legacy Intel overlay destinations absent from r18.
            // Its separately pinned ARM64 inventory is authoritative for the shipped files.
            guard TurtleClientFingerprint.sha256Hex(of: lockURL) == "3f1a063abd52c16a0c098e3e40ea6c50773bc287d1ef4e5a62eab2439e1b03b6",
                  let path = descriptor.arm64LockFileRelativePath,
                  let pin = descriptor.requiredWineFiles.first(where: { $0.relativePath == path }) else {
                throw StandardRuntimeError.invalidLock("Invalid Preview Wine lock.")
            }
            try verifyFilePin(pin, under: wineRoot, labelPrefix: "Wine/", fileManager: fileManager)
            let data = try Data(contentsOf: wineRoot.appendingPathComponent(path))
            guard let inventory = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let invSchema = inventory["schemaVersion"] as? Int, invSchema == 1,
                  let files = inventory["files"] as? [String: String], !files.isEmpty else {
                throw StandardRuntimeError.invalidLock("Missing or invalid ARM64 inventory.")
            }
            if let invWine = inventory["wine"] as? [String: Any],
               let commit = invWine["commit"] as? String, commit != descriptor.wineCommit {
                throw StandardRuntimeError.invalidLock("ARM64 inventory wine.commit mismatch.")
            }
            if let invMinOS = inventory["macOSMinimumVersion"] as? String, invMinOS != descriptor.minimumMacOSVersion {
                throw StandardRuntimeError.invalidLock("ARM64 inventory macOSMinimumVersion mismatch.")
            }
            for (file, hash) in files {
                try verifyFilePin(FilePin(relativePath: file, sha256: hash, allowRelativeSymlink: true),
                                  under: wineRoot, labelPrefix: "Wine/", fileManager: fileManager)
            }
            return
        }
        if let overlays = json["overlays"] as? [String: Any] {
            let pinnedHashes = Dictionary(
                uniqueKeysWithValues: descriptor.requiredWineFiles.compactMap { pin in
                    pin.sha256.map { (pin.relativePath, $0.lowercased()) }
                }
            )
            for (groupName, rawEntries) in overlays {
                guard let entries = rawEntries as? [[String: Any]] else {
                    throw StandardRuntimeError.invalidLock("overlays.\(groupName) must be an array.")
                }
                for entry in entries {
                    guard let destination = entry["destination"] as? String,
                          isSafeRelativePath(destination) else {
                        throw StandardRuntimeError.invalidLock("Unsafe destination in overlays.\(groupName).")
                    }
                    let rawHash = (entry["assembledSha256"] as? String) ?? (entry["sha256"] as? String)
                    guard let expectedHash = rawHash?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                          isValidSHA256Hex(expectedHash) else {
                        throw StandardRuntimeError.invalidLock("Invalid SHA-256 for overlay \(destination).")
                    }
                    if let pinnedHash = pinnedHashes[destination], pinnedHash != expectedHash {
                        throw StandardRuntimeError.invalidLock(
                            "runtime-lock.json hash for \(destination) does not match manifest pin."
                        )
                    }
                    let pin = FilePin(relativePath: destination, sha256: expectedHash)
                    try verifyFilePin(pin, under: wineRoot, labelPrefix: "Wine/", fileManager: fileManager)
                }
            }
        } else if descriptor.engine == .rosetta {
            throw StandardRuntimeError.invalidLock("Missing overlays section in runtime-lock.json.")
        }
    }

    private static func verifyKosmicKrispManifest(in wineRoot: URL, fileManager: FileManager) throws {
        let manifestURL = wineRoot.appendingPathComponent("lib/vulkan/icd.d/KosmicKrisp_icd.json", isDirectory: false)
        try rejectIfSymlink(manifestURL, fileManager: fileManager)
        guard isRealRegularFile(manifestURL, fileManager: fileManager),
              let data = try? Data(contentsOf: manifestURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let icd = json["ICD"] as? [String: Any],
              icd["library_path"] as? String == "../../external/libvulkan_kosmickrisp.dylib" else {
            throw StandardRuntimeError.invalidLock("Invalid or missing KosmicKrisp_icd.json.")
        }
    }

    private static func verifyOptionalX87(
        _ x87Root: URL,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager
    ) throws {
        try verifyTreeContainment(root: x87Root, allowRelativeSymlinks: false, fileManager: fileManager)
        let entries = try listDirectoryEntries(at: x87Root, fileManager: fileManager)
        guard !entries.isEmpty else {
            throw StandardRuntimeError.invalidStage("Optional X87/ directory is present but empty.")
        }

        let groups = Dictionary(grouping: descriptor.optionalX87Files) { pin in
            pin.relativePath.split(separator: "/").first.map(String.init) ?? ""
        }
        for entry in entries {
            guard let expectedPins = groups[entry] else {
                throw StandardRuntimeError.unexpectedComponent("X87/\(entry)")
            }
            let subdir = x87Root.appendingPathComponent(entry, isDirectory: true)
            guard isRealDirectory(subdir, fileManager: fileManager) else {
                throw StandardRuntimeError.invalidStage("X87/\(entry) must be a directory.")
            }
            for pin in expectedPins {
                try verifyFilePin(pin, under: x87Root, labelPrefix: "X87/", fileManager: fileManager)
            }
        }
    }

    private static func verifyFilePin(
        _ pin: FilePin,
        under root: URL,
        labelPrefix: String,
        fileManager: FileManager
    ) throws {
        guard isSafeRelativePath(pin.relativePath) else {
            throw StandardRuntimeError.pathEscape(labelPrefix + pin.relativePath)
        }
        let target = root.appendingPathComponent(pin.relativePath, isDirectory: false)
        let label = labelPrefix + pin.relativePath

        let resolvedTarget: URL
        if isSymbolicLink(target, fileManager: fileManager) {
            guard pin.allowRelativeSymlink else {
                throw StandardRuntimeError.unsafeSymlink(label)
            }
            resolvedTarget = try resolveContainedRelativeSymlink(at: target, within: root, fileManager: fileManager)
        } else {
            resolvedTarget = target
        }

        guard isRealRegularFile(resolvedTarget, fileManager: fileManager) else {
            throw StandardRuntimeError.missingComponent(label)
        }

        let size: Int64
        do {
            let attributes = try fileManager.attributesOfItem(atPath: resolvedTarget.path)
            size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        } catch {
            throw StandardRuntimeError.missingComponent(label)
        }
        guard size > 0 else {
            throw StandardRuntimeError.missingComponent("\(label) (empty)")
        }
        if let expectedBytes = pin.bytes, size != expectedBytes {
            throw StandardRuntimeError.sizeMismatch(path: label, expected: expectedBytes, actual: size)
        }

        if pin.isExecutable && !fileManager.isExecutableFile(atPath: resolvedTarget.path) {
            throw StandardRuntimeError.notExecutable(label)
        }

        if let expectedArch = pin.requiredArch {
            let architectures = try parseMachOArchitectures(at: resolvedTarget)
            guard architectures.contains(expectedArch) else {
                throw StandardRuntimeError.architectureMismatch(path: label, expected: expectedArch.rawValue)
            }
        }

        if let expectedHash = pin.sha256?.lowercased() {
            guard isValidSHA256Hex(expectedHash) else {
                throw StandardRuntimeError.invalidLock("Malformed expected SHA-256 for \(label).")
            }
            guard let actualHash = TurtleClientFingerprint.sha256Hex(of: resolvedTarget) else {
                throw StandardRuntimeError.missingComponent("\(label) (unreadable)")
            }
            guard actualHash == expectedHash else {
                throw StandardRuntimeError.checksumMismatch(path: label, expected: expectedHash, actual: actualHash)
            }
        }
    }

    // MARK: - Mach-O Header Parsing (Pure Swift, Zero Subprocesses)

    private static let mhMagic64LE: UInt32 = 0xfeedfacf
    private static let mhCigam64BE: UInt32 = 0xcffaedfe
    private static let fatMagicBE: UInt32 = 0xcafebabe
    private static let fatMagic64BE: UInt32 = 0xcafebabf
    private static let cpuTypeX86_64: UInt32 = 0x01000007
    private static let cpuTypeARM64: UInt32 = 0x0100000c
    private static let maxFatArchitectures: UInt32 = 32

    static func parseMachOArchitectures(at url: URL) throws -> Set<RuntimeArchitecture> {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            throw StandardRuntimeError.missingComponent(url.path)
        }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        guard fileSize >= 8 else { return [] }
        try? handle.seek(toOffset: 0)
        guard let header = try? handle.read(upToCount: 8), header.count == 8 else { return [] }
        let bytes = [UInt8](header)

        let magicBE = beUInt32(bytes, at: 0)
        let magicLE = leUInt32(bytes, at: 0)

        // Thin 64-bit Mach-O
        if magicLE == mhMagic64LE {
            guard fileSize >= 32 else { return [] }
            let cpu = leUInt32(bytes, at: 4)
            return architectureSet(for: cpu)
        }
        if magicLE == mhCigam64BE {
            guard fileSize >= 32 else { return [] }
            let cpu = beUInt32(bytes, at: 4)
            return architectureSet(for: cpu)
        }

        // Universal Fat Mach-O (32-bit or 64-bit table entries)
        if magicBE == fatMagicBE || magicBE == fatMagic64BE {
            let isFat64 = magicBE == fatMagic64BE
            let entrySize: UInt64 = isFat64 ? 32 : 20
            let nfat = beUInt32(bytes, at: 4)
            guard nfat >= 1, nfat <= maxFatArchitectures else { return [] }
            let tableBytes = UInt64(nfat) * entrySize
            let headerEnd = 8 + tableBytes
            guard fileSize >= headerEnd else { return [] }

            guard let tableData = try? handle.read(upToCount: Int(tableBytes)),
                  tableData.count == Int(tableBytes) else { return [] }
            let table = [UInt8](tableData)

            var found = Set<RuntimeArchitecture>()
            for i in 0..<Int(nfat) {
                let offset = i * Int(entrySize)
                let cpu = beUInt32(table, at: offset)
                let sliceOffset: UInt64
                let sliceSize: UInt64
                if isFat64 {
                    sliceOffset = beUInt64(table, at: offset + 8)
                    sliceSize = beUInt64(table, at: offset + 16)
                } else {
                    sliceOffset = UInt64(beUInt32(table, at: offset + 8))
                    sliceSize = UInt64(beUInt32(table, at: offset + 12))
                }

                let (sliceEnd, overflow) = sliceOffset.addingReportingOverflow(sliceSize)
                guard !overflow, sliceOffset >= headerEnd, sliceSize >= 32, sliceEnd <= fileSize else {
                    return []
                }

                // Confirm slice actually begins with a valid 64-bit Mach-O header (guards against Java .class files).
                if let arch = architectureSet(for: cpu).first {
                    try? handle.seek(toOffset: sliceOffset)
                    guard let sliceHeader = try? handle.read(upToCount: 8), sliceHeader.count == 8 else {
                        return []
                    }
                    let sliceBytes = [UInt8](sliceHeader)
                    let sliceMagicLE = leUInt32(sliceBytes, at: 0)
                    let sliceCPU: UInt32
                    if sliceMagicLE == mhMagic64LE {
                        sliceCPU = leUInt32(sliceBytes, at: 4)
                    } else if sliceMagicLE == mhCigam64BE {
                        sliceCPU = beUInt32(sliceBytes, at: 4)
                    } else {
                        return []
                    }
                    guard sliceCPU == cpu else { return [] }
                    found.insert(arch)
                }
            }
            return found
        }

        return []
    }

    private static func architectureSet(for cpuType: UInt32) -> Set<RuntimeArchitecture> {
        switch cpuType {
        case cpuTypeX86_64: return [.x86_64]
        case cpuTypeARM64: return [.arm64]
        default: return []
        }
    }

    private static func leUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func beUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func beUInt64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        (UInt64(beUInt32(bytes, at: offset)) << 32) | UInt64(beUInt32(bytes, at: offset + 4))
    }

    // MARK: - Filesystem Containment & Safety Helpers

    private static func locateBundledPatchingRoot(in resourceURL: URL) -> URL? {
        var candidates = resourceBundleNames.map { name in
            resourceURL
                .appendingPathComponent("\(name).bundle", isDirectory: true)
                .appendingPathComponent("Contents/Resources/Patching", isDirectory: true)
        }
        candidates += resourceBundleNames.map { resourceURL.appendingPathComponent("\($0).bundle/Patching") }
        candidates.append(resourceURL.appendingPathComponent("Patching", isDirectory: true))
        return candidates.first { isRealDirectory($0, fileManager: .default) }
    }

    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\0"),
              !path.contains("\\"),
              !path.contains(":") else {
            return false
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty else { return false }
        return components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private static func isValidSHA256Hex(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    private static func verifyTreeContainment(
        root: URL,
        allowRelativeSymlinks: Bool,
        fileManager: FileManager
    ) throws {
        var stack: [URL] = [root]
        while let current = stack.popLast() {
            let names = try listDirectoryEntries(at: current, fileManager: fileManager)
            for name in names {
                guard name != ".", name != "..", !name.contains("\0"), !name.contains("/") else {
                    throw StandardRuntimeError.pathEscape(current.appendingPathComponent(name).path)
                }
                let child = current.appendingPathComponent(name)
                let attributes: [FileAttributeKey: Any]
                do {
                    attributes = try fileManager.attributesOfItem(atPath: child.path)
                } catch {
                    throw StandardRuntimeError.storageOperationFailed(
                        "Cannot inspect \(child.path): \(error.localizedDescription)"
                    )
                }
                let type = attributes[.type] as? FileAttributeType
                switch type {
                case .typeDirectory:
                    stack.append(child)
                case .typeRegular:
                    continue
                case .typeSymbolicLink:
                    guard allowRelativeSymlinks else {
                        throw StandardRuntimeError.unsafeSymlink(child.path)
                    }
                    _ = try resolveContainedRelativeSymlink(at: child, within: root, fileManager: fileManager)
                default:
                    throw StandardRuntimeError.unexpectedComponent("Non-regular file: \(child.path)")
                }
            }
        }
    }

    private static func resolveContainedRelativeSymlink(
        at linkURL: URL,
        within root: URL,
        fileManager: FileManager
    ) throws -> URL {
        let rootReal = root.resolvingSymlinksInPath().standardizedFileURL
        let rootRealPath = rootReal.path
        var current = linkURL
        var visited = Set<String>()

        for _ in 0..<16 {
            let currentKey = current.standardizedFileURL.path
            guard visited.insert(currentKey).inserted else {
                throw StandardRuntimeError.unsafeSymlink("Symlink cycle at \(linkURL.path)")
            }
            guard let destination = try? fileManager.destinationOfSymbolicLink(atPath: current.path),
                  !destination.isEmpty,
                  !destination.contains("\0"),
                  !destination.hasPrefix("/"),
                  !destination.contains("\\") else {
                throw StandardRuntimeError.unsafeSymlink(current.path)
            }

            let parentReal = current.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            let parentRealPath = parentReal.path
            guard parentRealPath == rootRealPath || parentRealPath.hasPrefix(rootRealPath + "/") else {
                throw StandardRuntimeError.pathEscape(current.path)
            }

            var relativeComponents: [String]
            if parentRealPath == rootRealPath {
                relativeComponents = []
            } else {
                let suffix = String(parentRealPath.dropFirst(rootRealPath.count + 1))
                relativeComponents = suffix.split(separator: "/").map(String.init)
            }

            for part in destination.split(separator: "/", omittingEmptySubsequences: false) {
                if part.isEmpty || part == "." { continue }
                if part == ".." {
                    guard !relativeComponents.isEmpty else {
                        throw StandardRuntimeError.pathEscape(linkURL.path)
                    }
                    relativeComponents.removeLast()
                } else {
                    relativeComponents.append(String(part))
                }
            }

            let nextURL = relativeComponents.reduce(rootReal) { url, component in
                url.appendingPathComponent(component)
            }
            guard let attrs = try? fileManager.attributesOfItem(atPath: nextURL.path) else {
                throw StandardRuntimeError.unsafeSymlink("Dangling symlink at \(linkURL.path)")
            }
            if (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
                current = nextURL
                continue
            }
            let resolved = nextURL.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path == rootRealPath || resolved.path.hasPrefix(rootRealPath + "/") else {
                throw StandardRuntimeError.pathEscape(linkURL.path)
            }
            return resolved
        }

        throw StandardRuntimeError.unsafeSymlink("Symlink depth exceeded at \(linkURL.path)")
    }

    private static func directoryContainsRegularFile(_ dir: URL, fileManager: FileManager) throws -> Bool {
        var stack: [URL] = [dir]
        while let current = stack.popLast() {
            for name in try listDirectoryEntries(at: current, fileManager: fileManager) {
                let child = current.appendingPathComponent(name)
                guard let attrs = try? fileManager.attributesOfItem(atPath: child.path) else { continue }
                let type = attrs[.type] as? FileAttributeType
                if type == .typeRegular { return true }
                if type == .typeDirectory { stack.append(child) }
            }
        }
        return false
    }

    private static func listDirectoryEntries(at url: URL, fileManager: FileManager) throws -> [String] {
        do {
            return try fileManager.contentsOfDirectory(atPath: url.path)
        } catch {
            throw StandardRuntimeError.storageOperationFailed(
                "Could not list directory \(url.path): \(error.localizedDescription)"
            )
        }
    }

    private static func ensureRealDirectoryChain(
        _ directory: URL,
        stopAt base: URL,
        fileManager: FileManager
    ) throws {
        let basePath = base.standardizedFileURL.path
        var toCheck: [URL] = []
        var cursor = directory.standardizedFileURL
        while cursor.path != basePath && cursor.path.hasPrefix(basePath + "/") {
            toCheck.append(cursor)
            cursor = cursor.deletingLastPathComponent()
        }
        try rejectIfSymlink(base, fileManager: fileManager)
        for url in toCheck.reversed() {
            try rejectIfSymlink(url, fileManager: fileManager)
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard isRealDirectory(directory, fileManager: fileManager) else {
            throw StandardRuntimeError.storageOperationFailed("Failed to create real directory at \(directory.path).")
        }
    }

    private static func rejectIfSymlink(_ url: URL, fileManager: FileManager) throws {
        if isSymbolicLink(url, fileManager: fileManager) {
            throw StandardRuntimeError.unsafeSymlink(url.path)
        }
    }

    private static func isSymbolicLink(_ url: URL, fileManager: FileManager) -> Bool {
        (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private static func isRealDirectory(_ url: URL, fileManager: FileManager) -> Bool {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path) else { return false }
        return (attrs[.type] as? FileAttributeType) == .typeDirectory
    }

    private static func isRealRegularFile(_ url: URL, fileManager: FileManager) -> Bool {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path) else { return false }
        return (attrs[.type] as? FileAttributeType) == .typeRegular
    }

    /// Compares two staged or installed runtime roots (e.g. network download vs local archive import)
    /// across all required Wine/Patching hashes, execute bits, and pinned relative symlink targets.
    static func verifyInstalledEquivalence(
        first: URL,
        second: URL,
        descriptor: RuntimeDescriptor,
        fileManager: FileManager = .default
    ) -> RuntimeEquivalenceReport {
        var mismatches: [String] = []
        var checkedFiles = 0
        var checkedSymlinks = 0

        let firstWine = first.appendingPathComponent("Wine", isDirectory: true)
        let secondWine = second.appendingPathComponent("Wine", isDirectory: true)
        let firstPatch = first.appendingPathComponent("Patching", isDirectory: true)
        let secondPatch = second.appendingPathComponent("Patching", isDirectory: true)

        func comparePin(_ pin: FilePin, rootA: URL, rootB: URL, prefix: String) {
            checkedFiles += 1
            let label = prefix + pin.relativePath
            let urlA = rootA.appendingPathComponent(pin.relativePath, isDirectory: false)
            let urlB = rootB.appendingPathComponent(pin.relativePath, isDirectory: false)
            let hashA = TurtleClientFingerprint.sha256Hex(of: urlA)
            let hashB = TurtleClientFingerprint.sha256Hex(of: urlB)
            if hashA != hashB || hashA == nil {
                mismatches.append("\(label): hash mismatch (\(hashA ?? "missing") vs \(hashB ?? "missing"))")
            }
            let execA = fileManager.isExecutableFile(atPath: urlA.path)
            let execB = fileManager.isExecutableFile(atPath: urlB.path)
            if execA != execB {
                mismatches.append("\(label): execute bit mismatch (\(execA) vs \(execB))")
            }
        }

        for pin in descriptor.requiredWineFiles {
            comparePin(pin, rootA: firstWine, rootB: secondWine, prefix: "Wine/")
        }
        let patchPins = descriptor.requiredPatchingFiles + (descriptor.id == rosetta.id ? descriptor.optionalX87Files : [])
        for pin in patchPins {
            comparePin(pin, rootA: firstPatch, rootB: secondPatch, prefix: "Patching/")
        }
        for (relativeLink, expectedTarget) in descriptor.pinnedSymlinkTargets.sorted(by: { $0.key < $1.key }) {
            checkedSymlinks += 1
            let urlA = firstWine.appendingPathComponent(relativeLink, isDirectory: false)
            let urlB = secondWine.appendingPathComponent(relativeLink, isDirectory: false)
            let linkA = try? fileManager.destinationOfSymbolicLink(atPath: urlA.path)
            let linkB = try? fileManager.destinationOfSymbolicLink(atPath: urlB.path)
            if linkA == nil && linkB == nil {
                mismatches.append("Wine/\(relativeLink): pinned symlink missing in both roots")
            } else if linkA != linkB {
                mismatches.append("Wine/\(relativeLink): symlink target mismatch (\(linkA ?? "none") vs \(linkB ?? "none"))")
            } else if let linkA, linkA != expectedTarget {
                mismatches.append("Wine/\(relativeLink): symlink target \(linkA) != pinned \(expectedTarget)")
            }
        }
        return RuntimeEquivalenceReport(
            runtimeID: descriptor.id,
            checkedFiles: checkedFiles,
            checkedSymlinks: checkedSymlinks,
            mismatches: mismatches
        )
    }
}
