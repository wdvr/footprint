import SwiftData
import XCTest
@testable import Footprint

/// The owner's situation in Dec 2026: a library full of detected stays (the
/// `Visit` log) and zero city rows, because the city layer never recorded.
/// The backfill must turn those stays into the city rows the map layer, the
/// Cities collection and the medals all read.
@MainActor
final class CityVisitBackfillTests: XCTestCase {
    private var container: ModelContainer!
    private var gazetteer: CityGazetteer!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        gazetteer = CityGazetteer(cities: [
            City(id: "gn:5391959", name: "San Francisco", countryCode: "US", subdivisionCode: "US-CA",
                 latitude: 37, longitude: -122, radiusMeters: 8_000, population: 864_816),
        ])
    }

    private var context: ModelContext { container.mainContext }

    private func stayRow(
        kind: DetectedVisitKind = .visited,
        arrivedAt: Date,
        latitude: Double = 37.001,
        longitude: Double = -122.001
    ) {
        context.insert(Visit(DetectedVisit(
            level: .country, countryCode: "US", subdivisionCode: "CA",
            kind: kind, arrivedAt: arrivedAt, departedAt: arrivedAt.addingTimeInterval(3600),
            centroidLatitude: latitude, centroidLongitude: longitude,
            sampleCount: 30, source: .gps
        )))
        try? context.save()
    }

    private func cityPlaces() throws -> [VisitedPlace] {
        let city = VisitedPlace.RegionType.city.rawValue
        return try context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { $0.regionType == city }))
    }

    private func cityVisits() throws -> [Visit] {
        try context.fetch(FetchDescriptor<Visit>()).filter(\.isCityVisit)
    }

    func testBackfillCreatesTheCityRowsTheMapLayerReads() throws {
        stayRow(arrivedAt: t0)

        let newCities = CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(7200))

        XCTAssertEqual(newCities, ["gn:5391959"])
        let places = try cityPlaces()
        XCTAssertEqual(places.map(\.regionCode), ["gn:5391959"])
        XCTAssertEqual(places.first?.isFullVisit, true)
        XCTAssertEqual(places.first?.visitedDate, t0)
        XCTAssertEqual(try cityVisits().map(\.cityId), ["gn:5391959"])
        // The exact derivation ContentView.cityMapPins and the Cities screens use.
        let records = places.map(\.cityVisitRecord)
        XCTAssertEqual(CityCounting.visitedCityIDs(from: records), ["gn:5391959"])
        XCTAssertEqual(CityCounting.transitCityIDs(from: records), [])
    }

    func testBackfillIsIdempotent() throws {
        stayRow(arrivedAt: t0)
        CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(7200))

        let second = CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(10_800))

        XCTAssertEqual(second, [])
        XCTAssertEqual(try cityPlaces().count, 1)
        XCTAssertEqual(try cityPlaces().first?.visitCount, 1)
        XCTAssertEqual(try cityVisits().count, 1)
    }

    func testBackfillKeepsTransitAsTransit() throws {
        stayRow(kind: .transit, arrivedAt: t0)

        CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(7200))

        let places = try cityPlaces()
        XCTAssertEqual(places.map(\.isTransit), [true])
        let records = places.map(\.cityVisitRecord)
        XCTAssertEqual(CityCounting.visitedCityIDs(from: records), [])
        XCTAssertEqual(CityCounting.transitCityIDs(from: records), ["gn:5391959"])
    }

    func testBackfillIgnoresStaysOutsideEveryCity() throws {
        stayRow(arrivedAt: t0, latitude: 38, longitude: -122)

        let newCities = CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(7200))

        XCTAssertEqual(newCities, [])
        XCTAssertEqual(try cityPlaces().count, 0)
        XCTAssertEqual(try cityVisits().count, 0)
    }

    func testBackfillSkipsGrandfatheredRowsWithoutCentroids() throws {
        let row = Visit(DetectedVisit(
            level: .country, countryCode: "US", subdivisionCode: nil,
            kind: .visited, arrivedAt: t0, departedAt: t0,
            centroidLatitude: 0, centroidLongitude: 0, sampleCount: 0, source: .manual
        ))
        row.evidenceRaw = VisitEvidenceKind.grandfathered.rawValue
        context.insert(row)
        try context.save()

        let newCities = CityVisitBackfill.run(in: context, gazetteer: gazetteer, now: t0.addingTimeInterval(7200))

        XCTAssertEqual(newCities, [])
        XCTAssertEqual(try cityPlaces().count, 0)
    }
}
