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
                journeyTrailMode: trailMode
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
            let centers = RegionCenters.centers(for: playback.stops)
            for index in playback.stops.indices {
                playback.stops[index].coordinate = centers[playback.stops[index].id]
            }
            playback.visitPoints = Self.visitPoints(from: visitedPlaces)
            if !reduceMotion, !isPlaying, playback.revealedCount == 0 { startPlayback() }
        }
        .onDisappear { pausePlayback() }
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
            }
        }
        .onChange(of: trailMode) { _, newValue in
            AppSettings.shared.playbackTrailMode = newValue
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
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled else { break }
                let now = clock.now
                playback.advance(by: (now - last) / .seconds(1), speed: playbackSpeed.rawValue)
                last = now
                if playback.isAtEnd {
                    isPlaying = false
                    break
                }
            }
        }
    }

    private func pausePlayback() {
        isPlaying = false
        playTask?.cancel()
        playTask = nil
    }

    private func flagEmoji(for countryCode: String) -> String {
        CountryFlag.emoji(for: countryCode)
    }

    /// The recorded visits landmarks are earned against: visited gazetteer cities
    /// (at their real coordinates, dated by their first visit) plus the user's
    /// geotagged photo clusters (dated by their earliest photo). Region membership
    /// alone earns nothing: a landmark counts only when one of these points came
    /// within about 15 km of it.
    private static func visitPoints(from places: [VisitedPlace]) -> [VisitPoint] {
        let records = places.map(\.cityVisitRecord)
        let firstDates = CityCounting.firstVisitDates(from: records)
        let gazetteer = CityGazetteer.bundledOrEmpty
        var points: [VisitPoint] = CityCounting.visitedCityIDs(from: records).compactMap { id in
            guard let city = gazetteer.city(id: id) else { return nil }
            return VisitPoint(coordinate: GeoPoint(latitude: city.latitude, longitude: city.longitude),
                              date: firstDates[id] ?? .distantPast)
        }
        points += PhotoLocationStore.shared.load().map {
            VisitPoint(coordinate: GeoPoint(latitude: $0.latitude, longitude: $0.longitude),
                       date: $0.earliestDate ?? .distantPast)
        }
        return points
    }
}

/// Representative points for timeline stops: a point inside each region's largest landmass, so a
/// country's overseas islands do not drag its point out to sea. Subdivisions without a bundled
/// boundary file (e.g. German states) use the subdivision points in `world_states.json`.
enum RegionCenters {
    static func centers(for stops: [TimelineStop]) -> [String: GeoPoint] {
        var countries: [String: GeoPoint] = [:]
        for boundary in GeoJSONParser.parseCountries() {
            let code = boundary.id == "CN-TW" ? "TW" : boundary.id
            if let point = center(of: boundary.polygons) { countries[code] = point }
        }
        var subdivisions: [String: GeoPoint] = [:]
        let listed = worldStatePoints()
        for country in Set(stops.filter { !$0.isCountry }.map(\.countryCode)) {
            for boundary in GeoJSONParser.parseStates(forCountry: country) {
                if let point = center(of: boundary.polygons) {
                    subdivisions["\(country)-\(SubdivisionCode.short(boundary.id))"] = point
                }
            }
            for state in GeographicData.states(for: country) where subdivisions["\(country)-\(state.id)"] == nil {
                let name = listedNames["\(country)-\(state.id)"] ?? state.name
                subdivisions["\(country)-\(state.id)"] = listed[country]?[normalized(name)]
            }
        }
        var result: [String: GeoPoint] = [:]
        for stop in stops {
            result[stop.id] = stop.isCountry
                ? countries[stop.regionCode]
                : subdivisions["\(stop.countryCode)-\(stop.regionCode)"] ?? countries[stop.countryCode]
        }
        return result
    }

    static func center(of polygons: [MKPolygon]) -> GeoPoint? {
        func area(_ polygon: MKPolygon) -> Double { polygon.boundingMapRect.width * polygon.boundingMapRect.height }
        guard let largest = polygons.max(by: { area($0) < area($1) }) else { return nil }
        let ring = UnsafeBufferPointer(start: largest.points(), count: largest.pointCount).map {
            GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        return GeoPoint.interiorPoint(of: ring)
    }

    /// Subdivisions named differently in `world_states.json`.
    private static let listedNames = [
        "DE-HE": "Hessen",
        "MX-COA": "Coahuila de Zaragoza",
        "MX-MEX": "Estado de México",
        "MX-MIC": "Michoacán de Ocampo",
        "MX-VER": "Veracruz de Ignacio de la Llave",
    ]

    private struct ListedState: Decodable {
        let name: String
        let lat: String
        let lng: String
    }

    /// Country code -> normalized subdivision name -> point.
    private static func worldStatePoints() -> [String: [String: GeoPoint]] {
        guard let url = Bundle.main.url(forResource: "world_states", withExtension: "json", subdirectory: "GeoData")
                ?? Bundle.main.url(forResource: "world_states", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: [ListedState]].self, from: data)
        else { return [:] }
        return decoded.mapValues { states in
            var points: [String: GeoPoint] = [:]
            for state in states {
                if let lat = Double(state.lat), let lng = Double(state.lng) {
                    points[normalized(state.name)] = GeoPoint(latitude: lat, longitude: lng)
                }
            }
            return points
        }
    }

    private static func normalized(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: " state", with: "")
            .replacingOccurrences(of: " province", with: "")
            .trimmingCharacters(in: .whitespaces)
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
