import Foundation

/// Where a timeline stop's date came from (see `TimelineStop.dateSource`).
enum StopDateSource: String, Equatable, Sendable {
    case visitedDate
    /// The place row carries no first-visit date; the stop plays at the
    /// date of the visit point that planted it (route resolution in
    /// `RegionEntryPoints.resolveRoute`, Dec 1 2026).
    case entryPoint
    case markedAt
}

/// One place appearing in timeline playback, in the order it was first visited.
struct TimelineStop: Identifiable, Equatable, Sendable {
    let id: String
    let date: Date
    let regionType: String
    let regionCode: String
    let regionName: String
    /// Country the place belongs to (itself for a country).
    let countryCode: String
    /// How much this stop matters to the story, priced into its dwell by
    /// `PlaybackPacing` (v2): a country arrival outweighs a subdivision, repeat
    /// visits and longer stays add weight, a transit stop weighs least. 1 is neutral.
    var weight: Double = 1
    /// Days the visit spanned (arrival to departure, at least 1), from the place's
    /// recorded dates. `PlaybackPacing` prices a major stop's guaranteed dwell from
    /// this, NOT from the spatial extent of its locations: a stop whose photos and
    /// places all share one coordinate still spanned real days.
    var spanDays: Int = 1
    var coordinate: GeoPoint?
    /// Where `date` came from (route diagnostics, Dec 2026): the place's
    /// recorded first-visit date; the date of the visit point that
    /// planted the stop, when the row carries no date of its own (see
    /// `RegionEntryPoints.resolveRoute`); or, before that resolution,
    /// the day the row was marked. A stop playing at its markedAt date
    /// is a stop whose position in the route says "when it was entered",
    /// not "when it happened", which is exactly the confusion the trace
    /// exists to name.
    var dateSource: StopDateSource = .visitedDate

    var isCountry: Bool { regionType == VisitedPlace.RegionType.country.rawValue }

    /// Parent country of each subdivision region type.
    static let regionTypeToCountry: [String: String] = [
        VisitedPlace.RegionType.usState.rawValue: "US",
        VisitedPlace.RegionType.canadianProvince.rawValue: "CA",
        VisitedPlace.RegionType.belgianProvince.rawValue: "BE",
        VisitedPlace.RegionType.dutchProvince.rawValue: "NL",
        VisitedPlace.RegionType.frenchRegion.rawValue: "FR",
        VisitedPlace.RegionType.spanishCommunity.rawValue: "ES",
        VisitedPlace.RegionType.italianRegion.rawValue: "IT",
        VisitedPlace.RegionType.germanState.rawValue: "DE",
        VisitedPlace.RegionType.ukCountry.rawValue: "GB",
        VisitedPlace.RegionType.russianFederalSubject.rawValue: "RU",
        VisitedPlace.RegionType.argentineProvince.rawValue: "AR",
        VisitedPlace.RegionType.australianState.rawValue: "AU",
        VisitedPlace.RegionType.mexicanState.rawValue: "MX",
        VisitedPlace.RegionType.brazilianState.rawValue: "BR",
        VisitedPlace.RegionType.japanesePrefecture.rawValue: "JP",
        VisitedPlace.RegionType.southKoreanProvince.rawValue: "KR",
        VisitedPlace.RegionType.norwegianCounty.rawValue: "NO",
        VisitedPlace.RegionType.turkishProvince.rawValue: "TR",
        VisitedPlace.RegionType.swedishCounty.rawValue: "SE",
        VisitedPlace.RegionType.chineseProvince.rawValue: "CN",
        VisitedPlace.RegionType.indianState.rawValue: "IN",
        VisitedPlace.RegionType.indonesianProvince.rawValue: "ID",
        VisitedPlace.RegionType.polishVoivodeship.rawValue: "PL",
        VisitedPlace.RegionType.czechRegion.rawValue: "CZ",
    ]

    /// Visited countries and subdivisions (not counties, not bucket list), oldest first; undated
    /// places use the day they were marked. A place recorded twice plays once, at its earliest date.
    static func stops(from places: [VisitedPlace]) -> [TimelineStop] {
        var seen = Set<String>()
        return places
            .filter { place in
                // Countries and subdivisions only: city-layer and named-region rows are not stops
                // (a Quebec City row must not play next to the Quebec province row).
                !place.isDeleted && place.isVisited
                    && (place.regionType == VisitedPlace.RegionType.country.rawValue
                        || regionTypeToCountry[place.regionType] != nil)
            }
            .map { place in
                // Country rows speak the canonical code (see CountryCode):
                // a row the boundary matcher planted as "CN-TW" and a row
                // sync planted as "TW" are the same place and must dedupe
                // into one stop here even before the data migration runs.
                let isCountry = place.regionType == VisitedPlace.RegionType.country.rawValue
                let regionCode = isCountry ? CountryCode.canonical(place.regionCode) : place.regionCode
                return TimelineStop(
                    id: "\(place.regionType):\(regionCode)",
                    date: place.visitedDate ?? place.markedAt,
                    regionType: place.regionType,
                    regionCode: regionCode,
                    regionName: place.regionName,
                    countryCode: isCountry
                        ? regionCode
                        : regionTypeToCountry[place.regionType] ?? place.regionCode,
                    weight: Self.stopWeight(for: place),
                    spanDays: place.visitDuration ?? 1,
                    dateSource: place.visitedDate != nil ? .visitedDate : .markedAt
                )
            }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .filter { seen.insert($0.id).inserted }
    }

    /// The pacing weight of one place, from the fields the app records today: country
    /// arrivals count most, then subdivisions; repeat visits and multi-day stays add
    /// weight (saturating); a transit/layover stop is a pass-through and weighs least.
    static func stopWeight(for place: VisitedPlace) -> Double {
        if place.isTransit { return 0.4 }
        var weight = place.regionType == VisitedPlace.RegionType.country.rawValue ? 1.75 : 1.0
        if place.visitCount > 1 {
            weight += min(0.9, 0.45 * log2(Double(place.visitCount)))
        }
        if let days = place.visitDuration, days > 1 {
            weight += min(0.8, Double(days - 1) * 0.08)
        }
        return min(3.5, weight)
    }
}

struct GeoPoint: Equatable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    /// A point inside the ring: the bounding-box middle when that is inside, otherwise the middle of
    /// the widest stretch of the ring along the box's middle latitude (for Norway, Vietnam, Croatia...).
    static func interiorPoint(of ring: [GeoPoint]) -> GeoPoint? {
        guard let first = ring.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for p in ring {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        let middle = GeoPoint(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        if contains(middle, in: ring) { return middle }
        let crossings = edges(of: ring).compactMap { a, b -> Double? in
            guard (a.latitude > middle.latitude) != (b.latitude > middle.latitude) else { return nil }
            return a.longitude + (middle.latitude - a.latitude) / (b.latitude - a.latitude) * (b.longitude - a.longitude)
        }.sorted()
        var best: (west: Double, east: Double)?
        for i in stride(from: 0, to: crossings.count - 1, by: 2) where crossings[i + 1] - crossings[i] > (best.map { $0.east - $0.west } ?? 0) {
            best = (crossings[i], crossings[i + 1])
        }
        guard let best else { return middle }
        return GeoPoint(latitude: middle.latitude, longitude: (best.west + best.east) / 2)
    }

    static func contains(_ point: GeoPoint, in ring: [GeoPoint]) -> Bool {
        var inside = false
        for (a, b) in edges(of: ring) where (a.latitude > point.latitude) != (b.latitude > point.latitude) {
            let longitude = a.longitude + (point.latitude - a.latitude) / (b.latitude - a.latitude) * (b.longitude - a.longitude)
            if point.longitude < longitude { inside.toggle() }
        }
        return inside
    }

    private static func edges(of ring: [GeoPoint]) -> [(GeoPoint, GeoPoint)] {
        guard ring.count > 1 else { return [] }
        return ring.indices.map { (ring[$0], ring[($0 + 1) % ring.count]) }
    }

    /// Great-circle distance in meters (haversine).
    func distanceMeters(to other: GeoPoint) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(latitude * .pi / 180) * cos(other.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(a)))
    }

    /// Great-circle central angle in degrees.
    func angularDistanceDegrees(to other: GeoPoint) -> Double {
        distanceMeters(to: other) / 111_194.9266
    }

    /// Point `fraction` of the way along the great circle to `other`, so legs bend like flight paths
    /// and cross the antimeridian the short way.
    func interpolated(to other: GeoPoint, fraction: Double) -> GeoPoint {
        func vector(_ p: GeoPoint) -> (Double, Double, Double) {
            let lat = p.latitude * .pi / 180, lon = p.longitude * .pi / 180
            return (cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        }
        let a = vector(self), b = vector(other)
        let dot = max(-1, min(1, a.0 * b.0 + a.1 * b.1 + a.2 * b.2))
        let angle = acos(dot)
        guard angle > 1e-9, abs(angle - .pi) > 1e-9 else { return fraction < 0.5 ? self : other }
        let wa = sin((1 - fraction) * angle) / sin(angle), wb = sin(fraction * angle) / sin(angle)
        let x = wa * a.0 + wb * b.0, y = wa * a.1 + wb * b.1, z = wa * a.2 + wb * b.2
        return GeoPoint(latitude: atan2(z, sqrt(x * x + y * y)) * 180 / .pi, longitude: atan2(y, x) * 180 / .pi)
    }
}

/// One recorded visit with a real location: a visited gazetteer city or a cluster of
/// geotagged photos. Landmark earning is judged against these points, never against
/// region membership: being somewhere in France is not being at the Eiffel Tower.
struct VisitPoint: Equatable, Sendable {
    let coordinate: GeoPoint
    /// When the visit happened; `distantPast` when the evidence carries no date.
    let date: Date
}

/// Which evidence stream produced an `AttributedVisitPoint`.
enum VisitPointSource: String, Equatable, Sendable {
    case photoCluster
    case city
}

/// A visit point with the region attribution its source carries: gazetteer
/// cities know their country and subdivision ("US-CA"); photo clusters know
/// their country and (where the rematch resolved it) their state code.
/// Attribution is what lets a stop be planted where the user actually first
/// entered its region instead of at a computed region center.
struct AttributedVisitPoint: Equatable, Sendable {
    let coordinate: GeoPoint
    /// When the visit happened; `distantPast` when the evidence carries no date.
    let date: Date
    var countryCode: String?
    /// "CC-SUB" key of the subdivision, when known.
    var subdivisionKey: String?
    /// Provenance for route diagnostics (Dec 2026): which evidence stream
    /// produced this point, and the record behind it, so a wrong point in
    /// the playback route can be traced to the exact photo cluster or city.
    /// All optional; points built outside the playback view carry none.
    var source: VisitPointSource = .photoCluster
    /// Photo cluster grid cell key (photo points only).
    var clusterGridKey: String? = nil
    /// Photos in the cluster (photo points only).
    var photoCount: Int? = nil
    /// Truncated SHA-256 of the cluster's first photo asset identifier:
    /// upload-safe, the full identifier below never leaves the device.
    var firstAssetHash: String? = nil
    /// The cluster's first photo asset local identifier. ON DEVICE ONLY:
    /// route diagnostics strips it from anything uploaded.
    var firstAssetID: String? = nil
    /// Gazetteer city id (city points only).
    var cityID: String? = nil

    var plain: VisitPoint { VisitPoint(coordinate: coordinate, date: date) }
}

/// Boundary rings used to attribute unattributed points to a region by
/// containment: country code -> rings, "CC-SUB" -> rings.
struct RegionRings: Equatable, Sendable {
    var countries: [String: [[GeoPoint]]] = [:]
    var subdivisions: [String: [[GeoPoint]]] = [:]
}

/// Where each stop sits on the map: the user's FIRST ENTERED place in the
/// stop's region (owner ruling, Nov 28 2026: "Flag should be where we first
/// enter... Drop center of country at all, never go there unless user went
/// there"). This replaces the old RegionCenters behaviour, which planted
/// every stop at its region's interior point, so the trail, the entry flags
/// and the follow camera all ran center-to-center through places the user
/// never went.
///
/// A stop's coordinate is the earliest located visit point inside its
/// region: first by the attribution the point carries, then by containment
/// in the region's boundary rings for points without attribution. Dated
/// points win over undated ones (an undated point's location is real but
/// its place in the entry order is unknown). A stop with no located point
/// in its region keeps a nil coordinate: the trail, flags and camera skip
/// it, and the region still fills and counts when its stop reveals.
enum RegionEntryPoints {
    /// The one ordering every entry-point consumer shares: dated
    /// evidence first, earliest first; undated evidence last (an
    /// undated point's location is real but its place in the entry
    /// order is unknown).
    private static func ordered(_ points: [AttributedVisitPoint]) -> [AttributedVisitPoint] {
        points.sorted { a, b in
            let aUndated = a.date == .distantPast, bUndated = b.date == .distantPast
            if aUndated != bUndated { return !aUndated }
            return a.date < b.date
        }
    }

    static func assignCoordinates(to stops: [TimelineStop], points: [AttributedVisitPoint],
                                  rings: RegionRings) -> [TimelineStop] {
        let ordered = ordered(points)
        return stops.map { stop in
            var stop = stop
            stop.coordinate = entryPoint(for: stop, in: ordered, rings: rings)?.coordinate
            return stop
        }
    }

    /// The route playback actually plays: coordinates planted exactly
    /// as in `assignCoordinates`, and the stops dated by the evidence
    /// that planted them.
    ///
    /// A stop whose place carries a recorded first-visit date plays at
    /// that date, located or not. A stop with NO recorded date used to
    /// play at the day its row was marked: for rows created by an
    /// import or a sync that day is bookkeeping, not a visit, so a
    /// batch of undated rows all landed on one instant at the end of
    /// the timeline and the route teleported between them (the owner's
    /// trace, Dec 1 2026: eight stops at 2026-03-16T03:06:51Z). Such a
    /// stop now plays at the date of the point that planted it, the
    /// same earliest attributed-or-contained evidence; and a stop with
    /// no dated evidence at all (no entry point, or only undated
    /// points) does not play: there is no evidence it was ever visited
    /// at a point in time. The place still counts everywhere else
    /// (places, stats, medals); this is the playback route only. The
    /// result is re-sorted by (date, id), the builder's own order.
    static func resolveRoute(to stops: [TimelineStop], points: [AttributedVisitPoint],
                             rings: RegionRings) -> [TimelineStop] {
        let ordered = ordered(points)
        var resolved: [TimelineStop] = []
        resolved.reserveCapacity(stops.count)
        for var stop in stops {
            let entry = entryPoint(for: stop, in: ordered, rings: rings)
            stop.coordinate = entry?.coordinate
            if stop.dateSource == .markedAt {
                guard let entry = entry, entry.date != .distantPast else { continue }
                stop = TimelineStop(
                    id: stop.id, date: entry.date, regionType: stop.regionType,
                    regionCode: stop.regionCode, regionName: stop.regionName,
                    countryCode: stop.countryCode, weight: stop.weight,
                    spanDays: stop.spanDays, coordinate: stop.coordinate,
                    dateSource: .entryPoint)
            }
            resolved.append(stop)
        }
        return resolved.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// The point that plants `stop`: first by the attribution the
    /// point carries, then by containment in the region's boundary
    /// rings for points without attribution.
    private static func entryPoint(for stop: TimelineStop, in points: [AttributedVisitPoint],
                                   rings: RegionRings) -> AttributedVisitPoint? {
        if stop.isCountry {
            if let attributed = points.first(where: { $0.countryCode == stop.countryCode }) {
                return attributed
            }
            let regionRings = rings.countries[stop.countryCode] ?? []
            return points.first { point in regionRings.contains { GeoPoint.contains(point.coordinate, in: $0) } }
        }
        let key = "\(stop.countryCode)-\(stop.regionCode)"
        if let attributed = points.first(where: { $0.subdivisionKey == key }) {
            return attributed
        }
        let regionRings = rings.subdivisions[key] ?? []
        return points.first { point in regionRings.contains { GeoPoint.contains(point.coordinate, in: $0) } }
    }
}

/// The one country-code mapping for the whole app (Dec 1 2026). Data
/// sources disagree on a few codes: the bundled boundary outlines call
/// Taiwan "CN-TW" (its dataset files it under China), while ISO, the
/// gazetteer, sync and the backend all call it "TW". Left unmapped, one
/// place split into two rows with two flags, and the flag builder turned
/// "CN-TW" into a China flag, a junk scalar and a Taiwan flag in a
/// single label. Every boundary that produces or consumes a country
/// code (matcher, photo store, place rows, stops, flags) canonicalizes
/// through here, so a place is one code everywhere. Hong Kong and Macao
/// need no entry: the outlines already use their ISO codes "HK"/"MO".
enum CountryCode {
    private static let aliases: [String: String] = [
        "CN-TW": "TW",
    ]

    static func canonical(_ code: String) -> String {
        let upper = code.uppercased()
        return aliases[upper] ?? upper
    }
}

/// Flag emoji for an ISO country code (regional indicator pair). The
/// code is canonicalized first, and anything that is not exactly two
/// ASCII letters yields NO flag at all: a place must never render a
/// question-mark or garbage flag (Dec 1 2026).
enum CountryFlag {
    static func emoji(for countryCode: String) -> String {
        let code = CountryCode.canonical(countryCode)
        guard code.count == 2, code.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.uppercaseLetters.contains($0) }) else {
            return ""
        }
        return code.unicodeScalars
            .compactMap { UnicodeScalar(127_397 + $0.value) }
            .map(String.init)
            .joined()
    }
}

/// The playback route as the journey actually happened (Dec 1 2026):
/// built from the recorded visit points themselves (photo clusters and
/// gazetteer cities), never from the place-row list, so a visited place
/// anywhere on earth produces a stop whether or not the app ships
/// subdivision boundaries for its country. (Australia has no state
/// boundaries in the app, so Western Australia never existed as a stop
/// and the owner's whole 2011 trip, Perth and Port Hedland alike,
/// played as one Perth dot.) Points are bucketed into place-visits:
/// walking the dated points in time order, a point joins the open visit
/// when it lands within `mergeRadiusMeters` of the visit's first point
/// and within `maxGapDays` of the visit's previous point; otherwise it
/// opens a new visit. One stop per visit, dated by its first point, so
/// the route is chronological by construction, close clusters merge,
/// and a return to a place plays as a new arrival instead of a
/// flip-flop. Undated points cannot be ordered and plant nothing, the
/// same evidence rule `RegionEntryPoints.resolveRoute` applies to
/// place rows. VisitedPlace subdivision rows stay what they are good
/// at (labels, stats, medals); the route no longer depends on them.
enum JourneyRoute {
    static let mergeRadiusMeters: Double = 75_000
    static let maxGapDays: Double = 45

    static func stops(from points: [AttributedVisitPoint], rings: RegionRings) -> [TimelineStop] {
        let dated = points
            .filter { $0.date != .distantPast }
            .sorted { ($0.date, $0.clusterGridKey ?? $0.cityID ?? "") < ($1.date, $1.clusterGridKey ?? $1.cityID ?? "") }
        var buckets: [[AttributedVisitPoint]] = []
        for point in dated {
            if let open = buckets.last, let anchor = open.first, let previous = open.last,
               anchor.coordinate.distanceMeters(to: point.coordinate) <= mergeRadiusMeters,
               point.date.timeIntervalSince(previous.date) <= maxGapDays * 86_400 {
                buckets[buckets.count - 1].append(point)
            } else {
                buckets.append([point])
            }
        }
        var stops: [TimelineStop] = []
        var enteredCountries = Set<String>()
        for (index, bucket) in buckets.enumerated() {
            guard let first = bucket.first, let last = bucket.last else { continue }
            guard let country = country(of: first, rings: rings) else { continue }
            let spanDays = max(1, Int(last.date.timeIntervalSince(first.date) / 86_400) + 1)
            var weight = enteredCountries.contains(country) ? 1.0 : 1.75
            weight += min(0.8, Double(spanDays - 1) * 0.08)
            enteredCountries.insert(country)
            stops.append(stop(for: bucket, country: country, index: index,
                              spanDays: spanDays, weight: min(3.5, weight)))
        }
        return stops
    }

    /// The visit's country: the entry point's own attribution,
    /// canonicalized; for an unattributed point, the country outline
    /// containing it (the rings are keyed by canonical code already,
    /// see RegionBoundaries). A point with neither plants no stop: its
    /// place cannot be named.
    private static func country(of point: AttributedVisitPoint, rings: RegionRings) -> String? {
        if let attributed = point.countryCode {
            return CountryCode.canonical(attributed)
        }
        return rings.countries.first { entry in
            entry.value.contains { GeoPoint.contains(point.coordinate, in: $0) }
        }.map { CountryCode.canonical($0.key) }
    }

    private static func stop(for bucket: [AttributedVisitPoint], country: String, index: Int,
                             spanDays: Int, weight: Double) -> TimelineStop {
        let first = bucket[0]
        let id = "visit:\(country):\(Int(first.date.timeIntervalSince1970)):\(index)"
        // US and Canadian state fills key off subdivision stops (see
        // TimelinePlayback.visibleStateCodes), so a visit whose entry
        // point carries a US/CA subdivision keeps that shape; every
        // other visit is a country stop standing at the place itself.
        if let key = first.subdivisionKey, key.hasPrefix("\(country)-") {
            let code = String(key.dropFirst(country.count + 1))
            let type = country == "US" ? VisitedPlace.RegionType.usState.rawValue
                : country == "CA" ? VisitedPlace.RegionType.canadianProvince.rawValue : nil
            if let type {
                return TimelineStop(
                    id: id, date: first.date, regionType: type, regionCode: code,
                    regionName: subdivisionName(country: country, code: code) ?? label(for: first, country: country),
                    countryCode: country, weight: weight, spanDays: spanDays,
                    coordinate: first.coordinate, dateSource: .entryPoint)
            }
        }
        return TimelineStop(
            id: id, date: first.date,
            regionType: VisitedPlace.RegionType.country.rawValue, regionCode: country,
            regionName: label(for: first, country: country),
            countryCode: country, weight: weight, spanDays: spanDays,
            coordinate: first.coordinate, dateSource: .entryPoint)
    }

    /// The name the arrivals ticker shows for a visit: the gazetteer
    /// city when the entry point is one, else the subdivision name,
    /// else the country name.
    private static func label(for point: AttributedVisitPoint, country: String) -> String {
        if let cityID = point.cityID, let city = CityGazetteer.bundled?.city(id: cityID) {
            return city.name
        }
        if let key = point.subdivisionKey, key.hasPrefix("\(country)-"),
           let name = subdivisionName(country: country, code: String(key.dropFirst(country.count + 1))) {
            return name
        }
        return GeographicData.countries.first { $0.id == country }?.name ?? country
    }

    private static func subdivisionName(country: String, code: String) -> String? {
        GeographicData.states(for: country).first { $0.id == code }?.name
    }
}

/// Playback state for the timeline: a continuous position along the stops, so every tick moves
/// the journey forward however few places there are.
struct TimelinePlayback: Equatable, Sendable {
    var stops: [TimelineStop] {
        didSet {
            pacing = PlaybackPacing(stops: stops)
            rebuildLandmarkIndex()
            rebuildEntryFlagCache()
        }
    }

    /// How the stops share the playback time; recomputed whenever the stops change (the
    /// view fills in their coordinates after creating the playback).
    private(set) var pacing: PlaybackPacing
    /// Recorded visits with real coordinates, filled in by the view after creation
    /// (like the stops' coordinates). Landmarks are earned against these points.
    var visitPoints: [VisitPoint] = [] {
        didSet { rebuildLandmarkIndex() }
    }

    /// Reveal stop index per landmark id, precomputed from the current stops
    /// and visit points whenever either changes. Playback asks
    /// `visibleLandmarks()` on every frame (30 fps); the earning computation
    /// behind it (a haversine pass over every visit point for each of the
    /// 1,164 catalog landmarks, plus a stop scan per landmark) is far too
    /// expensive to redo per frame, so it happens once per data change here
    /// and the per-frame query is a dictionary lookup per landmark.
    private var landmarkRevealIndex: [String: Int] = [:]
    /// Every catalog landmark the index has judged, earned or not. This set
    /// is what keeps the per-frame query honest: before fix round 2 the
    /// index held only EARNED landmarks, so `visibleLandmarks()` read a
    /// missing entry as "not indexed" and re-ran the full earning pass
    /// (every visit point, haversine) for every unearned landmark on every
    /// frame: ~49 ms of the ~51 ms frame in the perf repro, the actual
    /// "performance is horrific" of build 2824. A judged landmark with no
    /// reveal entry is simply never visible.
    private var judgedLandmarkIDs: Set<String> = []

    private mutating func rebuildLandmarkIndex() {
        var index: [String: Int] = [:]
        var judged = Set<String>()
        for landmark in Landmark.catalog {
            judged.insert(landmark.id)
            guard let reveal = Self.revealIndex(for: landmark, stops: stops, points: visitPoints) else { continue }
            index[landmark.id] = reveal
        }
        landmarkRevealIndex = index
        judgedLandmarkIDs = judged
    }

    /// The stop index at which a landmark reveals, or nil when the journey
    /// never earns it. The single source of the reveal rule, shared by the
    /// precomputed index and the direct path in `visibleLandmarks(from:)`.
    private static func revealIndex(for landmark: Landmark, stops: [TimelineStop], points: [VisitPoint]) -> Int? {
        guard let earned = landmark.earnedDate(among: points) else { return nil }
        let scoped = scopedStopIndices(for: landmark, in: stops)
        guard let last = scoped.last else { return nil }
        // An unknown-time earning (.distantPast) reveals at the place's
        // LAST stop, never its first: undated evidence must not make a
        // landmark appear the moment its country first appears.
        return earned == .distantPast ? last
            : (scoped.first { stops[$0].date >= earned } ?? last)
    }
    /// The user's home country (set in onboarding/Settings, or inferred from
    /// their photos), filled in by the view after creation. It earns no entry
    /// flag: arriving home is not a discovery. Nil = unknown, flag everything.
    var homeCountryCode: String? = nil {
        didSet { rebuildEntryFlagCache() }
    }

    /// The entry flags for the current stops and home country, recomputed
    /// only when one of those inputs changes. `visibleEntryFlags` is read on
    /// every playback frame; rebuilding the flag list from the stops on
    /// every access was a standing per-frame cost (fix round 2, Nov 29
    /// 2026: the playback perf repro priced it into every tick).
    private var cachedEntryFlags: [EntryFlag] = []

    private mutating func rebuildEntryFlagCache() {
        var flagged = Set<String>()
        cachedEntryFlags = stops.enumerated().compactMap { index, stop in
            guard let coordinate = stop.coordinate,
                  stop.countryCode != homeCountryCode,
                  flagged.insert(stop.countryCode).inserted else { return nil }
            return EntryFlag(stopIndex: index, countryCode: stop.countryCode, coordinate: coordinate, date: stop.date)
        }
    }
    /// -1 before the first stop appears; `k + f` means stops 0...k are shown and the line is `f` of
    /// the way to stop k+1.
    private(set) var position: Double = -1

    init(stops: [TimelineStop]) {
        self.stops = stops
        self.pacing = PlaybackPacing(stops: stops)
        self.rebuildEntryFlagCache()
        self.rebuildLandmarkIndex()
    }

    /// Single-pass init for a fully prepared timeline (playback round 3,
    /// Nov 29 2026). The view used to create the playback bare and then
    /// assign `visitPoints` and coordinate-carrying `stops` afterwards,
    /// and every assignment's didSet rebuilt the landmark index, so the
    /// 1,164-landmark earning pass ran two or three times, on the main
    /// actor, before the first frame could paint. Here every input is in
    /// place before the one rebuild, and the whole value is built off the
    /// main actor (see `PlaybackPrepare`).
    init(stops: [TimelineStop], visitPoints: [VisitPoint], homeCountryCode: String?) {
        self.stops = stops
        self.visitPoints = visitPoints
        self.homeCountryCode = homeCountryCode
        self.pacing = PlaybackPacing(stops: stops)
        self.rebuildEntryFlagCache()
        self.rebuildLandmarkIndex()
    }

    /// Seconds at 1x for the whole timeline, as priced by the pacing.
    var duration: Double { pacing.totalDuration }

    private var endPosition: Double { Double(stops.count - 1) }

    var isAtEnd: Bool { !stops.isEmpty && position >= endPosition }

    /// 0...1, for the scrubber.
    var progress: Double {
        guard !stops.isEmpty else { return 0 }
        return (position + 1) / Double(stops.count)
    }

    var revealedCount: Int {
        guard !stops.isEmpty else { return 0 }
        return min(stops.count, Int(floor(position)) + 1)
    }

    var revealedStops: ArraySlice<TimelineStop> { stops.prefix(revealedCount) }

    var latestStop: TimelineStop? { revealedStops.last }

    /// The date the readout shows at the current position (playback
    /// round 3): the current stop's own date while the head dwells on
    /// it, then a run through the calendar toward the next stop's date
    /// while the head travels, using the same dwell/transit split the
    /// head's motion uses, so the big month readout ticks through the
    /// months of a long gap instead of jumping on arrival. Before the
    /// first stop it is the first stop's date; at the end, the last
    /// stop's. The interpolated value is floored to its month and
    /// clamped to never precede the current stop's date, so the readout
    /// is monotonic in position.
    var displayDate: Date? {
        guard let first = stops.first else { return nil }
        guard position >= 0 else { return first.date }
        let k = Int(floor(position))
        guard k < stops.count - 1 else { return stops[stops.count - 1].date }
        let current = stops[k].date
        let leg = k + 1
        let dwell = pacing.legDwellDurations[leg]
        let transit = pacing.legTransitDurations[leg]
        let dwellShare = (dwell + transit) > 0 ? dwell / (dwell + transit) : 0
        let fraction = position - Double(k)
        guard fraction > dwellShare, dwellShare < 1 else { return current }
        let travel = min(1, max(0, (fraction - dwellShare) / (1 - dwellShare)))
        let next = stops[k + 1].date
        let interval = next.timeIntervalSince(current)
        guard interval > 0 else { return current }
        let raw = current.addingTimeInterval(interval * travel)
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month], from: raw)
        guard let floored = calendar.date(from: parts) else { return raw }
        return max(floored, current)
    }

    mutating func advance(by seconds: Double, speed: Double = 1) {
        guard !stops.isEmpty else { return }
        // Elapsed time is converted through the pacing, so a dense cluster of stops takes
        // longer to cross than a long empty gap does.
        var next = pacing.position(atTime: pacing.time(atPosition: position) + seconds * speed)
        // Summing frame steps drifts (240 steps of 1/240 land at -2e-15, not 0), which would hold a
        // stop back a frame and leave playback short of the end after exactly `duration` seconds.
        if abs(next - next.rounded()) < 1e-9 { next = next.rounded() }
        position = min(endPosition, max(-1, next))
    }

    mutating func seek(toProgress value: Double) {
        guard !stops.isEmpty, value.isFinite else { return }
        position = min(endPosition, max(-1, min(1, value) * Double(stops.count) - 1))
    }

    /// Seek directly to a position (stop index space, -1 before the
    /// first stop). The route plan's sampler works in positions; the
    /// scrubber works in progress.
    mutating func seek(toPosition value: Double) {
        guard !stops.isEmpty, value.isFinite else { return }
        position = min(endPosition, max(-1, value))
    }

    mutating func rewind() { position = -1 }

    mutating func skipToEnd() {
        guard !stops.isEmpty else { return }
        position = endPosition
    }

    /// The settled part of the journey: every shown stop with a known location. It changes
    /// only when a new stop appears, so the map can keep it as one stable overlay.
    var journeyTrail: [GeoPoint] {
        var path: [GeoPoint] = []
        for stop in revealedStops {
            if let point = stop.coordinate, path.last != point { path.append(point) }
        }
        return path
    }

    /// Where the journey's head is now: partway (eased) along the leg to the next stop, or
    /// the last settled point when it is sitting on a stop. Nil before anything is shown.
    var journeyTip: GeoPoint? {
        let trail = journeyTrail
        let fraction = position - floor(position)
        // The head departs from the CURRENT stop's own coordinate, not from the
        // trail's last distinct point: when the current stop shares its coordinate
        // with an earlier one (a collapsed cluster), the trail holds that point once,
        // and departing from `trail.last` is still correct only because the points
        // coincide. Anchoring on the stop itself keeps that true by construction.
        guard let from = (revealedCount > 0 ? stops[revealedCount - 1].coordinate : nil) ?? trail.last
        else { return nil }
        if fraction > 0, revealedCount < stops.count {
            // The head's target. A next stop AT the current point needs no travel:
            // the head sits (that stop's dwell still plays). A next stop with NO
            // coordinate must not freeze the head for its whole leg and then
            // teleport it (the pre-fix behaviour: `to` was exactly
            // `stops[revealedCount].coordinate`, and nil meant no movement), so an
            // unlocated next stop looks ahead to the next located, distinct point.
            let to: GeoPoint?
            if let next = stops[revealedCount].coordinate {
                to = next == from ? nil : next
            } else {
                to = stops[revealedCount...].lazy.compactMap(\.coordinate).first { $0 != from }
            }
            if let to {
                // The first share of the leg is the dwell on the current stop (pacing
                // v2): the head sits still, then travels for the remaining share. The
                // shares come from the pacing's EFFECTIVE leg split (after the total
                // clamp and the major-stop dwell guarantee), so the drawn head and
                // the clock agree.
                let dwell = pacing.legDwellDurations[revealedCount]
                let transit = pacing.legTransitDurations[revealedCount]
                let dwellShare = (dwell + transit) > 0 ? dwell / (dwell + transit) : 0
                let travel = min(1, max(0, (fraction - dwellShare) / (1 - dwellShare)))
                guard travel > 0 else { return from }
                let eased = travel * travel * (3 - 2 * travel)
                return from.interpolated(to: to, fraction: eased)
            }
        }
        return from
    }

    /// The journey drawn so far: the settled trail plus the moving head.
    var journeyPath: [GeoPoint] {
        var path = journeyTrail
        if let tip = journeyTip, tip != path.last { path.append(tip) }
        return path
    }

    var visibleCountryCodes: Set<String> {
        Set(revealedStops.filter(\.isCountry).map(\.regionCode))
    }

    /// Map overlay codes ("US-CA"); a country tracked at country level fills all its subdivisions.
    func visibleStateCodes(tracksStates: (String) -> Bool, subdivisions: (String) -> [String]) -> Set<String> {
        var codes = Set<String>()
        for stop in revealedStops {
            if stop.regionType == VisitedPlace.RegionType.usState.rawValue
                || stop.regionType == VisitedPlace.RegionType.canadianProvince.rawValue {
                codes.insert("\(stop.countryCode)-\(stop.regionCode)")
            } else if stop.isCountry, !tracksStates(stop.regionCode) {
                for code in subdivisions(stop.regionCode) { codes.insert("\(stop.regionCode)-\(code)") }
            }
        }
        return codes
    }

    /// Landmarks the journey has earned AND reached. Earning is spatial (the 15 km rule in
    /// `Landmark.earnedDate`): a landmark counts only when a recorded visit actually came
    /// within about 15 km of it, so a trip to Provence never earns the Eiffel Tower.
    /// The reveal moment is the first stop of the landmark's own place (its subdivision
    /// when the timeline tracks it, else its country) dated on or after the earning visit;
    /// failing that, the place's last stop, so an earned landmark always shows by the end
    /// and never vanishes as later stops appear.
    func visibleLandmarks(from catalog: [Landmark] = Landmark.catalog) -> [Landmark] {
        catalog.filter { landmark in
            if judgedLandmarkIDs.contains(landmark.id) {
                // Judged when the index was built: a reveal entry means
                // earned (visible once playback passes it); no entry means
                // never earned, and the earning pass must NOT run again.
                guard let reveal = landmarkRevealIndex[landmark.id] else { return false }
                return revealedCount > reveal
            }
            // A landmark outside the indexed catalog (a test fixture passed
            // via `from:`) takes the direct path with the same rule.
            guard let reveal = Self.revealIndex(for: landmark, stops: stops, points: visitPoints) else { return false }
            return revealedCount > reveal
        }
    }

    /// Indices of the stops that stand for a landmark's place: its subdivision's stops
    /// when the timeline has them, otherwise its country's stops.
    private static func scopedStopIndices(for landmark: Landmark, in stops: [TimelineStop]) -> [Int] {
        if let sub = landmark.subdivisionCode {
            let subStops = stops.indices.filter {
                !stops[$0].isCountry && stops[$0].countryCode == landmark.countryCode && stops[$0].regionCode == sub
            }
            if !subStops.isEmpty { return subStops }
        }
        return stops.indices.filter { stops[$0].countryCode == landmark.countryCode }
    }
}

enum PlaybackSpeed: Double, CaseIterable, Sendable {
    case half = 0.5
    case normal = 1
    case double = 2
    case quadruple = 4

    var label: String {
        switch self {
        case .half: return "0.5×"
        case .normal: return "1×"
        case .double: return "2×"
        case .quadruple: return "4×"
        }
    }

    var next: PlaybackSpeed {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// A place in the arrivals ticker; `age` runs 0 (just appeared) to 1 (leaving).
struct RecentStop: Equatable, Sendable {
    let stop: TimelineStop
    let age: Double
}

/// A scrubber tick where the first place of `year` appears.
struct PlaybackYearMarker: Equatable, Sendable {
    let year: Int
    let progress: Double
}

extension TimelinePlayback {
    /// Countries shown so far; subdivisions do not count.
    var countryCount: Int { visibleCountryCodes.count }

    /// Places that appeared within the last `window` stops of playback, newest first.
    func recentStops(window: Double, limit: Int = 3) -> [RecentStop] {
        guard window > 0, limit > 0 else { return [] }
        var recent: [RecentStop] = []
        for index in stride(from: revealedCount - 1, through: 0, by: -1) {
            let age = (position - Double(index)) / window
            guard age < 1 else { break }
            recent.append(RecentStop(stop: stops[index], age: max(0, age)))
            if recent.count == limit { break }
        }
        return recent
    }

    func yearMarkers(calendar: Calendar = .current) -> [PlaybackYearMarker] {
        var markers: [PlaybackYearMarker] = []
        var previous: Int?
        for (index, stop) in stops.enumerated() {
            let year = calendar.component(.year, from: stop.date)
            if let previous, year != previous {
                markers.append(PlaybackYearMarker(year: year, progress: Double(index + 1) / Double(stops.count)))
            }
            previous = year
        }
        return markers
    }
}

/// A famous sight drawn on the playback map as a 2.5D cartoon once a recorded visit
/// has actually come within about 15 km of it (see `earnedDate(among:)`).
struct Landmark: Identifiable, Hashable, Sendable {
    enum Style: String, CaseIterable, Sendable {
        case latticeTower, clockTower, statue, pyramid, dome, pagoda, sails, arena, gate, peak, wall, bridge,
             temple, windmill, spire, atomium
        // Natural-feature styles (feedback round, Nov 28 2026): the catalog's
        // stage-2 classifier had collapsed every natural site into .peak, so
        // lakes, caves, waterfalls and islands all drew as the snow-capped
        // mountain. These cases give the big natural buckets their own glyphs.
        case falls, tree, water, island, cave, mesa, dune
    }

    /// Display tier, finest place the landmark belongs to. The map reveals tiers by
    /// zoom (see `LandmarkDisplaySelector`): country icons carry the far view,
    /// subdivision icons the regional view, city icons the close view, so the map
    /// never piles up.
    enum Tier: Int, Comparable, Sendable {
        case country = 0
        case subdivision = 1
        case city = 2

        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let id: String
    let name: String
    let countryCode: String
    let subdivisionCode: String?
    /// The city the landmark stands in, when it is a city sight. A landmark with a
    /// city is city tier even when its subdivision is also recorded.
    let cityName: String?
    /// True when the landmark stands in its country's capital city (the dataset
    /// flags these; see CAPITAL_CITY in scripts/landmarks_catalog.py). A
    /// capital's representative is its country's face at regional zooms: the
    /// display selector seats it before non-capitals and never lets cap or
    /// spacing crowd it out (owner, Nov 28 2026).
    let isCapitalCity: Bool
    let coordinate: GeoPoint
    let style: Style

    init(_ id: String, _ name: String, _ countryCode: String, _ subdivisionCode: String? = nil,
         _ latitude: Double, _ longitude: Double, _ style: Style, city: String? = nil,
         capital: Bool = false) {
        self.id = id
        self.name = name
        self.countryCode = countryCode
        self.subdivisionCode = subdivisionCode
        self.cityName = city
        self.isCapitalCity = capital
        self.coordinate = GeoPoint(latitude: latitude, longitude: longitude)
        self.style = style
    }

    var tier: Tier {
        if cityName != nil { return .city }
        return subdivisionCode == nil ? .country : .subdivision
    }

    /// How close a recorded visit must come for the landmark to count as visited:
    /// about 15 km (owner's rule, Nov 28 2026: "visiting France is not Eiffel Tower").
    static let earningRadiusMeters: Double = 15_000

    /// The date of the earliest recorded visit within `earningRadiusMeters` of this
    /// landmark, or nil when no recorded visit ever came that close. A visit
    /// point with no date (the view stamps undated evidence `.distantPast`)
    /// still proves the visit happened, but not when: it only earns when no
    /// dated point qualifies, and then the earning date is `.distantPast`,
    /// "earned at an unknown time", which `visibleLandmarks` handles so the
    /// landmark cannot pop in with its place's first stop as if mere arrival
    /// had earned it (owner's Washington Monument case, Nov 28 2026).
    func earnedDate(among points: [VisitPoint]) -> Date? {
        var earliest: Date?
        var undated = false
        for point in points where point.coordinate.distanceMeters(to: coordinate) <= Self.earningRadiusMeters {
            if point.date == .distantPast { undated = true; continue }
            if earliest == nil || point.date < earliest! { earliest = point.date }
        }
        if let earliest { return earliest }
        return undated ? .distantPast : nil
    }

    // The catalog lives in LandmarkCatalog.swift, generated from
    // scripts/landmarks_catalog.py (edit the dataset, not the Swift).
}

/// A country's flag: dropped on the location of the country's FIRST located
/// entry at the moment that entry appears, showing the country flag with the
/// entry's month and year under it. ONE flag per country, ever (owner ruling
/// 2026-11-28 16:54 PT, reversing round 4's flag-per-entry: repeat entries
/// into a country plant nothing). A dropped flag stays a flag for the rest
/// of the playback (owner ruling, Nov 29 2026: flags must not go away; only
/// the date label may drop, and only when zoomed far out, which the map
/// view handles by zoom). The home country gets no flag at all: it is home,
/// not a discovery.
struct EntryFlag: Identifiable, Equatable, Sendable {
    /// Index into `TimelinePlayback.stops` of the entry the flag drops with.
    let stopIndex: Int
    let countryCode: String
    let coordinate: GeoPoint
    let date: Date

    var id: Int { stopIndex }
    var flag: String { CountryFlag.emoji(for: countryCode) }
    /// "MM/YYYY" of the entry's date, captioned under the flag (owner,
    /// Nov 28 2026: "Spell year full 04/2007").
    var dateLabel: String { Self.monthYearLabel(for: date) }

    static func monthYearLabel(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .year], from: date)
        return String(format: "%02d/%04d", parts.month ?? 0, parts.year ?? 0)
    }
}

extension TimelinePlayback {
    /// One flag per country, at that country's first LOCATED entry, in stop
    /// order. An entry with no known location plants no flag and does not
    /// claim the country: a later located entry into the same country still
    /// gets its flag. Repeat entries into an already-flagged country plant
    /// nothing. The home country (when known) is excluded entirely.
    /// Cached: recomputed only when the stops or the home country change
    /// (see `rebuildEntryFlagCache`), never per frame.
    var entryFlags: [EntryFlag] { cachedEntryFlags }

    /// Flags whose entry has appeared; grows monotonically as playback
    /// advances, and a dropped flag never leaves the map and never shrinks
    /// (owner ruling, Nov 29 2026: "flags go away. Those should stay for
    /// sure (unless zoomed out far, then only labels disappear)"). The
    /// earlier settle-into-a-dot behaviour is gone; the map drops only the
    /// date label at far zooms, and does it in the view, by zoom, not here
    /// by time.
    var visibleEntryFlags: [EntryFlag] {
        entryFlags.filter { revealedCount > $0.stopIndex }
    }
}
