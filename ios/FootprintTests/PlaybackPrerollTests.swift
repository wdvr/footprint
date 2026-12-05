import AVFoundation
import XCTest

@testable import Footprint

/// Playback round 3 (Nov 29 2026, owner feedback on 2825): the export
/// freeze fix (the loop must never starve the main runloop on cache
/// hits), the follow/recenter state machine, the predictive route plan
/// and pre-roll readiness rules, the frame cache's sorted lookup and
/// clear race, the single-pass prepare, and the travelling date readout.
@MainActor
final class PlaybackPrerollTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_600_000_000)

    private func stop(_ code: String, day: Int, at point: GeoPoint? = nil) -> TimelineStop {
        TimelineStop(id: "country:\(code)", date: t0.addingTimeInterval(Double(day) * 86_400),
                     regionType: VisitedPlace.RegionType.country.rawValue, regionCode: code,
                     regionName: code, countryCode: code, coordinate: point)
    }

    /// Two located stops: the pacing prices this at exactly 8 s (its floor).
    private func fixturePlayback() -> TimelinePlayback {
        TimelinePlayback(stops: [
            stop("FR", day: 0, at: GeoPoint(latitude: 48.85, longitude: 2.35)),
            stop("JP", day: 30, at: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
    }

    private func solidImage(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.setFillColor(UIColor.systemGreen.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - Follow state machine

    private func camera(_ lat: Double, _ lon: Double, span: Double = 10) -> JourneyCamera {
        JourneyCamera(center: GeoPoint(latitude: lat, longitude: lon),
                      latitudeDelta: span, longitudeDelta: span)
    }

    func testFollowAppliesThenConvergesAndSkips() {
        var state = JourneyFollowState()
        let target = camera(48.85, 2.35)
        // First step: nothing applied yet, so the target applies whole.
        guard case .apply(let first) = state.step(target: target, live: camera(0, 0, span: 160), factor: 0.3) else {
            return XCTFail("first follow step must apply")
        }
        XCTAssertEqual(first, target)
        state.didApply(readBack: target)
        // Second step, live region still the applied one, target
        // unchanged: the eased camera equals the applied one, so the
        // step is converged and nothing is re-applied.
        guard case .converged = state.step(target: target, live: target, factor: 0.3) else {
            return XCTFail("an arrived follow camera must converge, not re-apply")
        }
    }

    func testFollowDetectsTakeoverOnlyBeyondThresholds() {
        var state = JourneyFollowState()
        let target = camera(48.85, 2.35)
        _ = state.step(target: target, live: camera(0, 0, span: 160), factor: 0.3)
        state.didApply(readBack: target)
        // A small drift (an animated setRegion still settling) is not a
        // takeover.
        guard case .converged = state.step(target: target, live: camera(48.95, 2.45), factor: 0.3) else {
            return XCTFail("small drift must not read as takeover")
        }
        // A real pan is.
        guard case .tookOver = state.step(target: target, live: camera(50.5, 2.35), factor: 0.3) else {
            return XCTFail("a pan past 0.2 degrees must read as takeover")
        }
        XCTAssertTrue(state.disabled)
        // And once disabled, steps stay disabled.
        guard case .disabled = state.step(target: target, live: target, factor: 0.3) else {
            return XCTFail("disabled follow must stay disabled")
        }
    }

    func testRecenterSnapIsNotSwallowedByTheTakeoverCheck() {
        var state = JourneyFollowState()
        let target = camera(48.85, 2.35)
        _ = state.step(target: target, live: camera(0, 0, span: 160), factor: 0.3)
        state.didApply(readBack: target)
        _ = state.step(target: target, live: camera(50.5, 2.35), factor: 0.3) // takeover
        XCTAssertTrue(state.disabled)
        // Recenter (unanimated): applies the target at once and
        // re-engages.
        guard case .apply(let applied) = state.recenter(live: camera(50.5, 2.35), target: target, animated: false) else {
            return XCTFail("recenter must apply")
        }
        XCTAssertEqual(applied, target)
        XCTAssertFalse(state.disabled)
        state.didApply(readBack: target)
        // The very next follow step, with the live region now the
        // recentered one, must NOT read the recenter itself as a fresh
        // takeover.
        guard case .converged = state.step(target: target, live: target, factor: 0.3) else {
            return XCTFail("the recenter's own apply must not read as a takeover")
        }
    }

    func testRecenterGlideConvergesWithinTheDeadline() {
        var state = JourneyFollowState()
        let target = camera(48.85, 2.35, span: 10)
        let liveStart = camera(49.35, 2.85, span: 14) // half a degree away
        guard case .apply = state.recenter(live: liveStart, target: target, animated: true) else {
            return XCTFail("glide recenter must apply its seed")
        }
        state.didApply(readBack: liveStart)
        // Simulate the driver: 30 steps of factor 0.3 (one second at
        // 30 fps), each time the live region is what was last applied.
        var live = liveStart
        var converged = false
        for _ in 0..<30 {
            switch state.step(target: target, live: live, factor: 0.3) {
            case .apply(let next):
                live = next
                state.didApply(readBack: next)
            case .converged:
                converged = true
            case .reset, .disabled, .tookOver:
                XCTFail("glide must not reset, disable or take over")
                return
            }
            if converged { break }
        }
        XCTAssertTrue(converged, "a half-degree glide must converge within a second of 0.3 steps")
    }

    func testFollowResetOnEmptyPathReenables() {
        var state = JourneyFollowState()
        let target = camera(48.85, 2.35)
        _ = state.step(target: target, live: camera(0, 0, span: 160), factor: 0.3)
        state.didApply(readBack: target)
        _ = state.step(target: target, live: camera(50.5, 2.35), factor: 0.3)
        XCTAssertTrue(state.disabled)
        guard case .reset = state.step(target: nil, live: target, factor: 0.3) else {
            return XCTFail("an empty path must reset the follow state")
        }
        XCTAssertFalse(state.disabled)
        XCTAssertNil(state.camera)
    }

    // MARK: - Route plan

    func testRoutePlanStartsAtTheFirstStop() {
        let playback = fixturePlayback()
        let framings = PlaybackRoutePlan.framings(for: playback)
        XCTAssertFalse(framings.isEmpty)
        let opening = try? XCTUnwrap(framings.first)
        // The opening framing is stamped with the playback time the
        // first stop's position is reached (the end of the opening
        // dwell): it is on screen from t = 0 until then.
        XCTAssertEqual(opening?.playbackTime ?? -1,
                       playback.pacing.time(atPosition: 0), accuracy: 1e-9)
        XCTAssertEqual(opening?.camera.center.latitude ?? 0, 48.85, accuracy: 1e-9)
        XCTAssertEqual(opening?.camera.center.longitude ?? 0, 2.35, accuracy: 1e-9)
        XCTAssertTrue(opening?.isCountryArrival ?? false, "the first framing is the first country's arrival")
        // The opening region is that framing, so the map's first painted
        // frame is Paris at a sane span, never the world rect at 0,0.
        let region = PlaybackRoutePlan.openingRegion(for: playback)
        XCTAssertEqual(region?.center.latitude ?? 0, 48.85, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(region?.span.latitudeDelta ?? 0, JourneyCameraPlanner.minimumSpan)
        // Times never run backwards, and consecutive framings differ.
        for (a, b) in zip(framings, framings.dropFirst()) {
            XCTAssertLessThanOrEqual(a.playbackTime, b.playbackTime)
            XCTAssertNotEqual(a.key, b.key)
        }
        // Tokyo is a country arrival too.
        XCTAssertTrue(framings.contains { $0.isCountryArrival && abs($0.camera.center.latitude - 35.68) < 1 })
    }

    func testRoutePlanWindowsAreBoundedOnALongJourney() {
        var stops: [TimelineStop] = []
        for i in 0..<1000 {
            stops.append(stop("C\(i)", day: i * 3,
                              at: GeoPoint(latitude: -55 + Double(i) * 0.11,
                                           longitude: -170 + Double(i) * 0.34)))
        }
        let playback = TimelinePlayback(stops: stops)
        let start = Date()
        let framings = PlaybackRoutePlan.framings(for: playback)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 1.5, "route plan for 1,000 stops must stay cheap: \(elapsed)s")
        XCTAssertLessThanOrEqual(framings.count, 3 * stops.count)
        let full = PlaybackRoutePlan.fullWindow(from: framings, window: 20)
        XCTAssertLessThanOrEqual(full.count, 24)
        XCTAssertGreaterThanOrEqual(full.count, min(6, framings.count))
        let tail = PlaybackRoutePlan.coarseTail(from: framings, after: full)
        XCTAssertLessThanOrEqual(tail.count, 48)
        XCTAssertTrue(Set(tail.map(\.key)).isDisjoint(with: Set(full.map(\.key))))
    }

    // MARK: - Pre-roll readiness

    @MainActor
    private final class FakeWarmer: PlaybackWarming {
        var warmedKeys: Set<PlaybackFramingKey> = []
        private(set) var warmedCount = 0
        func warm(_ framings: [PlaybackFraming], size: CGSize) async {
            for framing in framings {
                warmedKeys.insert(framing.key)
                warmedCount += 1
            }
        }
        func cancelAll() {}
    }

    /// A clock the test moves by hand: `sleep` advances it instead of
    /// waiting, so budget behaviour is deterministic.
    private final class FakeClock: @unchecked Sendable {
        private let lock = NSLock()
        private var offset: Duration = .zero
        private let epoch = ContinuousClock.now
        var now: ContinuousClock.Instant {
            lock.lock()
            defer { lock.unlock() }
            return epoch + offset
        }
        func advance(_ duration: Duration) {
            lock.lock()
            offset += duration
            lock.unlock()
        }
    }

    private func preparedData() -> PlaybackRoutePlanData {
        let playback = fixturePlayback()
        return PlaybackPrepare.Prepared(
            playback: playback, routePlan: PlaybackRoutePlan.framings(for: playback))
    }

    private func awaitReady(_ preroll: PlaybackPreroll, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while preroll.phase != .ready, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func testPrerollReadyWhenWindowWarmedAndFirstFrameRendered() async {
        let warmer = FakeWarmer()
        let clock = FakeClock()
        let preroll = PlaybackPreroll(
            warmer: warmer,
            now: { clock.now },
            sleep: { duration in clock.advance(duration) }
        )
        let data = preparedData()
        preroll.start(
            size: CGSize(width: 390, height: 844), speed: 1,
            prepare: { data },
            onPrepared: { _ in },
            initialFramingRendered: { true }
        )
        await awaitReady(preroll)
        XCTAssertEqual(preroll.phase, .ready)
        XCTAssertEqual(preroll.progress, 1)
        XCTAssertGreaterThan(warmer.warmedCount, 0)
    }

    func testPrerollBudgetExpiresIntoReadiness() async {
        let warmer = FakeWarmer()
        let clock = FakeClock()
        let preroll = PlaybackPreroll(
            warmer: warmer,
            now: { clock.now },
            // Every sleep jumps the clock past the whole budget.
            sleep: { _ in clock.advance(.seconds(60)) }
        )
        let data = preparedData()
        preroll.start(
            size: CGSize(width: 390, height: 844), speed: 1,
            prepare: { data },
            onPrepared: { _ in },
            initialFramingRendered: { false }
        )
        await awaitReady(preroll)
        XCTAssertEqual(preroll.phase, .ready, "the 5 s budget must release readiness even with no rendered frame")
    }

    // MARK: - Prepare

    func testSinglePassInitMatchesTheOldAssignmentSequence() async {
        let stops = [
            stop("FR", day: 0, at: GeoPoint(latitude: 48.85, longitude: 2.35)),
            stop("JP", day: 30, at: GeoPoint(latitude: 35.68, longitude: 139.69)),
            stop("US", day: 60, at: GeoPoint(latitude: 40.71, longitude: -74.0)),
        ]
        let points = [
            VisitPoint(coordinate: GeoPoint(latitude: 48.8584, longitude: 2.2945),
                       date: t0),
            VisitPoint(coordinate: GeoPoint(latitude: 35.68, longitude: 139.69),
                       date: t0.addingTimeInterval(30 * 86_400)),
        ]
        // The old way: bare init, then the two assignments (two extra
        // landmark-index rebuilds).
        var old = TimelinePlayback(stops: stops)
        old.visitPoints = points
        old.homeCountryCode = "FR"
        old.stops = stops
        // The new way: one init with everything in place.
        let prepared = await PlaybackPrepare.run(PlaybackPrepare.Inputs(
            stops: stops, visitPoints: points, homeCountryCode: "FR"))
        var new = prepared.playback
        XCTAssertEqual(prepared.routePlan.isEmpty, false)
        for progress in [0.0, 0.34, 0.67, 1.0] {
            old.seek(toProgress: progress)
            new.seek(toProgress: progress)
            XCTAssertEqual(old.journeyPath, new.journeyPath, "path differs at \(progress)")
            XCTAssertEqual(old.visibleEntryFlags.map(\.stopIndex),
                           new.visibleEntryFlags.map(\.stopIndex), "flags differ at \(progress)")
            XCTAssertEqual(old.visibleLandmarks().map(\.id),
                           new.visibleLandmarks().map(\.id), "landmarks differ at \(progress)")
            XCTAssertEqual(old.displayDate, new.displayDate, "date differs at \(progress)")
        }
    }

    // MARK: - Display date

    func testDisplayDateDwellsThenTravels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let jan = calendar.date(from: DateComponents(year: 2020, month: 1, day: 15))!
        let apr = calendar.date(from: DateComponents(year: 2020, month: 4, day: 15))!
        var playback = TimelinePlayback(stops: [
            TimelineStop(id: "country:FR", date: jan,
                         regionType: VisitedPlace.RegionType.country.rawValue, regionCode: "FR",
                         regionName: "FR", countryCode: "FR",
                         coordinate: GeoPoint(latitude: 48.85, longitude: 2.35)),
            TimelineStop(id: "country:JP", date: apr,
                         regionType: VisitedPlace.RegionType.country.rawValue, regionCode: "JP",
                         regionName: "JP", countryCode: "JP",
                         coordinate: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
        XCTAssertEqual(playback.displayDate, jan, "before the first stop: the first stop's date")
        playback.seek(toPosition: 0)
        XCTAssertEqual(playback.displayDate, jan, "dwelling on the first stop: its date")
        // Monotonic across the whole leg, and it leaves January before
        // arriving (the readout travels with the head).
        var last = jan
        var leftJanuary = false
        for step in 1...20 {
            playback.seek(toPosition: Double(step) / 20)
            let date = try? XCTUnwrap(playback.displayDate)
            XCTAssertGreaterThanOrEqual(date ?? .distantPast, last)
            if let date, date > jan { leftJanuary = true }
            last = date ?? last
        }
        XCTAssertTrue(leftJanuary, "the readout must move through the gap's months")
        playback.skipToEnd()
        XCTAssertEqual(playback.displayDate, apr)
    }

    // MARK: - Frame cache

    func testCacheLookupMatchesBruteForce() {
        let cache = PlaybackFrameCache(pixelSize: CGSize(width: 64, height: 64))
        let image = solidImage(CGSize(width: 64, height: 64))
        var times: [Double] = []
        for i in 0..<200 {
            let time = Double(i) * 0.37 + Double(i % 7) * 0.01
            times.append(time)
            cache.store(image, atPlaybackTime: time)
        }
        let deadline = Date().addingTimeInterval(10)
        while cache.count < times.count, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertEqual(cache.count, times.count)
        for probe in stride(from: 0.0, through: 75.0, by: 1.31) {
            let brute = times.min(by: { abs($0 - probe) < abs($1 - probe) })!
            let url = cache.entryURL(nearPlaybackTime: probe, tolerance: 0.1)
            if abs(brute - probe) <= 0.1 {
                XCTAssertNotNil(url, "probe \(probe): nearest stored \(brute) is within tolerance")
            } else {
                XCTAssertNil(url, "probe \(probe): nearest stored \(brute) is out of tolerance")
            }
        }
    }

    func testCacheClearDropsInFlightStores() {
        let cache = PlaybackFrameCache(pixelSize: CGSize(width: 64, height: 64))
        let image = solidImage(CGSize(width: 64, height: 64))
        for i in 0..<20 {
            cache.store(image, atPlaybackTime: Double(i))
        }
        // Clear lands before the encode queue drains: the queued stores
        // belong to the state the clear threw away and must not land.
        cache.clear()
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
            if cache.count > 0 { break }
        }
        // Give any straggler encode its chance to (wrongly) land.
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(cache.count, 0, "stores queued before a clear must be dropped")
    }

    // MARK: - Arrival choreography

    func testArrivalChoreographyTiming() {
        XCTAssertEqual(ArrivalChoreography.flagDelay, 0.12, accuracy: 1e-9)
        XCTAssertEqual(ArrivalChoreography.landmarkDelay(index: 0), 0.24, accuracy: 1e-9)
        XCTAssertEqual(ArrivalChoreography.landmarkDelay(index: 3), 0.48, accuracy: 1e-9)
        XCTAssertEqual(ArrivalChoreography.landmarkDelay(index: 100), 0.64, accuracy: 1e-9)
        XCTAssertLessThan(ArrivalChoreography.flagDelay, ArrivalChoreography.landmarkDelay(index: 0))
    }

    // MARK: - Export freeze regression

    /// The 2825 owner's case, as a fixture: an export whose every frame
    /// is a cache hit. On 2825 the loop never yielded on that path and
    /// the app hung within seconds. Here a 60 Hz main-runloop timer
    /// must keep ticking throughout, progress must advance in steps,
    /// and the export must finish with the planned duration.
    func testExportAllCacheHitsKeepsTheRunloopAlive() async throws {
        let size = CGSize(width: 300, height: 300)
        let cache = PlaybackFrameCache(pixelSize: size)
        // 961 frames: the 8 s fixture at half speed, 60 fps.
        let plan = PlaybackExportPlan(duration: 8, speed: .half, framesPerSecond: 60)
        XCTAssertEqual(plan.frameCount, 961)
        let image = solidImage(size)
        for frame in 0..<plan.frameCount {
            cache.store(image, atPlaybackTime: plan.playbackTime(atFrame: frame))
        }
        let deadline = Date().addingTimeInterval(30)
        while cache.count < plan.frameCount, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(cache.count, plan.frameCount)

        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = 60
        exporter.settleMilliseconds = 5

        var maxGap: TimeInterval = 0
        var lastTick = Date()
        var progressSamples: [Double] = []
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            let now = Date()
            maxGap = max(maxGap, now.timeIntervalSince(lastTick))
            lastTick = now
            let progress = exporter.progress
            if progressSamples.last != progress { progressSamples.append(progress) }
        }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }

        await exporter.export(playback: fixturePlayback(), speed: .half,
                              size: size, scale: 1, trailMode: .keep, frameCache: cache)
        timer.invalidate()
        guard case .finished(let url) = exporter.phase else {
            return XCTFail("all-cache-hit export did not finish: \(exporter.phase)")
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        XCTAssertLessThan(maxGap, 0.25,
                          "the main runloop starved for \(maxGap)s during an all-cache-hit export (the 2825 freeze)")
        XCTAssertGreaterThanOrEqual(progressSamples.count, 5,
                                    "progress must advance in visible steps, got \(progressSamples.count)")
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, plan.videoDuration, accuracy: 0.35)
    }

    /// Cancellation lands promptly even mid-run of cache hits.
    func testExportCancelDuringCacheHits() async throws {
        let size = CGSize(width: 300, height: 300)
        let cache = PlaybackFrameCache(pixelSize: size)
        let plan = PlaybackExportPlan(duration: 8, speed: .half, framesPerSecond: 60)
        let image = solidImage(size)
        for frame in 0..<plan.frameCount {
            cache.store(image, atPlaybackTime: plan.playbackTime(atFrame: frame))
        }
        let deadline = Date().addingTimeInterval(30)
        while cache.count < plan.frameCount, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = 60
        exporter.settleMilliseconds = 5
        let playback = fixturePlayback()
        let task = Task { @MainActor in
            await exporter.export(playback: playback, speed: .half,
                                  size: size, scale: 1, trailMode: .keep, frameCache: cache)
        }
        try await Task.sleep(for: .milliseconds(300))
        let cancelledAt = Date()
        exporter.cancel()
        await task.value
        XCTAssertEqual(exporter.phase, .cancelled)
        XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 0.5,
                          "cancel must land within half a second")
    }

    // MARK: - Branding pins

    func testBrandingLinesArePinned() {
        XCTAssertEqual(PlaybackExportBranding.wordmark, "#footprint")
        XCTAssertEqual(PlaybackExportBranding.finalFrameLine, "Footprint")
    }

    func testEncoderBrandingIsDeterministicAcrossThreads() async {
        let base = solidImage(CGSize(width: 120, height: 80))
        let onMain = PlaybackFrameEncoder.branded(base, size: base.size, scale: 1, isFinalFrame: true)
        let offMain = await Task.detached {
            PlaybackFrameEncoder.branded(base, size: base.size, scale: 1, isFinalFrame: true)
        }.value
        XCTAssertEqual(onMain.size, offMain.size)
        XCTAssertEqual(onMain.pngData(), offMain.pngData(),
                       "branding must be byte-identical on and off the main thread")
    }
}
