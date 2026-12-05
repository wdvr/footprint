import CoreLocation
import XCTest

@testable import Footprint

@MainActor
final class TimelinePlaybackTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_600_000_000)

    private func stop(_ code: String, day: Int, type: VisitedPlace.RegionType = .country, country: String? = nil,
                      at point: GeoPoint? = nil) -> TimelineStop {
        TimelineStop(id: "\(type.rawValue):\(code)", date: t0.addingTimeInterval(Double(day) * 86_400),
                     regionType: type.rawValue, regionCode: code, regionName: code,
                     countryCode: country ?? code, coordinate: point)
    }

    private func stops(_ count: Int) -> [TimelineStop] {
        (0..<count).map { stop("C\($0)", day: $0, at: GeoPoint(latitude: 0, longitude: Double($0))) }
    }

    /// Plays at 30 frames a second, like the view, for `seconds`.
    private func play(_ playback: inout TimelinePlayback, seconds: Double, speed: Double = 1) {
        for _ in 0..<Int(seconds * 30) { playback.advance(by: 1.0 / 30, speed: speed) }
    }

    // MARK: - Playback

    /// The shipped player kept an integer index and dropped each tick's fractional advance, so with
    /// fewer than 360 places it never got past the first one.
    func testPlayReachesTheEndWithFewPlaces() {
        var playback = TimelinePlayback(stops: stops(20))
        play(&playback, seconds: 4)
        XCTAssertGreaterThan(playback.revealedCount, 1)
        play(&playback, seconds: playback.duration)
        XCTAssertTrue(playback.isAtEnd)
        XCTAssertEqual(playback.revealedCount, 20)
        XCTAssertEqual(playback.progress, 1, accuracy: 1e-9)
    }

    func testEveryFrameMovesForward() {
        var playback = TimelinePlayback(stops: stops(3))
        var last = playback.progress
        for _ in 0..<30 {
            playback.advance(by: 1.0 / 30)
            XCTAssertGreaterThan(playback.progress, last)
            last = playback.progress
        }
    }

    func testSpeedShortensPlayback() {
        var playback = TimelinePlayback(stops: stops(20))
        play(&playback, seconds: playback.duration / 4 + 0.1, speed: 4)
        XCTAssertTrue(playback.isAtEnd)
    }

    func testDurationIsBounded() {
        // The pacing model v2 (PlaybackPacing): a dwell per stop plus a transit with
        // saturating gap and distance terms, the whole movie clamped to 8...240 s.
        // Ten daily stops form one trip cluster, so each dwell doubles.
        XCTAssertEqual(TimelinePlayback(stops: stops(2)).duration, 8, accuracy: 0.001)
        let ten = TimelinePlayback(stops: stops(10))
        XCTAssertEqual(ten.duration, ten.pacing.totalDuration, accuracy: 0.001)
        XCTAssertEqual(ten.duration, 19.1, accuracy: 0.5)
        XCTAssertEqual(TimelinePlayback(stops: stops(500)).duration, 240, accuracy: 0.001)
    }

    func testSeekRewindAndSkip() {
        var playback = TimelinePlayback(stops: stops(4))
        XCTAssertEqual(playback.revealedCount, 0)
        playback.seek(toProgress: 0.5)
        XCTAssertEqual(playback.revealedCount, 2)
        playback.seek(toProgress: 1)
        XCTAssertTrue(playback.isAtEnd)
        playback.rewind()
        XCTAssertEqual(playback.revealedCount, 0)
        XCTAssertTrue(playback.journeyPath.isEmpty)
        playback.skipToEnd()
        XCTAssertEqual(playback.revealedCount, 4)
    }

    func testEmptyTimelineDoesNothing() {
        var playback = TimelinePlayback(stops: [])
        playback.advance(by: 10)
        playback.seek(toProgress: 1)
        XCTAssertEqual(playback.revealedCount, 0)
        XCTAssertFalse(playback.isAtEnd)
        XCTAssertTrue(playback.journeyPath.isEmpty)
    }

    // MARK: - Journey line

    func testJourneyLineFliesTowardTheNextPlace() {
        let a = GeoPoint(latitude: 0, longitude: 0), b = GeoPoint(latitude: 0, longitude: 10)
        var playback = TimelinePlayback(stops: [stop("A", day: 0, at: a), stop("B", day: 1, at: b)])
        playback.seek(toProgress: 0.75)  // A shown, halfway through the leg to B
        let path = playback.journeyPath
        XCTAssertEqual(path.count, 2)
        XCTAssertEqual(path[0], a)
        // Pacing v2: the first share of the leg is the dwell on A, so halfway through
        // the leg the head has only covered about a fifth of the way to B.
        XCTAssertEqual(path[1].longitude, 2.17, accuracy: 0.05)
        playback.skipToEnd()
        XCTAssertEqual(playback.journeyPath, [a, b])
    }

    func testJourneyTrailSettlesAndTipFlies() {
        // The map draws the trail and the moving leg as separate overlays, so the trail
        // must contain only settled stops while the tip carries the in-flight head.
        let a = GeoPoint(latitude: 0, longitude: 0)
        let b = GeoPoint(latitude: 0, longitude: 10)
        var playback = TimelinePlayback(stops: [stop("A", day: 0, at: a), stop("B", day: 1, at: b)])
        playback.seek(toProgress: 0.75)
        XCTAssertEqual(playback.journeyTrail, [a])
        XCTAssertEqual(playback.journeyTip?.longitude ?? -1, 2.17, accuracy: 0.05)
        playback.skipToEnd()
        XCTAssertEqual(playback.journeyTrail, [a, b])
        XCTAssertEqual(playback.journeyTip, b)
    }

    func testJourneyLineSkipsPlacesWithoutALocationAndRepeats() {
        let a = GeoPoint(latitude: 10, longitude: 10)
        var playback = TimelinePlayback(stops: [stop("A", day: 0, at: a), stop("B", day: 1), stop("C", day: 2, at: a)])
        playback.skipToEnd()
        XCTAssertEqual(playback.journeyPath, [a])
    }

    func testGreatCircleCrossesTheAntimeridianTheShortWay() {
        let mid = GeoPoint(latitude: 0, longitude: 170).interpolated(to: GeoPoint(latitude: 0, longitude: -170), fraction: 0.5)
        XCTAssertEqual(abs(mid.longitude), 180, accuracy: 0.01)
        let start = GeoPoint(latitude: 51.5, longitude: -0.1)
        XCTAssertEqual(start.interpolated(to: GeoPoint(latitude: 40.7, longitude: -74), fraction: 0), start)
    }

    func testInteriorPointWhenTheBoxMiddleIsOutside() {
        // A "C": the bounding-box middle (5, 5) is in the gap.
        let ring = [(0, 0), (0, 10), (10, 10), (10, 8), (2, 8), (2, 2), (10, 2), (10, 0)]
            .map { GeoPoint(latitude: Double($0.0), longitude: Double($0.1)) }
        guard let point = GeoPoint.interiorPoint(of: ring) else { return XCTFail("no interior point") }
        XCTAssertTrue(GeoPoint.contains(point, in: ring))
    }

    // MARK: - Entry points (feedback round, Nov 28 2026: country centers removed)

    /// The old test here pinned RegionCenters: every stop planted at its
    /// region's interior point. The owner removed that behaviour outright
    /// ("Drop center of country at all, never go there unless user went
    /// there"), so the pins below cover the replacement: a stop's coordinate
    /// is a real first-entered place in its region, and regions without a
    /// located point get no coordinate at all.
    func testEntryPointsLandInsideTheirCountry() {
        let capitals: [String: GeoPoint] = [
            "NO": GeoPoint(latitude: 59.9139, longitude: 10.7522),
            "VN": GeoPoint(latitude: 21.0278, longitude: 105.8342),
            "HR": GeoPoint(latitude: 45.8150, longitude: 15.9819),
            "FR": GeoPoint(latitude: 48.8566, longitude: 2.3522),
            "US": GeoPoint(latitude: 40.7128, longitude: -74.0060),
            "CL": GeoPoint(latitude: -33.4489, longitude: -70.6693),
            "IT": GeoPoint(latitude: 41.9028, longitude: 12.4964),
        ]
        let codes = Array(capitals.keys).sorted()
        let stops = codes.enumerated().map { stop($1, day: $0) }
        let points = codes.enumerated().map {
            AttributedVisitPoint(coordinate: capitals[$1]!, date: t0, countryCode: $1, subdivisionKey: nil)
        }
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        GeoLocationMatcher.shared.loadBoundariesIfNeeded()
        for (index, code) in codes.enumerated() {
            XCTAssertEqual(planted[index].coordinate, capitals[code], code)
            guard let point = planted[index].coordinate else { continue }
            let match = GeoLocationMatcher.shared.matchCoordinate(
                CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
            XCTAssertEqual(match?.countryCode, code, code)
        }
    }

    func testSubdivisionEntryPointsAreTheirOwnPlaces() {
        let berlin = GeoPoint(latitude: 52.5200, longitude: 13.4050)
        let munich = GeoPoint(latitude: 48.1351, longitude: 11.5820)
        let stops = [stop("DE", day: 0), stop("BE", day: 1, type: .germanState, country: "DE"),
                     stop("BY", day: 2, type: .germanState, country: "DE")]
        let points = [
            AttributedVisitPoint(coordinate: berlin, date: t0, countryCode: "DE", subdivisionKey: "DE-BE"),
            AttributedVisitPoint(coordinate: munich, date: t0.addingTimeInterval(86_400),
                                 countryCode: "DE", subdivisionKey: "DE-BY"),
        ]
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        XCTAssertEqual(planted[0].coordinate, berlin, "Germany's first entry is the earliest German point")
        XCTAssertEqual(planted[1].coordinate, berlin)
        XCTAssertEqual(planted[2].coordinate, munich)
        XCTAssertNotEqual(planted[1].coordinate, planted[2].coordinate)
    }

    func testSubdivisionsWithoutLocatedPointsGetNoCoordinate() {
        // The old behaviour planted Hessen / Veracruz / Estado de Mexico at
        // points listed in world_states.json (computed stand-ins). Those are
        // not places the user went: with no located point, the stop gets no
        // coordinate, never a listed center.
        let stops = [stop("DE", day: 0), stop("HE", day: 1, type: .germanState, country: "DE"),
                     stop("MX", day: 2), stop("VER", day: 3, type: .mexicanState, country: "MX"),
                     stop("MEX", day: 4, type: .mexicanState, country: "MX")]
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: [], rings: RegionRings())
        for stop in planted {
            XCTAssertNil(stop.coordinate, stop.id)
        }
    }

    // MARK: - Route resolution (Dec 1 2026: undated rows teleported to the end)

    private func iso(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string)!
    }

    /// The owner's trace, rebuilt: places with no visitedDate, all marked
    /// in one import instant (2026-03-16T03:06:51Z), used to play at that
    /// instant in a row at the end of the route. Taiwan and Delaware had
    /// dated photo evidence the old dating ignored (Taiwan's cluster is
    /// even filed under the CN-TW code dialect, so only containment finds
    /// it); Greece, Montenegro and Kansas had no located evidence at all.
    func testUndatedImportBatchDoesNotPlayAtTheEnd() {
        let markedAt = iso("2026-03-16T03:06:51Z")
        let places = [
            VisitedPlace(regionType: .country, regionCode: "GB", regionName: "United Kingdom",
                         visitedDate: iso("2025-07-10T09:19:35Z"), markedAt: iso("2025-07-10T09:19:35Z")),
            VisitedPlace(regionType: .country, regionCode: "GR", regionName: "Greece", markedAt: markedAt),
            VisitedPlace(regionType: .country, regionCode: "ME", regionName: "Montenegro", markedAt: markedAt),
            VisitedPlace(regionType: .usState, regionCode: "KS", regionName: "Kansas", markedAt: markedAt),
            VisitedPlace(regionType: .country, regionCode: "TW", regionName: "Taiwan", markedAt: markedAt),
            VisitedPlace(regionType: .usState, regionCode: "DE", regionName: "Delaware", markedAt: markedAt),
        ]
        let taipei = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 25.0339, longitude: 121.5653),
            date: iso("2015-10-24T00:18:44Z"), countryCode: "CN-TW", subdivisionKey: nil,
            source: .photoCluster, clusterGridKey: "2781,13507", photoCount: 4)
        let delawarePhoto = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 39.6947, longitude: -75.5383),
            date: iso("2020-08-01T21:45:49Z"), countryCode: "US", subdivisionKey: nil,
            source: .photoCluster, clusterGridKey: "4410,-8394", photoCount: 1)
        var rings = RegionRings()
        rings.countries["TW"] = [[
            GeoPoint(latitude: 24.5, longitude: 121.0), GeoPoint(latitude: 24.5, longitude: 122.0),
            GeoPoint(latitude: 25.5, longitude: 122.0), GeoPoint(latitude: 25.5, longitude: 121.0),
        ]]
        rings.subdivisions["US-DE"] = [[
            GeoPoint(latitude: 39.0, longitude: -76.0), GeoPoint(latitude: 39.0, longitude: -75.0),
            GeoPoint(latitude: 40.0, longitude: -75.0), GeoPoint(latitude: 40.0, longitude: -76.0),
        ]]

        let resolved = RegionEntryPoints.resolveRoute(
            to: TimelineStop.stops(from: places), points: [taipei, delawarePhoto], rings: rings)

        // Taiwan takes its photo's 2015 date, Delaware its photo's 2020
        // date, GB keeps its recorded date; the unevidenced batch is gone
        // and nothing plays at the shared markedAt instant.
        XCTAssertEqual(resolved.map(\.id), ["country:TW", "us_state:DE", "country:GB"])
        XCTAssertEqual(resolved[0].date, iso("2015-10-24T00:18:44Z"))
        XCTAssertEqual(resolved[0].dateSource, .entryPoint)
        XCTAssertEqual(resolved[0].coordinate, taipei.coordinate)
        XCTAssertEqual(resolved[1].date, iso("2020-08-01T21:45:49Z"))
        XCTAssertEqual(resolved[1].dateSource, .entryPoint)
        XCTAssertEqual(resolved[1].coordinate, delawarePhoto.coordinate)
        XCTAssertEqual(resolved[2].dateSource, .visitedDate)
        XCTAssertNil(resolved[2].coordinate, "a dated stop with no located point still plays, unlocated")
        XCTAssertFalse(resolved.contains { $0.date == markedAt })
    }

    /// An undated place whose only evidence carries no date either has
    /// no defensible position in time: it does not play.
    func testUndatedPlaceWithOnlyUndatedEvidenceDoesNotPlay() {
        let place = VisitedPlace(regionType: .country, regionCode: "GR", regionName: "Greece",
                                 markedAt: iso("2026-03-16T03:06:51Z"))
        let undatedPoint = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 37.98, longitude: 23.72), date: .distantPast,
            countryCode: "GR", subdivisionKey: nil, source: .photoCluster)
        let resolved = RegionEntryPoints.resolveRoute(
            to: TimelineStop.stops(from: [place]), points: [undatedPoint], rings: RegionRings())
        XCTAssertTrue(resolved.isEmpty)
    }

    /// Resolution only repairs undated stops: a recorded first-visit
    /// date stands even with no located evidence, and is never
    /// overridden by earlier point evidence.
    func testDatedStopsAreNeverRedatedOrDropped() {
        let france = VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France",
                                  visitedDate: iso("2019-05-01T12:00:00Z"),
                                  markedAt: iso("2026-03-16T03:06:51Z"))
        let japan = VisitedPlace(regionType: .country, regionCode: "JP", regionName: "Japan",
                                 visitedDate: iso("2019-06-15T12:00:00Z"),
                                 markedAt: iso("2026-03-16T03:06:51Z"))
        let tokyo = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 35.68, longitude: 139.69),
            date: iso("2018-04-01T00:00:00Z"), countryCode: "JP", subdivisionKey: nil,
            source: .photoCluster)
        let resolved = RegionEntryPoints.resolveRoute(
            to: TimelineStop.stops(from: [france, japan]), points: [tokyo], rings: RegionRings())
        XCTAssertEqual(resolved.map(\.id), ["country:FR", "country:JP"])
        XCTAssertEqual(resolved[0].date, iso("2019-05-01T12:00:00Z"))
        XCTAssertEqual(resolved[0].dateSource, .visitedDate)
        XCTAssertNil(resolved[0].coordinate)
        XCTAssertEqual(resolved[1].date, iso("2019-06-15T12:00:00Z"))
        XCTAssertEqual(resolved[1].dateSource, .visitedDate)
        XCTAssertEqual(resolved[1].coordinate, tokyo.coordinate)
    }

    // MARK: - Stops

    func testStopsAreVisitedPlacesInDateOrder() {
        let places = [
            VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France", visitedDate: t0.addingTimeInterval(86_400)),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California", visitedDate: t0),
            VisitedPlace(regionType: .country, regionCode: "JP", regionName: "Japan", status: .bucketList, visitedDate: t0),
            VisitedPlace(regionType: .country, regionCode: "DE", regionName: "Germany", visitedDate: t0, isDeleted: true),
            VisitedPlace(regionType: .usCounty, regionCode: "06075", regionName: "San Francisco County", visitedDate: t0),
            VisitedPlace(regionType: .country, regionCode: "IT", regionName: "Italy", markedAt: t0.addingTimeInterval(2 * 86_400)),
        ]
        let stops = TimelineStop.stops(from: places)
        XCTAssertEqual(stops.map(\.regionCode), ["CA", "FR", "IT"])
        XCTAssertEqual(stops.map(\.countryCode), ["US", "FR", "IT"])
    }

    /// City-layer and named-region rows are not countries or subdivisions: they never become
    /// stops (a Quebec City row must not play next to the Quebec province row).
    func testCityAndRegionPlacesAreNotStops() {
        let places = [
            VisitedPlace(regionType: .canadianProvince, regionCode: "QC", regionName: "Quebec", visitedDate: t0),
            VisitedPlace(regionType: .city, regionCode: "gn:6325494", regionName: "Québec", visitedDate: t0),
            VisitedPlace(regionType: .region, regionCode: "us-bay-area", regionName: "Bay Area", visitedDate: t0),
        ]
        let stops = TimelineStop.stops(from: places)
        XCTAssertEqual(stops.map(\.id), ["canadian_province:QC"])
    }

    func testVisibleStateCodes() {
        var playback = TimelinePlayback(stops: [
            stop("CA", day: 0, type: .usState, country: "US"),
            stop("BE", day: 1),
            stop("FR", day: 2),
        ])
        playback.skipToEnd()
        let codes = playback.visibleStateCodes(tracksStates: { $0 == "FR" }, subdivisions: { $0 == "BE" ? ["VAN", "WBR"] : ["IDF"] })
        XCTAssertEqual(codes, ["US-CA", "BE-VAN", "BE-WBR"])
        XCTAssertEqual(playback.visibleCountryCodes, ["BE", "FR"])
    }

    // MARK: - Landmarks

    private func visitPoint(_ latitude: Double, _ longitude: Double, day: Int) -> VisitPoint {
        VisitPoint(coordinate: GeoPoint(latitude: latitude, longitude: longitude),
                   date: t0.addingTimeInterval(Double(day) * 86_400))
    }

    func testLandmarksAppearWithTheirPlace() {
        var playback = TimelinePlayback(stops: [stop("FR", day: 0), stop("US", day: 1)])
        playback.visitPoints = [visitPoint(48.8584, 2.2945, day: 0),
                                visitPoint(40.6892, -74.0445, day: 1),
                                visitPoint(37.8080, -122.4750, day: 1)]
        XCTAssertTrue(playback.visibleLandmarks().isEmpty)
        playback.seek(toProgress: 0.5)
        // The day-0 point sits on the Eiffel Tower, so the Paris landmarks it
        // earns (15 km rule) appear with the FR stop; the US landmarks wait.
        let halfway = playback.visibleLandmarks()
        XCTAssertTrue(halfway.map(\.id).contains("eiffel"))
        XCTAssertTrue(halfway.allSatisfy { $0.countryCode == "FR" })
        playback.skipToEnd()
        XCTAssertTrue(Set(playback.visibleLandmarks().map(\.id)).isSuperset(of: ["eiffel", "liberty", "goldengate"]))
    }

    /// The owner's case (Nov 28 2026): a trip to France that never came near Paris
    /// earns no Eiffel Tower. Region membership alone earns nothing.
    func testFranceWithoutParisEarnsNoEiffelTower() {
        var playback = TimelinePlayback(stops: [stop("FR", day: 0),
                                                stop("PAC", day: 0, type: .frenchRegion, country: "FR")])
        // Avignon, in the Vaucluse: a real recorded visit to France, ~580 km from the tower.
        playback.visitPoints = [visitPoint(43.9493, 4.8055, day: 0)]
        playback.skipToEnd()
        // No Eiffel Tower (the point of the test). Since stage 2 the
        // Avignon landmark itself is in the catalog and IS earned by this
        // visit, so the visible set is no longer empty.
        let ids = Set(playback.visibleLandmarks().map(\.id))
        XCTAssertFalse(ids.contains("eiffel"))
        XCTAssertTrue(ids.contains("historiccentreofavignonpapalpa"))
    }

    func testLandmarkEarningRadiusIsAbout15Km() {
        let eiffel = Landmark.catalog.first { $0.id == "eiffel" }!
        XCTAssertEqual(Landmark.earningRadiusMeters, 15_000)
        // ~10 km north of the tower earns it; ~20 km away does not.
        XCTAssertNotNil(eiffel.earnedDate(among: [visitPoint(48.9484, 2.2945, day: 0)]))
        XCTAssertNil(eiffel.earnedDate(among: [visitPoint(49.0384, 2.2945, day: 0)]))
        // The earliest close visit is the earning date.
        XCTAssertEqual(eiffel.earnedDate(among: [visitPoint(48.8584, 2.2945, day: 5),
                                                  visitPoint(48.8600, 2.2945, day: 2)]),
                       t0.addingTimeInterval(2 * 86_400))
    }

    func testStateLandmarksWaitForTheirStateWhenStatesAreTracked() {
        var playback = TimelinePlayback(stops: [stop("US", day: 0), stop("CA", day: 1, type: .usState, country: "US")])
        playback.visitPoints = [visitPoint(37.8080, -122.4750, day: 1)]
        playback.seek(toProgress: 0.5)
        XCTAssertTrue(playback.visibleLandmarks().isEmpty)
        playback.skipToEnd()
        let ids = Set(playback.visibleLandmarks().map(\.id))
        XCTAssertTrue(ids.contains("goldengate"))
        XCTAssertFalse(ids.contains("liberty"))
    }

    /// An earned landmark appears when playback reaches the trip that earned it,
    /// not when its country first appears for another reason.
    func testLandmarkAppearsWhenTheEarningTripPlays() {
        var playback = TimelinePlayback(stops: [stop("FR", day: 0),
                                                stop("IDF", day: 10, type: .frenchRegion, country: "FR")])
        playback.visitPoints = [visitPoint(43.9493, 4.8055, day: 0),
                                visitPoint(48.8584, 2.2945, day: 10)]
        playback.seek(toProgress: 0.5)
        // The Paris landmarks must not show yet (the Avignon landmark,
        // earned by the day-0 visit and in the catalog since stage 2,
        // legitimately does).
        XCTAssertFalse(playback.visibleLandmarks().map(\.id).contains("eiffel"))
        playback.skipToEnd()
        // The Paris point earns the Paris cluster, not only the tower; what
        // matters here is that none of it showed before the earning trip.
        let shown = playback.visibleLandmarks()
        XCTAssertTrue(shown.map(\.id).contains("eiffel"))
        XCTAssertTrue(shown.allSatisfy { $0.countryCode == "FR" })
    }

    func testLandmarksNeverVanishAsLaterStopsAppear() {
        var playback = TimelinePlayback(stops: [stop("US", day: 0), stop("FR", day: 1),
                                                stop("CA", day: 2, type: .usState, country: "US")])
        playback.visitPoints = [visitPoint(48.8584, 2.2945, day: 1),
                                visitPoint(37.8080, -122.4750, day: 2)]
        var shown = Set<String>()
        for step in 0...30 {
            playback.seek(toProgress: Double(step) / 30)
            let now = Set(playback.visibleLandmarks().map(\.id))
            XCTAssertTrue(now.isSuperset(of: shown), "step \(step)")
            shown = now
        }
        // Monotonicity above is the property; the final set must at least
        // contain the two landmarks the fixture points sit on (the Paris
        // point also earns the rest of the Paris cluster since stage 1).
        XCTAssertTrue(shown.isSuperset(of: ["eiffel", "goldengate"]))
    }

    func testLandmarkCatalogIsValid() {
        let catalog = Landmark.catalog
        XCTAssertEqual(Set(catalog.map(\.id)).count, catalog.count)
        // The catalog grew materially past the original 32 (owner, Nov 28 2026:
        // a tiered system of landmarks per country, state and city).
        XCTAssertGreaterThanOrEqual(catalog.count, 60)
        for tier in [Landmark.Tier.country, .subdivision, .city] {
            XCTAssertTrue(catalog.contains { $0.tier == tier }, "no landmark at tier \(tier)")
        }
        let countries = Set(GeographicData.countries.map(\.id))
        GeoLocationMatcher.shared.loadBoundariesIfNeeded()
        for landmark in catalog {
            XCTAssertTrue(countries.contains(landmark.countryCode), landmark.id)
            if landmark.tier == .city {
                XCTAssertNotNil(landmark.cityName, landmark.id)
            }
            if let sub = landmark.subdivisionCode {
                XCTAssertTrue(GeographicData.states(for: landmark.countryCode).contains { $0.id == sub }, landmark.id)
            }
            let match = GeoLocationMatcher.shared.matchCoordinateWithTolerance(
                CLLocationCoordinate2D(latitude: landmark.coordinate.latitude, longitude: landmark.coordinate.longitude),
                toleranceMeters: 3_000
            )
            let code: String? = match?.countryCode == "CN-TW" ? "TW" : match?.countryCode
            XCTAssertEqual(code, landmark.countryCode, landmark.id)
        }
    }

    func testEveryLandmarkStyleRenders() {
        for style in Landmark.Style.allCases {
            XCTAssertNotNil(LandmarkAnnotationView.image(for: style), style.rawValue)
        }
    }

    func testGeoPointDistance() {
        let paris = GeoPoint(latitude: 48.8566, longitude: 2.3522)
        let london = GeoPoint(latitude: 51.5074, longitude: -0.1278)
        XCTAssertEqual(paris.distanceMeters(to: london), 343_000, accuracy: 6_000)
        XCTAssertEqual(paris.distanceMeters(to: paris), 0, accuracy: 0.001)
    }

    // MARK: - Movie overlays (from #130)

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testDuplicatePlacesPlayOnceAtTheirEarliestVisit() {
        let places = [
            VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France", visitedDate: t0.addingTimeInterval(20 * 86_400)),
            VisitedPlace(regionType: .country, regionCode: "BE", regionName: "Belgium", visitedDate: t0.addingTimeInterval(5 * 86_400)),
            VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France", visitedDate: t0.addingTimeInterval(2 * 86_400)),
        ]
        let stops = TimelineStop.stops(from: places)
        XCTAssertEqual(stops.map(\.regionCode), ["FR", "BE"])
        XCTAssertEqual(stops.first?.date, t0.addingTimeInterval(2 * 86_400))
    }

    func testSameDateTiesAreOrderedDeterministically() {
        let nl = VisitedPlace(regionType: .country, regionCode: "NL", regionName: "Netherlands", visitedDate: t0)
        let be = VisitedPlace(regionType: .country, regionCode: "BE", regionName: "Belgium", visitedDate: t0)
        XCTAssertEqual(TimelineStop.stops(from: [nl, be]).map(\.id), TimelineStop.stops(from: [be, nl]).map(\.id))
    }

    func testSingleVisitPlaysFromAnEmptyMap() {
        var playback = TimelinePlayback(stops: [stop("BE", day: 0)])
        XCTAssertEqual(playback.revealedCount, 0)
        XCTAssertNil(playback.latestStop)
        play(&playback, seconds: playback.duration)
        XCTAssertTrue(playback.isAtEnd)
        XCTAssertEqual(playback.revealedCount, 1)
    }

    func testDateReadoutAdvancesMonotonically() {
        var playback = TimelinePlayback(stops: stops(12))
        var last = Date.distantPast
        while !playback.isAtEnd {
            playback.advance(by: 1.0 / 30)
            if let date = playback.latestStop?.date {
                XCTAssertGreaterThanOrEqual(date, last)
                last = date
            }
        }
    }

    func testOutOfRangeSeekIsClamped() {
        var playback = TimelinePlayback(stops: stops(4))
        playback.seek(toProgress: 2)
        XCTAssertTrue(playback.isAtEnd)
        playback.seek(toProgress: -1)
        XCTAssertEqual(playback.revealedCount, 0)
        playback.seek(toProgress: 0.5)
        playback.seek(toProgress: .nan)
        XCTAssertEqual(playback.progress, 0.5, accuracy: 1e-9)
    }

    func testNegativeAdvanceStopsAtStart() {
        var playback = TimelinePlayback(stops: stops(4))
        playback.advance(by: -100)
        XCTAssertEqual(playback.progress, 0, accuracy: 1e-9)
        XCTAssertEqual(playback.revealedCount, 0)
        XCTAssertTrue(playback.revealedStops.isEmpty)
    }

    func testCountryCountIgnoresSubdivisions() {
        var playback = TimelinePlayback(stops: [
            stop("US", day: 0),
            stop("CA", day: 1, type: .usState, country: "US"),
            stop("NY", day: 2, type: .usState, country: "US"),
            stop("MX", day: 3),
        ])
        XCTAssertEqual(playback.countryCount, 0)
        playback.seek(toProgress: 0.75)
        XCTAssertEqual(playback.revealedStops.map(\.regionCode), ["US", "CA", "NY"])
        XCTAssertEqual(playback.countryCount, 1)
        playback.skipToEnd()
        XCTAssertEqual(playback.countryCount, 2)
    }

    func testRecentArrivalsWindow() {
        var playback = TimelinePlayback(stops: stops(5))
        XCTAssertTrue(playback.recentStops(window: 2).isEmpty)

        // Position 3.5: stop 3 appeared half a stop ago, stop 2 one and a half, stop 1 is gone.
        playback.seek(toProgress: 4.5 / 5)
        let recent = playback.recentStops(window: 2)
        XCTAssertEqual(recent.map(\.stop.regionCode), ["C3", "C2"])
        XCTAssertEqual(recent[0].age, 0.25, accuracy: 1e-9)
        XCTAssertEqual(recent[1].age, 0.75, accuracy: 1e-9)

        playback.skipToEnd()
        XCTAssertEqual(playback.recentStops(window: 3).first?.age, 0)
        XCTAssertEqual(playback.recentStops(window: 3, limit: 1).map(\.stop.regionCode), ["C4"])
        XCTAssertTrue(playback.recentStops(window: 0).isEmpty)
    }

    func testHalfSpeedTakesTwiceAsLong() {
        var normal = TimelinePlayback(stops: stops(10))
        var half = normal
        play(&normal, seconds: 2)
        play(&half, seconds: 4, speed: PlaybackSpeed.half.rawValue)
        XCTAssertEqual(half.progress, normal.progress, accuracy: 1e-6)
    }

    func testYearMarkersFallOnTheFirstPlaceOfEachYear() {
        // t0 is 2020-09-13; days 0, 200, 300, 800 fall in 2020, 2021, 2021, 2022.
        var playback = TimelinePlayback(stops: [
            stop("BE", day: 0), stop("NL", day: 200), stop("DE", day: 300), stop("FR", day: 800),
        ])
        let markers = playback.yearMarkers(calendar: utc)
        XCTAssertEqual(markers.map(\.year), [2021, 2022])
        XCTAssertEqual(markers.map(\.progress), markers.map(\.progress).sorted())
        for marker in markers {
            playback.seek(toProgress: marker.progress + 1e-9)
            XCTAssertEqual(playback.latestStop.map { utc.component(.year, from: $0.date) }, marker.year)
        }
        XCTAssertTrue(TimelinePlayback(stops: [stop("BE", day: 0)]).yearMarkers(calendar: utc).isEmpty)
    }

    func testSpeedCyclesThroughAllOptions() {
        XCTAssertEqual(PlaybackSpeed.half.next, .normal)
        XCTAssertEqual(PlaybackSpeed.quadruple.next, .half)
        XCTAssertEqual(PlaybackSpeed.allCases.map(\.rawValue), [0.5, 1, 2, 4])
    }
    // MARK: - Journey camera

    func testJourneyCameraStartsAtTheFirstStop() {
        let first = GeoPoint(latitude: 52.09, longitude: 5.12)
        let camera = JourneyCameraPlanner.camera(for: [first])
        XCTAssertEqual(camera?.center, first, "the movie opens on the first stop, not on 0,0")
        XCTAssertEqual(camera?.latitudeDelta, JourneyCameraPlanner.minimumSpan)
        XCTAssertNil(JourneyCameraPlanner.camera(for: []))
    }

    func testJourneyCameraFollowsSuccessiveStops() {
        let stops = [
            GeoPoint(latitude: 35.69, longitude: 51.42),
            GeoPoint(latitude: 48.85, longitude: 2.29),
            GeoPoint(latitude: 40.71, longitude: -74.01),
        ]
        for count in 1...stops.count {
            let camera = JourneyCameraPlanner.camera(for: Array(stops.prefix(count)))
            XCTAssertEqual(camera?.center, stops[count - 1],
                           "prefix \(count) is centered on its last stop")
        }
    }

    func testJourneyCameraFramesTheLegJustTravelled() {
        // Reykjavik -> Vancouver: a long leg widens the frame to hold it, but the camera
        // still sits on the destination stop, not on the mid-Atlantic.
        let camera = JourneyCameraPlanner.camera(for: [
            GeoPoint(latitude: 64.15, longitude: -21.94),
            GeoPoint(latitude: 49.28, longitude: -123.12),
        ])
        XCTAssertEqual(camera?.center, GeoPoint(latitude: 49.28, longitude: -123.12))
        XCTAssertGreaterThan(camera?.longitudeDelta ?? 0, 100)
        XCTAssertLessThan(camera?.longitudeDelta ?? 999, 360)
    }

    func testJourneyCameraCrossesTheAntimeridianTheShortWay() {
        // Fiji -> Samoa is ~11 degrees of longitude the short way, not ~349.
        let camera = JourneyCameraPlanner.camera(for: [
            GeoPoint(latitude: -17.61, longitude: 177.44),
            GeoPoint(latitude: -13.83, longitude: -171.77),
        ])
        XCTAssertEqual(camera?.center, GeoPoint(latitude: -13.83, longitude: -171.77))
        XCTAssertLessThan(camera?.longitudeDelta ?? 999, 60)
    }

    func testJourneyCameraEasesTowardTheTarget() {
        let start = JourneyCamera(center: GeoPoint(latitude: 52.09, longitude: 5.12),
                                  latitudeDelta: 10, longitudeDelta: 10)
        let target = JourneyCamera(center: GeoPoint(latitude: 40.71, longitude: -74.01),
                                   latitudeDelta: 60, longitudeDelta: 120)
        let stepped = start.eased(toward: target, factor: 0.3)
        XCTAssertGreaterThan(stepped.center.latitude, target.center.latitude)
        XCTAssertLessThan(stepped.center.latitude, start.center.latitude)
        XCTAssertGreaterThan(stepped.longitudeDelta, start.longitudeDelta)
        XCTAssertLessThan(stepped.longitudeDelta, target.longitudeDelta)
        let arrived = start.eased(toward: target, factor: 1)
        XCTAssertEqual(arrived.center.latitude, target.center.latitude, accuracy: 1e-9)
        XCTAssertEqual(arrived.center.longitude, target.center.longitude, accuracy: 1e-9)
        XCTAssertEqual(arrived.latitudeDelta, target.latitudeDelta, accuracy: 1e-9)
        XCTAssertEqual(arrived.longitudeDelta, target.longitudeDelta, accuracy: 1e-9)
    }

    // MARK: - Journey route (Dec 1 2026: the route is the points, bucketed)

    private func cluster(_ lat: Double, _ lon: Double, _ date: String,
                         country: String? = nil, subdivision: String? = nil) -> AttributedVisitPoint {
        AttributedVisitPoint(
            coordinate: GeoPoint(latitude: lat, longitude: lon), date: iso(date),
            countryCode: country, subdivisionKey: subdivision, source: .photoCluster,
            clusterGridKey: "\(lat),\(lon)", photoCount: 3)
    }

    /// The owner's 2011 Australia trip: Perth, then the Port Hedland
    /// area twice over eleven days, with a Karijini-side cluster between
    /// the Hedland stays. The old route had ONE Australia stop (Perth);
    /// the bucketed route has a stop per place-visit, in date order.
    func testJourneyRouteAustraliaTrip() {
        let points = [
            cluster(-31.958, 115.857, "2011-08-17T19:29:05Z", country: "AU"),
            cluster(-20.303, 118.624, "2011-08-18T18:18:32Z", country: "AU"),
            cluster(-20.310, 118.640, "2011-08-21T10:00:00Z", country: "AU"),
            cluster(-22.300, 118.300, "2011-08-24T10:00:00Z", country: "AU"),
            cluster(-20.377, 118.983, "2011-08-28T16:08:05Z", country: "AU"),
        ]
        let stops = JourneyRoute.stops(from: points, rings: RegionRings())
        XCTAssertEqual(stops.count, 4, "Perth, Port Hedland, Karijini, Port Hedland again: \(stops.map(\.id))")
        XCTAssertEqual(stops.map(\.countryCode), ["AU", "AU", "AU", "AU"])
        XCTAssertEqual(stops[0].coordinate, GeoPoint(latitude: -31.958, longitude: 115.857))
        XCTAssertEqual(stops[1].coordinate, GeoPoint(latitude: -20.303, longitude: 118.624))
        XCTAssertEqual(stops[1].spanDays, 3, "the two Hedland stays before Karijini merge into one visit")
        XCTAssertEqual(stops[2].coordinate, GeoPoint(latitude: -22.300, longitude: 118.300), "Karijini gets its own dot")
        XCTAssertEqual(stops[3].coordinate, GeoPoint(latitude: -20.377, longitude: 118.983),
                       "coming back to the Hedland area after Karijini is a new arrival, in date order")
        XCTAssertEqual(stops.map(\.date), stops.map(\.date).sorted(), "strictly chronological")
    }

    /// Clusters close together in space and time are one visit; coming
    /// back to a place after leaving it is a new stop, not a flip-flop.
    func testJourneyRouteMergesCloseClustersAndReplaysReturns() {
        let home1 = cluster(37.87, -122.27, "2020-01-05T10:00:00Z", country: "US", subdivision: "US-CA")
        let home2 = cluster(37.88, -122.26, "2020-01-20T10:00:00Z", country: "US", subdivision: "US-CA")
        let away = cluster(48.85, 2.35, "2020-02-01T10:00:00Z", country: "FR")
        let home3 = cluster(37.87, -122.27, "2020-02-10T10:00:00Z", country: "US", subdivision: "US-CA")
        let stops = JourneyRoute.stops(from: [home1, home2, away, home3], rings: RegionRings())
        XCTAssertEqual(stops.count, 3)
        XCTAssertEqual(stops.map(\.countryCode), ["US", "FR", "US"])
        XCTAssertEqual(stops[0].regionType, VisitedPlace.RegionType.usState.rawValue,
                       "a US visit keeps its subdivision shape for state fills")
        XCTAssertEqual(stops[0].regionCode, "CA")
        XCTAssertEqual(stops[0].spanDays, 16)
    }

    /// A long gap at the same place is a separate visit: sparse evidence
    /// years apart must not stretch one stop across the whole span.
    func testJourneyRouteSplitsOnLongGap() {
        let points = [
            cluster(51.50, -0.12, "2015-03-01T10:00:00Z", country: "GB"),
            cluster(51.51, -0.13, "2019-03-01T10:00:00Z", country: "GB"),
        ]
        let stops = JourneyRoute.stops(from: points, rings: RegionRings())
        XCTAssertEqual(stops.count, 2)
        XCTAssertEqual(stops.map(\.spanDays), [1, 1])
    }

    /// Undated points cannot be ordered and plant nothing; a point with
    /// no attributable country plants nothing either.
    func testJourneyRouteNeedsDatedAttributedEvidence() {
        let undated = AttributedVisitPoint(
            coordinate: GeoPoint(latitude: 37.98, longitude: 23.72), date: .distantPast,
            countryCode: "GR", subdivisionKey: nil, source: .photoCluster)
        let anonymous = cluster(0.0, -160.0, "2020-01-01T00:00:00Z")
        XCTAssertTrue(JourneyRoute.stops(from: [undated, anonymous], rings: RegionRings()).isEmpty)
    }

    /// A Taiwan cluster filed under the boundary dataset's CN-TW code
    /// produces ONE Taiwan stop speaking the canonical code.
    func testJourneyRouteCanonicalizesTaiwan() {
        let taipei = cluster(25.034, 121.565, "2015-10-24T00:18:44Z", country: "CN-TW")
        let stops = JourneyRoute.stops(from: [taipei], rings: RegionRings())
        XCTAssertEqual(stops.count, 1)
        XCTAssertEqual(stops[0].countryCode, "TW")
        XCTAssertEqual(stops[0].regionCode, "TW")
    }

    /// An unattributed point inside a known outline takes the outline's
    /// country (containment fallback).
    func testJourneyRouteAttributesByContainment() {
        var rings = RegionRings()
        rings.countries["TW"] = [[
            GeoPoint(latitude: 24.5, longitude: 121.0), GeoPoint(latitude: 24.5, longitude: 122.0),
            GeoPoint(latitude: 25.5, longitude: 122.0), GeoPoint(latitude: 25.5, longitude: 121.0),
        ]]
        let inside = cluster(25.034, 121.565, "2015-10-24T00:18:44Z")
        let stops = JourneyRoute.stops(from: [inside], rings: rings)
        XCTAssertEqual(stops.map(\.countryCode), ["TW"])
    }

    /// Every country in the evidence gets its clusters represented: the
    /// route does not depend on the subdivision-coverage list.
    func testJourneyRouteCoversEveryVisitedCountry() {
        let points = [
            cluster(-31.958, 115.857, "2011-08-17T19:29:05Z", country: "AU"),
            cluster(64.15, -21.94, "2012-05-01T10:00:00Z", country: "IS"),
            cluster(35.68, 139.69, "2013-05-01T10:00:00Z", country: "JP"),
            cluster(-33.45, -70.67, "2014-05-01T10:00:00Z", country: "CL"),
        ]
        let stops = JourneyRoute.stops(from: points, rings: RegionRings())
        XCTAssertEqual(Set(stops.map(\.countryCode)), ["AU", "IS", "JP", "CL"])
    }

    // MARK: - Country codes and flags (Dec 1 2026)

    func testCountryCodeCanonicalization() {
        XCTAssertEqual(CountryCode.canonical("CN-TW"), "TW")
        XCTAssertEqual(CountryCode.canonical("cn-tw"), "TW")
        XCTAssertEqual(CountryCode.canonical("TW"), "TW")
        XCTAssertEqual(CountryCode.canonical("US"), "US")
        XCTAssertEqual(CountryCode.canonical("HK"), "HK")
        XCTAssertEqual(CountryCode.canonical("MO"), "MO")
    }

    func testCountryFlagNeverRendersGarbage() {
        XCTAssertEqual(CountryFlag.emoji(for: "TW"), "🇹🇼")
        XCTAssertEqual(CountryFlag.emoji(for: "CN-TW"), "🇹🇼", "one Taiwan flag, never a China flag plus junk")
        XCTAssertEqual(CountryFlag.emoji(for: "CN"), "🇨🇳")
        XCTAssertEqual(CountryFlag.emoji(for: "HK"), "🇭🇰")
        XCTAssertEqual(CountryFlag.emoji(for: ""), "")
        XCTAssertEqual(CountryFlag.emoji(for: "XXX"), "")
        XCTAssertEqual(CountryFlag.emoji(for: "U1"), "")
        XCTAssertEqual(CountryFlag.emoji(for: "🇹🇼"), "")
    }

    /// The place-row route unifies the split Taiwan rows too: a CN-TW
    /// row and a TW row dedupe into a single country stop.
    func testStopsUnifySplitTaiwanRows() {
        let places = [
            VisitedPlace(regionType: .country, regionCode: "CN-TW", regionName: "Taiwan",
                         visitedDate: iso("2015-10-24T00:18:44Z"), markedAt: iso("2026-03-16T03:06:51Z")),
            VisitedPlace(regionType: .country, regionCode: "TW", regionName: "Taiwan",
                         markedAt: iso("2026-03-16T03:06:51Z")),
        ]
        let stops = TimelineStop.stops(from: places)
        XCTAssertEqual(stops.map(\.id), ["country:TW"])
        XCTAssertEqual(stops[0].date, iso("2015-10-24T00:18:44Z"))
    }
}
