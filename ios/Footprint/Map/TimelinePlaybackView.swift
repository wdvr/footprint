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
    @StateObject private var exporter = PlaybackVideoExporter()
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
    /// The live map view, handed over by `CountryMapView` when it is
    /// created, so the play loop can snapshot what it actually rendered.
    @State private var liveMapBox = WeakMapViewBox()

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
        playback.latestStop.map { Self.dateFormatter.string(from: $0.date) } ?? ""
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

    var body: some View {
        ZStack {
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
                entryFlags: playback.visibleEntryFlags,
                journeyTrailMode: trailMode,
                onMapViewReady: { mapView in liveMapBox.mapView = mapView }
            )
            .ignoresSafeArea()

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
            PerfTrace.measure(name: "footprint.playback.prepare", operation: "playback.prepare") {
                // The timeline data is (re)built here: any frames an earlier
                // state of it rendered name the wrong pictures now.
                frameCache.clear()
                let attributed = Self.attributedVisitPoints(from: visitedPlaces)
                playback.visitPoints = attributed.map(\.plain)
                // Stops sit where the user first entered each region, never
                // at a region center (owner ruling, Nov 28 2026: "Drop center
                // of country at all, never go there unless user went
                // there"). See RegionEntryPoints.
                playback.stops = RegionEntryPoints.assignCoordinates(
                    to: playback.stops, points: attributed,
                    rings: RegionBoundaries.load(for: playback.stops))
            }
            if !reduceMotion, !isPlaying, playback.revealedCount == 0 { startPlayback() }
        }
        .onDisappear {
            pausePlayback()
            exporter.cancel()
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
                        startPlayback()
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
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Rewind to start")

                Button {
                    isPlaying ? pausePlayback() : startPlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.white)
                }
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
        playTask?.cancel()
        playTask = Task { @MainActor in
            let clock = ContinuousClock()
            var last = clock.now
            // Perf tracing (feedback round, Nov 28 2026): one transaction per
            // 300-tick window carrying the tick cost stats, so a phone run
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
                try? await Task.sleep(for: .milliseconds(33))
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
                if tickCount >= 300 {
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
                    if let shownTime { captureLiveFrame(atPlaybackTime: shownTime) }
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
    private func captureLiveFrame(atPlaybackTime time: Double) {
        guard let mapView = liveMapBox.mapView, mapView.bounds.width > 0 else { return }
        let size = mapView.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            mapView.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        frameCache.store(image, atPlaybackTime: time)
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
                subdivisionKey: city.subdivisionCode)
        }
        points += PhotoLocationStore.shared.load().map { location in
            AttributedVisitPoint(
                coordinate: GeoPoint(latitude: location.latitude, longitude: location.longitude),
                date: location.earliestDate ?? .distantPast,
                countryCode: location.countryCode,
                subdivisionKey: location.countryCode.flatMap { code in
                    location.stateCode.map { "\(code)-\($0)" }
                })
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
