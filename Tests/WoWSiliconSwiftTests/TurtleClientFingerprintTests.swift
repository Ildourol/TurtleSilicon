import XCTest
@testable import WoWSiliconSwift

final class TurtleClientFingerprintTests: XCTestCase {
    func testDistinguishesBuild7272AndBuild7979DespiteIdenticalByteSize() {
        let build7272 = TurtleClientFingerprint.match(
            byteSize: 4_907_008,
            sha256: "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577"
        )
        let build7979 = TurtleClientFingerprint.match(
            byteSize: 4_907_008,
            sha256: "4cbd65ebf2f3f88dc1e52f76af783639b9dc17dda7314650d0ac3440a6b71ff1"
        )

        XCTAssertEqual(build7272, .turtleWoW1181Build7272)
        XCTAssertEqual(build7979, .turtleWoW1181Build7979)
    }

    func testRejectsSizeOnlyOrHashOnlyMismatch() {
        XCTAssertEqual(
            TurtleClientFingerprint.match(
                byteSize: 4_907_008,
                sha256: "0000000000000000000000000000000000000000000000000000000000000000"
            ),
            .unknown
        )
        XCTAssertEqual(
            TurtleClientFingerprint.match(
                byteSize: 4_907_007,
                sha256: "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577"
            ),
            .unknown
        )
    }

    func testIdentifyReturnsUnknownForNonMatchingTempFileWithoutModifyingIt() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TortoiseFingerprintTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeExe = dir.appendingPathComponent("WoW.exe")
        let sentinel = Data("not-a-wow-binary".utf8)
        try sentinel.write(to: fakeExe)

        XCTAssertEqual(TurtleClientFingerprint.identify(executableURL: fakeExe), .unknown)
        XCTAssertEqual(try Data(contentsOf: fakeExe), sentinel)
    }
}
