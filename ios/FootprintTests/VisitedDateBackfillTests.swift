import SwiftData
import XCTest
@testable import Footprint

/// Regression tests for the March-2026 date collapse: places created by import or sync carry
/// no first-visit date, so medal facts and playback stops were dated by the day the rows were
/// created. The fix dates undated rows from on-device evidence (detected visits, photos) and
/// stops sync from erasing a known date with a nil server value.
@MainActor
final class VisitedDateBackfillTests: XCTestCase {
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
        suiteName = "VisitedDateBackfillTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        container = nil
    }

    private func date(_ day: String) -> Date { iso.date(from: day + "T12:00:00Z")! }

    private func makeService(photoLocations: [PhotoLocation] = []) throws -> MedalService {
        let service = MedalService(catalog: try MedalEngineTests.loadCatalog())
        service.defaults = defaults
        service.photoLocations = { photoLocations }
        service.distanceKm = { 0 }
        service.cityMatcherOverride = CityMatcher(gazetteer: CityGazetteer(cities: []))
        return service
    }

    private func medals() -> [String: EarnedMedal] {
        let rows = (try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? []
        return Dictionary(rows.map { ($0.medalId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    @discardableResult
    private func insertPlace(code: String, name: String? = nil, visited: String?,
                             marked: String = "2026-03-15",
                             visitType: VisitedPlace.VisitType = .visited) -> VisitedPlace {
        let place = VisitedPlace(regionType: .country, regionCode: code, regionName: name ?? code,
                                 visitType: visitType, visitedDate: visited.map(date), markedAt: date(marked))
        context.insert(place)
        return place
    }

    private func insertVisit(country: String, arrived: String, kind: DetectedVisitKind = .visited,
                             dateKnown: Bool = true) {
        let detected = DetectedVisit(
            level: .country, countryCode: country, subdivisionCode: nil, kind: kind,
            arrivedAt: date(arrived), departedAt: date(arrived).addingTimeInterval(3600),
            centroidLatitude: 52.1, centroidLongitude: 5.1, sampleCount: 12, source: .gps
        )
        let visit = Visit(detected)
        visit.isDateKnown = dateKnown
        context.insert(visit)
    }

    /// FINDINGS test 1: dated places plus an undated block marked on one day. After the
    /// backfill runs inside medal evaluation, the milestone follows the dated evidence
    /// (the Netherlands' detected 2023 arrival), not the 2026-03-15 mark day.
    func testUndatedPlaceIsDatedByVisitEvidenceBeforeMedalsAreEarned() throws {
        let codes = ["FR", "DE", "IT", "ES", "GB", "BE", "AT", "CH", "PT", "IE",
                     "DK", "SE", "NO", "FI", "GR", "CZ", "PL", "HU", "HR", "SI",
                     "SK", "EE", "LV", "LT"]
        let base = date("2015-01-15")
        for (i, code) in codes.enumerated() {
            insertPlace(code: code, visited: nil, marked: "2015-01-01")
                .visitedDate = base.addingTimeInterval(Double(i) * 45 * 86400)
        }
        let nl = insertPlace(code: "NL", name: "Netherlands", visited: nil)
        insertVisit(country: "NL", arrived: "2023-05-01")
        try context.save()

        let service = try makeService()
        service.evaluate(in: context, now: date("2026-11-28"))

        XCTAssertEqual(nl.visitedDate, date("2023-05-01"),
                       "the undated row is backfilled from the detected visit, not left to its mark day")
        let tiers = medals()["globetrotter_25"]?.tierHistory.filter { !$0.isLegacy } ?? []
        XCTAssertEqual(tiers.last?.earnedAt, date("2023-05-01"))
        XCTAssertEqual(tiers.last?.trigger, "Netherlands")
    }

    /// FINDINGS test 2: a place with no visit date but photo evidence dated 2019 is dated
    /// 2019 by the backfill, and that is the date the medal layer consumes.
    func testBackfillDatesUndatedPlaceFromPhotoEvidence() throws {
        let place = insertPlace(code: "NL", name: "Netherlands", visited: nil)
        let photo = PhotoLocation(latitude: 52.09, longitude: 5.12, photoCount: 4,
                                  earliestDate: date("2019-06-15"), countryCode: "NL",
                                  regionName: "Netherlands")
        let changed = VisitedDateBackfill.run(in: context, photoLocations: [photo], now: date("2026-11-28"))
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(place.visitedDate, date("2019-06-15"))
        XCTAssertEqual(MedalService.placeFacts([place]).first?.date, date("2019-06-15"))
    }

    /// Evidence that must never date a place: grandfathered visit rows (synthetic arrival)
    /// and layovers over a place the user counts as a full visit (§2.5).
    func testSyntheticAndTransitEvidenceDoesNotDateAPlace() {
        let nl = insertPlace(code: "NL", visited: nil)
        insertVisit(country: "NL", arrived: "2020-01-01", dateKnown: false)
        XCTAssertEqual(VisitedDateBackfill.run(in: context, photoLocations: []), 0)
        XCTAssertNil(nl.visitedDate)

        insertVisit(country: "NL", arrived: "2021-01-01", kind: .transit)
        XCTAssertEqual(VisitedDateBackfill.run(in: context, photoLocations: []), 0)
        XCTAssertNil(nl.visitedDate)

        // The same transit stay does date a place the user counts as transit.
        let transitPlace = insertPlace(code: "IS", visited: nil, visitType: .transit)
        insertVisit(country: "IS", arrived: "2022-02-02", kind: .transit)
        XCTAssertEqual(VisitedDateBackfill.run(in: context, photoLocations: []), 1)
        XCTAssertEqual(transitPlace.visitedDate, date("2022-02-02"))
    }

    /// FINDINGS test 3: a server change whose visitedDate is nil leaves the local date
    /// intact; when both sides know a date, the earlier one wins.
    func testSyncMergeNeverErasesALocalVisitedDate() {
        let local = date("2020-04-01"), server = date("2021-04-01")
        XCTAssertEqual(SyncManager.mergedVisitedDate(local: local, server: nil), local)
        XCTAssertEqual(SyncManager.mergedVisitedDate(local: nil, server: server), server)
        XCTAssertEqual(SyncManager.mergedVisitedDate(local: server, server: local), local)
        XCTAssertEqual(SyncManager.mergedVisitedDate(local: local, server: server), local)
        XCTAssertNil(SyncManager.mergedVisitedDate(local: nil, server: nil))
    }
}
