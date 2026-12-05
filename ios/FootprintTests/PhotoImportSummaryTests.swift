import SwiftData
import XCTest
@testable import Footprint

/// The post-import summary data: `importLocations` reports what it added and how many
/// existing places received visit dates, so the import flow can show a real summary
/// instead of finishing silently.
@MainActor
final class PhotoImportSummaryTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let iso = ISO8601DateFormatter()

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self, EarnedMedal.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
    }

    override func tearDown() async throws {
        container = nil
    }

    private func date(_ day: String) -> Date { iso.date(from: day + "T12:00:00Z")! }

    func testImportReturnsSummaryOfAddedPlaces() throws {
        let locations = [
            DiscoveredLocation(regionType: .country, regionCode: "FR", regionName: "France",
                               photoCount: 12, earliestDate: date("2019-05-01")),
            DiscoveredLocation(regionType: .usState, regionCode: "CA", regionName: "California",
                               photoCount: 30, earliestDate: date("2020-06-15")),
        ]
        let summary = PhotoImportManager.shared.importLocations(locations, into: context)

        XCTAssertEqual(summary.addedCount, 2)
        XCTAssertEqual(summary.totalPhotos, 42)
        XCTAssertEqual(summary.datesBackfilled, 0)
        XCTAssertEqual(summary.addedLocations.map(\.regionCode), ["FR", "CA"])

        let places = try context.fetch(FetchDescriptor<VisitedPlace>())
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(places.first { $0.regionCode == "FR" }?.visitedDate, date("2019-05-01"),
                       "the added place is dated by its earliest photo")
        XCTAssertEqual(places.first { $0.regionCode == "CA" }?.visitedDate, date("2020-06-15"))
    }

    func testImportReportsBackfilledDatesForExistingPlaces() throws {
        let existing = VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France", visitedDate: nil)
        context.insert(existing)
        try context.save()

        let manager = PhotoImportManager.shared
        manager.existingPlacePhotoDates = ["country:FR": date("2018-02-01")]
        let summary = manager.importLocations([], into: context)

        XCTAssertEqual(summary.addedCount, 0)
        XCTAssertEqual(summary.datesBackfilled, 1)
        XCTAssertEqual(existing.visitedDate, date("2018-02-01"))
        XCTAssertTrue(manager.existingPlacePhotoDates.isEmpty, "backfill data is consumed by the import")
    }

    func testEmptyImportSummaryIsZero() {
        let summary = PhotoImportManager.shared.importLocations([], into: context)
        XCTAssertEqual(summary, PhotoImportSummary(addedLocations: [], datesBackfilled: 0))
    }
}
