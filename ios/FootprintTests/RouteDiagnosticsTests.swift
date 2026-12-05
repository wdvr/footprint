import XCTest

@testable import Footprint

/// Track B (Dec 1, 2026): route diagnostics. The owner watched his
/// full-history playback bounce Australia -> Taiwan -> Australia near the
/// end; these tests pin the machinery that names the record behind such a
/// jump: the jump analyzer's rules, the trace's date-source and provenance
/// capture, and the upload redaction (nothing identifiable leaves the
/// phone, coordinates rounded, asset identifiers hashed only).
@MainActor
final class RouteDiagnosticsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ n: Int) -> Date { t0.addingTimeInterval(Double(n) * 86_400) }

    private func stop(_ code: String, day n: Int, lat: Double, lon: Double,
                      type: VisitedPlace.RegionType = .country, country: String? = nil,
                      dateSource: StopDateSource = .visitedDate) -> TimelineStop {
        TimelineStop(id: "\(type.rawValue):\(code)", date: day(n),
                     regionType: type.rawValue, regionCode: code, regionName: code,
                     countryCode: country ?? code,
                     coordinate: GeoPoint(latitude: lat, longitude: lon),
                     dateSource: dateSource)
    }

    // Sydney, Taipei, Melbourne: the owner's reported shape.
    private var bouncingStops: [TimelineStop] {
        [
            stop("AU", day: 0, lat: -33.87, lon: 151.21),
            stop("TW", day: 2, lat: 25.03, lon: 121.56),
            stop("AU-NSW", day: 4, lat: -33.87, lon: 151.21, type: .australianState, country: "AU"),
        ]
    }

    func testReversalDetectedForAustraliaTaiwanAustralia() {
        let reversals = RouteJumpAnalyzer.reversals(for: bouncingStops)
        XCTAssertEqual(reversals.count, 1)
        XCTAssertEqual(reversals.first?.country, "AU")
        XCTAssertEqual(reversals.first?.viaCountry, "TW")
        XCTAssertEqual(reversals.first?.stopIndices, [0, 1, 2])
    }

    func testLongLegsFlaggedBothWays() {
        let legs = RouteJumpAnalyzer.legs(for: bouncingStops)
        XCTAssertEqual(legs.count, 2)
        XCTAssertTrue(legs.allSatisfy(\.isLong))
        XCTAssertGreaterThan(legs[0].kilometers, 7000)
    }

    func testShortHopsAreNotReversals() {
        // Belgium -> Netherlands -> Belgium is a drive, not a data bug:
        // under the long-leg threshold it must not flag.
        let stops = [
            stop("BE", day: 0, lat: 50.85, lon: 4.35),
            stop("NL", day: 1, lat: 52.37, lon: 4.90),
            stop("BE", day: 2, lat: 51.05, lon: 3.72),
        ]
        XCTAssertTrue(RouteJumpAnalyzer.reversals(for: stops).isEmpty)
        XCTAssertTrue(RouteJumpAnalyzer.legs(for: stops).allSatisfy { !$0.isLong })
    }

    func testOneWayLongLegIsNotAReversal() {
        let stops = [
            stop("AU", day: 0, lat: -33.87, lon: 151.21),
            stop("TW", day: 2, lat: 25.03, lon: 121.56),
            stop("JP", day: 4, lat: 35.68, lon: 139.69),
        ]
        XCTAssertTrue(RouteJumpAnalyzer.reversals(for: stops).isEmpty)
        XCTAssertEqual(RouteJumpAnalyzer.legs(for: stops).filter(\.isLong).count, 2)
    }

    func testUnlocatedStopsAreSkippedNotTreatedAsZeroZero() {
        var stops = bouncingStops
        stops.insert(TimelineStop(id: "country:FR", date: day(1), regionType: "country",
                                  regionCode: "FR", regionName: "FR", countryCode: "FR"), at: 1)
        // FR has no coordinate: the located sequence is still AU, TW, AU.
        let reversals = RouteJumpAnalyzer.reversals(for: stops)
        XCTAssertEqual(reversals.count, 1)
        XCTAssertEqual(reversals.first?.stopIndices, [0, 2, 3])
    }

    func testTraceCapturesDateSourceAndWinningPointProvenance() {
        let au = VisitedPlace(regionType: .country, regionCode: "AU", regionName: "Australia",
                              visitedDate: day(0), markedAt: day(30))
        let tw = VisitedPlace(regionType: .country, regionCode: "TW", regionName: "Taiwan",
                              visitedDate: nil, markedAt: day(2))
        let stops = TimelineStop.stops(from: [au, tw])
        XCTAssertEqual(stops.map(\.dateSource), [.visitedDate, .markedAt])

        let sydneyCluster = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: -33.87, longitude: 151.21), date: day(0),
            countryCode: "AU", subdivisionKey: "AU-NSW",
            source: .photoCluster, clusterGridKey: "-3766,16801", photoCount: 14,
            firstAssetHash: DiagnosticsHash.truncatedSHA256("ABC123/L0/001"),
            firstAssetID: "ABC123/L0/001")
        let taipeiCluster = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 25.03, longitude: 121.56), date: day(2),
            countryCode: "TW", subdivisionKey: nil,
            source: .photoCluster, clusterGridKey: "2781,13506", photoCount: 3,
            firstAssetHash: DiagnosticsHash.truncatedSHA256("XYZ999/L0/001"),
            firstAssetID: "XYZ999/L0/001")

        let trace = RouteTraceBuilder.build(
            stops: bouncingStops, places: [au, tw],
            points: [sydneyCluster, taipeiCluster], appBuild: "test")

        XCTAssertEqual(trace.stopCount, 3)
        XCTAssertEqual(trace.stops[0].entry?.source, "photoCluster")
        XCTAssertEqual(trace.stops[0].entry?.gridKey, "-3766,16801")
        XCTAssertEqual(trace.stops[0].entry?.photoCount, 14)
        XCTAssertEqual(trace.stops[0].entry?.assetID, "ABC123/L0/001")
        XCTAssertEqual(trace.stops[0].placeVisitedDate, day(0))
        XCTAssertEqual(trace.stops[0].dateSource, "visitedDate")
        XCTAssertEqual(trace.reversals.count, 1)
        // Flagged evidence: the AU stop's candidates include its entry point.
        let auCandidates = trace.flaggedPoints.filter { $0.stopIndex == 0 }
        XCTAssertEqual(auCandidates.count, 1)
        XCTAssertTrue(auCandidates[0].isEntryPoint)
    }

    func testAnonymizedProjectionStripsAssetIDsAndRoundsCoordinates() {
        let cluster = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: -33.8688, longitude: 151.2093), date: day(0),
            countryCode: "AU", subdivisionKey: nil,
            source: .photoCluster, clusterGridKey: "g", photoCount: 1,
            firstAssetHash: "deadbeefcafebabe", firstAssetID: "SECRET-ID/L0/001")
        let stops = [stop("AU", day: 0, lat: -33.8688, lon: 151.2093)]
        let trace = RouteTraceBuilder.build(stops: stops, places: [], points: [cluster], appBuild: "test")

        let anon = trace.anonymized()
        XCTAssertNil(anon.stops[0].entry?.assetID)
        XCTAssertEqual(anon.stops[0].entry?.assetHash, "deadbeefcafebabe")
        XCTAssertEqual(anon.stops[0].latitude ?? 0, -33.869, accuracy: 0.0001)
        XCTAssertEqual(anon.stops[0].longitude ?? 0, 151.209, accuracy: 0.0001)

        let json = trace.uploadJSON()
        XCTAssertFalse(json.contains("SECRET-ID"), "upload payload must never carry a full asset identifier")
        XCTAssertFalse(json.contains("151.2093"), "upload payload must not carry full-precision coordinates")
    }

    func testTraceIDIsStableForSameRoute() {
        let a = RouteTraceBuilder.build(stops: bouncingStops, places: [], points: [], appBuild: "1")
        let b = RouteTraceBuilder.build(stops: bouncingStops, places: [], points: [], appBuild: "2")
        XCTAssertEqual(a.traceID, b.traceID, "same route, same id: the upload throttle keys on it")
    }
}
