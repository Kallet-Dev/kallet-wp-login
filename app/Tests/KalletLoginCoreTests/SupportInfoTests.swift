import XCTest
@testable import KalletLoginCore

final class SupportInfoTests: XCTestCase {
    func testParsesOkAndBad() throws {
        let ok = try XCTUnwrap(SupportInfo.parse(["level": "ok", "count": 0, "text": "Allt lugnt", "url": "https://kallet.se/wpsupport"]))
        XCTAssertEqual(ok.level, .ok)
        XCTAssertEqual(ok.url.absoluteString, "https://kallet.se/wpsupport")
        let bad = try XCTUnwrap(SupportInfo.parse(["level": "bad", "count": 3, "text": "3 saker", "url": "https://kallet.se/wpsupport"]))
        XCTAssertEqual(bad.level, .bad)
        XCTAssertEqual(bad.count, 3)
    }

    func testRejectsMissingUnknownAndInsecure() {
        XCTAssertNil(SupportInfo.parse(nil))
        XCTAssertNil(SupportInfo.parse(["level": "ok"]))
        XCTAssertNil(SupportInfo.parse(["level": "weird", "url": "https://kallet.se/wpsupport"]))
        XCTAssertNil(SupportInfo.parse(["level": "ok", "url": "http://kallet.se/wpsupport"]))
        XCTAssertNil(SupportInfo.parse(["level": "ok", "url": "javascript:alert(1)"]))
    }

    func testClampsCountAndText() throws {
        let i = try XCTUnwrap(SupportInfo.parse(["level": "bad", "count": -5, "text": String(repeating: "x", count: 900), "url": "https://a.se/wpsupport"]))
        XCTAssertEqual(i.count, 0)
        XCTAssertEqual(i.text.count, 300)
    }
}
