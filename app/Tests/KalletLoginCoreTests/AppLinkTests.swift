import XCTest
@testable import KalletLoginCore

final class AppLinkTests: XCTestCase {
    private let secret = String(repeating: "a", count: 64)

    func testAddLinkRoundTrip() throws {
        let cfg = PastedConfig(name: "Apark & Co", url: "https://apark.se/", user: "pelle", secret: secret)
        let url = try XCTUnwrap(AppLink.makeAddLink(cfg))
        XCTAssertEqual(AppLink.parse(url), .add(cfg))
    }

    func testAddLinkAcceptsNonAsciiName() throws {
        let cfg = PastedConfig(name: "Västanå Slott", url: "https://vastanaslott.se/", user: "claude", secret: secret)
        let url = try XCTUnwrap(AppLink.makeAddLink(cfg))
        XCTAssertEqual(AppLink.parse(url), .add(cfg))
    }

    func testRejectsHttpAndShortSecretAndMissingUser() throws {
        XCTAssertNil(AppLink.parse(try XCTUnwrap(AppLink.makeAddLink(PastedConfig(name: "a", url: "http://a.se/", user: "u", secret: secret)))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(AppLink.makeAddLink(PastedConfig(name: "a", url: "https://a.se/", user: "u", secret: "kort")))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(AppLink.makeAddLink(PastedConfig(name: "a", url: "https://a.se/", user: " ", secret: secret)))))
    }

    func testEmptyNameFallsBackToHost() throws {
        let url = try XCTUnwrap(AppLink.makeAddLink(PastedConfig(name: "  ", url: "https://apark.se/", user: "u", secret: secret)))
        guard case .add(let cfg)? = AppLink.parse(url) else { return XCTFail("borde tolkas som add") }
        XCTAssertEqual(cfg.name, "apark.se")
    }

    func testLongNameIsCut() throws {
        let url = try XCTUnwrap(AppLink.makeAddLink(PastedConfig(name: String(repeating: "x", count: 300), url: "https://a.se/", user: "u", secret: secret)))
        guard case .add(let cfg)? = AppLink.parse(url) else { return XCTFail("borde tolkas som add") }
        XCTAssertEqual(cfg.name.count, 80)
    }

    func testRemoveLink() throws {
        let url = try XCTUnwrap(URL(string: "kalletwplogin://remove?url=https%3A%2F%2Fapark.se%2F"))
        XCTAssertEqual(AppLink.parse(url), .remove(url: "https://apark.se/"))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "kalletwplogin://remove?url=http%3A%2F%2Fapark.se%2F"))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "kalletwplogin://remove"))))
    }

    func testRejectsOtherSchemesGarbageAndUnknownActions() throws {
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "https://example.com/add?c=abc"))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "kalletwplogin://add?c=inte-base64!!"))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "kalletwplogin://add?c=e30"))))
        XCTAssertNil(AppLink.parse(try XCTUnwrap(URL(string: "kalletwplogin://delete-everything"))))
    }
}
