import XCTest
@testable import Footprint

/// Every built-in challenge has localized copy, and the streak/challenge strings resolve.
final class ChallengesPresentationTests: XCTestCase {
    func testBuiltInChallengesHaveLocalizedTitlesAndDetails() {
        for definition in ChallengeEngine.builtIn {
            XCTAssertNotEqual(definition.title, definition.id, definition.id)
            XCTAssertFalse(definition.title.hasPrefix("challenges."), definition.id)
            XCTAssertFalse(definition.detail.isEmpty, definition.id)
            XCTAssertFalse(definition.detail.hasPrefix("challenges."), definition.id)
        }
    }

    func testEnglishChallengeStrings() {
        XCTAssertEqual(L10n.Challenges.title, "Challenges & Streaks")
        XCTAssertEqual(L10n.Challenges.newPlacesMonthDescription(3), "Visit 3 new places this month")
        XCTAssertEqual(L10n.Challenges.cityHopperDescription(5, 7), "Visit 5 cities within 7 days this year")
        XCTAssertEqual(L10n.Challenges.completedCount(1, 4), "1 of 4 completed")
    }
}
