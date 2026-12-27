import XCTest
@testable import WoWSiliconSwift

final class WineOutputClassifierTests: XCTestCase {
    func testSplitFatalMarkerSurvivesCRLFTailEviction() {
        let capture = WineOutputCapture(logURL: nil)
        capture.append(Data("Fatal exce".utf8))
        capture.append(Data("ption!\r\n".utf8))
        capture.append(Data(String(repeating: "later\r\n", count: 60).utf8))
        XCTAssertFalse(capture.tailText.contains("Fatal"))
        XCTAssertEqual(WineOutputClassifier.classify(exitCode: 0, duration: 60,
            outputTail: capture.tailText, sawClientCrash: capture.detectedClientCrash), .clientCrashed)
    }

    func testRuntimeFailuresAfterStartup() {
        for marker in ["wine: Unhandled trap", "rosetta error: translation", "assertion failed [x]"] {
            XCTAssertEqual(WineOutputClassifier.classify(exitCode: 1, duration: 60, outputTail: marker), .runtimeFault)
            XCTAssertNil(WineOutputClassifier.classify(exitCode: 0, duration: 60, outputTail: marker))
        }
    }

    func testRetentionPreservesCurrentAndOtherFiles() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let current = folder.appendingPathComponent("launch-test-20261227-000000-ABCDEFFF.log")
        try Data().write(to: current)
        let other = folder.appendingPathComponent("launch-notes.log")
        try Data().write(to: other)
        for i in 0..<12 {
            let url = folder.appendingPathComponent(String(format: "launch-test-20261227-000000-%08X.log", i))
            try Data().write(to: url)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i + 100))], ofItemAtPath: url.path)
        }
        WineOutputCapture.trimLogs(in: folder, preserving: current)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).count, 11)
        XCTAssertTrue(fm.fileExists(atPath: current.path))
        XCTAssertTrue(fm.fileExists(atPath: other.path))
        XCTAssertFalse(fm.fileExists(atPath: folder.appendingPathComponent("launch-test-20261227-000000-00000000.log").path))
    }

    func testClassifiesExecutableNotFound() {
        let failure = WineOutputClassifier.classify(
            exitCode: 1,
            duration: 1.0,
            outputTail: "wine: cannot find L\"Z:\\\\Games\\\\WoW.exe\""
        )
        XCTAssertEqual(failure, .executableNotFound)
    }

    func testClassifiesVulkanFailure() {
        let failure = WineOutputClassifier.classify(
            exitCode: 1,
            duration: 2.0,
            outputTail: "Failed to create Vulkan instance: VK_ERROR_INCOMPATIBLE_DRIVER"
        )
        XCTAssertEqual(failure, .vulkanUnavailable)
    }

    func testClassifiesError132EvenOnZeroExit() {
        let failure = WineOutputClassifier.classify(
            exitCode: 0,
            duration: 600,
            outputTail: "This application has encountered a critical error:\nERROR #132 (0x85100084) Fatal Exception"
        )
        XCTAssertEqual(failure, .clientCrashed)
    }

    func testClassifiesSignalTermination() {
        let failure = WineOutputClassifier.classify(
            exitCode: 11,
            terminationReason: .uncaughtSignal,
            duration: 120,
            outputTail: ""
        )
        XCTAssertEqual(failure, .terminatedBySignal(11))
    }

    func testClassifiesFastUnknownExitAsStartupFailure() {
        let failure = WineOutputClassifier.classify(
            exitCode: 42,
            duration: 2.5,
            outputTail: "some error"
        )
        XCTAssertEqual(failure, .exitedAtStartup(code: 42))
    }

    func testIgnoresNormalExitAndLateUnrecognizedNonZeroExit() {
        XCTAssertNil(WineOutputClassifier.classify(exitCode: 0, duration: 300, outputTail: ""))
        XCTAssertNil(WineOutputClassifier.classify(exitCode: 1, duration: 300, outputTail: "closed"))
    }

    func testBoundedOutputTailRespectsLineLimit() {
        var tail = BoundedOutputTail(maxLines: 3, maxBytes: 1024)
        tail.append("one\ntwo\nthree\nfour\n")
        XCTAssertEqual(tail.lines, ["two", "three", "four"])
    }

    func testDefaultLogURLsAreUniqueForRapidRelaunches() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let first = WineOutputCapture.defaultLogURL(profileID: "vanillasilicon", now: now)
        let second = WineOutputCapture.defaultLogURL(profileID: "vanillasilicon", now: now)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first, second)
    }
}
