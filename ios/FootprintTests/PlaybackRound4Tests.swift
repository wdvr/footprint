import CoreLocation
import MapKit
import XCTest

@testable import Footprint

/// Round 4 (owner feedback on build 2808, Nov 28 2026, refined 14:54 PT):
/// (1a) on long journeys the route lines STOP APPEARING partway: the trail's
/// global 900-point thinning resamples the whole path at every stop once the
/// budget is crossed, so stop vertices vanish from the drawn path and the whole
/// world-spanning overlay is invalidated at every settle; the visited-country
/// fills were likewise torn down and re-added wholesale at every stop.
/// (1b) trail fading becomes a user option, defaulting to KEEP.
/// (2) a flag at EVERY timeline entry (country flag, MM/YY under it), replacing
/// the per-country first-visit pins.
/// (3) landmark icons are 56 pt wide but the selector's spacing was ~7% of the
/// span (~28 pt on a phone), so selected icons could still overlap.
@MainActor
final class PlaybackRound4Tests: XCTestCase {

    // MARK: - Long-journey fixture

    /// World-tour anchors (region centres) the fixture cycles through with a
    /// stride, so legs are long and varied like a real 22-year history.
    private static let anchors: [(lat: Double, lon: Double, country: String)] = [
        (48.85, 2.35, "FR"), (51.50, -0.12, "GB"), (40.71, -74.00, "US"),
        (35.68, 139.69, "JP"), (-33.86, 151.21, "AU"), (55.75, 37.61, "RU"),
        (-22.91, -43.17, "BR"), (30.04, 31.24, "EG"), (19.08, 72.88, "IN"),
        (-26.20, 28.05, "ZA"), (37.77, -122.42, "US"), (64.15, -21.94, "IS"),
        (1.35, 103.82, "SG"), (-34.60, -58.38, "AR"), (59.33, 18.07, "SE"),
        (39.90, 116.40, "CN"), (-41.29, 174.78, "NZ"), (25.20, 55.27, "AE"),
        (45.46, 9.19, "IT"), (61.50, 23.80, "FI"), (-33.45, -70.67, "CL"),
        (13.76, 100.50, "TH"), (52.52, 13.40, "DE"), (-31.95, 115.86, "AU"),
        (49.28, -123.12, "CA"), (28.61, 77.21, "IN"), (41.01, 28.98, "TR"),
        (-36.85, 174.76, "NZ"), (37.57, 126.98, "KR"), (59.91, 10.75, "NO"),
        (-12.05, -77.04, "PE"), (31.95, 35.93, "JO"), (53.35, -6.26, "IE"),
        (-29.85, 31.02, "ZA"), (21.31, -157.86, "US"),
    ]

    /// 420 stops, 2004-2026 (20 days apart), every one located.
    private func longJourneyStops(_ count: Int = 420) -> [TimelineStop] {
        let t0 = Date(timeIntervalSince1970: 1_072_915_200) // 2004-01-01
        return (0..<count).map { i in
            let anchor = Self.anchors[(i * 7 + i / 13) % Self.anchors.count]
            return TimelineStop(
                id: "stop-\(i)",
                date: t0.addingTimeInterval(Double(i) * 20 * 86_400),
                regionType: VisitedPlace.RegionType.country.rawValue,
                regionCode: "R\(i)", regionName: "Stop \(i)",
                countryCode: anchor.country,
                coordinate: GeoPoint(latitude: anchor.lat, longitude: anchor.lon)
            )
        }
    }

    private func drawnPoints(for stops: [TimelineStop]) -> [GeoPoint] {
        var playback = TimelinePlayback(stops: stops)
        playback.skipToEnd()
        return JourneyTrailGeometry.points(for: playback.journeyTrail)
    }

    // MARK: - Item 1a: the trail must keep every stop, at any journey length

    func testLongJourneyTrailKeepsEveryStopAsAVertex() {
        let stops = longJourneyStops()
        let drawn = drawnPoints(for: stops)
        // The fixture's raw arc points run to ~9,000: far past the old global
        // 900-point budget, which resampled the whole path and dropped stops.
        XCTAssertGreaterThan(drawn.count, 900)
        for stop in stops {
            let point = stop.coordinate!
            XCTAssertTrue(
                drawn.contains { abs($0.latitude - point.latitude) < 1e-6 && abs($0.longitude - point.longitude) < 1e-6 },
                "stop \(stop.id) at (\(point.latitude), \(point.longitude)) is not a vertex of the drawn trail"
            )
        }
    }

    func testLongJourneyTrailIsAppendStable() {
        // What is drawn for a prefix of the journey must be a prefix of what is
        // drawn for the whole journey: a new stop may only append points, never
        // move or remove points already on the map. The old global thinning
        // broke this from stop ~45 of this fixture onward.
        let stops = longJourneyStops()
        let full = drawnPoints(for: stops)
        for prefixCount in [40, 44, 45, 46, 60, 100, 200, 419] {
            let prefix = drawnPoints(for: Array(stops.prefix(prefixCount)))
            XCTAssertEqual(Array(full.prefix(prefix.count)), prefix,
                           "trail for the first \(prefixCount) stops is not a prefix of the full trail")
        }
    }

    func testLongJourneyVisitedCountriesCompleteAndMonotonic() {
        var playback = TimelinePlayback(stops: longJourneyStops())
        var seen = Set<String>()
        var previousCount = 0
        while !playback.isAtEnd {
            playback.advance(by: 0.5, speed: 4)
            let codes = playback.visibleCountryCodes
            XCTAssertTrue(seen.isSubset(of: codes), "a visited country vanished mid-playback")
            XCTAssertGreaterThanOrEqual(codes.count, previousCount)
            seen.formUnion(codes)
            previousCount = codes.count
        }
        XCTAssertEqual(playback.visibleCountryCodes, Set(Self.anchors.map(\.country)))
    }

    // MARK: - Item 3: selected landmark icons must not overlap on screen

    /// Icon separation on a reference phone screen (400 x 850 pt): two shown
    /// icons overlap when they are closer than an icon width (56 pt) plus a
    /// small gap on BOTH axes at once.
    private func assertSeparated(_ shown: [Landmark], latitudeDelta: Double, longitudeDelta: Double,
                                 file: StaticString = #filePath, line: UInt = #line) {
        for (a, b) in zip(shown, shown.dropFirst()) { _ = (a, b) } // pairs below cover all
        for i in shown.indices {
            for j in shown.indices where j > i {
                let a = shown[i].coordinate, b = shown[j].coordinate
                var dLon = abs(a.longitude - b.longitude)
                dLon = min(dLon, 360 - dLon)
                let dx = dLon / longitudeDelta * 400
                let dy = abs(a.latitude - b.latitude) / latitudeDelta * 850
                XCTAssertTrue(dx >= 58 || dy >= 58,
                              "\(shown[i].id) and \(shown[j].id) overlap on screen: \(dx) pt x \(dy) pt apart",
                              file: file, line: line)
            }
        }
    }

    func testSelectorSeparatesCountryIconsAtWorldZoom() {
        // Two country landmarks 20 degrees apart at the equator under a world
        // framing: ~33 pt apart on screen, less than one 56 pt icon. The old
        // degree-based test (min separation 16.8 degrees) showed both.
        let a = Landmark("a", "A", "FR", nil, 0, 0, .peak)
        let b = Landmark("b", "B", "FR", nil, 0, 20, .peak)
        let shown = LandmarkDisplaySelector.select([a, b], center: GeoPoint(latitude: 0, longitude: 10),
                                                   latitudeDelta: 120, longitudeDelta: 240)
        XCTAssertEqual(shown.count, 1)
        assertSeparated(shown, latitudeDelta: 120, longitudeDelta: 240)
    }

    func testSelectorNeverShowsOverlappingIconsFromTheCatalog() {
        let framings: [(lat: Double, lon: Double, latDelta: Double, lonDelta: Double)] = [
            (48, 10, 120, 240),   // world, centred on Europe
            (48, 10, 60, 90),     // continental
            (48, 10, 20, 30),     // regional
            (48.85, 2.35, 5, 8),  // city
            (37.77, -122.42, 20, 30),
            (0, 20, 120, 240),    // world, equator
            (-33.86, 151.21, 30, 45),
        ]
        for framing in framings {
            let shown = LandmarkDisplaySelector.select(
                Landmark.catalog,
                center: GeoPoint(latitude: framing.lat, longitude: framing.lon),
                latitudeDelta: framing.latDelta, longitudeDelta: framing.lonDelta
            )
            assertSeparated(shown, latitudeDelta: framing.latDelta, longitudeDelta: framing.lonDelta)
        }
    }

    func testSelectorEuropeTrioStandsAloneAtFarFraming() {
        // The August 2011 owner screenshot: Big Ben, Atomium and the Eiffel
        // Tower stacked on top of each other. At a far framing the tier gate
        // keeps city icons away entirely; at a regional one they must still be
        // screen-separated.
        let trio = Landmark.catalog.filter { ["bigben", "atomium", "eiffel"].contains($0.id) }
        XCTAssertEqual(trio.count, 3)
        let far = LandmarkDisplaySelector.select(trio, center: GeoPoint(latitude: 50, longitude: 15),
                                                 latitudeDelta: 55, longitudeDelta: 90)
        XCTAssertTrue(far.isEmpty)
        let regional = LandmarkDisplaySelector.select(trio, center: GeoPoint(latitude: 50.5, longitude: 2),
                                                      latitudeDelta: 9, longitudeDelta: 13)
        assertSeparated(regional, latitudeDelta: 9, longitudeDelta: 13)
    }
}
