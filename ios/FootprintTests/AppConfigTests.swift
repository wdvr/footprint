import XCTest
@testable import Footprint

final class AppConfigTests: XCTestCase {
    func testSupportURLIsBuyMeACoffeePage() {
        XCTAssertEqual(AppConfig.supportURL.absoluteString, "https://buymeacoffee.com/wdvr")
        XCTAssertEqual(AppConfig.supportURL.scheme, "https")
    }

    func testSupportFootprintLabel() {
        XCTAssertEqual(L10n.App.supportFootprint, "Support Footprint")
    }
}
