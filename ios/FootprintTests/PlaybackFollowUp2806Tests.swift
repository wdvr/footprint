import MapKit
import XCTest
@testable import Footprint

/// Follow-up to build 2806 owner feedback, two defects:
///
/// (1) "Australia still fraction of a second, maybe cause all pictures one
/// geolocation?" A major stop must get a guaranteed minimum dwell priced from its
/// days/weight, never from spatial extent, and the guarantee must survive the
/// total-duration clamp. The owner's real Australia rows could not be read (see
/// DATA-ANALYSIS.md follow-up: his AWS dev-table account is a stub with no AU
/// place and no prod table exists in that account), so these tests use a FIXTURE
/// replicating the reported pattern: one coordinate, many places, multi-day span.
///
/// (2) "Lines not working. Still lagging." Two mechanisms, both pinned here:
/// the leg overlay was rebuilt from scratch every frame (overlay churn, so the
/// segment near the head routinely never rendered), and `journeyTip` froze for a
/// whole leg whenever the next stop had no coordinate or shared the current one.
@MainActor
final class PlaybackFollowUp2806Tests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_086_998_400)

    private func stop(_ code: String, type: String = "country", country: String? = nil,
                      day: Int, lat: Double? = nil, lon: Double? = nil,
                      weight: Double = 1, spanDays: Int = 1) -> TimelineStop {
        TimelineStop(id: "\(type):\(code)", date: epoch.addingTimeInterval(Double(day) * 86_400),
                     regionType: type, regionCode: code, regionName: code,
                     countryCode: country ?? code, weight: weight, spanDays: spanDays,
                     coordinate: lat.map { GeoPoint(latitude: $0, longitude: lon!) })
    }

    // MARK: - (1) Collapsed-point major stop: the Australia pattern

    /// Every Australia place at ONE coordinate (Sydney), an 18-day span, states
    /// included: the country stop's effective dwell still hits the floor.
    func testCollapsedPointMajorStopGetsGuaranteedDwell() {
        let sydney = (lat: -33.87, lon: 151.21)
        let stops = [
            stop("US", day: 0, lat: 40.71, lon: -74.01, weight: 1.75),
            stop("AU", day: 400, lat: sydney.lat, lon: sydney.lon, weight: 1.75, spanDays: 18),
            stop("NSW", type: "australian_state", country: "AU", day: 402, lat: sydney.lat, lon: sydney.lon),
            stop("VIC", type: "australian_state", country: "AU", day: 409, lat: sydney.lat, lon: sydney.lon),
            stop("QLD", type: "australian_state", country: "AU", day: 416, lat: sydney.lat, lon: sydney.lon),
            stop("NZ", day: 420, lat: -41.29, lon: 174.78, weight: 1.75),
        ]
        // Sanity: the Australia chapter really is spatially collapsed.
        XCTAssertEqual(Set(stops[1...4].map { $0.coordinate! }).count, 1)
        let pacing = PlaybackPacing(stops: stops)
        let australia = 1
        XCTAssertTrue(PlaybackPacing.isMajor(stops[australia]))
        XCTAssertGreaterThanOrEqual(pacing.legDwellDurations[australia + 1],
                                    PlaybackPacing.majorDwellFloorSeconds - 1e-9,
                                    "a collapsed-point major stop must still dwell at the floor")
    }

    /// On a long timeline the 240 s clamp squeezes every leg; the floor is applied
    /// after the clamp, so the major stop keeps it even there.
    func testGuaranteeSurvivesTheTotalClamp() {
        var stops = (0..<300).map { i in
            stop("M\(i)", type: "us_state", country: "US", day: i * 30,
                 lat: 30 + Double(i % 10), lon: -100 + Double(i % 7))
        }
        stops.insert(stop("AU", day: 4500, lat: -33.87, lon: 151.21, weight: 1.75, spanDays: 18), at: 150)
        let pacing = PlaybackPacing(stops: stops)
        XCTAssertGreaterThanOrEqual(pacing.legDwellDurations[151],
                                    PlaybackPacing.majorDwellFloorSeconds - 1e-9)
        // The guarantee is bounded: at most one floor per major stop over budget.
        XCTAssertLessThanOrEqual(pacing.totalDuration,
                                 PlaybackPacing.totalRange.upperBound + PlaybackPacing.majorDwellFloorSeconds)
    }

    /// Minor collapsed stops get NO floor: a run of same-point minor stops must
    /// not inflate the movie.
    func testMinorCollapsedStopsDoNotBlowUpTotalDuration() {
        let point = (lat: 48.86, lon: 2.35)
        let stops = (0..<40).map { i in
            stop("FR-\(i)", type: "french_region", country: "FR", day: i * 3,
                 lat: point.lat, lon: point.lon)
        }
        let pacing = PlaybackPacing(stops: stops)
        for dwell in pacing.legDwellDurations {
            XCTAssertLessThan(dwell, PlaybackPacing.majorDwellFloorSeconds)
        }
        XCTAssertLessThanOrEqual(pacing.totalDuration, PlaybackPacing.totalRange.upperBound)
    }

    /// Days spanned come from the place's own recorded dates, not from geography.
    func testSpanDaysAndMajorComeFromRecordedDates() {
        let arrival = Date(timeIntervalSince1970: 1_500_000_000)
        let place = VisitedPlace(regionType: .country, regionCode: "AU", regionName: "Australia",
                                 visitedDate: arrival,
                                 departureDate: arrival.addingTimeInterval(17 * 86_400))
        let stops = TimelineStop.stops(from: [place])
        XCTAssertEqual(stops.first?.spanDays, 18)
        XCTAssertTrue(stops.first.map(PlaybackPacing.isMajor) ?? false)
    }

    // MARK: - (2a) The drawn line ends at the current head, every frame

    /// Dense France-cluster shape (short legs, Aug 2014): at every sampled
    /// position the path's last point IS the tip, and the leg geometry the map
    /// draws ends exactly at the tip, including on the short intra-country legs.
    func testLegGeometryEndsAtTheTipThroughoutACluster() {
        let coords: [(String, Double, Double)] = [
            ("FR", 48.86, 2.35), ("FR-06", 43.94, 7.02), ("FR-13", 43.54, 5.03),
            ("FR-84", 43.99, 5.18), ("FR-33", 44.88, -0.61),
        ]
        let stops = coords.enumerated().map { index, entry in
            stop(entry.0, type: index == 0 ? "country" : "french_region", country: "FR",
                 day: index * 4, lat: entry.1, lon: entry.2, weight: index == 0 ? 1.75 : 1)
        }
        var playback = TimelinePlayback(stops: stops)
        var steps = 0
        while !playback.isAtEnd {
            playback.advance(by: 0.05)
            steps += 1
            XCTAssertEqual(playback.journeyPath.last, playback.journeyTip,
                           "path must end at the head (step \(steps))")
            let leg = JourneyLegGeometry.points(trail: playback.journeyTrail, tip: playback.journeyTip)
            if let tip = playback.journeyTip, let last = playback.journeyTrail.last, tip != last {
                // Interpolated endpoints agree with the tip to float precision.
                XCTAssertEqual(leg.last?.latitude ?? 0, tip.latitude, accuracy: 1e-6,
                               "drawn leg must reach the head (step \(steps))")
                XCTAssertEqual(leg.last?.longitude ?? 0, tip.longitude, accuracy: 1e-6,
                               "drawn leg must reach the head (step \(steps))")
                XCTAssertEqual(leg.first?.latitude ?? 0, last.latitude, accuracy: 1e-6)
                XCTAssertEqual(leg.first?.longitude ?? 0, last.longitude, accuracy: 1e-6)
                XCTAssertEqual(leg.count, JourneyLegGeometry.subdivisions + 1)
            } else {
                XCTAssertTrue(leg.isEmpty)
            }
            XCTAssertLessThan(steps, 10_000)
        }
        XCTAssertGreaterThan(steps, 100, "the cluster movie should take many frames")
    }

    /// A short leg (tens of km) still draws: leg geometry is non-empty mid-leg.
    func testShortLegStillDraws() {
        let a = GeoPoint(latitude: 52.09, longitude: 5.12)
        let b = GeoPoint(latitude: 52.37, longitude: 4.90)  // ~35 km
        var playback = TimelinePlayback(stops: [
            stop("UT", type: "dutch_province", country: "NL", day: 0, lat: a.latitude, lon: a.longitude),
            stop("NH", type: "dutch_province", country: "NL", day: 2, lat: b.latitude, lon: b.longitude),
        ])
        playback.seek(toProgress: 0.975)  // position 0.95, deep into the transit share
        let leg = JourneyLegGeometry.points(trail: playback.journeyTrail, tip: playback.journeyTip)
        XCTAssertEqual(leg.count, JourneyLegGeometry.subdivisions + 1)
        XCTAssertEqual(leg.last?.longitude ?? 0, playback.journeyTip?.longitude ?? -1, accuracy: 1e-6)
    }

    // MARK: - (2b) No freeze-and-teleport on unlocated / same-point next stops

    /// Pre-fix, a next stop with NO coordinate froze the tip at the current stop
    /// for its entire leg; the head then teleported. Now the head looks ahead to
    /// the next located, distinct point and keeps moving.
    func testUnlocatedNextStopDoesNotFreezeTheHead() {
        let a = GeoPoint(latitude: 0, longitude: 0)
        let c = GeoPoint(latitude: 0, longitude: 10)
        var playback = TimelinePlayback(stops: [
            stop("A", day: 0, lat: a.latitude, lon: a.longitude),
            stop("B", day: 1),
            stop("C", day: 2, lat: c.latitude, lon: c.longitude),
        ])
        playback.seek(toProgress: (0.9 + 1) / 3)  // position 0.9: leg A -> B, transit share
        XCTAssertGreaterThan(playback.journeyTip?.longitude ?? 0, 1,
                             "head must be under way toward C, not frozen at A")
    }

    /// A same-coordinate next stop draws no phantom movement, and the following
    /// leg departs from that shared point normally.
    func testSameCoordinateNextStopHasNoPhantomLeg() {
        let a = GeoPoint(latitude: 0, longitude: 0)
        let c = GeoPoint(latitude: 0, longitude: 10)
        var playback = TimelinePlayback(stops: [
            stop("A", day: 0, lat: a.latitude, lon: a.longitude),
            stop("B", day: 1, lat: a.latitude, lon: a.longitude),
            stop("C", day: 2, lat: c.latitude, lon: c.longitude),
        ])
        playback.seek(toProgress: (0.9 + 1) / 3)  // leg A -> B, same point
        XCTAssertEqual(playback.journeyTip, a)
        playback.seek(toProgress: (1.9 + 1) / 3)  // leg B -> C, transit share
        XCTAssertGreaterThan(playback.journeyTip?.longitude ?? 0, 1)
    }

    // MARK: - (2c) The leg overlay is persistent, not rebuilt per frame

    /// The churn regression test: successive `updateJourney` calls with a moving
    /// tip must keep ONE leg overlay instance, updated in place to the latest
    /// tip, instead of removing and re-adding a new overlay each frame.
    func testLegOverlayPersistsAcrossFrames() {
        let view = CountryMapView(
            visitedCountryCodes: [], bucketListCountryCodes: [],
            visitedStateCodes: [], bucketListStateCodes: [],
            selectedCountry: .constant(nil), centerOnUserLocation: .constant(false))
        let coordinator = view.makeCoordinator()
        let mapView = MKMapView()
        let trail = [GeoPoint(latitude: 48.86, longitude: 2.35)]
        var first: JourneyLegOverlay?
        for step in 1...5 {
            let tip = GeoPoint(latitude: 48.86, longitude: 2.35 + Double(step) * 0.5)
            coordinator.updateJourney(trail: trail, tip: tip, in: mapView)
            let legs = mapView.overlays.compactMap { $0 as? JourneyLegOverlay }
            XCTAssertEqual(legs.count, 1, "exactly one leg overlay (frame \(step))")
            if let first {
                XCTAssertTrue(legs.first === first, "same overlay instance (frame \(step))")
            } else {
                first = legs.first
            }
            XCTAssertEqual(legs.first?.points.last?.longitude ?? 0, tip.longitude, accuracy: 1e-9,
                           "overlay geometry must end at the current tip (frame \(step))")
        }
        // When the head settles, the leg overlay goes away (the trail takes over).
        coordinator.updateJourney(trail: trail, tip: trail.last, in: mapView)
        XCTAssertTrue(mapView.overlays.compactMap { $0 as? JourneyLegOverlay }.isEmpty)
    }
}
