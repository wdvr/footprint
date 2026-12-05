import MapKit
import SwiftUI
import UIKit

/// Predictive pre-render for the timeline playback (playback round 3,
/// Nov 29 2026). The route a playback will take is known the moment the
/// view opens: every stop, every transit framing, every dwell framing,
/// all derived from the same deterministic model the playback and the
/// export use. This file turns that knowledge into warmth:
///
/// - `PlaybackRoutePlan` (pure) samples the framings the follow camera
///   will actually apply, each stamped with the playback time it is
///   needed at.
/// - `PlaybackTileWarmer` renders those regions with
///   `MKMapSnapshotter` in the live map's style and discards the images:
///   the point is the side effect, MapKit's shared tile and label
///   caches, so the live map finds its tiles resident when it gets
///   there. (That the snapshotter warms the live map's caches is
///   observed platform behaviour, not a documented guarantee; the
///   fallback if it ever stops holding is that pre-roll degrades to
///   the old behaviour, nothing breaks. The warmer times itself with
///   PerfTrace so a regression is visible.)
/// - `PlaybackPreroll` runs the warm-up against a hard 5-second budget
///   with a "Preparing your journey" card and a Start now button, and
///   keeps a rolling look-ahead warm while playback runs.
/// - `PlaybackPrepare` builds the playback value itself off the main
///   actor, so the landmark index is paid once, before the map exists,
///   instead of two or three times on the main thread at first paint.

// MARK: - Route plan

/// One camera framing the playback will visit, with the playback time
/// (in the model's own seconds, before the speed multiplier) at which
/// the follow camera reaches it.
struct PlaybackFraming: Equatable {
    let camera: JourneyCamera
    let playbackTime: Double
    /// True for the first framing inside each country (an arrival the
    /// coarse pre-roll pass prioritises).
    let isCountryArrival: Bool

    var key: PlaybackFramingKey { PlaybackFramingKey(camera: camera) }
}

/// Dedup/warmed identity of a framing: the framing's center and span
/// quantized to cells of a quarter span (2.5 degrees at the floor), so
/// two framings a viewer could not tell apart share a key.
struct PlaybackFramingKey: Hashable {
    let latCell: Int
    let lonCell: Int
    let spanCell: Int

    init(camera: JourneyCamera) {
        let cell = max(2.5, max(camera.latitudeDelta, camera.longitudeDelta) / 4)
        latCell = Int((camera.center.latitude / cell).rounded())
        lonCell = Int((camera.center.longitude / cell).rounded())
        spanCell = Int((log2(max(camera.latitudeDelta, 0.5) / 0.5)).rounded())
    }
}

extension JourneyCamera {
    /// Rough angular distance between two framings' centers, in
    /// degrees (short way around in longitude).
    func angularDistance(to other: JourneyCamera) -> Double {
        let dLat = center.latitude - other.center.latitude
        var dLon = abs(center.longitude - other.center.longitude)
        dLon = min(dLon, 360 - dLon)
        return (dLat * dLat + dLon * dLon).squareRoot()
    }
}

/// The pure route plan: which framings a playback visits, in order,
/// and when. Built by seeking a copy of the playback (the same model
/// code the live view and the export run), so the plan cannot drift
/// from what playback will do.
enum PlaybackRoutePlan {
    /// Every framing, in playback order. Sampling: the opening framing,
    /// then per leg up to two transit framings (at a third and two
    /// thirds of the leg's travel, only for legs long enough for the
    /// camera target to move materially) and the arrival framing at
    /// each position. Consecutive framings the landmark quantizer
    /// cannot tell apart collapse into the first.
    static func framings(for playback: TimelinePlayback) -> [PlaybackFraming] {
        guard !playback.stops.isEmpty else { return [] }
        var probe = playback
        var result: [PlaybackFraming] = []
        var lastKey: PlaybackFramingKey?
        var countriesSeen: Set<String> = []

        func record(position: Double) {
            probe.seek(toPosition: position)
            let path = probe.journeyPath
            guard !path.isEmpty, let camera = JourneyCameraPlanner.camera(for: path) else { return }
            let key = PlaybackFramingKey(camera: camera)
            guard key != lastKey else { return }
            lastKey = key
            var isArrival = false
            if let country = probe.latestStop?.countryCode, !countriesSeen.contains(country) {
                countriesSeen.insert(country)
                isArrival = true
            }
            result.append(PlaybackFraming(
                camera: camera,
                playbackTime: probe.pacing.time(atPosition: probe.position),
                isCountryArrival: isArrival
            ))
        }

        // Opening: the first position whose journey path is non-empty
        // (position -1 is the pre-first-stop state; the first stop
        // reveals at position 0).
        record(position: 0)
        let lastPosition = Double(playback.stops.count - 1)
        guard playback.stops.count > 1 else { return result }
        for leg in 1..<playback.stops.count {
            let dwell = playback.pacing.legDwellDurations[leg]
            let transit = playback.pacing.legTransitDurations[leg]
            let total = dwell + transit
            guard total > 0 else {
                record(position: Double(leg))
                continue
            }
            let from = playback.stops[leg - 1].coordinate.map {
                JourneyCamera(center: $0, latitudeDelta: 0, longitudeDelta: 0)
            }
            let to = playback.stops[leg].coordinate.map {
                JourneyCamera(center: $0, latitudeDelta: 0, longitudeDelta: 0)
            }
            if let from, let to, from.angularDistance(to: to) > JourneyCameraPlanner.minimumSpan {
                // Long leg: the camera target moves materially during
                // travel, so warm the third-points too. Their positions
                // sit at the matching fractions of the leg's travel
                // share (position is linear in the leg's combined
                // dwell+transit share).
                for travelFraction in [1.0 / 3.0, 2.0 / 3.0] {
                    let legFraction = (dwell + transit * travelFraction) / total
                    record(position: min(Double(leg - 1) + legFraction, lastPosition))
                }
            }
            record(position: Double(leg))
        }
        return result
    }

    /// The region the playback opens on: the first framing's camera.
    /// The live view and the export map both mount with this as their
    /// initial region, so frame one is the first stop's framing, never
    /// the world rect (the 0,0 start the owner reported).
    static func openingRegion(for playback: TimelinePlayback) -> MKCoordinateRegion? {
        framings(for: playback).first?.camera.coordinateRegion
    }

    /// The pre-roll's full-warm window: every framing needed within
    /// `window` playback seconds, capped, but never fewer than the
    /// first six (a short hop still deserves its arrival warm).
    static func fullWindow(from framings: [PlaybackFraming], window: Double, cap: Int = 24, minimum: Int = 6) -> [PlaybackFraming] {
        var result: [PlaybackFraming] = []
        for framing in framings {
            if framing.playbackTime <= window || result.count < minimum {
                result.append(framing)
                if result.count >= cap { break }
            } else {
                break
            }
        }
        return result
    }

    /// The coarse tail beyond the full window: every country arrival
    /// plus every fourth other arrival, so a long journey still lands
    /// warm at each country even when its dwells were not pre-rendered.
    static func coarseTail(from framings: [PlaybackFraming], after fullWindow: [PlaybackFraming], cap: Int = 48) -> [PlaybackFraming] {
        let warmed = Set(fullWindow.map(\.key))
        var result: [PlaybackFraming] = []
        var ordinal = 0
        for framing in framings where !warmed.contains(framing.key) {
            ordinal += 1
            if framing.isCountryArrival || ordinal % 4 == 0 {
                result.append(framing)
                if result.count >= cap { break }
            }
        }
        return result
    }
}

// MARK: - Prepare (off-main model build)

/// Builds the ready-to-play playback value off the main actor. The
/// caller collects the inputs on the main actor (the attribution and
/// entry-point assignment stay there, as before); the expensive part,
/// the landmark index over the full catalog, runs detached, once,
/// inside the single-pass init.
enum PlaybackPrepare {
    struct Inputs {
        /// Stops with their entry-point coordinates already assigned.
        let stops: [TimelineStop]
        let visitPoints: [VisitPoint]
        let homeCountryCode: String?
    }

    struct Prepared {
        let playback: TimelinePlayback
        let routePlan: [PlaybackFraming]
    }

    static func run(_ inputs: Inputs) async -> Prepared {
        await Task.detached(priority: .userInitiated) {
            let playback = TimelinePlayback(
                stops: inputs.stops,
                visitPoints: inputs.visitPoints,
                homeCountryCode: inputs.homeCountryCode
            )
            return Prepared(playback: playback, routePlan: PlaybackRoutePlan.framings(for: playback))
        }.value
    }
}

// MARK: - Tile warmer

/// The warming seam, so the pre-roll's timing rules can be tested with
/// a fake (the real warmer is `PlaybackTileWarmer`).
@MainActor
protocol PlaybackWarming: AnyObject {
    /// Framings already warmed in this session.
    var warmedKeys: Set<PlaybackFramingKey> { get }
    /// Warm every framing not already warm (bounded concurrency inside).
    /// Returns when all have finished or failed; failures still count
    /// as attempted, so a broken region never blocks readiness.
    func warm(_ framings: [PlaybackFraming], size: CGSize) async
    func cancelAll()
}

/// Renders route-plan regions through `MKMapSnapshotter` and throws the
/// images away: the warm tile/label caches are the product. Options
/// mirror the live playback map (muted standard, the current map style)
/// so the warmed tiles are the tiles the live map asks for.
@MainActor
final class PlaybackTileWarmer: PlaybackWarming {
    private(set) var warmedKeys: Set<PlaybackFramingKey> = []
    private var inFlight: [PlaybackFramingKey: MKMapSnapshotter] = [:]
    private let maxConcurrent: Int

    init(maxConcurrent: Int = 3) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    func warm(_ framings: [PlaybackFraming], size: CGSize) async {
        let pending = framings.filter { !warmedKeys.contains($0.key) }
        guard !pending.isEmpty, size.width > 0, size.height > 0 else { return }
        let transaction = PerfTrace.start(name: "footprint.playback.tilewarm", operation: "playback.tilewarm")
        transaction?.set("frames", pending.count)
        // Bounded-concurrency batches of unstructured tasks (a task
        // group whose children are main-actor closures trips the
        // region isolation checker in this toolchain; tasks created
        // here inherit the actor instead).
        var batchStart = 0
        while batchStart < pending.count {
            let batch = Array(pending[batchStart..<min(batchStart + maxConcurrent, pending.count)])
            var tasks: [Task<Void, Never>] = []
            for framing in batch {
                tasks.append(Task { await self.warmOne(framing, size: size) })
            }
            for task in tasks { await task.value }
            batchStart += batch.count
        }
        transaction?.finish()
    }

    private func warmOne(_ framing: PlaybackFraming, size: CGSize) async {
        let key = framing.key
        guard !warmedKeys.contains(key) else { return }
        warmedKeys.insert(key)
        let options = MKMapSnapshotter.Options()
        options.region = framing.camera.coordinateRegion
        options.size = size
        options.scale = UIScreen.main.scale
        options.mapType = .mutedStandard
        options.traitCollection = UITraitCollection(
            userInterfaceStyle: UIScreen.main.traitCollection.userInterfaceStyle)
        let snapshotter = MKMapSnapshotter(options: options)
        inFlight[key] = snapshotter
        defer { inFlight[key] = nil }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            snapshotter.start(with: .global(qos: .utility)) { _, _ in
                // Success or failure, the attempt is the warm-up: a
                // failed region simply renders live later.
                continuation.resume()
            }
        }
    }

    func cancelAll() {
        for snapshotter in inFlight.values { snapshotter.cancel() }
        inFlight.removeAll()
    }
}

// MARK: - Pre-roll

/// Runs the playback pre-roll: prepare, mount, warm, ready, against a
/// hard budget. Readiness is `(initial framing rendered OR the mount
/// fallback elapsed) AND (full window warmed OR budget expired OR the
/// user tapped Start now)`. The card's visibility is debounced
/// separately (it appears only if readiness takes more than a beat, and
/// once up it stays up for a minimum beat), so a warm start never
/// flashes UI.
@MainActor
final class PlaybackPreroll: ObservableObject {
    enum Phase {
        /// Building the playback value off-main; the map is not
        /// mounted yet, so nothing can paint the world rect.
        case locating
        /// Map mounted at the opening framing; warming in flight.
        case warming
        /// Safe to play.
        case ready
    }

    @Published private(set) var phase: Phase = .locating
    /// 0...1 across the full-warm window's framings.
    @Published private(set) var progress: Double = 0
    /// Debounced card visibility (see the type comment).
    @Published private(set) var showsCard = false

    /// The hard budget from view open to forced readiness.
    static let budget: TimeInterval = 5.0
    /// How long after mount readiness may wait for the first rendered
    /// frame before the fallback releases it.
    static let initialRenderFallback: TimeInterval = 2.0
    /// Playback seconds of route the full window covers (scaled by the
    /// playback speed at call time).
    static let fullWindowSeconds: Double = 20

    private let warmer: PlaybackWarming
    private let now: @Sendable () -> ContinuousClock.Instant
    private let sleep: @Sendable (Duration) async -> Void
    private var runTask: Task<Void, Never>?
    private var tailTask: Task<Void, Never>?
    private var startedAt: ContinuousClock.Instant?
    private var startNowRequested = false

    init(
        warmer: PlaybackWarming = PlaybackTileWarmer(),
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async -> Void = { duration in
            try? await Task.sleep(for: duration)
        }
    ) {
        self.warmer = warmer
        self.now = now
        self.sleep = sleep
    }

    var isReady: Bool { phase == .ready }

    /// Begin the pre-roll. `prepare` builds the playback and its route
    /// plan (off-main inside); `onPrepared` mounts the map with the
    /// plan; `initialFramingRendered` reports the map's first fully
    /// rendered frame. The returned task is the whole pre-roll; it
    /// completes when the phase reaches `.ready`.
    func start(
        size: CGSize,
        speed: Double,
        prepare: @escaping @MainActor () async -> PlaybackRoutePlanData,
        onPrepared: @escaping @MainActor (PlaybackRoutePlanData) -> Void,
        initialFramingRendered: @escaping () -> Bool
    ) {
        runTask?.cancel()
        startedAt = now()
        startNowRequested = false
        phase = .locating
        progress = 0
        showsCard = false
        runTask = Task { [weak self] in
            guard let self else { return }
            let cardTask = Task { [weak self] in
                await self?.sleep(.milliseconds(300))
                guard let self, self.phase != .ready else { return }
                self.showsCard = true
            }
            let data = await prepare()
            onPrepared(data)
            self.phase = .warming
            let framings = data.routePlan
            let full = PlaybackRoutePlan.fullWindow(
                from: framings, window: Self.fullWindowSeconds * speed
            )
            let tail = PlaybackRoutePlan.coarseTail(from: framings, after: full)
            // Warm in slices so progress moves and the Start now /
            // budget checks run between slices.
            var warmedCount = 0
            for framing in full {
                if self.startNowRequested || self.budgetExpired { break }
                await self.warmer.warm([framing], size: size)
                warmedCount += 1
                self.progress = full.isEmpty ? 1 : Double(warmedCount) / Double(full.count)
            }
            if !self.startNowRequested, !self.budgetExpired {
                // Coarse tail with whatever budget remains. It runs as
                // its own task, sliced with budget checks, so it never
                // delays readiness: the render wait below proceeds in
                // parallel, and the look-ahead takes over once playing.
                self.tailTask?.cancel()
                self.tailTask = Task { [weak self] in
                    guard let self else { return }
                    for framing in tail {
                        if Task.isCancelled || self.startNowRequested || self.budgetExpired { break }
                        await self.warmer.warm([framing], size: size)
                    }
                }
            }
            // Readiness also waits for the first rendered frame of the
            // mounted map (or its fallback), unless the user or the
            // budget already released us.
            let mountDeadline = self.now() + .seconds(Self.initialRenderFallback)
            while !initialFramingRendered(),
                  self.now() < mountDeadline,
                  !self.startNowRequested,
                  !self.budgetExpired {
                await self.sleep(.milliseconds(50))
            }
            self.progress = 1
            // Honour the card's minimum visible time.
            if self.showsCard {
                await self.sleep(.milliseconds(600))
            }
            cardTask.cancel()
            self.showsCard = false
            self.phase = .ready
        }
    }

    /// The user tapped Start now: readiness no longer waits for warmth.
    func startNow() {
        startNowRequested = true
    }

    /// Rolling look-ahead while playback runs: warm the framings coming
    /// due in the next `within` playback seconds that are not warm yet.
    /// Bounded per call; the view calls it on a timer.
    func warmLookAhead(framings: [PlaybackFraming], after playbackTime: Double, within: Double, size: CGSize) async {
        let upcoming = framings.filter {
            $0.playbackTime > playbackTime
                && $0.playbackTime <= playbackTime + within
                && !warmer.warmedKeys.contains($0.key)
        }
        guard !upcoming.isEmpty else { return }
        await warmer.warm(Array(upcoming.prefix(4)), size: size)
    }

    /// Pre-warm the framings a scrub is about to need, racing a budget:
    /// when the budget wins, in-flight snapshots are cancelled and the
    /// caller proceeds (the frames simply render live).
    func prewarmAfterScrub(framings: [PlaybackFraming], after playbackTime: Double, size: CGSize, budget: Duration = .seconds(1)) async {
        let upcoming = framings.filter {
            $0.playbackTime >= playbackTime && !warmer.warmedKeys.contains($0.key)
        }
        guard !upcoming.isEmpty else { return }
        let targets = Array(upcoming.prefix(3))
        let sleepFn = self.sleep
        // Race the warm against the budget with two actor-inheriting
        // tasks and a shared flag (a task group trips the region
        // isolation checker here; see PlaybackTileWarmer.warm).
        let flag = ScrubRaceFlag()
        let warmTask = Task { @MainActor in
            await warmer.warm(targets, size: size)
            if flag.warmed == nil { flag.warmed = true }
        }
        let budgetTask = Task { @MainActor in
            await sleepFn(budget)
            if flag.warmed == nil { flag.warmed = false }
        }
        while flag.warmed == nil {
            await sleepFn(.milliseconds(10))
        }
        if flag.warmed == false {
            warmer.cancelAll()
        }
        warmTask.cancel()
        budgetTask.cancel()
    }

    /// Stop everything (the view went away).
    func stop() {
        runTask?.cancel()
        runTask = nil
        tailTask?.cancel()
        tailTask = nil
        warmer.cancelAll()
    }

    private var budgetExpired: Bool {
        guard let startedAt else { return false }
        return now() - startedAt >= .seconds(Self.budget)
    }
}

/// What `PlaybackPrepare` hands the pre-roll: the built playback and
/// its route plan.
typealias PlaybackRoutePlanData = PlaybackPrepare.Prepared

/// Shared flag for the scrub pre-warm race (see
/// `PlaybackPreroll.prewarmAfterScrub`).
@MainActor
private final class ScrubRaceFlag {
    var warmed: Bool?
}
