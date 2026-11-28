import XCTest
@testable import Footprint

/// Playback pacing v2, designed from the owner's modelled timeline (see
/// DATA-ANALYSIS.md in the run records: the simulator store on the Mac was empty,
/// so the fixture is modelled on the documented stats: 28 countries, 2004-2026,
/// NL in Jul 2014, France in Aug 2014, an Australia trip in Nov 2017, and a tail of
/// undated places whose effective date is the 2026-03-15 bulk markedAt day).
@MainActor
final class PlaybackPacingV2Tests: XCTestCase {
    /// 2004-06-12, the fixture's first stop.
    private let epoch = Date(timeIntervalSince1970: 1_086_998_400)

    private func stop(_ name: String, type: String, country: String, day: Int,
                      lat: Double, lon: Double, weight: Double) -> TimelineStop {
        TimelineStop(id: "\(type):\(name)", date: epoch.addingTimeInterval(Double(day) * 86_400),
                     regionType: type, regionCode: name, regionName: name, countryCode: country,
                     weight: weight, coordinate: GeoPoint(latitude: lat, longitude: lon))
    }

    /// The owner's modelled stop sequence, in TimelineStop.stops order.
    private var ownerFixture: [TimelineStop] { [
        stop("BE", type: "country", country: "BE", day: 0, lat: 50.85, lon: 4.35, weight: 1.75),
        stop("DE", type: "country", country: "DE", day: 798, lat: 52.52, lon: 13.4, weight: 1.75),
        stop("FR-75 Paris dept", type: "french_region", country: "FR", day: 1053, lat: 48.86, lon: 2.35, weight: 1.0),
        stop("GB", type: "country", country: "GB", day: 1582, lat: 51.51, lon: -0.13, weight: 1.75),
        stop("ES", type: "country", country: "ES", day: 1869, lat: 40.42, lon: -3.7, weight: 1.75),
        stop("IT", type: "country", country: "IT", day: 2275, lat: 41.9, lon: 12.5, weight: 1.75),
        stop("AT", type: "country", country: "AT", day: 2989, lat: 48.21, lon: 16.37, weight: 1.75),
        stop("CH", type: "country", country: "CH", day: 2992, lat: 46.95, lon: 7.45, weight: 1.75),
        stop("PL", type: "country", country: "PL", day: 3315, lat: 52.23, lon: 21.01, weight: 1.75),
        stop("NL", type: "country", country: "NL", day: 3673, lat: 52.13, lon: 5.29, weight: 1.75),
        stop("UT Utrecht", type: "dutch_province", country: "NL", day: 3675, lat: 52.09, lon: 5.12, weight: 1.0),
        stop("NH North Holland", type: "dutch_province", country: "NL", day: 3679, lat: 52.72, lon: 4.82, weight: 1.0),
        stop("ZH South Holland", type: "dutch_province", country: "NL", day: 3682, lat: 52.0, lon: 4.56, weight: 1.0),
        stop("GE Gelderland", type: "dutch_province", country: "NL", day: 3685, lat: 52.1, lon: 5.95, weight: 1.0),
        stop("FR Friesland", type: "dutch_province", country: "NL", day: 3687, lat: 53.09, lon: 5.78, weight: 1.0),
        stop("West Flanders", type: "belgian_province", country: "BE", day: 3690, lat: 51.04, lon: 3.22, weight: 1.0),
        stop("FR", type: "country", country: "FR", day: 3703, lat: 48.86, lon: 2.35, weight: 1.75),
        stop("FR-06 Alpes-Maritimes", type: "french_region", country: "FR", day: 3707, lat: 43.94, lon: 7.02, weight: 1.0),
        stop("FR-13 Bouches-du-Rhone", type: "french_region", country: "FR", day: 3711, lat: 43.54, lon: 5.03, weight: 1.0),
        stop("FR-84 Vaucluse", type: "french_region", country: "FR", day: 3715, lat: 43.99, lon: 5.18, weight: 1.0),
        stop("FR-33 Gironde", type: "french_region", country: "FR", day: 3719, lat: 44.88, lon: -0.61, weight: 1.0),
        stop("DK", type: "country", country: "DK", day: 4025, lat: 55.68, lon: 12.57, weight: 1.75),
        stop("SE", type: "country", country: "SE", day: 4031, lat: 59.33, lon: 18.07, weight: 1.75),
        stop("NO", type: "country", country: "NO", day: 4416, lat: 59.91, lon: 10.75, weight: 1.75),
        stop("US-NY", type: "us_state", country: "US", day: 4498, lat: 42.65, lon: -73.76, weight: 1.0),
        stop("US", type: "country", country: "US", day: 4501, lat: 40.71, lon: -74.01, weight: 1.75),
        stop("US-CA", type: "us_state", country: "US", day: 4508, lat: 37.77, lon: -122.42, weight: 1.0),
        stop("US-NV", type: "us_state", country: "US", day: 4512, lat: 36.17, lon: -115.14, weight: 1.0),
        stop("AU", type: "country", country: "AU", day: 4899, lat: -33.87, lon: 151.21, weight: 1.75),
        stop("NSW", type: "australian_state", country: "AU", day: 4899, lat: -31.88, lon: 147.29, weight: 1.0),
        stop("VIC", type: "australian_state", country: "AU", day: 4906, lat: -36.6, lon: 144.68, weight: 1.0),
        stop("QLD", type: "australian_state", country: "AU", day: 4913, lat: -22.16, lon: 144.58, weight: 1.0),
        stop("WA", type: "australian_state", country: "AU", day: 4917, lat: -25.23, lon: 121.02, weight: 1.0),
        stop("NZ", type: "country", country: "NZ", day: 4921, lat: -41.29, lon: 174.78, weight: 1.75),
        stop("JP", type: "country", country: "JP", day: 5046, lat: 35.68, lon: 139.69, weight: 1.75),
        stop("JP-13 Tokyo", type: "japanese_prefecture", country: "JP", day: 5048, lat: 35.68, lon: 139.69, weight: 1.0),
        stop("KR", type: "country", country: "KR", day: 5052, lat: 37.57, lon: 126.98, weight: 1.75),
        stop("CA", type: "country", country: "CA", day: 5530, lat: 43.65, lon: -79.38, weight: 1.75),
        stop("CA-ON", type: "canadian_province", country: "CA", day: 5530, lat: 44.0, lon: -79.0, weight: 1.0),
        stop("CA-QC", type: "canadian_province", country: "CA", day: 5536, lat: 46.8, lon: -71.2, weight: 1.0),
        stop("CA-BC", type: "canadian_province", country: "CA", day: 5542, lat: 53.73, lon: -127.65, weight: 1.0),
        stop("MX", type: "country", country: "MX", day: 5719, lat: 19.43, lon: -99.13, weight: 1.75),
        stop("GR", type: "country", country: "GR", day: 6300, lat: 37.98, lon: 23.73, weight: 1.75),
        stop("TR", type: "country", country: "TR", day: 6545, lat: 41.01, lon: 28.98, weight: 1.75),
        stop("EG", type: "country", country: "EG", day: 6796, lat: 30.04, lon: 31.24, weight: 1.75),
        stop("IE", type: "country", country: "IE", day: 7005, lat: 53.35, lon: -6.26, weight: 1.75),
        stop("IS", type: "country", country: "IS", day: 7300, lat: 64.15, lon: -21.94, weight: 1.75),
        stop("EE", type: "country", country: "EE", day: 7377, lat: 59.44, lon: 24.75, weight: 1.75),
        stop("LV", type: "country", country: "LV", day: 7380, lat: 56.95, lon: 24.11, weight: 1.75),
        stop("LT", type: "country", country: "LT", day: 7383, lat: 54.69, lon: 25.28, weight: 1.75),
        stop("DE-BY Bayern", type: "german_state", country: "DE", day: 7946, lat: 49.02, lon: 11.98, weight: 1.0),
        stop("ES-CT Catalonia", type: "spanish_community", country: "ES", day: 7946, lat: 41.82, lon: 1.62, weight: 1.0),
        stop("GB-SCT Scotland", type: "uk_country", country: "GB", day: 7946, lat: 57.12, lon: -4.71, weight: 1.0),
        stop("IT-LA Lazio", type: "italian_region", country: "IT", day: 7946, lat: 41.85, lon: 12.98, weight: 1.0),
        stop("US-AZ", type: "us_state", country: "US", day: 7946, lat: 34.05, lon: -111.09, weight: 1.0),
        stop("US-CO", type: "us_state", country: "US", day: 7946, lat: 39.55, lon: -105.78, weight: 1.0),
        stop("US-FL", type: "us_state", country: "US", day: 7946, lat: 27.66, lon: -81.64, weight: 1.0),
        stop("US-IL", type: "us_state", country: "US", day: 7946, lat: 40.63, lon: -89.4, weight: 1.0),
        stop("US-OR", type: "us_state", country: "US", day: 7946, lat: 43.8, lon: -120.55, weight: 1.0),
        stop("US-TX", type: "us_state", country: "US", day: 7946, lat: 31.97, lon: -99.9, weight: 1.0),
        stop("US-UT", type: "us_state", country: "US", day: 7946, lat: 39.32, lon: -111.09, weight: 1.0),
        stop("US-WA", type: "us_state", country: "US", day: 7946, lat: 47.04, lon: -120.55, weight: 1.0),    ] }

    // MARK: - Fixture sanity

    func testOwnerFixtureShape() {
        let stops = ownerFixture
        XCTAssertEqual(stops.count, 62)
        XCTAssertEqual(Set(stops.filter(\.isCountry).map(\.regionCode)).count, 28)
        let tail = stops.suffix(12)
        XCTAssertTrue(tail.allSatisfy { Calendar(identifier: .gregorian).component(.year, from: $0.date) == 2026 })
        XCTAssertEqual(Set(tail.map(\.date)).count, 1, "the undated tail shares the bulk markedAt day")
    }

    // MARK: - Dwell: Australia hangs, a pass-through does not

    func testAustraliaDwellIsAtLeastTripleAMinorStop() {
        let stops = ownerFixture
        let pacing = PlaybackPacing(stops: stops)
        let australia = stops.firstIndex { $0.regionCode == "AU" }!
        let minor = PlaybackPacing.dwellDuration(weight: 1, clusterSize: 1)
        XCTAssertGreaterThanOrEqual(pacing.dwellDurations[australia], 3 * minor)
        // The whole Australia chapter (country + NSW, VIC, QLD, WA legs) gets real time.
        let chapter = pacing.legDurations[australia...australia + 4].reduce(0, +)
        XCTAssertGreaterThan(chapter, 12)
    }

    func testDwellScalesWithWeightAndCluster() {
        let light = PlaybackPacing.dwellDuration(weight: 0.4, clusterSize: 1)
        let plain = PlaybackPacing.dwellDuration(weight: 1, clusterSize: 1)
        let country = PlaybackPacing.dwellDuration(weight: 1.75, clusterSize: 1)
        let clustered = PlaybackPacing.dwellDuration(weight: 1, clusterSize: 10)
        XCTAssertEqual(light, PlaybackPacing.dwellBaseSeconds, accuracy: 0.001)
        XCTAssertGreaterThan(country, plain)
        XCTAssertEqual(clustered, plain * 2, accuracy: 0.001)
        XCTAssertLessThanOrEqual(PlaybackPacing.dwellDuration(weight: 3.5, clusterSize: 10),
                                 PlaybackPacing.maxDwellSeconds)
    }

    func testStopWeightsFromPlaceFields() {
        func place(_ type: VisitedPlace.RegionType, visitType: VisitedPlace.VisitType = .visited,
                   visits: Int = 1, stayDays: Int? = nil) -> VisitedPlace {
            let arrival = Date(timeIntervalSince1970: 1_500_000_000)
            let place = VisitedPlace(regionType: type, regionCode: "XX", regionName: "XX",
                                     visitType: visitType, visitedDate: arrival,
                                     departureDate: stayDays.map { arrival.addingTimeInterval(Double($0 - 1) * 86_400) })
            place.visitCount = visits
            return place
        }
        XCTAssertEqual(TimelineStop.stopWeight(for: place(.country)), 1.75, accuracy: 0.001)
        XCTAssertEqual(TimelineStop.stopWeight(for: place(.usState)), 1.0, accuracy: 0.001)
        XCTAssertEqual(TimelineStop.stopWeight(for: place(.country, visitType: .transit)), 0.4, accuracy: 0.001)
        XCTAssertEqual(TimelineStop.stopWeight(for: place(.country, visits: 4)), 2.65, accuracy: 0.001)
        XCTAssertEqual(TimelineStop.stopWeight(for: place(.country, stayDays: 11)), 2.55, accuracy: 0.001)
    }

    func testHeadSitsDuringTheDwellThenTravels() {
        let a = GeoPoint(latitude: 0, longitude: 0), b = GeoPoint(latitude: 0, longitude: 10)
        func makeStop(_ code: String, day: Int, at point: GeoPoint) -> TimelineStop {
            TimelineStop(id: "country:\(code)", date: epoch.addingTimeInterval(Double(day) * 86_400),
                         regionType: "country", regionCode: code, regionName: code, countryCode: code,
                         coordinate: point)
        }
        var playback = TimelinePlayback(stops: [makeStop("A", day: 0, at: a), makeStop("B", day: 1, at: b)])
        playback.seek(toProgress: 0.55)  // position 0.1: inside A's dwell share of the leg
        XCTAssertEqual(playback.journeyTip, a)
        playback.seek(toProgress: 0.95)  // position 0.9: well into the transit share
        XCTAssertGreaterThan(playback.journeyTip?.longitude ?? 0, 8)
    }

    // MARK: - Transit: sparse stretches cannot whip past

    func testNoLegExceedsTheSpeedCap() {
        let stops = ownerFixture
        let pacing = PlaybackPacing(stops: stops)
        for index in 1..<stops.count where pacing.transitDurations[index] < PlaybackPacing.maxTransitSeconds {
            let km = stops[index - 1].coordinate!.distanceKm(to: stops[index].coordinate!)
            let speed = km / pacing.transitDurations[index]
            XCTAssertLessThanOrEqual(speed, PlaybackPacing.maxSpeedKmPerSecond + 0.5,
                                     "leg \(index) (\(stops[index - 1].regionCode) -> \(stops[index].regionCode))")
        }
        // The long haul into Australia is the fixture's sparsest leg: months of silence,
        // 12,433 km. Its transit is set by the speed cap, not the saturating terms.
        let australia = stops.firstIndex { $0.regionCode == "AU" }!
        let km = stops[australia - 1].coordinate!.distanceKm(to: stops[australia].coordinate!)
        XCTAssertGreaterThan(km, 12_000)
        XCTAssertEqual(pacing.transitDurations[australia], km / PlaybackPacing.maxSpeedKmPerSecond, accuracy: 0.01)
    }

    func testBulkDatedTailKeepsMinimumLegTime() {
        // Twelve undated places all effective-dated the same day: no calendar gap and
        // (within the US) short hops, yet every leg still gets dwell + transit base.
        let tail = Array(ownerFixture.suffix(12))
        let pacing = PlaybackPacing(stops: tail)
        for leg in pacing.legDurations.dropFirst() {
            XCTAssertGreaterThanOrEqual(leg, PlaybackPacing.dwellBaseSeconds + PlaybackPacing.beatSeconds - 0.001)
        }
    }

    func testOwnerFixtureTotalDurationBudget() {
        let playback = TimelinePlayback(stops: ownerFixture)
        XCTAssertGreaterThan(playback.duration, 150)
        XCTAssertLessThanOrEqual(playback.duration, PlaybackPacing.totalRange.upperBound)
    }

    // MARK: - Route lines: every prefix

    func testEveryPrefixYieldsItsSegments() {
        let stops = ownerFixture
        for count in 1...stops.count {
            var playback = TimelinePlayback(stops: Array(stops.prefix(count)))
            playback.skipToEnd()
            var expected: [GeoPoint] = []
            for stop in stops.prefix(count) {
                if let point = stop.coordinate, expected.last != point { expected.append(point) }
            }
            XCTAssertEqual(playback.journeyTrail, expected, "prefix \(count)")
            if expected.count >= 2 {
                XCTAssertGreaterThanOrEqual(playback.journeyPath.count, 2, "prefix \(count) must draw a segment")
            }
        }
    }

    func testSubdivisionOnlyPrefixDrawsALine() {
        // The Jul 2014 screenshot case: only subdivision stops revealed so far (the
        // country stop's date comes later). Their own centers are distinct points, so
        // the path must already have segments before any country stop appears.
        let utrecht = GeoPoint(latitude: 52.09, longitude: 5.12)
        let northHolland = GeoPoint(latitude: 52.72, longitude: 4.82)
        let southHolland = GeoPoint(latitude: 52.00, longitude: 4.56)
        func province(_ code: String, day: Int, at point: GeoPoint) -> TimelineStop {
            TimelineStop(id: "dutch_province:\(code)", date: epoch.addingTimeInterval(Double(day) * 86_400),
                         regionType: "dutch_province", regionCode: code, regionName: code,
                         countryCode: "NL", coordinate: point)
        }
        var playback = TimelinePlayback(stops: [province("UT", day: 0, at: utrecht),
                                                province("NH", day: 4, at: northHolland),
                                                province("ZH", day: 7, at: southHolland)])
        playback.skipToEnd()
        XCTAssertEqual(playback.journeyTrail, [utrecht, northHolland, southHolland])
        XCTAssertGreaterThanOrEqual(playback.journeyPath.count, 2)
    }

    func testSameCenterPrefixHasNoPhantomSegment() {
        // A subdivision whose center fell back to its country's center shares that
        // point: the trail holds the point once and draws no zero-length segment.
        let center = GeoPoint(latitude: 52.13, longitude: 5.29)
        func stop(_ id: String, type: String, day: Int) -> TimelineStop {
            TimelineStop(id: id, date: epoch.addingTimeInterval(Double(day) * 86_400),
                         regionType: type, regionCode: id, regionName: id, countryCode: "NL",
                         coordinate: center)
        }
        var playback = TimelinePlayback(stops: [stop("NL", type: "country", day: 0),
                                                stop("UT", type: "dutch_province", day: 2)])
        playback.skipToEnd()
        XCTAssertEqual(playback.journeyPath, [center])
    }

    func testJourneyLineWidthIsOneConstant() {
        // Both journey renderers (settled trail and moving leg) use this single
        // constant, in screen points, so the width cannot scale with zoom or differ
        // between the trail and the leg.
        XCTAssertEqual(JourneyLineStyle.lineWidth, 4)
    }
}
