import MapKit
import SwiftUI

/// Movie-style playback of the travel history: a journey line flies from place to place in the
/// order they were first visited, filling the map in and standing landmarks up as it goes.
struct TimelinePlaybackView: View {
    let visitedPlaces: [VisitedPlace]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var playback: TimelinePlayback
    @State private var isPlaying = false
    @State private var playbackSpeed: PlaybackSpeed = .normal
    @State private var trailMode: AppSettings.PlaybackTrailMode = AppSettings.shared.playbackTrailMode
    @State private var resumeAfterScrub = false
    @State private var selectedCountry: String? = nil
    @State private var centerOnUserLocation = false
    @State private var playTask: Task<Void, Never>?
    // The exporter is owned app-wide (Track C, Dec 1 2026): leaving this
    // screen no longer cancels a running export, and its progress lives
    // in the Dynamic Island while it runs in the background.
    @ObservedObject private var exporter = PlaybackExportCenter.shared.exporter
    @State private var showExportSheet = false
    /// The frames this playback renders while the user watches, kept so
    /// the video export can reuse them instead of re-rendering the whole
    /// timeline (fix round 2, Nov 29 2026). Sized to the export's render:
    /// the full screen at 2x, exactly what the export sheet asks for; if
    /// the live map's size ever differs, the exporter's size check simply
    /// ignores the cache.
    @State private var frameCache = PlaybackFrameCache(
        pixelSize: CGSize(width: UIScreen.main.bounds.width * 2,
                          height: UIScreen.main.bounds.height * 2))
    /// The last frame filed in the cache, reduced to a comparable
    /// signature (the same ingredients the exporter's own frame reuse
    /// keys on; see FrameSignature in PlaybackVideoExporter). While a
    /// playback dwells, consecutive ticks draw the same frame, and
    /// re-snapshotting it every 33 ms anyway (a full-screen map render
    /// at 2x on the main thread, inside the measured tick) was the
    /// tick's largest single cost (playback perf, Nov 29 2026). The
    /// capture is skipped while the signature stands; the export loses
    /// nothing, because its own dedup reuses one dwell frame for the
    /// whole dwell, and any moment the cache lacks is re-rendered by
    /// the export's deterministic path.
    @State private var lastCaptureSignature: CaptureSignature?
    /// When the last frame was filed in the cache. Captures are throttled
    /// (see `captureLiveFrame`): the signature alone cannot throttle,
    /// because a moving camera changes it on essentially every tick.
    @State private var lastCaptureAt: Date = .distantPast

    private struct CaptureSignature: Equatable {
        let revealedCount: Int
        let tipLatitude: Int
        let tipLongitude: Int
        let trailCount: Int
        let landmarkIDs: [String]
        let flagStops: [Int]
        let regionCenterLatitude: Int
        let regionCenterLongitude: Int
        let regionSpanLatitude: Int
        let regionSpanLongitude: Int

        init(of playback: TimelinePlayback, region: MKCoordinateRegion) {
            revealedCount = playback.revealedCount
            let tip = playback.journeyTip
            tipLatitude = tip.map { Int(($0.latitude * 1000).rounded()) } ?? .min
            tipLongitude = tip.map { Int(($0.longitude * 1000).rounded()) } ?? .min
            trailCount = playback.journeyTrail.count
            landmarkIDs = playback.visibleLandmarks().map(\.id)
            flagStops = playback.visibleEntryFlags.map(\.stopIndex)
            regionCenterLatitude = Int((region.center.latitude * 100).rounded())
            regionCenterLongitude = Int((region.center.longitude * 100).rounded())
            regionSpanLatitude = Int((region.span.latitudeDelta * 100).rounded())
            regionSpanLongitude = Int((region.span.longitudeDelta * 100).rounded())
        }
    }
    /// The live map view, handed over by `CountryMapView` when it is
    /// created, so the play loop can snapshot what it actually rendered.
    @State private var liveMapBox = WeakMapViewBox()
    /// The map's follow/recenter control (playback round 3).
    @StateObject private var journeyControl = JourneyMapControl()
    /// The predictive pre-roll (playback round 3): builds the playback
    /// off the main actor, mounts the map at the opening framing, and
    /// warms the route's map tiles before playback starts.
    @StateObject private var preroll = PlaybackPreroll()
    /// The prepared route plan (framings + when each is needed), used
    /// for the opening region and the rolling look-ahead warm.
    @State private var routePlan: [PlaybackFraming] = []
    /// True once the prepared playback has replaced the bare one and
    /// the map may mount (at the opening framing, never at 0,0).
    @State private var mapReady = false
    /// True while a scrub-release pre-warm is in flight (the play
    /// button shows a spinner instead of the play glyph).
    @State private var isScrubWarming = false
    /// Last arrival haptic, for the 400 ms throttle.
    @State private var lastHapticAt: Date = .distantPast

    /// How many stops of playback a new place stays in the arrivals ticker.
    private let arrivalWindow = 2.0

    init(visitedPlaces: [VisitedPlace]) {
        self.visitedPlaces = visitedPlaces
        var playback = TimelinePlayback(stops: TimelineStop.stops(from: visitedPlaces))
        // The user's own answer applies from the first frame; the photo
        // inference (when they never answered) fills in from the task below.
        playback.homeCountryCode = AppSettings.shared.homeCountryCode
        _playback = State(initialValue: playback)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return f
    }()

    private var currentDateLabel: String {
        playback.displayDate.map { Self.dateFormatter.string(from: $0) } ?? ""
    }

    private var yearRange: (Int, Int) {
        guard let first = playback.stops.first, let last = playback.stops.last else { return (0, 0) }
        let cal = Calendar.current
        return (cal.component(.year, from: first.date), cal.component(.year, from: last.date))
    }

    private var visibleStateCodes: Set<String> {
        playback.visibleStateCodes(
            tracksStates: { AppSettings.shared.shouldTrackStates(for: $0) },
            subdivisions: { GeographicData.states(for: $0).map(\.id) }
        )
    }

    /// Landmarks earned near the stop the journey is currently visiting,
    /// promoted to full glyphs while the journey is there (see
    /// LandmarkDisplaySelector). The journey camera never zooms past a
    /// 10 degree span, so without this the city-tier sights (Taipei 101,
    /// the Kremlin) could only ever stand as minimal dots during
    /// playback, and the owner never saw a landmark (Dec 1 2026).
    private var promotedLandmarkIDs: Set<String> {
        guard let anchor = playback.latestStop?.coordinate else { return [] }
        return Set(playback.visibleLandmarks()
            .filter { $0.coordinate.distanceMeters(to: anchor) <= 30_000 }
            .map(\.id))
    }

    var body: some View {
        ZStack {
            // The map mounts only once the playback is prepared, at the
            // opening framing (playback round 3): before that there is
            // no map to paint the world rect at 0,0, and once mounted it
            // fades in on its first fully rendered frame.
            if mapReady {
                CountryMapView(
                    visitedCountryCodes: playback.visibleCountryCodes,
                    bucketListCountryCodes: [],
                    visitedStateCodes: visibleStateCodes,
                    bucketListStateCodes: [],
                    selectedCountry: $selectedCountry,
                    centerOnUserLocation: $centerOnUserLocation,
                    journeyTrail: playback.journeyTrail,
                    journeyTip: playback.journeyTip,
                    landmarks: playback.visibleLandmarks(),
                    promotedLandmarkIDs: promotedLandmarkIDs,
                    entryFlags: playback.visibleEntryFlags,
                    journeyTrailMode: trailMode,
                    onMapViewReady: { mapView in liveMapBox.mapView = mapView },
                    journeyControl: journeyControl,
                    initialRegion: routePlan.first?.camera.coordinateRegion,
                    journeyClock: playback.pacing.time(atPosition: playback.position)
                )
                .ignoresSafeArea()
                .opacity(journeyControl.hasRenderedInitialFraming ? 1 : 0)
            } else {
                Color.black.ignoresSafeArea()
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                if playback.stops.isEmpty {
                    emptyState
                } else {
                    arrivals
                    controls
                }
            }

            if preroll.showsCard {
                preparingCard
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            if reduceMotion { playback.skipToEnd() }
        }
        .task {
            if playback.homeCountryCode == nil {
                playback.homeCountryCode = await AppSettings.shared.resolvedHomeCountryCode()
            }
            let homeCountryCode = playback.homeCountryCode
            let bareStops = playback.stops
            preroll.start(
                size: UIScreen.main.bounds.size,
                speed: playbackSpeed.rawValue,
                prepare: {
                    // The timeline data is (re)built here: any frames an
                    // earlier state of it rendered name the wrong
                    // pictures now.
                    frameCache.clear()
                    lastCaptureSignature = nil
                    lastCaptureAt = .distantPast
                    let attributed = Self.attributedVisitPoints(from: visitedPlaces)
                    // The route is the journey itself, bucketed from
                    // the recorded points (JourneyRoute, Dec 1 2026):
                    // every visited place on earth plays, not only the
                    // countries with subdivision coverage, and stops sit
                    // where the user actually went, never at a region
                    // center (owner ruling, Nov 28 2026). A user with
                    // no dated points at all keeps the place-row route:
                    // RegionEntryPoints.resolveRoute dates its undated
                    // stops by their entry evidence and drops the ones
                    // with no dated evidence at all, so an undated
                    // import batch cannot play at its markedAt instant.
                    // The attribution and assignment stay on the main
                    // actor, as before; the landmark index builds once,
                    // off it, in PlaybackPrepare.
                    let rings = RegionBoundaries.load(for: bareStops)
                    let assigned = PerfTrace.measure(name: "footprint.playback.prepare", operation: "playback.prepare") {
                        let journey = JourneyRoute.stops(from: attributed, rings: rings)
                        return journey.isEmpty
                            ? RegionEntryPoints.resolveRoute(to: bareStops, points: attributed, rings: rings)
                            : journey
                    }
                    // Route diagnostics (Dec 2026): freeze exactly what
                    // built this route, so a wrong leg can be traced to
                    // the record behind it. Stored on device; uploaded
                    // only when the owner enabled it in Settings.
                    RouteDiagnostics.record(stops: assigned, places: visitedPlaces, points: attributed)
                    return await PlaybackPrepare.run(PlaybackPrepare.Inputs(
                        stops: assigned,
                        visitPoints: attributed.map(\.plain),
                        homeCountryCode: homeCountryCode
                    ))
                },
                onPrepared: { data in
                    var prepared = data.playback
                    if reduceMotion { prepared.skipToEnd() }
                    playback = prepared
                    routePlan = data.routePlan
                    mapReady = true
                },
                initialFramingRendered: { journeyControl.hasRenderedInitialFraming }
            )
        }
        .onChange(of: preroll.phase) { _, phase in
            // Autoplay exactly when the pre-roll says the start is warm
            // (the old code started as soon as the main-actor prepare
            // finished, tiles cold and camera at the world rect).
            if phase == .ready, !reduceMotion, !isPlaying, playback.revealedCount == 0 {
                startPlayback()
            }
        }
        .onChange(of: playback.visibleEntryFlags.count) { _, _ in
            // A soft tick as each entry flag lands (playback round 3),
            // throttled so a burst of reveals stays one gesture.
            guard isPlaying, Date().timeIntervalSince(lastHapticAt) > 0.4 else { return }
            lastHapticAt = Date()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .onDisappear {
            pausePlayback()
            // A running export is NOT cancelled here anymore (Track C):
            // it belongs to the app now, keeps rendering in the
            // background, and resumes from its saved segments if the
            // system interrupts it.
            preroll.stop()
        }
        .sheet(isPresented: $showExportSheet) {
            PlaybackExportSheet(
                playback: playback,
                initialSpeed: playbackSpeed,
                trailMode: trailMode,
                mapSize: UIScreen.main.bounds.size,
                exporter: exporter,
                frameCache: frameCache
            )
        }
    }

    // MARK: - Overlays

    private var topBar: some View {
        VStack(spacing: 6) {
            HStack {
                Button {
                    pausePlayback()
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                }
                .accessibilityLabel("Close playback")

                // Route trace export (owner request, Dec 1 2026): the
                // trace is frozen at prepare time, so it can be shared
                // at any point in playback, paused or playing, without
                // watching the journey to the end. Same file and
                // mechanism as the Settings export; the Settings toggle
                // and the upload behaviour are untouched.
                if FileManager.default.fileExists(atPath: RouteTraceStore.fileURL.path) {
                    ShareLink(item: RouteTraceStore.fileURL) {
                        Label("Export trace", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.45), in: Capsule())
                            .shadow(radius: 4)
                    }
                    .accessibilityLabel("Export route trace")
                }
                Spacer()
            }

            if !currentDateLabel.isEmpty {
                Text(currentDateLabel)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: currentDateLabel)

                let countries = playback.countryCount
                let places = playback.revealedCount
                HStack(spacing: 16) {
                    counter(value: countries, label: countries == 1 ? "country" : "countries")
                    counter(value: places, label: places == 1 ? "place" : "places")
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .background(
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private func counter(value: Int, label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Text("\(value)")
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.subheadline)
        }
        .foregroundStyle(.white.opacity(0.9))
        .shadow(color: .black.opacity(0.5), radius: 4)
        .accessibilityElement(children: .combine)
    }

    /// The pre-roll's "preparing" card (playback round 3): shown only
    /// when warming takes more than a beat, with a way to start anyway.
    /// Autoplay never waits for the card, only for readiness.
    private var preparingCard: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Preparing your journey")
                    .font(.headline)
                    .foregroundStyle(.white)
                ProgressView(value: preroll.progress)
                    .frame(width: 180)
                    .tint(.white)
                Button("Start now") {
                    preroll.startNow()
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.white.opacity(0.2), in: Capsule())
                .accessibilityLabel("Start playback now")
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var emptyState: some View {
        Text("Mark places as visited to play back your journey.")
            .font(.headline)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(20)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.bottom, 60)
    }

    /// The last few places to appear, fading out as playback moves on.
    private var arrivals: some View {
        let recent = playback.recentStops(window: arrivalWindow)
        return VStack(spacing: 8) {
            ForEach(recent.reversed(), id: \.stop.id) { item in
                HStack(spacing: 8) {
                    Text(flagEmoji(for: item.stop.countryCode)).font(.title2)
                    Text(item.stop.regionName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .opacity(1 - item.age * item.age)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: recent.map(\.stop.id))
        .padding(.bottom, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Recently visited: \(recent.map(\.stop.regionName).joined(separator: ", "))"))
        .accessibilityHidden(recent.isEmpty)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            // Recenter (playback round 3): visible exactly while the
            // user has taken the map over during a journey; tapping it
            // glides the camera back to the playback head and resumes
            // following.
            if !journeyControl.isFollowing, !playback.journeyPath.isEmpty, preroll.phase == .ready {
                HStack {
                    Spacer()
                    Button {
                        journeyControl.recenter()
                    } label: {
                        Image(systemName: "scope")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.4), radius: 4)
                    }
                    .accessibilityLabel("Recenter on journey")
                }
            }
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { playback.progress },
                        set: { playback.seek(toProgress: $0) }
                    )
                ) { editing in
                    if editing {
                        resumeAfterScrub = isPlaying
                        pausePlayback()
                    } else if resumeAfterScrub, !playback.isAtEnd {
                        // Warm where the head is about to go before
                        // resuming (playback round 3): a beat at most,
                        // with a spinner on the play button meanwhile.
                        resumeAfterScrub = false
                        isScrubWarming = true
                        let targetTime = playback.pacing.time(atPosition: playback.position)
                        let plan = routePlan
                        Task { @MainActor in
                            await preroll.prewarmAfterScrub(
                                framings: plan, after: targetTime,
                                size: UIScreen.main.bounds.size)
                            isScrubWarming = false
                            startPlayback()
                        }
                    }
                }
                .tint(.white)
                .background(alignment: .leading) {
                    GeometryReader { proxy in
                        ForEach(playback.yearMarkers(), id: \.year) { marker in
                            Capsule()
                                .fill(.white.opacity(0.45))
                                .frame(width: 2, height: 10)
                                .position(x: proxy.size.width * marker.progress, y: proxy.size.height / 2)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .accessibilityLabel("Timeline position")
                .accessibilityValue(currentDateLabel)

                let (startYear, endYear) = yearRange
                if startYear != endYear {
                    HStack {
                        Text(String(startYear))
                        Spacer()
                        Text(String(endYear))
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                }
            }

            HStack(spacing: 24) {
                Button {
                    pausePlayback()
                    playback.rewind()
                    // The follow state resets on the next map update;
                    // recenter onto the opening framing right after it.
                    DispatchQueue.main.async {
                        journeyControl.recenter(animated: false)
                    }
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Rewind to start")

                Button {
                    isPlaying ? pausePlayback() : startPlayback()
                } label: {
                    if isScrubWarming {
                        ProgressView()
                            .tint(.white)
                            .font(.largeTitle)
                    } else {
                        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.white)
                    }
                }
                .disabled(!isPlaying && preroll.phase != .ready)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                Menu {
                    ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
                        Button {
                            playbackSpeed = speed
                        } label: {
                            if playbackSpeed == speed {
                                Label(speed.label, systemImage: "checkmark")
                            } else {
                                Text(speed.label)
                            }
                        }
                    }
                } label: {
                    Text(playbackSpeed.label)
                        .monospacedDigit()
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.2))
                        .clipShape(Capsule())
                }
                .accessibilityLabel("Playback speed")
                .accessibilityValue(playbackSpeed.label)

                Menu {
                    ForEach(AppSettings.PlaybackTrailMode.allCases, id: \.self) { mode in
                        Button {
                            trailMode = mode
                        } label: {
                            if trailMode == mode {
                                Label(mode.displayName, systemImage: "checkmark")
                            } else {
                                Text(mode.displayName)
                            }
                        }
                    }
                } label: {
                    Text("Trail: \(trailMode.shortName)")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.2))
                        .clipShape(Capsule())
                }
                .accessibilityLabel("Trail persistence")
                .accessibilityValue(trailMode.displayName)

                Button {
                    pausePlayback()
                    showExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Export video")
            }
        }
        .onChange(of: trailMode) { _, newValue in
            AppSettings.shared.playbackTrailMode = newValue
            // Cached frames were rendered under the old trail mode; the
            // export must not reuse them for a video in the new one.
            frameCache.clear()
            lastCaptureSignature = nil
            lastCaptureAt = .distantPast
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
    }

    // MARK: - Playback

    private func startPlayback() {
        guard !playback.stops.isEmpty else { return }
        if playback.isAtEnd { playback.rewind() }
        isPlaying = true
        // Playing always re-engages the follow camera (playback round
        // 3): if the user had taken the map over, Play glides back to
        // the head instead of playing on into empty space.
        journeyControl.recenter(animated: true)
        playTask?.cancel()
        playTask = Task { @MainActor in
            let clock = ContinuousClock()
            var last = clock.now
            // Perf tracing (feedback round, Nov 28 2026): one transaction per
            // 600-tick window carrying the tick cost stats, so a phone run
            // shows what a playback frame actually costs in GlitchTip.
            var tickTx = PerfTrace.start(name: "footprint.playback.ticks", operation: "playback.tick")
            var tickCount = 0
            var tickTotal = 0.0
            var tickMax = 0.0
            // The playback time the map is currently showing. It is captured
            // into the frame cache at the START of the next tick, once the
            // state it names has actually been rendered (fix round 2: the
            // export reuses the render the user just watched).
            var shownTime: Double? = nil
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled else { break }
                let now = clock.now
                let tickStart = Date()
                if let shownTime { captureLiveFrame(atPlaybackTime: shownTime) }
                playback.advance(by: (now - last) / .seconds(1), speed: playbackSpeed.rawValue)
                shownTime = playback.pacing.time(atPosition: playback.position)
                let tickDuration = Date().timeIntervalSince(tickStart)
                tickCount += 1
                tickTotal += tickDuration
                tickMax = max(tickMax, tickDuration)
                // Rolling look-ahead (playback round 3): about once a
                // second, warm the framings the next stretch of route
                // will need, so the pre-roll's warmth never runs out
                // mid-journey. Fire-and-forget: the warmer dedups and
                // caps itself, and playback never waits on it.
                if tickCount % 60 == 0 {
                    let aheadTime = playback.pacing.time(atPosition: playback.position)
                    let speed = playbackSpeed.rawValue
                    let plan = routePlan
                    Task { @MainActor in
                        await preroll.warmLookAhead(
                            framings: plan, after: aheadTime + speed,
                            within: 15 * speed, size: UIScreen.main.bounds.size)
                    }
                }
                if tickCount >= 600 {
                    tickTx?.set("ticks", tickCount)
                    tickTx?.set("tickAvgMs", tickTotal / Double(tickCount) * 1000)
                    tickTx?.set("tickMaxMs", tickMax * 1000)
                    tickTx?.finish()
                    tickTx = PerfTrace.start(name: "footprint.playback.ticks", operation: "playback.tick")
                    tickCount = 0
                    tickTotal = 0
                    tickMax = 0
                }
                last = now
                if playback.isAtEnd {
                    // Let the final frame render, then keep it for the
                    // export too: the last frame is the one the export
                    // most wants to reuse.
                    try? await Task.sleep(for: .milliseconds(120))
                    if let shownTime { captureLiveFrame(atPlaybackTime: shownTime, force: true) }
                    isPlaying = false
                    break
                }
            }
            tickTx?.finish()
        }
    }

    private func pausePlayback() {
        isPlaying = false
        playTask?.cancel()
        playTask = nil
    }

    /// Snapshot the live map exactly as it stands (unbranded; the exporter
    /// burns the branding in per frame) at the export's render scale, and
    /// file it in the frame cache under the playback time it shows.
    /// Skipped while the drawn frame is unchanged since the last filed
    /// one (see `lastCaptureSignature`).
    private func captureLiveFrame(atPlaybackTime time: Double, force: Bool = false) {
        guard let mapView = liveMapBox.mapView, mapView.bounds.width > 0 else { return }
        // Throttled (playback smoothness, Dec 1 2026): a full-screen 2x
        // drawHierarchy snapshot of the map is the play tick's largest
        // cost by far, and while the camera travels the signature below
        // changes on essentially every tick, so unthrottled capture ran
        // it at the full tick rate and held playback at 5-10 fps. The
        // export loses nothing at ~6 captures a second: its own dedup
        // reuses one frame across a dwell, and its deterministic path
        // re-renders any moment the cache lacks.
        let now = Date()
        guard force || now.timeIntervalSince(lastCaptureAt) >= 0.15 else { return }
        let signature = CaptureSignature(of: playback, region: mapView.region)
        guard signature != lastCaptureSignature else { return }
        let size = mapView.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            mapView.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        frameCache.store(image, atPlaybackTime: time)
        lastCaptureSignature = signature
        lastCaptureAt = now
    }

    private func flagEmoji(for countryCode: String) -> String {
        CountryFlag.emoji(for: countryCode)
    }

    /// The recorded visits landmarks are earned against: visited gazetteer cities
    /// (at their real coordinates, dated by their first visit) plus the user's
    /// geotagged photo clusters (dated by their earliest photo). Region membership
    /// alone earns nothing: a landmark counts only when one of these points came
    /// within about 15 km of it. The points keep the region attribution their
    /// source carries, which is also what plants each stop at the user's first
    /// entered place in its region (see RegionEntryPoints).
    private static func attributedVisitPoints(from places: [VisitedPlace]) -> [AttributedVisitPoint] {
        let records = places.map(\.cityVisitRecord)
        let firstDates = CityCounting.firstVisitDates(from: records)
        let gazetteer = CityGazetteer.bundledOrEmpty
        var points: [AttributedVisitPoint] = CityCounting.visitedCityIDs(from: records).compactMap { id in
            guard let city = gazetteer.city(id: id) else { return nil }
            return AttributedVisitPoint(
                coordinate: GeoPoint(latitude: city.latitude, longitude: city.longitude),
                date: firstDates[id] ?? .distantPast,
                countryCode: city.countryCode,
                subdivisionKey: city.subdivisionCode,
                source: .city,
                cityID: id)
        }
        points += PhotoLocationStore.shared.load().map { location in
            AttributedVisitPoint(
                coordinate: GeoPoint(latitude: location.latitude, longitude: location.longitude),
                date: location.earliestDate ?? .distantPast,
                countryCode: location.countryCode,
                subdivisionKey: location.countryCode.flatMap { code in
                    location.stateCode.map { "\(code)-\($0)" }
                },
                source: .photoCluster,
                clusterGridKey: location.gridKey,
                photoCount: location.photoCount,
                firstAssetHash: location.photoAssetIDs.first.map(DiagnosticsHash.truncatedSHA256),
                firstAssetID: location.photoAssetIDs.first)
        }
        return points
    }
}

/// A weak box for the live `MKMapView`, so the playback view can snapshot
/// the map its `CountryMapView` created without owning it.
private final class WeakMapViewBox {
    weak var mapView: MKMapView?
}

/// Boundary rings for the regions the timeline plays, in the shape
/// `RegionEntryPoints` consumes: they attribute visit points that carry no
/// region attribution of their own to a region by containment, so a stop can
/// still be planted at a real first entry. (This is the boundary half of the
/// old RegionCenters; the centers themselves are gone by the owner's ruling:
/// nothing in playback may target a region's center.)
enum RegionBoundaries {
    static func load(for stops: [TimelineStop]) -> RegionRings {
        var rings = RegionRings()
        for boundary in GeoJSONParser.parseCountries() {
            let code = boundary.id == "CN-TW" ? "TW" : boundary.id
            rings.countries[code] = boundary.polygons.map(ring(of:))
        }
        for country in Set(stops.filter { !$0.isCountry }.map(\.countryCode)) {
            for boundary in GeoJSONParser.parseStates(forCountry: country) {
                rings.subdivisions["\(country)-\(SubdivisionCode.short(boundary.id))"] = boundary.polygons.map(ring(of:))
            }
        }
        return rings
    }

    private static func ring(of polygon: MKPolygon) -> [GeoPoint] {
        UnsafeBufferPointer(start: polygon.points(), count: polygon.pointCount).map {
            GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
    }
}
/// Where the playback camera should look: a center and a span, in degrees.
struct JourneyCamera: Equatable, Sendable {
    var center: GeoPoint
    var latitudeDelta: Double
    var longitudeDelta: Double

    /// A step toward the target, so per-frame camera updates glide instead of jumping when
    /// a new leg starts. Longitude goes the short way around.
    func eased(toward target: JourneyCamera, factor: Double) -> JourneyCamera {
        var dLon = target.center.longitude - center.longitude
        if dLon > 180 { dLon -= 360 } else if dLon < -180 { dLon += 360 }
        var lon = center.longitude + dLon * factor
        if lon > 180 { lon -= 360 } else if lon < -180 { lon += 360 }
        return JourneyCamera(
            center: GeoPoint(latitude: center.latitude + (target.center.latitude - center.latitude) * factor,
                             longitude: lon),
            latitudeDelta: latitudeDelta + (target.latitudeDelta - latitudeDelta) * factor,
            longitudeDelta: longitudeDelta + (target.longitudeDelta - longitudeDelta) * factor
        )
    }
}

/// The camera framing for the journey revealed so far. Pure, so the follow behavior is
/// testable without a map: centered on the head of the path (the first stop at the start,
/// never on 0,0) and wide enough to hold the leg just travelled.
enum JourneyCameraPlanner {
    /// The narrowest framing: the first stop, and short hops.
    static let minimumSpan = 10.0
    /// How much wider than the last leg the frame is, so both ends of the leg sit inside it.
    static let legPadding = 2.4

    static func camera(for path: [GeoPoint]) -> JourneyCamera? {
        guard let head = path.last else { return nil }
        var latitudeDelta = minimumSpan
        var longitudeDelta = minimumSpan
        if path.count >= 2 {
            let previous = path[path.count - 2]
            let dLat = abs(head.latitude - previous.latitude)
            let rawDLon = abs(head.longitude - previous.longitude)
            let dLon = min(rawDLon, 360 - rawDLon)
            latitudeDelta = min(120, max(minimumSpan, dLat * legPadding))
            longitudeDelta = min(240, max(minimumSpan, dLon * legPadding))
        }
        return JourneyCamera(center: head, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
    }
}

#Preview {
    TimelinePlaybackView(visitedPlaces: [])
}
