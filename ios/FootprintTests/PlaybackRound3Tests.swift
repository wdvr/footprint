import CoreLocation
import MapKit
import XCTest

@testable import Footprint

/// Round 3 (owner feedback on build 2809, Nov 28 2026): zoom-proportional route
/// lines that keep up at far zoom, the tiered landmark density rules, and the
/// landmark catalog's tiers.
@MainActor
final class PlaybackRound3Tests: XCTestCase {

    private func assertPoint(_ point: GeoPoint?, equals expected: GeoPoint, file: StaticString = #filePath, line: UInt = #line) {
        guard let point else { return XCTFail("missing point", file: file, line: line) }
        XCTAssertEqual(point.latitude, expected.latitude, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(point.longitude, expected.longitude, accuracy: 1e-6, file: file, line: line)
    }

    // MARK: - Line width by zoom (item 1)

    func testLineWidthIsFullWeightZoomedIn() {
        XCTAssertEqual(JourneyLineStyle.width(forZoomScale: 1e-3), JourneyLineStyle.lineWidth)
        XCTAssertEqual(JourneyLineStyle.width(forZoomScale: JourneyLineStyle.closeZoomScale),
                       JourneyLineStyle.lineWidth)
    }

    func testLineWidthThinsOutAtWorldZoom() {
        XCTAssertEqual(JourneyLineStyle.width(forZoomScale: 1e-6), JourneyLineStyle.farWidth)
        XCTAssertEqual(JourneyLineStyle.width(forZoomScale: JourneyLineStyle.farZoomScale),
                       JourneyLineStyle.farWidth)
        XCTAssertLessThan(JourneyLineStyle.width(forZoomScale: 2.2e-6), 2.0)
    }

    func testLineWidthGrowsMonotonicallyWithZoom() {
        let scales: [MKZoomScale] = [2e-6, 5e-6, 1e-5, 3e-5, 1e-4, 2e-4]
        let widths = scales.map { JourneyLineStyle.width(forZoomScale: $0) }
        for (a, b) in zip(widths, widths.dropFirst()) {
            XCTAssertLessThanOrEqual(a, b)
        }
        XCTAssertTrue(widths.allSatisfy { $0 >= JourneyLineStyle.farWidth && $0 <= JourneyLineStyle.lineWidth })
    }

    // MARK: - Arc resolution by zoom (item 1)

    func testLegSubdivisionsScaleWithLegAgainstSpan() {
        XCTAssertEqual(JourneyLegGeometry.subdivisions(legDegrees: 5, spanDegrees: 10), 10)
        XCTAssertEqual(JourneyLegGeometry.subdivisions(legDegrees: 90, spanDegrees: 240), 8)
        XCTAssertEqual(JourneyLegGeometry.subdivisions(legDegrees: 1, spanDegrees: 100), 4)
        XCTAssertEqual(JourneyLegGeometry.subdivisions(legDegrees: 100, spanDegrees: 5), 48)
    }

    func testLegPointsUseSpanPricedResolution() {
        let trail = [GeoPoint(latitude: 0, longitude: 0)]
        let tip = GeoPoint(latitude: 0, longitude: 5)
        let leg = JourneyLegGeometry.points(trail: trail, tip: tip, latitudeDelta: 10)
        // The expectation goes through the same mapping with the leg's computed
        // angle (haversine rounding puts it a hair off exactly 5 degrees).
        let expected = JourneyLegGeometry.subdivisions(
            legDegrees: trail[0].angularDistanceDegrees(to: tip), spanDegrees: 10) + 1
        XCTAssertEqual(leg.count, expected)
        assertPoint(leg.last, equals: tip)
    }

    func testTrailGeometryKeepsEveryStopOnLongJourneys() {
        // 200 stops zig-zagging across the world: round 4 removed the global
        // point budget (it resampled the whole path once crossed, dropping
        // most stops as vertices); the per-leg cap alone bounds the cost, and
        // every stop stays a vertex of the drawn path at any journey length.
        let trail = (0..<200).map { GeoPoint(latitude: Double($0 % 17) * 5 - 40, longitude: Double($0) * 1.7 - 170) }
        let points = JourneyTrailGeometry.points(for: trail)
        XCTAssertGreaterThan(points.count, 900)
        XCTAssertEqual(points.first, trail.first)
        assertPoint(points.last, equals: trail.last!)
        for stop in trail {
            XCTAssertTrue(points.contains { abs($0.latitude - stop.latitude) < 1e-6 && abs($0.longitude - stop.longitude) < 1e-6 },
                          "stop \(stop) missing from the drawn trail")
        }
    }

    func testTrailGeometryInterpolatesLongLegsOnly() {
        let a = GeoPoint(latitude: 0, longitude: 0)
        let b = GeoPoint(latitude: 0, longitude: 90)
        let points = JourneyTrailGeometry.points(for: [a, b])
        XCTAssertGreaterThan(points.count, 2)
        XCTAssertLessThanOrEqual(points.count, JourneyTrailGeometry.maxPointsPerLeg + 1)
        XCTAssertEqual(points.first, a)
        assertPoint(points.last, equals: b)
        let hop = JourneyTrailGeometry.points(for: [a, GeoPoint(latitude: 0.1, longitude: 0.1)])
        XCTAssertEqual(hop.count, 2)
    }

    // MARK: - Landmark tiers (item 2)

    func testLandmarkTiers() {
        let byID = Dictionary(uniqueKeysWithValues: Landmark.catalog.map { ($0.id, $0) })
        XCTAssertEqual(byID["eiffel"]?.tier, .city)
        XCTAssertEqual(byID["goldengate"]?.tier, .city)
        XCTAssertEqual(byID["grandcanyon"]?.tier, .subdivision)
        XCTAssertEqual(byID["rushmore"]?.tier, .subdivision)
        XCTAssertEqual(byID["kinderdijk"]?.tier, .country)
        XCTAssertEqual(byID["machupicchu"]?.tier, .country)
    }

    // MARK: - Display density (item 2)

    private func landmark(_ id: String, _ tier: Landmark.Tier, _ lat: Double, _ lng: Double) -> Landmark {
        // Tier is derived from the fields, so pick the combination that yields it.
        switch tier {
        case .country: return Landmark(id, id, "FR", nil, lat, lng, .peak)
        case .subdivision: return Landmark(id, id, "US", "CA", lat, lng, .peak)
        case .city: return Landmark(id, id, "FR", nil, lat, lng, .peak, city: "Paris")
        }
    }

    func testSelectorShowsOnlyCountryTierAtFarZoom() {
        // Renamed in spirit by fix round 2 (Nov 29 2026): this test used to
        // pin "only the country tier stands at far zoom", the rule that
        // made every state face (Mount Rushmore among them) vanish from
        // the wide view. The owner's persistence rule replaced it:
        // representatives are glyphs at every gate, and everything else
        // earned stands as a dot. Here "s" is California's representative
        // (a US subdivision landmark), seated ahead of the country
        // landmark; the two would overlap at this span, so the country
        // landmark stands as a dot, and the city landmark as a dot too.
        let center = GeoPoint(latitude: 48, longitude: 10)
        let all = [landmark("c", .country, 48, 10),
                   landmark("s", .subdivision, 50, 12),
                   landmark("t", .city, 49, 11)]
        let shown = LandmarkDisplaySelector.select(all, center: center, latitudeDelta: 60, longitudeDelta: 60)
        XCTAssertEqual(shown.map(\.id), ["s"])
        let selection = LandmarkDisplaySelector.selection(all, center: center, latitudeDelta: 60, longitudeDelta: 60)
        XCTAssertEqual(Set(selection.dots.map(\.id)), ["c", "t"])
    }

    func testSelectorAddsSubdivisionTierAtRegionalZoom() {
        let center = GeoPoint(latitude: 48, longitude: 10)
        let all = [landmark("c", .country, 48, 10),
                   landmark("s", .subdivision, 52, 14),
                   landmark("t", .city, 49, 11)]
        let shown = LandmarkDisplaySelector.select(all, center: center, latitudeDelta: 20, longitudeDelta: 20)
        XCTAssertEqual(Set(shown.map(\.id)), ["c", "s"])
    }

    func testSelectorShowsAllTiersZoomedIn() {
        let center = GeoPoint(latitude: 48.85, longitude: 2.35)
        let shown = LandmarkDisplaySelector.select([landmark("t", .city, 48.86, 2.36)],
                                                   center: center, latitudeDelta: 5, longitudeDelta: 5)
        XCTAssertEqual(shown.map(\.id), ["t"])
    }

    func testSelectorDropsIconsThatWouldPileUp() {
        let center = GeoPoint(latitude: 48, longitude: 10)
        // Two country icons ~1 degree apart under a 40-degree span (minimum
        // separation 2.8 degrees): only one can stand as a glyph.
        let near = landmark("near", .country, 48.2, 10.2)
        let far = landmark("far", .country, 49.2, 11.2)
        // Corrected expectation (fix round 2, Nov 29 2026): this test used
        // to expect the icon nearer the view center to win, but that was
        // the pre-feedback-round rule, removed deliberately because a
        // center-dependent winner flips back and forth as the follow
        // camera glides (owner: "icons flip back and forth"). Priority is
        // catalog order (the input order here): the first-listed landmark
        // wins the glyph slot, whichever side of the center it is on.
        let shown = LandmarkDisplaySelector.select([far, near], center: center, latitudeDelta: 40, longitudeDelta: 40)
        XCTAssertEqual(shown.map(\.id), ["far"])
        let reversed = LandmarkDisplaySelector.select([near, far], center: center, latitudeDelta: 40, longitudeDelta: 40)
        XCTAssertEqual(reversed.map(\.id), ["near"])
        // And the loser no longer vanishes (fix round 2, owner: icons must
        // not disappear): it stands as a dot.
        let selection = LandmarkDisplaySelector.selection([far, near], center: center, latitudeDelta: 40, longitudeDelta: 40)
        XCTAssertEqual(selection.glyphs.map(\.id), ["far"])
        XCTAssertEqual(selection.dots.map(\.id), ["near"])
    }

    func testSelectorPrefersCountryOverCityWhenCrowded() {
        let center = GeoPoint(latitude: 48.85, longitude: 2.35)
        let city = landmark("city", .city, 48.86, 2.36)
        let country = landmark("country", .country, 48.90, 2.40)
        // Span 5: minimum separation 0.35 degrees; the two are ~0.06 apart, so
        // only one stands, and the country tier outranks the city tier.
        let shown = LandmarkDisplaySelector.select([city, country], center: center, latitudeDelta: 5, longitudeDelta: 5)
        XCTAssertEqual(shown.map(\.id), ["country"])
    }

    func testSelectorExcludesOffscreenAndCapsCount() {
        let center = GeoPoint(latitude: 0, longitude: 0)
        var many: [Landmark] = []
        for i in 0..<60 {
            many.append(landmark("m\(i)", .country, -14 + Double(i % 10) * 3, -14 + Double(i / 10) * 5))
        }
        many.append(landmark("offscreen", .country, 70, 150))
        let shown = LandmarkDisplaySelector.select(many, center: center, latitudeDelta: 20, longitudeDelta: 20)
        XCTAssertEqual(shown.count, LandmarkDisplaySelector.maxShown)
        XCTAssertFalse(shown.contains { $0.id == "offscreen" })
    }
}
