import XCTest
@testable import KalletLoginCore

final class GoogleLinksTests: XCTestCase {
    func testAnalytics() {
        XCTAssertEqual(GoogleLinks.analytics(propertyID: "123456").absoluteString,
                       "https://analytics.google.com/analytics/web/#/p123456/reports/intelligenthome")
        XCTAssertEqual(GoogleLinks.analytics(propertyID: "abc").absoluteString, "https://analytics.google.com/analytics/web/")
        XCTAssertEqual(GoogleLinks.analytics(propertyID: nil).absoluteString, "https://analytics.google.com/analytics/web/")
    }
    func testSearchConsoleGuessAndGiven() {
        XCTAssertEqual(GoogleLinks.searchConsole(property: nil, siteURL: "https://www.Example.com/x").absoluteString,
                       "https://search.google.com/search-console?resource_id=https%3A%2F%2Fwww.example.com%2F")
        XCTAssertEqual(GoogleLinks.searchConsole(property: "https://example.com/", siteURL: "x").absoluteString,
                       "https://search.google.com/search-console?resource_id=https%3A%2F%2Fexample.com%2F")
        XCTAssertEqual(GoogleLinks.searchConsole(property: nil, siteURL: "").absoluteString,
                       "https://search.google.com/search-console")
    }
}
