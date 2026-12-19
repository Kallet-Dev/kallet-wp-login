import XCTest
@testable import KalletLoginCore

final class ClaudeAccessTests: XCTestCase {
    func testURLParts() throws {
        let on = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "example.com", user: "a", secret: "s", action: "on", minutes: 60,
                                                    now: Date(timeIntervalSince1970: 1000), nonce: "abcdef123456")).absoluteString
        XCTAssertTrue(on.hasPrefix("https://example.com/?kallet_claude=on&u=a&t=1000&n=abcdef123456&s="))
        XCTAssertTrue(on.hasSuffix("&m=60"))
        let setup = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "example.com", user: "a", secret: "s", action: "setup", role: "editor")).absoluteString
        XCTAssertTrue(setup.hasSuffix("&role=editor"))
        let bad = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "example.com", user: "a", secret: "s", action: "setup", role: "x")).absoluteString
        XCTAssertTrue(bad.hasSuffix("&role=administrator"))
        XCTAssertNil(ClaudeAccess.makeURL(siteURL: "example.com", user: "a", secret: "s", action: "delete"))
    }

    func testDescribe() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ClaudeAccess.describe(nil, now: now), "Pluginet behöver uppdateras")
        XCTAssertEqual(ClaudeAccess.describe(ClaudeAccess.State(exists: false, enabled: false), now: now), "Ej inställd")
        XCTAssertEqual(ClaudeAccess.describe(ClaudeAccess.State(exists: true, enabled: false), now: now), "Av")
        // Utgången tid räknas som av, även om pluginet inte hunnit uppdatera sitt svar.
        XCTAssertEqual(ClaudeAccess.describe(ClaudeAccess.State(exists: true, enabled: true, until: now.addingTimeInterval(-5)), now: now), "Av")
        XCTAssertEqual(ClaudeAccess.describe(ClaudeAccess.State(exists: true, enabled: true, until: Date(timeIntervalSince1970: 4_102_444_800)), now: now), "På tills vidare")
        XCTAssertTrue(ClaudeAccess.describe(ClaudeAccess.State(exists: true, enabled: true, until: now.addingTimeInterval(3600)), now: now).hasPrefix("På till "))
    }

    func testParseState() {
        let s = ClaudeAccess.state(from: ["exists": true, "enabled": true, "until": 1_900_000_000, "role": "editor"])
        XCTAssertEqual(s?.exists, true)
        XCTAssertEqual(s?.role, "editor")
        XCTAssertEqual(s?.until, Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertNil(s?.lastUsed)
        let used = ClaudeAccess.state(from: ["exists": true, "enabled": false, "until": 0, "role": "administrator", "lastUsed": 1_800_000_000])
        XCTAssertEqual(used?.lastUsed, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertNil(ClaudeAccess.state(from: [:]))
    }

    func testSetupURLCarriesSlotOnlyWhenAsked() throws {
        let plain = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "https://example.com", user: "pelle", secret: "k", action: "setup",
                                                        now: Date(timeIntervalSince1970: 1_700_000_000), nonce: "abc"))
        XCTAssertFalse(plain.absoluteString.contains("slot="))
        let mac = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "https://example.com", user: "pelle", secret: "k", action: "setup",
                                                      slot: "mac", now: Date(timeIntervalSince1970: 1_700_000_000), nonce: "abc"))
        XCTAssertTrue(mac.absoluteString.contains("&slot=mac"))
        let on = try XCTUnwrap(ClaudeAccess.makeURL(siteURL: "https://example.com", user: "pelle", secret: "k", action: "on",
                                                     minutes: 60, slot: "mac", now: Date(timeIntervalSince1970: 1_700_000_000), nonce: "abc"))
        XCTAssertFalse(on.absoluteString.contains("slot="))
    }
}
