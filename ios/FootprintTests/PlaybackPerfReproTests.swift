import MapKit
import XCTest

@testable import Footprint

/// Simulator repro for the fix-round-2 perf and export work (owner steer,
/// Nov 29 2026: "repro the playback in simulator as well as export,
/// hillclimb perf there"). These tests print their measurements; the
/// before/after numbers are recorded in the round's SUMMARY. The fixture is
/// a representative heavy history: ~300 stops across the catalog's
/// countries and subdivisions, with visit points that earn roughly a third
/// of the catalog, so a playback tick does the same work the owner's phone
/// does per frame.
@MainActor
final class PlaybackPerfReproTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_500_000_000)

    private func day(_ n: Int) -> Date { t0.addingTimeInterval(Double(n) * 86_400) }

    /// Stops and points derived from the real catalog, so earning, reveal
    /// scoping and selection all run over real data shapes.
    private func heavyPlayback() -> TimelinePlayback {
        var stops: [TimelineStop] = []
        var seenCountries = Set<String>()
        var seenSubs = Set<String>()
        var dayIndex = 0
        for landmark in Landmark.catalog {
            if stops.count >= 320 { break }
            if seenCountries.insert(landmark.countryCode).inserted {
                stops.append(TimelineStop(
                    id: "country:\(landmark.countryCode)", date: day(dayIndex * 9),
                    regionType: VisitedPlace.RegionType.country.rawValue,
                    regionCode: landmark.countryCode, regionName: landmark.countryCode,
                    countryCode: landmark.countryCode, coordinate: landmark.coordinate))
                dayIndex += 1
            }
            if let sub = landmark.subdivisionCode,
               seenSubs.insert("\(landmark.countryCode)-\(sub)").inserted, stops.count < 320 {
                let type = TimelineStop.regionTypeToCountry.first { $0.value == landmark.countryCode }?.key
                    ?? VisitedPlace.RegionType.usState.rawValue
                stops.append(TimelineStop(
                    id: "\(type):\(sub)", date: day(dayIndex * 9),
                    regionType: type, regionCode: sub, regionName: sub,
                    countryCode: landmark.countryCode, coordinate: landmark.coordinate))
                dayIndex += 1
            }
        }
        stops.sort { $0.date < $1.date }
        var playback = TimelinePlayback(stops: stops)
        playback.visitPoints = Landmark.catalog.enumerated().compactMap { index, landmark in
            index % 3 == 0
                ? VisitPoint(coordinate: landmark.coordinate, date: day((index % max(1, stops.count)) * 9))
                : nil
        }
        return playback
    }

    /// One playback frame of model work, exactly what the live view's body
    /// reads after every advance: the derived sets, the trail and tip, the
    /// visible landmarks and flags, the arrivals and the year markers.
    private func modelFrame(_ playback: TimelinePlayback) -> Int {
        var sink = 0
        sink += playback.visibleCountryCodes.count
        sink += playback.visibleStateCodes(
            tracksStates: { _ in true },
            subdivisions: { GeographicData.states(for: $0).map(\.id) }).count
        sink += playback.journeyTrail.count
        sink += playback.journeyTip == nil ? 0 : 1
        sink += playback.visibleLandmarks().count
        sink += playback.visibleEntryFlags.count
        sink += playback.recentStops(window: 2).count
        sink += playback.yearMarkers().count
        sink += playback.countryCount
        return sink
    }

    func testReproModelFrameCost() {
        var playback = heavyPlayback()
        XCTAssertGreaterThan(playback.stops.count, 120)
        // Warm up mid-journey so every derived set is populated.
        for _ in 0..<300 { playback.advance(by: 1.0 / 30) }
        _ = modelFrame(playback)
        let ticks = 600
        var advanceTotal = 0.0
        var frameTotal = 0.0
        var frameMax = 0.0
        var sink = 0
        for _ in 0..<ticks {
            let a0 = Date()
            playback.advance(by: 1.0 / 30)
            let a1 = Date()
            sink += modelFrame(playback)
            let a2 = Date()
            advanceTotal += a1.timeIntervalSince(a0)
            let frame = a2.timeIntervalSince(a1)
            frameTotal += frame
            frameMax = max(frameMax, frame)
        }
        NSLog("REPRO model: stops=\(playback.stops.count) earnedVisible=\(playback.visibleLandmarks().count) "
            + "advanceAvgMs=\(advanceTotal / Double(ticks) * 1000) "
            + "frameAvgMs=\(frameTotal / Double(ticks) * 1000) frameMaxMs=\(frameMax * 1000) sink=\(sink)")
    }

    /// A map view that counts how often the camera is (re)applied: the
    /// follow camera's per-frame setRegion is the suspected dominant cost,
    /// because every application makes MapKit re-render its overlays.
    private final class CountingMapView: MKMapView {
        var setRegionCount = 0
        override func setRegion(_ region: MKCoordinateRegion, animated: Bool) {
            setRegionCount += 1
            super.setRegion(region, animated: animated)
        }
    }

    func testReproMapFrameCost() {
        var playback = heavyPlayback()
        let view = CountryMapView(
            visitedCountryCodes: [], bucketListCountryCodes: [],
            visitedStateCodes: [], bucketListStateCodes: [],
            selectedCountry: .constant(nil), centerOnUserLocation: .constant(false))
        let coordinator = CountryMapView.Coordinator(view)
        let mapView = CountingMapView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first {
            let window = UIWindow(windowScene: scene)
            window.addSubview(mapView)
            window.isHidden = false
            addTeardownBlock { window.isHidden = true }
        }
        for _ in 0..<300 { playback.advance(by: 1.0 / 30) }
        let ticks = 300
        var journeyTotal = 0.0
        var landmarkTotal = 0.0
        var flagTotal = 0.0
        var maxTick = 0.0
        let regionsBefore = mapView.setRegionCount
        for _ in 0..<ticks {
            playback.advance(by: 1.0 / 30)
            // The derived inputs are the model frame's cost (testReproModelFrameCost);
            // here only the coordinator's own work is timed, per call.
            let trail = playback.journeyTrail
            let tip = playback.journeyTip
            let landmarks = playback.visibleLandmarks()
            let flags = playback.visibleEntryFlags
            let t0 = Date()
            coordinator.updateJourney(trail: trail, tip: tip, in: mapView)
            let t1 = Date()
            coordinator.updateLandmarks(landmarks, in: mapView)
            let t2 = Date()
            coordinator.updateEntryFlags(flags, in: mapView)
            let t3 = Date()
            journeyTotal += t1.timeIntervalSince(t0)
            landmarkTotal += t2.timeIntervalSince(t1)
            flagTotal += t3.timeIntervalSince(t2)
            maxTick = max(maxTick, t3.timeIntervalSince(t0))
        }
        NSLog("REPRO map: journeyAvgMs=\(journeyTotal / Double(ticks) * 1000) "
            + "landmarksAvgMs=\(landmarkTotal / Double(ticks) * 1000) "
            + "flagsAvgMs=\(flagTotal / Double(ticks) * 1000) updateMaxMs=\(maxTick * 1000) "
            + "setRegionCalls=\(mapView.setRegionCount - regionsBefore) over \(ticks) ticks")
    }

    /// The production-settings export of the small fixture (8 s at 1x,
    /// 30 fps, 33 ms settle, phone-size at 2x): 241 frames. This is the
    /// per-frame cost that extrapolates to the owner's ~11 minutes on a
    /// full-length timeline.
    func testReproExportWallTime() async {
        let t0 = Date(timeIntervalSince1970: 1_600_000_000)
        func stop(_ code: String, day: Int, at point: GeoPoint) -> TimelineStop {
            TimelineStop(id: "country:\(code)", date: t0.addingTimeInterval(Double(day) * 86_400),
                         regionType: VisitedPlace.RegionType.country.rawValue, regionCode: code,
                         regionName: code, countryCode: code, coordinate: point)
        }
        let playback = TimelinePlayback(stops: [
            stop("FR", day: 0, at: GeoPoint(latitude: 48.85, longitude: 2.35)),
            stop("JP", day: 30, at: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
        XCTAssertEqual(playback.duration, 8, accuracy: 0.001)
        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = 30
        exporter.settleMilliseconds = 33
        let start = Date()
        await exporter.export(playback: playback, speed: .normal,
                              size: CGSize(width: 393, height: 852), scale: 2,
                              trailMode: .keep)
        let elapsed = Date().timeIntervalSince(start)
        guard case .finished(let url) = exporter.phase else {
            XCTFail("export did not finish: \(exporter.phase)")
            return
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 30)
        NSLog("REPRO export: frames=\(plan.frameCount) wallSeconds=\(elapsed) "
            + "perFrameMs=\(elapsed / Double(plan.frameCount) * 1000)")
    }

    /// The live tick's capture cost: one full-screen map snapshot at 2x,
    /// exactly what `TimelinePlaybackView.captureLiveFrame` pays on the
    /// main thread for every frame it files in the cache. Measured so
    /// the dwell skip (Nov 29 2026: capture only when the drawn frame
    /// changed) has its number: this is the per-capture price the skip
    /// avoids on unchanged ticks, which are the majority of ticks on a
    /// real journey (every stop dwells for seconds).
    func testReproLiveCaptureCost() {
        let mapView = MKMapView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        mapView.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 48, longitude: -100),
            span: MKCoordinateSpan(latitudeDelta: 55, longitudeDelta: 60))
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first {
            let window = UIWindow(windowScene: scene)
            window.addSubview(mapView)
            window.isHidden = false
            addTeardownBlock { window.isHidden = true }
        }
        let size = mapView.bounds.size
        func capture() -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                mapView.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
            }
        }
        _ = capture()
        let captures = 30
        let start = Date()
        var sink = 0
        for _ in 0..<captures { sink += Int(capture().size.height) }
        let total = Date().timeIntervalSince(start)
        NSLog("REPRO capture: captures=\(captures) avgMs=\(total / Double(captures) * 1000) sink=\(sink)")
    }
}
