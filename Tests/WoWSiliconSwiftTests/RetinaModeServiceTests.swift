import XCTest
@testable import WoWSiliconSwift

final class RetinaModeServiceTests: XCTestCase {
    func testIsRetinaModeEnabledExactKeyAndIgnoresCommentsAndCollisions() {
        let reg = """
        WINE REGISTRY Version 2
        [Software\\Wine\\Mac Driver] 1700000000
        #time=1dbd859c084de18
        ; "RetinaMode"="Y"
        ;; "RetinaMode"="Y"
        # "RetinaMode"="Y"
        "RetinaModeEnabled"="Y"
        "MyRetinaMode"="Y"
        "OtherKey"="RetinaMode=Y"
        """

        XCTAssertFalse(RetinaModeService.isRetinaModeEnabled(in: reg))
    }

    func testIsRetinaModeEnabledMatchesLegacyDoubleBackslashSection() {
        let reg = """
        WINE REGISTRY Version 2
        [Software\\\\Wine\\\\Mac Driver] 1700000000
        #time=1dbd859c084de18
        "RetinaMode"="Y"
        """

        XCTAssertTrue(RetinaModeService.isRetinaModeEnabled(in: reg))
    }

    func testIsRetinaModeEnabledUsesLatestValueWithinSection() {
        let regDisabledLast = """
        WINE REGISTRY Version 2
        [Software\\Wine\\Mac Driver] 1700000000
        "RetinaMode"="Y"
        "RetinaMode"="N"
        ; "RetinaMode"="Y"
        "RetinaModeExtra"="Y"
        """
        XCTAssertFalse(RetinaModeService.isRetinaModeEnabled(in: regDisabledLast))

        let regEnabledLast = """
        WINE REGISTRY Version 2
        [Software\\Wine\\Mac Driver] 1700000000
        "RetinaMode"="N"
        "RetinaMode"="Y"
        [Software\\Wine\\Other] 1700000001
        "RetinaMode"="N"
        """
        XCTAssertTrue(RetinaModeService.isRetinaModeEnabled(in: regEnabledLast))
    }

    func testIsRetinaModeEnabledIgnoresOtherSections() {
        let reg = """
        WINE REGISTRY Version 2
        [Software\\Wine\\Explorer] 1700000000
        "RetinaMode"="Y"
        [Software\\Wine\\Mac Driver] 1700000001
        #time=1dbd859c084de18
        "UseGCMouse"="Y"
        """

        XCTAssertFalse(RetinaModeService.isRetinaModeEnabled(in: reg))
    }

    func testUpsertRetinaModePreservesCommentedAndCollidingLines() {
        let lines = [
            "WINE REGISTRY Version 2",
            #"[Software\\Wine\\Mac Driver]"#,
            "#time=1dbd859c084de18",
            #"; "RetinaMode"="Y""#,
            #""RetinaModeEnabled"="Y""#,
            #""RetinaMode"="N""#
        ]

        let updated = RetinaModeService.upsertRetinaMode(lines: lines, enabled: true)
        XCTAssertTrue(updated.contains(#"; "RetinaMode"="Y""#))
        XCTAssertTrue(updated.contains(#""RetinaModeEnabled"="Y""#))
        XCTAssertTrue(updated.contains(#""RetinaMode"="Y""#))
        XCTAssertFalse(updated.contains(#""RetinaMode"="N""#))
    }
}
