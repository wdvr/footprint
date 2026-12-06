import SwiftData
import XCTest
@testable import Footprint

/// Timeline import (#107): derived visits land on `VisitedPlace` / `Visit` through the pipeline's
/// upserts, deduped against existing visits, and no raw sample is stored.
@MainActor
final class TimelineImporterTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var pipeline: VisitPipeline!
    private var defaults: UserDefaults!

    private let ghent = City(id: "be-ghent", name: "Ghent", countryCode: "BE", subdivisionCode: "BE-VOV",
                             latitude: 51.0543, longitude: 3.7174, radiusMeters: 8_000)
    private var gazetteer: CityGazetteer { CityGazetteer(cities: [ghent]) }

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        defaults = UserDefaults(suiteName: "TimelineImporterTests")
        defaults.removePersistentDomain(forName: "TimelineImporterTests")
        pipeline = VisitPipeline(container: container)
        pipeline.defaults = defaults
        pipeline.cityLayer.gazetteer = gazetteer
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: "TimelineImporterTests")
        container = nil
        pipeline = nil
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func visit(
        _ level: PlaceLevel, _ country: String, _ subdivision: String? = nil,
        from: String, to: String, kind: DetectedVisitKind = .visited,
        source: SampleSource = .timeline, centroid: (Double, Double) = (51.05, 3.72)
    ) -> DetectedVisit {
        DetectedVisit(level: level, countryCode: country, subdivisionCode: subdivision, kind: kind,
                      arrivedAt: date(from), departedAt: date(to), centroidLatitude: centroid.0, centroidLongitude: centroid.1,
                      sampleCount: 2, source: source)
    }

    private func sample(_ iso: String, _ latitude: Double, _ longitude: Double) -> EvidenceSample {
        EvidenceSample(timestamp: date(iso), latitude: latitude, longitude: longitude, horizontalAccuracy: 50, source: .timeline)
    }

    /// Europe north of 45°N is Belgium, everything else the US.
    private let stubResolver: VisitDetector.Resolver = { latitude, _ in
        latitude > 45 ? PlaceKey(countryCode: "BE", subdivisionCode: "VOV") : PlaceKey(countryCode: "US", subdivisionCode: "NY")
    }

    private func cityVisit(from: String, to: String) -> DetectedCityVisit {
        DetectedCityVisit(cityId: ghent.id, countryCode: "BE", subdivisionCode: "VOV", kind: .visited,
                          arrivedAt: date(from), departedAt: date(to), centroidLatitude: 51.05, centroidLongitude: 3.72,
                          sampleCount: 2, source: .timeline)
    }

    private var belgiumTrip: TimelineImportAnalysis {
        TimelineImportAnalysis(
            visits: [
                visit(.country, "BE", from: "2019-04-03T08:00:00Z", to: "2019-04-05T18:00:00Z"),
                visit(.subdivision, "BE", "VOV", from: "2019-04-03T08:00:00Z", to: "2019-04-05T18:00:00Z"),
                visit(.country, "FR", from: "2019-04-06T08:00:00Z", to: "2019-04-06T09:00:00Z", kind: .transit),
            ],
            cityVisits: [cityVisit(from: "2019-04-03T08:00:00Z", to: "2019-04-05T18:00:00Z")]
        )
    }

    private func places() throws -> [VisitedPlace] {
        try context.fetch(FetchDescriptor<VisitedPlace>()).filter { !$0.isDeleted }
    }

    // MARK: - Analysis

    func testAnalyzeDerivesVisitsFromParsedTimeline() throws {
        let json = """
        {"semanticSegments": [
          {"startTime": "2024-06-01T08:00:00Z", "endTime": "2024-06-03T08:00:00Z",
           "visit": {"topCandidate": {"placeLocation": {"latLng": "51.0543°, 3.7174°"}}}}
        ]}
        """
        let parsed = try GoogleTimelineParser.parse(Data(json.utf8))
        let analysis = TimelineImporter.analyze(
            parsed.samples,
            resolve: { _, _ in PlaceKey(countryCode: "BE", subdivisionCode: "VOV") },
            cityMatcher: CityMatcher(gazetteer: gazetteer)
        )

        XCTAssertEqual(Set(analysis.visits.map(\.level)), [.country, .subdivision])
        XCTAssertTrue(analysis.visits.allSatisfy { $0.kind == .visited && $0.source == .timeline })
        XCTAssertEqual(analysis.visits.first?.arrivedAt, date("2024-06-01T08:00:00Z"))
        XCTAssertEqual(analysis.cityVisits.map(\.cityId), [ghent.id])
    }

    func testAnalyzeAgainstBundledBoundaries() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Timeline/android_timeline.json"))
        let parsed = try GoogleTimelineParser.parse(data)
        let analysis = TimelineImporter.analyze(parsed.samples, resolve: VisitPipeline.boundaryResolver, cityMatcher: nil)

        let countries = Set(analysis.visits.filter { $0.level == .country && $0.kind == .visited }.map(\.countryCode))
        XCTAssertEqual(countries, ["BE", "FR"])
    }

    func testFinalStayAfterAFlightIsKept() {
        // Ghent, a 7 h flight, then 3 h in New York at the very end of the export.
        let samples = [
            sample("2024-03-01T08:00:00Z", 51.05, 3.72), sample("2024-03-01T12:00:00Z", 51.05, 3.72),
            sample("2024-03-01T19:00:00Z", 40.71, -74.0), sample("2024-03-01T22:00:00Z", 40.71, -74.0),
        ]
        let analysis = TimelineImporter.analyze(samples, resolve: stubResolver, cityMatcher: nil)
        XCTAssertTrue(analysis.visits.contains { $0.level == .country && $0.countryCode == "US" && $0.kind == .visited })
    }

    func testMissingMonthsSeparateTripsToTheSamePlace() {
        let samples = [
            sample("2024-03-01T08:00:00Z", 51.05, 3.72), sample("2024-03-01T20:00:00Z", 51.05, 3.72),
            sample("2024-05-10T08:00:00Z", 51.05, 3.72), sample("2024-05-10T20:00:00Z", 51.05, 3.72),
        ]
        let analysis = TimelineImporter.analyze(samples, resolve: stubResolver, cityMatcher: nil)
        let belgium = analysis.visits.filter { $0.level == .country }
        XCTAssertEqual(belgium.map(\.arrivedAt), [date("2024-03-01T08:00:00Z"), date("2024-05-10T08:00:00Z")])
        XCTAssertEqual(belgium.map(\.departedAt), [date("2024-03-01T20:00:00Z"), date("2024-05-10T20:00:00Z")])
    }

    // MARK: - Review

    func testCandidatesSplitNewFromAlreadyVisited() throws {
        context.insert(VisitedPlace(regionType: .country, regionCode: "BE", regionName: "Belgium",
                                    visitedDate: date("2022-01-01T00:00:00Z")))
        try context.save()

        let review = TimelineImporter.candidates(for: belgiumTrip, gazetteer: gazetteer, in: context)

        XCTAssertEqual(review.alreadyVisited, 1)
        XCTAssertEqual(review.candidates.map(\.id), ["country:FR", "belgian_province:VOV", "city:be-ghent"])
        XCTAssertEqual(review.candidates.first?.isTransitOnly, true)
        XCTAssertEqual(review.candidates.last?.firstVisit, date("2019-04-03T08:00:00Z"))
    }

    func testRemovedPlaceIsNotOfferedForOlderVisits() throws {
        let removed = VisitedPlace(regionType: .country, regionCode: "BE", regionName: "Belgium")
        removed.isDeleted = true
        removed.lastModifiedAt = date("2023-01-01T00:00:00Z")
        context.insert(removed)
        try context.save()

        let review = TimelineImporter.candidates(for: belgiumTrip, gazetteer: gazetteer, in: context)
        XCTAssertFalse(review.candidates.contains { $0.id == "country:BE" })

        TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)
        XCTAssertFalse(try places().contains { $0.regionCode == "BE" && $0.regionType == "country" })
    }

    func testExcludingACountryDropsEverythingInside() {
        let filtered = TimelineImporter.filter(belgiumTrip, excluding: ["country:BE"], gazetteer: gazetteer)
        XCTAssertEqual(filtered.visits.map(\.countryCode), ["FR"])
        XCTAssertTrue(filtered.cityVisits.isEmpty)

        let cityOnly = TimelineImporter.filter(belgiumTrip, excluding: ["city:be-ghent"], gazetteer: gazetteer)
        XCTAssertEqual(cityOnly.visits.count, 3)
        XCTAssertTrue(cityOnly.cityVisits.isEmpty)

        let regionOnly = TimelineImporter.filter(belgiumTrip, excluding: ["belgian_province:VOV"], gazetteer: gazetteer)
        XCTAssertEqual(regionOnly.visits.map(\.level), [.country, .country])
        XCTAssertTrue(regionOnly.cityVisits.isEmpty)
    }

    func testUntickedCountryDeselectsItsRegionsAndCities() {
        let review = TimelineImporter.candidates(for: belgiumTrip, gazetteer: gazetteer, in: context)
        let excluded: Set<String> = ["country:BE"]
        XCTAssertEqual(review.candidates.filter { $0.isIncluded(excluding: excluded) }.map(\.id), ["country:FR"])
    }

    func testUntickedCityStaysOutAfterCityBackfill() throws {
        let review = TimelineImporter.candidates(for: belgiumTrip, gazetteer: gazetteer, in: context)
        let ghentCandidate = try XCTUnwrap(review.candidates.first { $0.id == "city:be-ghent" })
        let selected = TimelineImporter.filter(belgiumTrip, excluding: [ghentCandidate.id], gazetteer: gazetteer)

        TimelineImporter.commit(selected, excludedCities: [ghentCandidate], pipeline: pipeline, defaults: defaults)
        CityVisitBackfill.run(in: context, gazetteer: gazetteer, defaults: defaults)

        // Kept out without a deletion that would sync and remove the city on other devices.
        XCTAssertFalse(try context.fetch(FetchDescriptor<VisitedPlace>()).contains { $0.regionType == "city" })
        XCTAssertTrue(try places().contains { $0.regionType == "country" && $0.regionCode == "BE" })

        // A later import with a different stay ticked records that stay only.
        let laterTrip = TimelineImportAnalysis(cityVisits: [cityVisit(from: "2021-07-01T08:00:00Z", to: "2021-07-02T18:00:00Z")])
        TimelineImporter.commit(laterTrip, pipeline: pipeline, defaults: defaults)
        CityVisitBackfill.run(in: context, gazetteer: gazetteer, defaults: defaults)
        let ghent = try XCTUnwrap(try places().first { $0.regionType == "city" && $0.regionCode == "be-ghent" })
        XCTAssertEqual(ghent.visitCount, 1)
        XCTAssertEqual(ghent.visitedDate, date("2021-07-01T08:00:00Z"))
        XCTAssertEqual(TimelineImporter.excludedCityIds(defaults), ["be-ghent"])
    }

    // MARK: - Commit

    func testCommitWritesPlacesAndVisitsWithoutSamples() throws {
        let summary = TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults,
                                              now: date("2026-01-01T00:00:00Z"))

        XCTAssertEqual(summary.placesAdded, 3)
        XCTAssertEqual(summary.citiesAdded, 1)
        let byKey = Dictionary(uniqueKeysWithValues: try places().map { ("\($0.regionType):\($0.regionCode)", $0) })
        XCTAssertEqual(byKey["country:BE"]?.visitedDate, date("2019-04-03T08:00:00Z"))
        XCTAssertEqual(byKey["country:BE"]?.isSynced, false)
        XCTAssertEqual(byKey["country:FR"]?.isTransit, true)
        XCTAssertNotNil(byKey["city:be-ghent"])

        let visits = try context.fetch(FetchDescriptor<Visit>())
        XCTAssertEqual(visits.count, 4)
        XCTAssertTrue(visits.allSatisfy { $0.sourceRaw == SampleSource.timeline.rawValue })
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LocationSample>()), 0)
        XCTAssertEqual(defaults.object(forKey: TimelineImporter.lastImportDefaultsKey) as? Date, date("2026-01-01T00:00:00Z"))
    }

    func testReimportingIsIdempotent() throws {
        TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)
        let second = TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)

        XCTAssertEqual(second.placesAdded, 0)
        XCTAssertEqual(second.citiesAdded, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Visit>()), 4)
        XCTAssertTrue(try places().allSatisfy { $0.visitCount == 1 })
    }

    func testImportMergesIntoOverlappingTrackedVisit() throws {
        // The phone already tracked part of the same stay; the import extends that row.
        pipeline.importVisits([visit(.country, "BE", from: "2019-04-04T10:00:00Z", to: "2019-04-04T20:00:00Z")], cityVisits: [])
        TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)

        let rows = try context.fetch(FetchDescriptor<Visit>()).filter { $0.levelRaw == PlaceLevel.country.rawValue && $0.countryCode == "BE" }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.arrivedAt, date("2019-04-03T08:00:00Z"))
        XCTAssertEqual(rows.first?.departedAt, date("2019-04-05T18:00:00Z"))
        let belgium = try places().first { $0.regionCode == "BE" && $0.regionType == "country" }
        XCTAssertEqual(belgium?.visitCount, 1)
        XCTAssertEqual(belgium?.visitedDate, date("2019-04-03T08:00:00Z"))
    }

    func testImportKeepsTheCentroidOfATrackedGPSStay() throws {
        pipeline.importVisits([visit(.country, "BE", from: "2019-04-04T10:00:00Z", to: "2019-04-04T20:00:00Z",
                                     source: .gps, centroid: (50.85, 4.35))], cityVisits: [])
        TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)

        let row = try XCTUnwrap(try context.fetch(FetchDescriptor<Visit>())
            .first { $0.levelRaw == PlaceLevel.country.rawValue && $0.countryCode == "BE" })
        XCTAssertEqual(row.sourceRaw, SampleSource.gps.rawValue)
        XCTAssertEqual(row.centroidLat, 50.85)
        XCTAssertEqual(row.centroidLon, 4.35)
    }

    func testImportBackdatesAndCountsExistingPlace() throws {
        context.insert(VisitedPlace(regionType: .country, regionCode: "BE", regionName: "Belgium",
                                    visitedDate: date("2022-01-01T00:00:00Z")))
        try context.save()

        let summary = TimelineImporter.commit(belgiumTrip, pipeline: pipeline, defaults: defaults)

        let belgium = try XCTUnwrap(try places().first { $0.regionCode == "BE" && $0.regionType == "country" })
        XCTAssertEqual(belgium.visitedDate, date("2019-04-03T08:00:00Z"))
        XCTAssertEqual(belgium.visitCount, 2)
        XCTAssertEqual(summary.placesAdded, 2)
        XCTAssertEqual(try places().filter { $0.regionCode == "BE" && $0.regionType == "country" }.count, 1)
    }
}
