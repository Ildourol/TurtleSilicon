import XCTest
@testable import WoWSiliconSwift

final class WineOutputClassifierTests: XCTestCase {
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
