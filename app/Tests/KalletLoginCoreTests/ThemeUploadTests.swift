import XCTest
@testable import KalletLoginCore

final class ThemeUploadTests: XCTestCase {
    func testURLCarriesAllSignedParts() throws {
        let hash = String(repeating: "a", count: 64)
        let url = try XCTUnwrap(ThemeUpload.makeURL(siteURL: "example.com/", user: "ad min", secret: "s3cret",
                                                    sha256: hash, now: Date(timeIntervalSince1970: 1000), nonce: "abcdef123456"))
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("https://example.com/?kallet_theme=1&u=ad%20min&t=1000&n=abcdef123456&s="))
        XCTAssertTrue(s.contains("&h=\(hash)&s2=\(ThemeUpload.signature(secret: "s3cret", sha256: hash, nonce: "abcdef123456"))"))
    }

    func testSignatureDependsOnHashAndNonce() {
        let a = ThemeUpload.signature(secret: "k", sha256: String(repeating: "a", count: 64), nonce: "n1")
        XCTAssertEqual(a.count, 64)
        XCTAssertNotEqual(a, ThemeUpload.signature(secret: "k", sha256: String(repeating: "b", count: 64), nonce: "n1"))
        XCTAssertNotEqual(a, ThemeUpload.signature(secret: "k", sha256: String(repeating: "a", count: 64), nonce: "n2"))
    }

    func testSha256OfFile() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("kallet-sha-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: f)
        defer { try? FileManager.default.removeItem(at: f) }
        XCTAssertEqual(try ThemeUpload.sha256Hex(of: f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testZipSlug() {
        XCTAssertEqual(ThemeZip.slug(fromNames: ["enfold/", "enfold/style.css", "__MACOSX/x", "enfold/a/b.php"]), "enfold")
        XCTAssertNil(ThemeZip.slug(fromNames: ["enfold/style.css", "other/x.php"]))
        XCTAssertNil(ThemeZip.slug(fromNames: ["enfold/../x.php"]))
        XCTAssertNil(ThemeZip.slug(fromNames: ["/enfold/style.css"]))
        XCTAssertNil(ThemeZip.slug(fromNames: ["Enfold/style.css"]))
    }

    func testZipVersion() {
        XCTAssertEqual(ThemeZip.version(inStyleCSS: "/*\nTheme Name: Enfold\nVersion: 7.1.2\n*/"), "7.1.2")
        XCTAssertEqual(ThemeZip.version(inStyleCSS: " * Version:   4.0 \n"), "4.0")
        XCTAssertNil(ThemeZip.version(inStyleCSS: "/* Theme Name: X */"))
    }
}
