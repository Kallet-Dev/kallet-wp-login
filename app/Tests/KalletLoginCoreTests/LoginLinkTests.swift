import XCTest
@testable import KalletLoginCore

final class LoginLinkTests: XCTestCase {
    // Samma vektor som tests/verify.php (beräknad oberoende med Python).
    func testSignatureMatchesPluginVector() {
        let sig = LoginLink.signature(secret: "testhemlighet", user: "pelle+x@kallet.se", ts: "1700000000", nonce: "abc123")
        XCTAssertEqual(sig, "3909f8630855e3cd7ebad6e69eb0eb35b598afbe5725c89014df380ee801cf59")
    }

    func testURLEncodesPlusAndAt() throws {
        let url = try XCTUnwrap(LoginLink.makeURL(siteURL: "example.com/", user: "pelle+x@kallet.se", secret: "testhemlighet",
                                                  now: Date(timeIntervalSince1970: 1_700_000_000), nonce: "abc123"))
        XCTAssertEqual(url.absoluteString,
            "https://example.com/?kallet_login=1&u=pelle%2Bx%40kallet.se&t=1700000000&n=abc123&s=3909f8630855e3cd7ebad6e69eb0eb35b598afbe5725c89014df380ee801cf59")
    }

    func testCheckModeUsesCheckFlag() throws {
        let url = try XCTUnwrap(LoginLink.makeURL(siteURL: "https://a.se", user: "a", secret: "s", mode: .check))
        XCTAssertTrue(url.absoluteString.contains("?kallet_check=1&"))
        XCTAssertFalse(url.absoluteString.contains("kallet_login"))
    }

    func testRejectsEmptySecretOrUser() {
        XCTAssertNil(LoginLink.makeURL(siteURL: "https://a.se", user: "", secret: "x"))
        XCTAssertNil(LoginLink.makeURL(siteURL: "https://a.se", user: "a", secret: ""))
    }

    func testParsePastedConfig() {
        let c = PastedConfig.parse(#"{"name":"Min sajt","url":"https://a.se/","user":"admin","secret":"s"}"#)
        XCTAssertEqual(c?.name, "Min sajt")
        XCTAssertNil(PastedConfig.parse("skräp"))
    }
}
