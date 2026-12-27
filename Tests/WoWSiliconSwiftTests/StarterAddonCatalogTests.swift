import XCTest
@testable import WoWSiliconSwift

final class StarterAddonCatalogTests: XCTestCase {
    func testMatchesCanonicalAndDotGitURLsAndRejectsBranchOverride() {
        let pfui = StarterAddonCatalog.match(url: "https://github.com/shagu/pfUI.git/")
        XCTAssertEqual(pfui?.name, "pfUI")
        XCTAssertEqual(pfui?.sha256.count, 64)
        XCTAssertNil(StarterAddonCatalog.match(url: "https://github.com/shagu/pfUI", branch: "main"))
        XCTAssertNil(StarterAddonCatalog.match(url: "https://github.com/untrusted/pfUI"))
    }

    func testAllEntriesHavePinnedCommitSHA256AndHTTPSArchiveURL() {
        XCTAssertEqual(StarterAddonCatalog.all.count, 5)
        for entry in StarterAddonCatalog.all {
            XCTAssertEqual(entry.revision.count, 40, entry.name)
            XCTAssertEqual(entry.sha256.count, 64, entry.name)
            XCTAssertGreaterThan(entry.sizeBytes, 0, entry.name)
            XCTAssertEqual(entry.archiveURL?.scheme, "https", entry.name)
        }
    }
}
