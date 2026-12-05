import CoreLocation
import Foundation
import SwiftData

/// Glue between the pure detector and SwiftData (§3.2): stores samples, derives `Visit` rows,
/// and upserts `VisitedPlace` for countries, subdivisions and US counties.
@MainActor
final class VisitPipeline {
    static let shared = VisitPipeline()

    /// A place the pipeline recorded as visited for the first time (or again after removal).
    struct NewPlace: Hashable, Sendable {
        let countryCode: String
        let subdivisionCode: String?
        var countyFips: String? = nil
    }

    struct Status: Equatable, Sendable {
        var pendingSamples = 0
        var storedSamples = 0
        var visits = 0
        var lastRunAt: Date?
        var distanceKm = 0.0
    }

    /// Re-derive this far back before the oldest pending sample, so ongoing stays keep growing.
    static let lookback: TimeInterval = 36 * 3600
    /// §3.1 retention: raw samples are kept for a rolling 13 months.
    static let sampleRetention: TimeInterval = 395 * 86_400
    static let distanceDefaultsKey = "visitPipeline.distanceMeters"
    static let distanceCountedThroughKey = "visitPipeline.distanceCountedThrough"
    static let heldBackSinceKey = "visitPipeline.heldBackSince"
    static let lastRunDefaultsKey = "visitPipeline.lastRunAt"
    /// Place data version the retained samples were last re-resolved against (§5.4.2).
    static let resolvedDataVersionKey = "visitPipeline.resolvedDataVersion"

    private(set) var container: ModelContainer?
    var config = VisitDetectionConfig.default
    var calendar = Calendar.current
    var resolve: VisitDetector.Resolver = VisitPipeline.boundaryResolver
    var defaults: UserDefaults = .standard
    var cityLayer = CityLayer()

    init(container: ModelContainer? = nil) {
        self.container = container
    }

    func configure(container: ModelContainer) {
        self.container = container
    }

    /// On-device boundary matching; the geocoder is never the source of a record (§3.4).
    nonisolated static func boundaryResolver(_ latitude: Double, _ longitude: Double) -> PlaceKey? {
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard let match = GeoLocationMatcher.matchCoordinateNonisolated(coordinate) else { return nil }
        let subdivision = match.stateCode.map { String($0.split(separator: "-").last ?? Substring($0)) }
        // Puerto Rico is its own country in the app but its municipios are county equivalents.
        let countyState = !AppSettings.isCountiesEnabled ? nil
            : match.countryCode == "PR" ? "PR" : (match.countryCode == "US" ? subdivision : nil)
        let county = countyState.flatMap { CountyMatcher.shared.county(latitude: latitude, longitude: longitude, state: $0) }
        return PlaceKey(countryCode: match.countryCode, subdivisionCode: subdivision, countyFips: county)
    }

    // MARK: - Ingest

    /// Stores samples (dropping ones too inaccurate to be evidence) and runs the pipeline.
    @discardableResult
    func record(_ samples: [EvidenceSample], now: Date = Date()) -> [NewPlace] {
        guard let context = container?.mainContext else { return [] }
        var inserted = 0
        for sample in samples where sample.horizontalAccuracy >= 0 && sample.horizontalAccuracy <= config.maxAccuracyMeters {
            context.insert(LocationSample(
                timestamp: sample.timestamp, latitude: sample.latitude, longitude: sample.longitude,
                horizontalAccuracy: sample.horizontalAccuracy, source: sample.source
            ))
            inserted += 1
        }
        guard inserted > 0 else { return [] }
        try? context.save()
        return run(now: now)
    }

    // MARK: - Run

    @discardableResult
    func run(now: Date = Date()) -> [NewPlace] {
        guard let context = container?.mainContext else { return [] }
        let pending = (try? context.fetch(FetchDescriptor<LocationSample>(
            predicate: #Predicate { $0.processedAt == nil },
            sortBy: [SortDescriptor(\.timestamp)]
        ))) ?? []
        var newPlaces: [NewPlace] = []

        if let oldestPending = pending.first?.timestamp {
            // A stay held back as a possible layover stays in the window however late the next fix is.
            let heldBack = defaults.object(forKey: Self.heldBackSinceKey) as? Date ?? .distantFuture
            let windowStart = min(oldestPending.addingTimeInterval(-Self.lookback), heldBack)
            let window = (try? context.fetch(FetchDescriptor<LocationSample>(
                predicate: #Predicate { $0.timestamp >= windowStart },
                sortBy: [SortDescriptor(\.timestamp)]
            ))) ?? []
            let evidence = window.map(\.evidence)
            let analysis = VisitDetector.analyze(evidence, resolve: resolve, config: config, calendar: calendar)
            defaults.set(analysis.heldBackSince, forKey: Self.heldBackSinceKey)
            newPlaces = upsert(analysis.visits, windowStart: windowStart, in: context, now: now)
            if CityLayer.isEnabled(defaults) {
                recordCities(evidence, windowStart: windowStart, in: context, now: now)
            }

            accumulateDistance(window: window, now: now)
            for sample in pending {
                sample.processedAt = now
            }
        }

        let retentionCutoff = now.addingTimeInterval(-Self.sampleRetention)
        // Fetch-and-delete rather than a batch delete, which skips samples not yet saved to the store
        let expired = FetchDescriptor<LocationSample>(predicate: #Predicate { $0.timestamp < retentionCutoff })
        for sample in (try? context.fetch(expired)) ?? [] {
            context.delete(sample)
        }
        try? context.save()
        defaults.set(now, forKey: Self.lastRunDefaultsKey)
        return newPlaces
    }

    /// Re-derives visits from every retained sample when the place data changed (e.g. counties
    /// arriving), so samples recorded before the update still yield the new levels. Idempotent:
    /// re-derived visits merge into the rows they overlap.
    @discardableResult
    func reresolveIfNeeded(dataVersion: String, force: Bool = false, now: Date = Date()) -> [NewPlace] {
        guard force || defaults.string(forKey: Self.resolvedDataVersionKey) != dataVersion else { return [] }
        let places = reresolve(now: now)
        defaults.set(dataVersion, forKey: Self.resolvedDataVersionKey)
        return places
    }

    @discardableResult
    func reresolve(now: Date = Date()) -> [NewPlace] {
        guard let context = container?.mainContext else { return [] }
        let samples = (try? context.fetch(FetchDescriptor<LocationSample>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
        guard let first = samples.first?.timestamp else { return [] }
        let analysis = VisitDetector.analyze(samples.map(\.evidence), resolve: resolve, config: config, calendar: calendar)
        let newPlaces = upsert(analysis.visits, windowStart: first, in: context, now: now)
        if CityLayer.isEnabled(defaults) {
            recordCities(samples.map(\.evidence), windowStart: first, in: context, now: now)
        }
        try? context.save()
        return newPlaces
    }

    /// Records visits derived from imported history (a Google Timeline export) through the same
    /// upserts as live detection, so re-importing a file, or importing history the phone already
    /// recorded, extends the overlapping rows instead of counting a second visit. The imported
    /// samples themselves are never stored.
    @discardableResult
    func importVisits(
        _ visits: [DetectedVisit],
        cityVisits: [DetectedCityVisit],
        now: Date = Date()
    ) -> (places: [NewPlace], cityIds: [String]) {
        guard let context = container?.mainContext else { return ([], []) }
        let arrivals = visits.map(\.arrivedAt) + cityVisits.map(\.arrivedAt)
        guard let first = arrivals.min() else { return ([], []) }
        let places = upsert(visits.sorted { $0.arrivedAt < $1.arrivedAt }, windowStart: first, in: context, now: now)
        var cityIds: [String] = []
        if !cityVisits.isEmpty, let gazetteer = cityLayer.resolvedGazetteer {
            cityIds = CityVisitRecorder.upsert(
                cityVisits.sorted { $0.arrivedAt < $1.arrivedAt }, gazetteer: gazetteer,
                windowStart: first, in: context, now: now
            )
        }
        try? context.save()
        return (places, cityIds)
    }

    func status() -> Status {
        guard let context = container?.mainContext else { return Status() }
        return Status(
            pendingSamples: (try? context.fetchCount(FetchDescriptor<LocationSample>(
                predicate: #Predicate { $0.processedAt == nil }
            ))) ?? 0,
            storedSamples: (try? context.fetchCount(FetchDescriptor<LocationSample>())) ?? 0,
            visits: (try? context.fetchCount(FetchDescriptor<Visit>())) ?? 0,
            lastRunAt: defaults.object(forKey: Self.lastRunDefaultsKey) as? Date,
            // The log path is the floor that survives sample retention; the track adds the
            // movement between stays.
            distanceKm: max(defaults.double(forKey: Self.distanceDefaultsKey), logDistanceMeters()) / 1000
        )
    }

    /// Forgets every sample, derived visit and running total (Clear All Data / account deletion),
    /// so nothing recorded for one account feeds the next account's stats or medals.
    func eraseAll() {
        guard let context = container?.mainContext else { return }
        for visit in (try? context.fetch(FetchDescriptor<Visit>())) ?? [] {
            context.delete(visit)
        }
        for sample in (try? context.fetch(FetchDescriptor<LocationSample>())) ?? [] {
            context.delete(sample)
        }
        try? context.save()
        for key in [Self.distanceDefaultsKey, Self.distanceCountedThroughKey, Self.heldBackSinceKey, Self.lastRunDefaultsKey] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Private

    /// Distance over legs after the last counted sample only, so late-arriving samples (e.g. a
    /// delayed `CLVisit` arrival) never re-count legs already summed.
    private func accumulateDistance(window: [LocationSample], now: Date) {
        let countedThrough = defaults.object(forKey: Self.distanceCountedThroughKey) as? Date ?? .distantPast
        let track = window.filter { $0.timestamp >= countedThrough }.map(\.evidence)
        guard let last = track.last else { return }
        let meters = DistanceAccumulator.meters(track, config: config)
        defaults.set(defaults.double(forKey: Self.distanceDefaultsKey) + meters, forKey: Self.distanceDefaultsKey)
        defaults.set(last.timestamp, forKey: Self.distanceCountedThroughKey)
    }

    private func upsert(
        _ detected: [DetectedVisit],
        windowStart: Date,
        in context: ModelContext,
        now: Date
    ) -> [NewPlace] {
        // Visits re-derived from an overlapping window extend the row they came from, however long
        // ago that row started.
        // Grandfathered rows mirror user records, not stays, so detections never merge into them.
        var existing = ((try? context.fetch(FetchDescriptor<Visit>(
            predicate: #Predicate { ($0.departedAt ?? $0.arrivedAt) >= windowStart }
        ))) ?? []).filter { $0.evidence == .detected }
        var newPlaces: [NewPlace] = []

        for visit in detected {
            if let row = existing.first(where: { overlaps($0, visit) }) {
                let previousArrival = row.arrivedAt
                row.arrivedAt = min(row.arrivedAt, visit.arrivedAt)
                row.departedAt = max(row.departedAt ?? visit.departedAt, visit.departedAt)
                row.sampleCount = max(row.sampleCount, visit.sampleCount)
                // A GPS row's centroid feeds the GPS-only distance; other evidence never moves it.
                if visit.source == .gps || row.source != .gps {
                    row.centroidLat = visit.centroidLatitude
                    row.centroidLon = visit.centroidLongitude
                }
                let upgraded = visit.kind == .visited && row.kind == .transit
                if upgraded {
                    row.kindRaw = DetectedVisitKind.visited.rawValue
                }
                // Evidence that moved the arrival earlier (e.g. imported history) backdates the place.
                if upgraded || row.arrivedAt < previousArrival,
                   let place = upsertPlace(for: visit, isNewVisit: false, backdateOnly: !upgraded, in: context, now: now) {
                    newPlaces.append(place)
                }
            } else {
                let row = Visit(visit)
                context.insert(row)
                try? context.save()
                existing.append(row)
                if let place = upsertPlace(for: visit, isNewVisit: true, in: context, now: now) {
                    newPlaces.append(place)
                }
            }
        }
        return newPlaces
    }

    private func overlaps(_ row: Visit, _ visit: DetectedVisit) -> Bool {
        row.levelRaw == visit.level.rawValue
            && row.countryCode == visit.countryCode
            && row.subdivisionCode == visit.subdivisionCode
            && row.countyFips == visit.countyFips
            && row.arrivedAt <= visit.departedAt
            && (row.departedAt ?? row.arrivedAt) >= visit.arrivedAt
    }

    /// Returns the place if this visit newly marks it visited. `backdateOnly`: earlier evidence of a
    /// recorded visit, which may only move an already-visited place's date.
    private func upsertPlace(
        for visit: DetectedVisit, isNewVisit: Bool, backdateOnly: Bool = false, in context: ModelContext, now: Date
    ) -> NewPlace? {
        let regionType: VisitedPlace.RegionType
        let regionCode: String
        let regionName: String
        switch visit.level {
        case .country:
            guard let country = GeographicData.countries.first(where: { $0.id == visit.countryCode }) else { return nil }
            regionType = .country
            regionCode = country.id
            regionName = country.name
        case .subdivision:
            guard let code = visit.subdivisionCode,
                  let type = GeographicData.regionType(for: visit.countryCode),
                  let state = GeographicData.states(for: visit.countryCode).first(where: { $0.id == code })
            else { return nil }
            regionType = type
            regionCode = code
            regionName = state.name
        case .county:
            guard let fips = visit.countyFips, let county = CountyIndex.shared?.counties[fips] else { return nil }
            regionType = .usCounty
            regionCode = fips
            regionName = county.name
        }
        let visitType: VisitedPlace.VisitType = visit.kind == .visited ? .visited : .transit
        let typeRaw = regionType.rawValue
        let places = (try? context.fetch(FetchDescriptor<VisitedPlace>(
            predicate: #Predicate { $0.regionType == typeRaw && $0.regionCode == regionCode }
        ))) ?? []
        let newPlace = NewPlace(
            countryCode: visit.countryCode,
            subdivisionCode: visit.level == .country ? nil : visit.subdivisionCode,
            countyFips: visit.level == .county ? regionCode : nil
        )

        if let place = places.first(where: { !$0.isDeleted && $0.isVisited }) {
            var changed = false
            if isNewVisit {
                place.visitCount += 1
                changed = true
            }
            // A layover never dates a place the user counts as a full visit (§2.5).
            if visitType == .visited || place.isTransit, place.visitedDate.map({ visit.arrivedAt < $0 }) ?? true {
                place.visitedDate = visit.arrivedAt
                changed = true
            }
            if visitType == .visited, place.isTransit {
                place.visitType = visitType.rawValue
                changed = true
            }
            if changed {
                place.lastModifiedAt = now
                place.isSynced = false
            }
            return nil
        }
        if backdateOnly {
            return nil
        }

        // A bucket-list entry becomes visited; a place the user removed comes back only for a visit
        // that started after they removed it.
        let reusable = places.first { !$0.isDeleted && $0.isBucketList }
            ?? places.first { $0.isDeleted && isNewVisit && visit.arrivedAt > $0.lastModifiedAt }
        if let place = reusable {
            place.status = VisitedPlace.PlaceStatus.visited.rawValue
            place.visitType = visitType.rawValue
            place.isDeleted = false
            place.visitedDate = visit.arrivedAt
            place.visitCount = 1
            place.lastModifiedAt = now
            place.isSynced = false
            return newPlace
        }
        if places.contains(where: { $0.isDeleted }) {
            return nil
        }
        context.insert(VisitedPlace(
            regionType: regionType,
            regionCode: regionCode,
            regionName: regionName,
            visitType: visitType,
            visitedDate: visit.arrivedAt,
            markedAt: now,
            lastModifiedAt: now
        ))
        try? context.save()
        return newPlace
    }
}
