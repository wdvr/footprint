import XCTest

@testable import Footprint

/// Owner feedback round on build 2822 (Nov 28, 2026, 20:21 PT):
/// 1. "Everything is a pyramid / mountain with snow?" — the catalog's style
///    data had collapsed: every natural site was .peak, everything else
///    unmatched was .temple. Pins: the distribution and named landmarks.
/// 2. "Icons flip back and forth" — the display selector broke ties by
///    nearest-the-moving-view-center and re-ran on every playback frame.
///    Pins: center-independent selection + the recompute quantizer.
/// 3. "Perf is bad moving around" — landmark earning recomputed per frame.
///    Pins: the precomputed reveal index returns the same answers.
/// 4. "Drop center of country at all" — stops were planted at region
///    centers. Pins: stops/flags/camera use first-entered places only, and
///    the home country (US for the owner) gets no entry flag by the
///    standing home rule, stated here so it can never look like a bug
///    someone silently "fixed" or reintroduced.
@MainActor
final class PlaybackFeedbackRoundTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_600_000_000)

    private func day(_ n: Int) -> Date { t0.addingTimeInterval(Double(n) * 86_400) }

    private func stop(_ code: String, day n: Int, type: VisitedPlace.RegionType = .country,
                      country: String? = nil) -> TimelineStop {
        TimelineStop(id: "\(type.rawValue):\(code)", date: day(n),
                     regionType: type.rawValue, regionCode: code, regionName: code,
                     countryCode: country ?? code)
    }

    // MARK: - 1. Icons

    func testCatalogStylesAreNotCollapsed() {
        let counts = Dictionary(grouping: Landmark.catalog, by: \.style).mapValues(\.count)
        // The snow-capped mountain was 301 of 1,164 entries before the fix.
        XCTAssertLessThan(counts[.peak] ?? 0, 130)
        XCTAssertGreaterThan(counts[.tree] ?? 0, 100)
        for style in [Landmark.Style.falls, .water, .island, .cave, .mesa, .dune] {
            XCTAssertGreaterThan(counts[style] ?? 0, 0, "no catalog entries use \(style)")
        }
        XCTAssertEqual(Set(counts.keys), Set(Landmark.Style.allCases), "every style is used")
    }

    func testEveryStyleHasPinArt() {
        for style in Landmark.Style.allCases {
            XCTAssertNotNil(LandmarkAnnotationView.image(for: style), "no pin image renders for \(style)")
        }
    }

    func testNamedLandmarksHaveTheirOwnIcons() {
        let byID = Dictionary(uniqueKeysWithValues: Landmark.catalog.map { ($0.id, $0.style) })
        XCTAssertEqual(byID["grandcanyon"], .mesa)     // a canyon, not a snow peak
        XCTAssertEqual(byID["badlands"], .mesa)        // eroded buttes (his screenshot)
        XCTAssertEqual(byID["sedona"], .mesa)          // Cathedral Rock
        XCTAssertEqual(byID["yellowstone"], .falls)    // Old Faithful is a geyser (his screenshot)
        XCTAssertEqual(byID["niagara"], .falls)
        XCTAssertEqual(byID["gullfoss"], .falls)
        XCTAssertEqual(byID["lakebaikal"], .water)     // a lake
        XCTAssertEqual(byID["matterhorn"], .peak)      // a real mountain keeps the peak
        XCTAssertEqual(byID["denali"], .peak)
        XCTAssertEqual(byID["eiffel"], .latticeTower)  // curated icons untouched
        XCTAssertEqual(byID["liberty"], .statue)
    }

    // MARK: - 2. Selection stability

    private func parisFixture() -> [Landmark] {
        [
            Landmark("parisA", "Paris A", "FR", nil, 48.8584, 2.2945, .spire, city: "Paris"),
            Landmark("parisB", "Paris B", "FR", nil, 48.8738, 2.3160, .dome, city: "Paris"),
            Landmark("lyonC", "Lyon C", "FR", nil, 45.7640, 4.8357, .temple, city: "Lyon"),
        ]
    }

    func testCityRepresentativeDoesNotDependOnViewCenter() {
        let landmarks = parisFixture()
        // Two framings whose centers sit on opposite Paris landmarks; the old
        // nearest-the-center priority swapped the Paris representative
        // between them (and re-popped the icon on every camera glide).
        let nearB = LandmarkDisplaySelector.select(
            landmarks, center: GeoPoint(latitude: 48.8738, longitude: 2.3160),
            latitudeDelta: 6, longitudeDelta: 6)
        let nearA = LandmarkDisplaySelector.select(
            landmarks, center: GeoPoint(latitude: 48.8584, longitude: 2.2945),
            latitudeDelta: 6, longitudeDelta: 6)
        XCTAssertEqual(nearA, nearB)
        XCTAssertEqual(nearA.map(\.id), ["parisA", "lyonC"])
    }

    func testSelectionIsStableAcrossSmallCenterMoves() {
        let landmarks = parisFixture()
        let base = LandmarkDisplaySelector.select(
            landmarks, center: GeoPoint(latitude: 47.3, longitude: 3.5),
            latitudeDelta: 6, longitudeDelta: 6)
        for offset in [(0.4, 0.3), (-0.5, 0.2), (0.2, -0.6), (-0.3, -0.4)] {
            let moved = LandmarkDisplaySelector.select(
                landmarks, center: GeoPoint(latitude: 47.3 + offset.0, longitude: 3.5 + offset.1),
                latitudeDelta: 6, longitudeDelta: 6)
            XCTAssertEqual(moved, base, "selection changed for a small center move \(offset)")
        }
    }

    func testSelectionQuantizer() {
        let center = GeoPoint(latitude: 47, longitude: 3)
        // A playback frame's worth of camera glide: no recompute.
        XCTAssertFalse(LandmarkSelectionQuantizer.shouldRecompute(
            cachedCenter: center, cachedLatitudeDelta: 10, cachedLongitudeDelta: 10,
            center: GeoPoint(latitude: 47.1, longitude: 3.1), latitudeDelta: 10.2, longitudeDelta: 9.9))
        // A tier-gate crossing (zooming past a gate): recompute.
        XCTAssertTrue(LandmarkSelectionQuantizer.shouldRecompute(
            cachedCenter: center, cachedLatitudeDelta: 8, cachedLongitudeDelta: 8,
            center: center, latitudeDelta: 12, longitudeDelta: 12))
        // A real pan (center moved past a quarter of the span): recompute.
        XCTAssertTrue(LandmarkSelectionQuantizer.shouldRecompute(
            cachedCenter: center, cachedLatitudeDelta: 10, cachedLongitudeDelta: 10,
            center: GeoPoint(latitude: 50, longitude: 3), latitudeDelta: 10, longitudeDelta: 10))
        // A real zoom (span changed by more than a fifth): recompute.
        XCTAssertTrue(LandmarkSelectionQuantizer.shouldRecompute(
            cachedCenter: center, cachedLatitudeDelta: 10, cachedLongitudeDelta: 10,
            center: center, latitudeDelta: 13, longitudeDelta: 10))
    }

    // MARK: - 3. Earning index (perf refactor keeps the answers)

    private func visitPoint(_ latitude: Double, _ longitude: Double, day n: Int) -> VisitPoint {
        VisitPoint(coordinate: GeoPoint(latitude: latitude, longitude: longitude), date: day(n))
    }

    func testVisibleLandmarksFromPrecomputedIndex() {
        var playback = TimelinePlayback(stops: [stop("FR", day: 0), stop("US", day: 1)])
        playback.visitPoints = [visitPoint(48.8584, 2.2945, day: 0),
                                visitPoint(40.6892, -74.0445, day: 1),
                                visitPoint(37.8080, -122.4750, day: 1)]
        XCTAssertTrue(playback.visibleLandmarks().isEmpty)
        playback.seek(toProgress: 0.5)
        // Corrected expectation (fix round 2, Nov 29 2026): this test used
        // to expect only "eiffel" here, but that contradicts the owner's
        // own 15 km earning rule: the fixture's point stands AT the Eiffel
        // Tower, and every central-Paris catalog landmark is within 15 km
        // of it (Versailles, at 14.1 km, is the far one), so all seven are
        // earned by that one visit and reveal with the France stop. The
        // reveal index was right; the expectation was wrong. Keeping the
        // map readable among the seven is the display selector's job, not
        // the earning rule's.
        XCTAssertEqual(Set(playback.visibleLandmarks().map(\.id)),
                       ["eiffel", "arcdetriomphe", "louvre", "pantheonparis",
                        "notredame", "sacrecoeur", "versailles"])
        playback.skipToEnd()
        XCTAssertTrue(Set(playback.visibleLandmarks().map(\.id)).isSuperset(of: ["eiffel", "liberty", "goldengate"]))
        // Reassigning the stops (what the view does when it plants their
        // coordinates) rebuilds the index and changes nothing.
        let planted = playback.stops.map { stop -> TimelineStop in
            var stop = stop
            stop.coordinate = GeoPoint(latitude: 1, longitude: 1)
            return stop
        }
        playback.stops = planted
        XCTAssertTrue(Set(playback.visibleLandmarks().map(\.id)).isSuperset(of: ["eiffel", "liberty", "goldengate"]))
    }

    func testUndatedEarningStillRevealsAtLastStopOfItsPlace() {
        var playback = TimelinePlayback(stops: [
            stop("US", day: 0),
            stop("CA", day: 1, type: .usState, country: "US"),
            stop("FR", day: 2),
        ])
        // An undated point on the Washington Monument (38.8895, -77.0353).
        playback.visitPoints = [VisitPoint(coordinate: GeoPoint(latitude: 38.8895, longitude: -77.0353),
                                           date: .distantPast)]
        playback.seek(toProgress: 0.34)  // only the US country stop revealed
        XCTAssertFalse(playback.visibleLandmarks().map(\.id).contains("washingtonmonument"),
                       "undated evidence must not reveal at the place's first stop")
        playback.skipToEnd()
        XCTAssertTrue(playback.visibleLandmarks().map(\.id).contains("washingtonmonument"))
    }

    // MARK: - 4. First entry, never a country center

    private let nyc = GeoPoint(latitude: 40.7128, longitude: -74.0060)
    private let sf = GeoPoint(latitude: 37.7749, longitude: -122.4194)
    private let la = GeoPoint(latitude: 34.0522, longitude: -118.2437)
    private let paris = GeoPoint(latitude: 48.8566, longitude: 2.3522)
    /// Roughly the US interior point the old RegionCenters planted stops at.
    private let usCenter = GeoPoint(latitude: 39.8, longitude: -98.5)

    private func entryFixture() -> (stops: [TimelineStop], points: [AttributedVisitPoint]) {
        let stops = [
            stop("US", day: 10),
            stop("NY", day: 10, type: .usState, country: "US"),
            stop("CA", day: 30, type: .usState, country: "US"),
            stop("FR", day: 40),
            stop("JP", day: 50),
        ]
        let points = [
            AttributedVisitPoint(coordinate: la, date: day(35), countryCode: "US", subdivisionKey: "US-CA"),
            AttributedVisitPoint(coordinate: nyc, date: day(10), countryCode: "US", subdivisionKey: "US-NY"),
            AttributedVisitPoint(coordinate: sf, date: day(30), countryCode: "US", subdivisionKey: "US-CA"),
            AttributedVisitPoint(coordinate: paris, date: day(40), countryCode: "FR", subdivisionKey: nil),
        ]
        return (stops, points)
    }

    func testStopsPlantAtFirstEnteredPlace() {
        let (stops, points) = entryFixture()
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        XCTAssertEqual(planted[0].coordinate, nyc, "US stop at the first US entry (New York), not the US center")
        XCTAssertNotEqual(planted[0].coordinate, usCenter)
        XCTAssertEqual(planted[1].coordinate, nyc, "New York stop at New York")
        XCTAssertEqual(planted[2].coordinate, sf, "California stop at its FIRST entry (SF), not the later LA point")
        XCTAssertEqual(planted[3].coordinate, paris)
        XCTAssertNil(planted[4].coordinate, "no located point in Japan: no coordinate is invented")
    }

    func testEntryPointsFallBackToBoundaryContainment() {
        let (stops, _) = entryFixture()
        // A point with no attribution at all, inside a ring drawn around NYC.
        let ring = [GeoPoint(latitude: 40.5, longitude: -74.3), GeoPoint(latitude: 40.5, longitude: -73.7),
                    GeoPoint(latitude: 41.0, longitude: -73.7), GeoPoint(latitude: 41.0, longitude: -74.3)]
        var rings = RegionRings()
        rings.countries["US"] = [ring]
        rings.subdivisions["US-NY"] = [ring]
        let anonymous = AttributedVisitPoint(coordinate: nyc, date: day(10), countryCode: nil, subdivisionKey: nil)
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: [anonymous], rings: rings)
        XCTAssertEqual(planted[0].coordinate, nyc)
        XCTAssertEqual(planted[1].coordinate, nyc)
        XCTAssertNil(planted[2].coordinate, "the NYC point is not inside California's (absent) rings")
    }

    func testEntryFlagPlantsAtFirstEntry() {
        let (stops, points) = entryFixture()
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        let playback = TimelinePlayback(stops: planted)
        let flags = playback.entryFlags
        XCTAssertEqual(flags.first?.countryCode, "US")
        XCTAssertEqual(flags.first?.coordinate, nyc, "the US flag stands where he first entered: New York")
        XCTAssertEqual(flags.first?.stopIndex, 0)
        XCTAssertEqual(flags.map(\.countryCode), ["US", "FR"], "one flag per country; Japan has no located entry")
    }

    func testHomeCountryGetsNoEntryFlag() {
        // The standing home rule (PlaybackFlagsHomeTests): the home country
        // earns no entry flag. The owner's home is the US, which is why his
        // playback shows no US flag; this pin keeps the rule explicit.
        let (stops, points) = entryFixture()
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        var playback = TimelinePlayback(stops: planted)
        playback.homeCountryCode = "US"
        XCTAssertEqual(playback.entryFlags.map(\.countryCode), ["FR"])
    }

    func testCameraNeverTargetsARegionCenter() {
        let (stops, points) = entryFixture()
        let planted = RegionEntryPoints.assignCoordinates(to: stops, points: points, rings: RegionRings())
        let path = planted.compactMap(\.coordinate)
        XCTAssertFalse(path.contains(usCenter))
        // The planner frames the path head: a place the user actually went.
        let camera = JourneyCameraPlanner.camera(for: path)
        XCTAssertEqual(camera?.center, path.last)
        let first = JourneyCameraPlanner.camera(for: [nyc])
        XCTAssertEqual(first?.center, nyc)
        XCTAssertNil(JourneyCameraPlanner.camera(for: []))
    }
}
