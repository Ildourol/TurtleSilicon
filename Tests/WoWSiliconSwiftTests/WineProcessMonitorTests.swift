import XCTest
@testable import WoWSiliconSwift

final class WineProcessMonitorTests: XCTestCase {
    func testRecognizesBundledWineAndWindowsChildProcesses() {
        let processList = #"""
          101 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\WoW.exe
          102 C:\windows\system32\services.exe
          103 Z:\Games\WoW.exe
          104 /Applications/WoWSilicon.app/Contents/Resources/Patching/x87sidecar/x87sidecar /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\WoW.exe
          105 /Applications/WoWSilicon.app/Contents/Resources/Patching/rosettax87/rosettax87 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine
        """#

        let result = WineProcessMonitor.processIDs(
            in: processList,
            runtimeRoot: "/Applications/WoWSilicon.app/Contents/Resources/Wine"
        )

        XCTAssertEqual(result, [101, 102, 103, 104, 105])
    }

    func testRecognizesWineHostExecutablesOutsideBundledRuntime() {
        let processList = """
          201 /opt/local/bin/wineserver -p0
          202 /opt/local/bin/wine64-preloader C:\\windows\\system32\\explorer.exe
          203 /opt/local/bin/wineloader2 Z:\\Games\\WoW.exe
        """

        let result = WineProcessMonitor.processIDs(in: processList, runtimeRoot: nil)

        XCTAssertEqual(result, [201, 202, 203])
    }

    func testRecognizesWineSystemHelpersWithBasenameOnlyCommands() {
        let processList = """
          211 start.exe /exec
          212 services.exe
          213 winedevice.exe
          214 explorer.exe /desktop
        """

        let result = WineProcessMonitor.processIDs(in: processList, runtimeRoot: nil)

        XCTAssertEqual(result, [211, 212, 213, 214])
    }

    func testIgnoresUnrelatedProcessesAndExeArguments() {
        let processList = """
          301 /Applications/VeraCrypt.app/Contents/MacOS/VeraCrypt
          302 /bin/ps -axo pid=,command=
          303 /usr/bin/editor /Users/test/readme.exe
          304 /Applications/WoWSilicon.app/Contents/MacOS/WoWSilicon
        """

        let result = WineProcessMonitor.processIDs(
            in: processList,
            runtimeRoot: "/Applications/WoWSilicon.app/Contents/Resources/Wine"
        )

        XCTAssertTrue(result.isEmpty)
    }

    func testDeduplicatesProcessIDs() {
        let processList = """
          401 /usr/local/bin/wine Z:\\Games\\WoW.exe
          401 Z:\\Games\\WoW.exe
        """

        let result = WineProcessMonitor.processIDs(in: processList, runtimeRoot: nil)

        XCTAssertEqual(result, [401])
    }

    func testApplicationProcessesExcludeWineInfrastructureAndAudioHelper() {
        let processList = #"""
          501 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wineserver
          502 services.exe
          503 C:\windows\system32\winedevice.exe
          504 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine /Applications/WoWSilicon.app/Contents/Resources/Audio/wowsilicon-audio.exe snapshot
          505 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine /Volumes/Games/Wow.exe
          506 Z:\Volumes\Games\Wow_tweaked.exe
        """#

        let result = WineProcessMonitor.applicationProcessIDs(
            in: processList,
            runtimeRoot: "/Applications/WoWSilicon.app/Contents/Resources/Wine"
        )

        XCTAssertEqual(result, [505, 506])
    }

    func testProcessIDsInOpenFilesMatchesOnlyTargetServerFolder() {
        let output = """
        p101
        n/private/tmp/.wine-501/server-1000010-abcd/lock
        p202
        n/private/tmp/.wine-501/server-1000010-ffff/lock
        p303
        n/private/tmp/.wine-501/server-1000010-abcd
        p404
        n/private/tmp/.wine-501/server-1000010-abcdef/lock
        """

        let result = WineProcessMonitor.processIDs(
            inOpenFiles: output,
            serverFolder: "/.wine-501/server-1000010-abcd"
        )

        XCTAssertEqual(result, [101, 303])
    }

    func testProcessIDsInEnvironmentProcessListMatchesExactBottlePrefix() {
        let output = #"""
          701 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\WoW.exe WINEPREFIX=/Users/test/TortoiseSiliconMod
          702 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\WoW.exe WINEPREFIX=/Users/test/TortoiseSiliconMod-2
          703 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\WoW.exe WINEPREFIX=/Users/test/TortoiseSiliconMod/
          704 /Applications/WoWSilicon.app/Contents/Resources/Wine/bin/wine Z:\Games\Other.exe WINEPREFIX=/Users/test/WoWSilicon
          705 /usr/bin/editor WINEPREFIX=/Users/test/TortoiseSiliconMod
        """#

        let result = WineProcessMonitor.processIDs(
            inEnvironmentProcessList: output,
            bottlePath: "/Users/test/TortoiseSiliconMod",
            runtimeRoot: "/Applications/WoWSilicon.app/Contents/Resources/Wine"
        )

        XCTAssertEqual(result, [701, 703])
    }

    func testManagedBottleWithSpacesAndSimilarSiblings() {
        let path = "/Users/Test/Library/Application Support/TortoiseSiliconMod/Bottles/fex.1"
        let output = """
        81 /bin/wine WoW.exe WINEPREFIX=\(path) WINEDEBUG=-all
        82 /bin/wine WoW.exe WINEPREFIX=\(path)/
        83 /bin/wine WoW.exe WINEPREFIX=\(path) backup LANG=en
        84 /bin/wine WoW.exe OTHER_WINEPREFIX=\(path)
        85 /bin/wine WoW.exe WINEPREFIX=\(path)/other
        86 /bin/editor WINEPREFIX=\(path) PATH=/bin/wine
        """
        XCTAssertEqual(WineProcessMonitor.processIDs(
            inEnvironmentProcessList: output, bottlePath: path, runtimeRoot: nil
        ), [81, 82])
    }

    func testCaseInsensitiveMatchingQuotedTokensAndWindowsPaths() {
        let output = #"""
          91 "/opt/custom/WINESERVER" -p0
          92 /custom/helper --runtime /Applications/WoWSilicon.app/Contents/Resources/wine
          93 /opt/ROSETTAX87/helper
          94 /opt/X87Sidecar/helper
          95 c:\games\WoW.EXE
          96 \\server\share\Game.Exe
          97 /usr/bin/tool --note foo.exe
          98 /usr/bin/tool 1:\
        """#

        XCTAssertEqual(
            WineProcessMonitor.processIDs(
                in: output,
                runtimeRoot: "  /Applications/WoWSilicon.app/Contents/Resources/Wine  "
            ),
            [91, 92, 93, 94, 95, 96]
        )
    }
}
