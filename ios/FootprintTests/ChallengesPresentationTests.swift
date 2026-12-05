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

    func testManuallyMarkedCitiesCountTowardCityHopper() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12)))
        let places = (0..<5).map { index in
            VisitedPlace(
                regionType: .city, regionCode: "city-\(index)", regionName: "City \(index)",
                visitedDate: calendar.date(byAdding: .day, value: index, to: start)
            )
        }
        let undated = VisitedPlace(regionType: .city, regionCode: "city-x", regionName: "City X", visitedDate: nil)
        let summary = ChallengeEngine.summary(
            visits: [], places: places + [undated], calendar: calendar,
            asOf: try XCTUnwrap(calendar.date(byAdding: .day, value: 10, to: start))
        )
        let hopper = try XCTUnwrap(summary.challenges.first { $0.id == "city_hopper_year" })
        XCTAssertEqual(hopper.value, 5)
        XCTAssertEqual(hopper.completedAt, calendar.date(byAdding: .day, value: 4, to: start))
    }

    func testYearOnlyCityDatesDoNotCountTowardCityHopper() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let newYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let places = (0..<5).map { index in
            VisitedPlace(regionType: .city, regionCode: "city-\(index)", regionName: "City \(index)", visitedDate: newYear)
        }
        let summary = ChallengeEngine.summary(
            visits: [], places: places, calendar: calendar,
            asOf: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1)))
        )
        let hopper = try XCTUnwrap(summary.challenges.first { $0.id == "city_hopper_year" })
        XCTAssertEqual(hopper.value, 0)
        XCTAssertNil(hopper.completedAt)
    }
}
