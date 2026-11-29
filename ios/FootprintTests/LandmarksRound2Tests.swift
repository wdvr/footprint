import XCTest
import CoreLocation
@testable import Footprint

/// Round 2 (owner, Nov 28 2026): per-city display cap with capital and
/// subdivision guarantees, Amsterdam coverage, proximity-only earning at
/// every tier (the Washington Monument regression), and the MM/YYYY flag
/// caption.
@MainActor
final class LandmarksRound2Tests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_600_000_000)

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func point(_ lat: Double, _ lon: Double, _ date: Date) -> VisitPoint {
        VisitPoint(coordinate: GeoPoint(latitude: lat, longitude: lon), date: date)
    }

    private func countryStop(_ code: String, _ date: Date, _ lat: Double, _ lon: Double) -> TimelineStop {
        TimelineStop(id: "country:\(code):\(date.timeIntervalSince1970)", date: date,
                     regionType: VisitedPlace.RegionType.country.rawValue,
                     regionCode: code, regionName: code, countryCode: code,
                     coordinate: GeoPoint(latitude: lat, longitude: lon))
    }

    private func select(_ landmarks: [Landmark], _ lat: Double, _ lon: Double,
                        _ span: Double) -> [Landmark] {
        select(landmarks, lat, lon, span, span)
    }

    private func select(_ landmarks: [Landmark], _ lat: Double, _ lon: Double,
                        _ latSpan: Double, _ lonSpan: Double) -> [Landmark] {
        LandmarkDisplaySelector.select(
            landmarks, center: GeoPoint(latitude: lat, longitude: lon),
            latitudeDelta: latSpan, longitudeDelta: lonSpan)
    }

    // MARK: - Fix 1: one landmark per city, over the full catalog

    func testPerCityCapHoldsAcrossZooms() {
        let framings: [(Double, Double, Double)] = [
            (59.93, 30.33, 2), (59.93, 30.33, 8), (55.75, 37.61, 8),
            (48.85, 2.35, 6), (40.71, -74.0, 8), (52.37, 4.90, 10),
            (35.68, 139.69, 8), (-33.86, 151.21, 8), (41.0, -100.0, 25),
        ]
        for (lat, lon, span) in framings {
            let shown = select(Landmark.catalog, lat, lon, span)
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
        let petersburg = Landmark.catalog.filter { $0.cityName == "Saint Petersburg" }
        XCTAssertGreaterThan(petersburg.count, 3, "catalog keeps its SPb depth")
        let shown = select(Landmark.catalog, 59.93, 30.33, 3)
        XCTAssertEqual(shown.filter { $0.cityName == "Saint Petersburg" }.count, 1)
    }

    // MARK: - Fix 1 (refined): capital guarantee

    func testCapitalRepresentativeIsFlagged() {
        let amsterdam = Landmark.catalog.filter { $0.cityName == "Amsterdam" }
        XCTAssertTrue(amsterdam.contains { $0.isCapitalCity },
                      "Amsterdam landmarks carry the capital flag")
        let washington = Landmark.catalog.filter { $0.cityName == "Washington" }
        XCTAssertTrue(washington.contains { $0.isCapitalCity },
                      "Washington landmarks carry the capital flag")
    }

    func testCapitalSurvivesCrowding() {
        // Dense Western-Europe framing: many earned landmarks compete for
        // the cap and spacing, Amsterdam's representative must be seated.
        let shown = select(Landmark.catalog, 50.5, 8.0, 12)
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
        let shown = select([ca, ny, tx, monument], 39.8, -98.5, 25, 60)
        XCTAssertTrue(shown.contains(ca), "CA state representative missing")
        XCTAssertTrue(shown.contains(ny), "NY state representative missing")
        XCTAssertTrue(shown.contains(tx), "TX state representative missing")
        let subdivisions = shown.compactMap(\.subdivisionCode)
        XCTAssertEqual(Set(subdivisions).count, subdivisions.count,
                       "two displayed landmarks share a subdivision")
    }

    // MARK: - Fix 2: Amsterdam displays exactly one landmark

    func testAmsterdamVisitDisplaysOneAmsterdamLandmark() {
        let when = date(2014, 7, 10)
        var playback = TimelinePlayback(stops: [countryStop("NL", when, 52.3676, 4.9041)])
        playback.visitPoints = [point(52.3676, 4.9041, when)]
        playback.skipToEnd()
        let earned = playback.visibleLandmarks()
        XCTAssertTrue(earned.contains { $0.cityName == "Amsterdam" },
                      "an Amsterdam visit must earn an Amsterdam landmark")
        let shown = select(earned, 52.37, 4.90, 12)
        XCTAssertEqual(shown.filter { $0.cityName == "Amsterdam" }.count, 1,
                       "expected exactly one Amsterdam landmark, got \(shown.map(\.id))")
    }

    // MARK: - Fix 3: proximity-only earning, all tiers

    func testWashingtonMonumentNotEarnedByUSArrival() {
        let monument = Landmark.catalog.first { $0.id == "washingtonmonument" }
        XCTAssertNotNil(monument)
        let when = date(2019, 5, 1)
        let nyc = point(40.7128, -74.0060, when)
        XCTAssertNil(monument!.earnedDate(among: [nyc]),
                     "New York evidence must not earn the Washington Monument")
        var playback = TimelinePlayback(stops: [countryStop("US", when, 40.7128, -74.0060)])
        playback.visitPoints = [nyc]
        playback.skipToEnd()
        XCTAssertFalse(playback.visibleLandmarks().contains { $0.id == "washingtonmonument" })
    }

    func testWashingtonMonumentEarnedNearDC() {
        let monument = Landmark.catalog.first { $0.id == "washingtonmonument" }!
        let dc = point(38.8951, -77.0363, date(2019, 5, 1)) // ~1 km away
        XCTAssertNotNil(monument.earnedDate(among: [dc]))
    }

    func testUndatedEvidenceDoesNotRevealAtFirstStop() {
        // The owner's bug in its exact shape: the only DC evidence carries
        // no date (bulk-created rows), so the monument must not pop in at
        // the first US stop (New York); it may only be on screen by the
        // last stop, when the playback has actually reached the DC area.
        let nycStop = countryStop("US", date(2018, 1, 1), 40.7128, -74.0060)
        let dcStop = countryStop("US", date(2018, 6, 1), 38.8951, -77.0363)
        var playback = TimelinePlayback(stops: [nycStop, dcStop])
        playback.visitPoints = [
            point(40.7128, -74.0060, date(2018, 1, 1)),
            VisitPoint(coordinate: GeoPoint(latitude: 38.8951, longitude: -77.0363),
                       date: .distantPast),
        ]
        playback.seek(toProgress: 0.5)
        XCTAssertFalse(playback.visibleLandmarks().contains { $0.id == "washingtonmonument" },
                       "undated evidence revealed the monument at the first US stop")
        playback.skipToEnd()
        XCTAssertTrue(playback.visibleLandmarks().contains { $0.id == "washingtonmonument" },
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
