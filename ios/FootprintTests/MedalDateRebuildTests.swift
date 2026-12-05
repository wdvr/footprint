import SwiftData
import XCTest
@testable import Footprint

/// "Rebuild medal dates": the user-triggered pass that recomputes stored award dates from
/// the underlying evidence, covering rows whose `visitedDate` is nil or was bulk-stamped.
@MainActor
final class MedalDateRebuildTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let iso = ISO8601DateFormatter()

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self, EarnedMedal.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        suiteName = "MedalDateRebuildTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        container = nil
    }

    private func makeService() throws -> MedalService {
        let service = MedalService(catalog: try MedalEngineTests.loadCatalog())
        service.defaults = defaults
        service.photoLocations = { [] }
        service.distanceKm = { 0 }
        service.cityMatcherOverride = CityMatcher(gazetteer: CityGazetteer(cities: []))
        return service
    }

    private func date(_ day: String) -> Date { iso.date(from: day + "T12:00:00Z")! }

    @discardableResult
    private func insert(_ code: String, visited: String?, marked: String = "2026-03-15") -> VisitedPlace {
        let place = VisitedPlace(regionType: .country, regionCode: code, regionName: code,
                                 visitedDate: visited.map(date), markedAt: date(marked))
        context.insert(place)
        return place
    }

    private func medals() -> [String: EarnedMedal] {
        let rows = (try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? []
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.medalId, $0) })
    }

    private func photo(_ code: String, _ lat: Double, _ lon: Double, _ day: String) -> PhotoLocation {
        PhotoLocation(latitude: lat, longitude: lon, photoCount: 4, earliestDate: date(day),
                      countryCode: code, regionName: code)
    }

    // MARK: - Bulk-stamped rows

    func testRebuildDatesBulkStampedPlacesFromPhotoEvidence() throws {
        // Rows created by a bulk import: no visit date, all marked on the same day.
        for code in ["FR", "DE", "NL", "BE", "IT"] { insert(code, visited: nil) }
        try context.save()
        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-28"))
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2026-03-15"),
                       "undated rows fall back to the bulk creation day")

        service.photoLocations = { [
            self.photo("FR", 48.85, 2.35, "2018-03-01"),
            self.photo("DE", 52.52, 13.40, "2018-04-01"),
            self.photo("NL", 52.37, 4.90, "2019-01-01"),
            self.photo("BE", 50.85, 4.35, "2019-02-01"),
            self.photo("IT", 41.90, 12.50, "2019-07-01"),
        ] }
        let report = service.rebuildMedalDates(in: context, now: date("2026-11-29"))

        XCTAssertEqual(report.placesDated, 5)
        XCTAssertGreaterThan(report.datesCorrected, 0)
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2018-03-01"),
                       "the medal takes the earliest evidence date, not the bulk stamp")
        let places = try context.fetch(FetchDescriptor<VisitedPlace>())
        XCTAssertTrue(places.allSatisfy { $0.visitedDate != nil })
    }

    func testRebuildWithoutEvidenceLeavesBulkDatesAlone() throws {
        insert("FR", visited: nil)
        try context.save()
        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-28"))

        let report = service.rebuildMedalDates(in: context, now: date("2026-11-29"))
        XCTAssertEqual(report.placesDated, 0)
        XCTAssertEqual(report.datesCorrected, 0, "nothing is re-dated without evidence")
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2026-03-15"))
    }

    // MARK: - Dates normal evaluation cannot fix

    func testRebuildCorrectsStoredDateThatIsEarlierThanTheEvidence() throws {
        let place = insert("FR", visited: "2010-01-01")
        try context.save()
        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-01"))
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2010-01-01"))

        // The underlying data is corrected; normal evaluation never moves a date later.
        place.visitedDate = date("2020-06-01")
        try context.save()
        service.evaluate(in: context, now: date("2026-11-02"))
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2010-01-01"))

        let report = service.rebuildMedalDates(in: context, now: date("2026-11-03"))
        XCTAssertGreaterThanOrEqual(report.datesCorrected, 1)
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2020-06-01"))
    }

    // MARK: - Safety

    func testRebuildIsIdempotent() throws {
        for code in ["FR", "DE", "NL"] { insert(code, visited: nil) }
        try context.save()
        let service = try makeService()
        service.photoLocations = { [
            self.photo("FR", 48.85, 2.35, "2018-03-01"),
            self.photo("DE", 52.52, 13.40, "2018-04-01"),
            self.photo("NL", 52.37, 4.90, "2019-01-01"),
        ] }
        service.evaluate(in: context, now: date("2026-11-28"))
        _ = service.rebuildMedalDates(in: context, now: date("2026-11-29"))
        let snapshot = medals().mapValues { $0.tierHistory }

        let second = service.rebuildMedalDates(in: context, now: date("2026-11-30"))
        XCTAssertEqual(second.placesDated, 0)
        XCTAssertEqual(second.datesCorrected, 0)
        XCTAssertEqual(medals().mapValues { $0.tierHistory }, snapshot)
    }

    func testRebuildKeepsMedalWhosePlaceWasRemoved() throws {
        let place = insert("FR", visited: "2024-05-01")
        try context.save()
        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-01"))

        place.isDeleted = true
        try context.save()
        _ = service.rebuildMedalDates(in: context, now: date("2026-11-02"))
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2024-05-01"),
                       "a kept medal keeps its stored date; rebuild never revokes")
    }

    func testRebuildDoesNotResurfaceCorrectedMedals() throws {
        insert("FR", visited: "2010-01-01")
        try context.save()
        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-01"))
        service.markSurfaced(Array(medals().values), in: context, now: date("2026-11-01"))
        XCTAssertNotNil(medals()["first_steps"]?.surfacedAt)

        let place = try XCTUnwrap(try context.fetch(FetchDescriptor<VisitedPlace>()).first)
        place.visitedDate = date("2020-06-01")
        try context.save()
        _ = service.rebuildMedalDates(in: context, now: date("2026-11-03"))
        XCTAssertEqual(medals()["first_steps"]?.earnedAt, date("2020-06-01"))
        XCTAssertNotNil(medals()["first_steps"]?.surfacedAt,
                        "a corrected date must not re-present the medal as new")
    }
}
