import XCTest
@testable import Footprint

/// The pacing model: playback time follows geographic progress, not calendar time.
final class PlaybackPacingTests: XCTestCase {
    /// 2005-01-01; only the spacing between stops matters.
    private let epoch = Date(timeIntervalSince1970: 1_104_537_600)
    private var counter = 0

    private func stop(daysAfterEpoch days: Double, lat: Double = 0, lon: Double = 0) -> TimelineStop {
        counter += 1
        return TimelineStop(
            id: "country:S\(counter)", date: epoch.addingTimeInterval(days * 86_400),
            regionType: VisitedPlace.RegionType.country.rawValue, regionCode: "S\(counter)",
            regionName: "S\(counter)", countryCode: "XX",
            coordinate: GeoPoint(latitude: lat, longitude: lon)
        )
    }

    // MARK: Gap compression

    func testLongGapsCompressHard() {
        // The same hop after longer and longer silences. The price rises a little, then
        // stops rising: a gap costs its cap, never its calendar length.
        let twoDays = PlaybackPacing.legDuration(from: stop(daysAfterEpoch: 0), to: stop(daysAfterEpoch: 2, lon: 1))
        let eightMonths = PlaybackPacing.legDuration(from: stop(daysAfterEpoch: 0), to: stop(daysAfterEpoch: 240, lon: 1))
        let sixYears = PlaybackPacing.legDuration(from: stop(daysAfterEpoch: 0), to: stop(daysAfterEpoch: 2_190, lon: 1))

        XCTAssertGreaterThan(eightMonths, twoDays)
        // V2 prices a leg as dwell + transit; on that full-leg basis the gap still
        // less than doubles the price (the transit alone is priced off a smaller base).
        let dwell = PlaybackPacing.dwellDuration(weight: 1, clusterSize: 1)
        XCTAssertLessThan(eightMonths + dwell, (twoDays + dwell) * 2)
        XCTAssertEqual(sixYears, eightMonths, accuracy: 0.01)
        XCTAssertLessThanOrEqual(
            sixYears,
            PlaybackPacing.beatSeconds + PlaybackPacing.maxGapSeconds + PlaybackPacing.maxDistanceSeconds + 0.001
        )
    }

    // MARK: Road-trip dwell

    func testRoadTripClusterEarnsFarMoreTimeThanOneLongGap() {
        // One timeline: a stop, a six-month silence, then a nine-day road trip with a stop
        // every day. Crossing the road trip must take far longer than crossing the silence.
        var stops = [stop(daysAfterEpoch: 0), stop(daysAfterEpoch: 180, lon: 5)]
        for day in 1...9 {
            stops.append(stop(daysAfterEpoch: 180 + Double(day), lon: 5 + Double(day) * 0.5))
        }
        let pacing = PlaybackPacing(stops: stops)
        let gapLeg = pacing.legDurations[1]
        let roadTripTime = pacing.legDurations[2...].reduce(0, +)
        XCTAssertGreaterThan(roadTripTime, gapLeg * 3)
    }

    func testAdvanceSpendsMoreTimeInDenseClusters() {
        // Same stop count and places; one timeline is a daily road trip, the other spreads
        // the same stops over months. After the same seconds of playback the road trip is
        // further along.
        let dense = (0..<12).map { stop(daysAfterEpoch: Double($0), lon: Double($0)) }
        let sparse = (0..<12).map { stop(daysAfterEpoch: Double($0) * 90, lon: Double($0)) }
        var densePlayback = TimelinePlayback(stops: dense)
        var sparsePlayback = TimelinePlayback(stops: sparse)
        densePlayback.advance(by: 6)
        sparsePlayback.advance(by: 6)
        XCTAssertGreaterThan(densePlayback.position, sparsePlayback.position)
        XCTAssertGreaterThan(densePlayback.revealedCount, sparsePlayback.revealedCount)
    }

    // MARK: Monotonic progress and inversion

    func testProgressIsMonotonicAndTimeAndPositionAreInverses() {
        let stops = (0..<40).map { i in
            stop(daysAfterEpoch: Double(i * i) / 2, lat: Double(i % 7), lon: Double(i) * 0.8)
        }
        let pacing = PlaybackPacing(stops: stops)
        var last = -1.0
        for step in 0...200 {
            let t = pacing.totalDuration * Double(step) / 200
            let position = pacing.position(atTime: t)
            XCTAssertGreaterThanOrEqual(position, last)
            last = position
            XCTAssertEqual(pacing.time(atPosition: position), t, accuracy: 0.01)
        }
        XCTAssertEqual(pacing.position(atTime: 0), -1, accuracy: 0.001)
        XCTAssertEqual(pacing.position(atTime: pacing.totalDuration), 39, accuracy: 0.001)
        XCTAssertEqual(pacing.time(atPosition: -1), 0, accuracy: 0.001)
        XCTAssertEqual(pacing.time(atPosition: 39), pacing.totalDuration, accuracy: 0.001)
    }

    // MARK: Total duration for the owner's stop shape

    func testOwnerShapedTimelinePlaysSlowerThanTheOldHalfSpeed() {
        // The owner's shape: two decades of travel (2004-2026), road-trip clusters of
        // near-daily stops separated by months-long silences, 72 stops in all. Under the
        // old flat model this played in 60 s at 1x, 120 s at 0.5x, and he found even 0.5x
        // too fast, so the new 1x must run longer than 120 s.
        var stops: [TimelineStop] = []
        var day = 0.0
        var lon = -122.0
        let clusterSizes = [5, 6, 7, 5, 6, 7, 5, 6, 7, 5, 6, 7]
        let silences = [250.0, 500, 800, 1100]
        for (cluster, size) in clusterSizes.enumerated() {
            for _ in 0..<size {
                stops.append(stop(daysAfterEpoch: day, lat: 37 + Double(cluster), lon: lon))
                day += 1
                lon += 0.7
            }
            day += silences[cluster % silences.count]
            lon -= 3
        }
        XCTAssertEqual(stops.count, 72)

        var playback = TimelinePlayback(stops: stops)
        XCTAssertGreaterThan(playback.duration, 120)
        XCTAssertLessThanOrEqual(playback.duration, PlaybackPacing.totalRange.upperBound)

        // The old 1x total (60 s) no longer finishes the movie; the new duration does.
        playback.advance(by: 60)
        XCTAssertFalse(playback.isAtEnd)
        playback.advance(by: playback.duration)
        XCTAssertTrue(playback.isAtEnd)
    }
}
