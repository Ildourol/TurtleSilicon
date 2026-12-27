import XCTest
@testable import WoWSiliconSwift

final class LogRedactorTests: XCTestCase {
    func testRedactsSecretsEmailsIPsAndHomePaths() {
        let input = """
        SET accountName "PLAYERONE"\r
        SET password "supersecret"\r
        SET realmName "Example"\r
        Authorization: Bearer abcdefgh12345678\r
        api_key=my_secret_key\r
        Contact: user@example.com from 192.168.1.42\r
        Path: /Users/alice/Games/WoW.exe\r
        Wine: Z:\\Users\\alice\\Games\\WoW.exe\r
        """

        let output = LogRedactor.redact(input, macUserName: "alice")

        for secret in ["PLAYERONE", "supersecret", "abcdefgh12345678", "my_secret_key", "user@example.com", "192.168.1.42", "/Users/alice", "Z:\\Users\\alice"] {
            XCTAssertFalse(output.contains(secret), "Secret leaked: \(secret)")
        }
        XCTAssertTrue(output.contains("SET accountName \"[REDACTED]\"\r\n"))
        XCTAssertTrue(output.contains("SET password \"[REDACTED]\"\r\n"))
        XCTAssertTrue(output.contains("SET realmName \"Example\"\r\n"))
        XCTAssertTrue(output.contains("<EMAIL>"))
        XCTAssertTrue(output.contains("<IP>"))
        XCTAssertTrue(output.contains("/Users/[REDACTED]"))
        XCTAssertTrue(output.contains("Z:\\Users\\[REDACTED]"))
    }
}
