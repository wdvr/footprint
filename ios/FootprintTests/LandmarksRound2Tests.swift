import XCTest
import CoreLocation
@testable import Footprint

/// Round 2 (owner, Nov 28 2026): per-city display cap with capital and
/// subdivision guarantees, Amsterdam coverage, proximity-only earning at
/// every tier (the Washington Monument regression), and the MM/YYYY flag
/// caption.
final class LandmarksRound2Tests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func point(_ lat: Double, _ lon: Double, _ date: Date) -> VisitPoint {
        VisitPoint(coordinate: GeoPoint(latitude: lat, longitude: lon), date: date)
    }

    private func select(_ landmarks: [Landmark], _ lat: Double, _ lon: Double,
                        _ span: Double) -> [Landmark] {
        LandmarkDisplaySelector.visibleLandmarks(
            in: landmarks,
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            latitudeDelta: span, longitudeDelta: span)
    }

    // MARK: - Fix 1: one landmark per city, over the full catalog

    func testPerCityCapHoldsAcrossZooms() {
        let framings: [(Double, Double, Double)] = [
            (59.93, 30.33, 2), (59.93, 30.33, 8), (55.75, 37.61, 8),
            (48.85, 2.35, 6), (40.71, -74.0, 8), (52.37, 4.90, 10),
            (35.68, 139.69, 8), (-33.86, 151.21, 8), (41.0, -100.0, 25),
        ]
        for (lat, lon, span) in framings {
            let shown = select(LandmarkCatalog.all, lat, lon, span)
            var cities = Set<String>()
            for lm in shown {
                guard let city = lm.cityName else { continue }
                let key = "\(lm.countryCode)|\(city)"
                XCTAssertFalse(cities.contains(key),
                               "\(key) displayed twice at span \(span)")
                cities.insert(key)
            }
        }
    }

    func testSaintPetersburgShowsOneLandmark() {
        let petersburg = LandmarkCatalog.all.filter { $0.cityName == "Saint Petersburg" }
        XCTAssertGreaterThan(petersburg.count, 3, "catalog keeps its SPb depth")
        let shown = select(LandmarkCatalog.all, 59.93, 30.33, 3)
        XCTAssertEqual(shown.filter { $0.cityName == "Saint Petersburg" }.count, 1)
    }

    // MARK: - Fix 1 (refined): capital guarantee

    func testCapitalRepresentativeIsFlagged() {
        let amsterdam = LandmarkCatalog.all.filter { $0.cityName == "Amsterdam" }
        XCTAssertTrue(amsterdam.contains { $0.isCapitalCity },
                      "Amsterdam landmarks carry the capital flag")
        let washington = LandmarkCatalog.all.filter { $0.cityName == "Washington" }
        XCTAssertTrue(washington.contains { $0.isCapitalCity },
                      "Washington landmarks carry the capital flag")
    }

    func testCapitalSurvivesCrowding() {
        // Dense Western-Europe framing: many earned landmarks compete for
        // the cap and spacing, Amsterdam's representative must be seated.
        let shown = select(LandmarkCatalog.all, 50.5, 8.0, 12)
        XCTAssertTrue(shown.contains { $0.cityName == "Amsterdam" },
                      "capital Amsterdam crowded out: \(shown.map(\.id))")
        XCTAssertEqual(shown.filter { $0.cityName == "Amsterdam" }.count, 1)
    }

    // MARK: - Fix 1 (refined): big countries spread per subdivision

    func testUSPerStateSpread() {
        let ca = Landmark("goldengate", "Golden Gate Bridge", "US", "CA",
                          37.8199, -122.4783, .bridge, city: "San Francisco")
        let ny = Landmark("liberty", "Statue of Liberty", "US", "NY",
                          40.6892, -74.0445, .statue, city: "New York")
        let tx = Landmark("alamo", "The Alamo", "US", "TX",
                          29.4259, -98.4861, .temple, city: "San Antonio")
        let monument = Landmark("washingtonmonument", "Washington Monument", "US", nil,
                                38.8895, -77.0353, .spire)
        let shown = select([ca, ny, tx, monument], 39.8, -98.5, 25)
        XCTAssertTrue(shown.contains(ca), "CA state representative missing")
        XCTAssertTrue(shown.contains(ny), "NY state representative missing")
        XCTAssertTrue(shown.contains(tx), "TX state representative missing")
        let subdivisions = shown.compactMap(\.subdivisionCode)
        XCTAssertEqual(Set(subdivisions).count, subdivisions.count,
                       "two displayed landmarks share a subdivision")
    }

    // MARK: - Fix 2: Amsterdam displays exactly one landmark

    func testAmsterdamVisitDisplaysOneAmsterdamLandmark() {
        let visit = point(52.3676, 4.9041, date(2014, 7, 10))
        let shown = TimelinePlayback.visibleLandmarks(
            stops: [visit], throughIndex: 0, visitPoints: [visit],
            center: CLLocationCoordinate2D(latitude: 52.37, longitude: 4.90),
            latitudeDelta: 12, longitudeDelta: 12)
        XCTAssertEqual(shown.filter { $0.cityName == "Amsterdam" }.count, 1,
                       "expected exactly one Amsterdam landmark, got \(shown.map(\.id))")
    }

    // MARK: - Fix 3: proximity-only earning, all tiers

    func testWashingtonMonumentNotEarnedByUSArrival() {
        let monument = LandmarkCatalog.all.first { $0.id == "washingtonmonument" }
        XCTAssertNotNil(monument)
        let nyc = point(40.7128, -74.0060, date(2019, 5, 1))
        XCTAssertNil(monument!.earnedDate(among: [nyc]),
                     "New York evidence must not earn the Washington Monument")
        let shown = TimelinePlayback.visibleLandmarks(
            stops: [nyc], throughIndex: 0, visitPoints: [nyc],
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -76.0),
            latitudeDelta: 10, longitudeDelta: 10)
        XCTAssertFalse(shown.contains { $0.id == "washingtonmonument" })
    }

    func testWashingtonMonumentEarnedNearDC() {
        let monument = LandmarkCatalog.all.first { $0.id == "washingtonmonument" }!
        let dc = point(38.8951, -77.0363, date(2019, 5, 1)) // ~1 km away
        XCTAssertNotNil(monument.earnedDate(among: [dc]))
    }

    func testUndatedEvidenceDoesNotRevealAtFirstStop() {
        // The owner's bug in its exact shape: the only DC evidence carries
        // no date (bulk-created rows), so the monument must not pop in at
        // the first US stop (New York); it may only be on screen by the
        // last stop, when the playback has actually reached the DC area.
        let nyc = point(40.7128, -74.0060, date(2018, 1, 1))
        let dcUndated = VisitPoint(
            coordinate: GeoPoint(latitude: 38.8951, longitude: -77.0363),
            date: .distantPast)
        let stops = [nyc, dcUndated]
        let atNewYork = TimelinePlayback.visibleLandmarks(
            stops: stops, throughIndex: 0, visitPoints: stops,
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -76.0),
            latitudeDelta: 10, longitudeDelta: 10)
        XCTAssertFalse(atNewYork.contains { $0.id == "washingtonmonument" },
                       "undated evidence revealed the monument at the first US stop")
        let atEnd = TimelinePlayback.visibleLandmarks(
            stops: stops, throughIndex: 1, visitPoints: stops,
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -76.0),
            latitudeDelta: 10, longitudeDelta: 10)
        XCTAssertTrue(atEnd.contains { $0.id == "washingtonmonument" },
                      "earned monument should be displayed by the last stop")
    }

    // MARK: - Fix 4: flag caption spells the full year

    func testFlagCaptionSpellsFullYear() {
        let july2014 = EntryFlag(stopIndex: 0, countryCode: "NL",
                                  coordinate: GeoPoint(latitude: 52.37, longitude: 4.90),
                                  date: date(2014, 7, 10))
        XCTAssertEqual(july2014.dateLabel, "07/2014")
        let april2007 = EntryFlag(stopIndex: 0, countryCode: "FR",
                                  coordinate: GeoPoint(latitude: 48.85, longitude: 2.35),
                                  date: date(2007, 4, 3))
        XCTAssertEqual(april2007.dateLabel, "04/2007")
    }
}
