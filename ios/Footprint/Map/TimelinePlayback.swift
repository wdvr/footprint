import Foundation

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
                TimelineStop(
                    id: "\(place.regionType):\(place.regionCode)",
                    date: place.visitedDate ?? place.markedAt,
                    regionType: place.regionType,
                    regionCode: place.regionCode,
                    regionName: place.regionName,
                    countryCode: place.regionType == VisitedPlace.RegionType.country.rawValue
                        ? place.regionCode
                        : regionTypeToCountry[place.regionType] ?? place.regionCode,
                    weight: Self.stopWeight(for: place),
                    spanDays: place.visitDuration ?? 1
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

/// Flag emoji for an ISO country code (regional indicator pair).
enum CountryFlag {
    static func emoji(for countryCode: String) -> String {
        countryCode.uppercased().unicodeScalars
            .compactMap { UnicodeScalar(127_397 + $0.value) }
            .map(String.init)
            .joined()
    }
}

/// Playback state for the timeline: a continuous position along the stops, so every tick moves
/// the journey forward however few places there are.
struct TimelinePlayback: Equatable, Sendable {
    var stops: [TimelineStop] {
        didSet { pacing = PlaybackPacing(stops: stops) }
    }

    /// How the stops share the playback time; recomputed whenever the stops change (the
    /// view fills in their coordinates after creating the playback).
    private(set) var pacing: PlaybackPacing
    /// Recorded visits with real coordinates, filled in by the view after creation
    /// (like the stops' coordinates). Landmarks are earned against these points.
    var visitPoints: [VisitPoint] = []
    /// The user's home country (set in onboarding/Settings, or inferred from
    /// their photos), filled in by the view after creation. It earns no entry
    /// flag: arriving home is not a discovery. Nil = unknown, flag everything.
    var homeCountryCode: String? = nil
    /// -1 before the first stop appears; `k + f` means stops 0...k are shown and the line is `f` of
    /// the way to stop k+1.
    private(set) var position: Double = -1

    init(stops: [TimelineStop]) {
        self.stops = stops
        self.pacing = PlaybackPacing(stops: stops)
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
            guard let earned = landmark.earnedDate(among: visitPoints) else { return false }
            let scoped = scopedStopIndices(for: landmark)
            guard let last = scoped.last else { return false }
            let reveal = scoped.first { stops[$0].date >= earned } ?? last
            return revealedCount > reveal
        }
    }

    /// Indices of the stops that stand for a landmark's place: its subdivision's stops
    /// when the timeline has them, otherwise its country's stops.
    private func scopedStopIndices(for landmark: Landmark) -> [Int] {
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
    let coordinate: GeoPoint
    let style: Style

    init(_ id: String, _ name: String, _ countryCode: String, _ subdivisionCode: String? = nil,
         _ latitude: Double, _ longitude: Double, _ style: Style, city: String? = nil) {
        self.id = id
        self.name = name
        self.countryCode = countryCode
        self.subdivisionCode = subdivisionCode
        self.cityName = city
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
    /// landmark, or nil when no recorded visit ever came that close.
    func earnedDate(among points: [VisitPoint]) -> Date? {
        var earliest: Date?
        for point in points where point.coordinate.distanceMeters(to: coordinate) <= Self.earningRadiusMeters {
            if earliest == nil || point.date < earliest! { earliest = point.date }
        }
        return earliest
    }

    static let catalog: [Landmark] = [
        // France / Benelux / Britain & Ireland
        Landmark("eiffel", "Eiffel Tower", "FR", nil, 48.8584, 2.2945, .latticeTower, city: "Paris"),
        Landmark("montsaintmichel", "Mont Saint-Michel", "FR", nil, 48.6361, -1.5115, .spire),
        Landmark("kinderdijk", "Kinderdijk Windmills", "NL", nil, 51.8838, 4.6394, .windmill),
        Landmark("atomium", "Atomium", "BE", nil, 50.8949, 4.3415, .atomium, city: "Brussels"),
        Landmark("bigben", "Big Ben", "GB", nil, 51.5007, -0.1246, .clockTower, city: "London"),
        Landmark("edinburghcastle", "Edinburgh Castle", "GB", nil, 55.9486, -3.1999, .temple, city: "Edinburgh"),
        Landmark("cliffsofmoher", "Cliffs of Moher", "IE", nil, 52.9362, -9.4708, .peak),
        // Iberia & Italy
        Landmark("belem", "Belém Tower", "PT", nil, 38.6916, -9.2160, .spire),
        Landmark("sagrada", "Sagrada Família", "ES", nil, 41.4036, 2.1744, .spire, city: "Barcelona"),
        Landmark("alhambra", "Alhambra", "ES", nil, 37.1760, -3.5881, .temple, city: "Granada"),
        Landmark("colosseum", "Colosseum", "IT", nil, 41.8902, 12.4922, .arena, city: "Rome"),
        Landmark("leaningtower", "Leaning Tower of Pisa", "IT", nil, 43.7230, 10.3966, .spire, city: "Pisa"),
        Landmark("rialto", "Rialto Bridge", "IT", nil, 45.4379, 12.3359, .bridge, city: "Venice"),
        // Central & Eastern Europe, Nordics
        Landmark("brandenburg", "Brandenburg Gate", "DE", nil, 52.5163, 13.3777, .gate, city: "Berlin"),
        Landmark("neuschwanstein", "Neuschwanstein Castle", "DE", "BY", 47.5576, 10.7498, .dome),
        Landmark("stephansdom", "St Stephen's Cathedral", "AT", nil, 48.2085, 16.3731, .spire),
        Landmark("hallstatt", "Hallstatt", "AT", nil, 47.5622, 13.6493, .peak),
        Landmark("matterhorn", "Matterhorn", "CH", nil, 45.9817, 7.6778, .peak),
        Landmark("wawel", "Wawel Castle", "PL", nil, 50.0540, 19.9354, .dome),
        Landmark("charlesbridge", "Charles Bridge", "CZ", nil, 50.0865, 14.4114, .bridge),
        Landmark("parliamentbudapest", "Hungarian Parliament", "HU", nil, 47.5069, 19.0456, .dome),
        Landmark("dubrovnik", "Dubrovnik Old Town", "HR", nil, 42.6407, 18.1100, .wall),
        Landmark("parthenon", "Parthenon", "GR", nil, 37.9715, 23.7267, .temple, city: "Athens"),
        Landmark("santorini", "Santorini", "GR", nil, 36.4618, 25.3753, .dome, city: "Oia"),
        Landmark("littlemermaid", "The Little Mermaid", "DK", nil, 55.6929, 12.5993, .statue),
        Landmark("stockholmstadshus", "Stockholm City Hall", "SE", nil, 59.3275, 18.0550, .spire),
        Landmark("helsinkicathedral", "Helsinki Cathedral", "FI", nil, 60.1704, 24.9522, .dome),
        Landmark("geiranger", "Geirangerfjord", "NO", nil, 62.0950, 7.0050, .peak),
        Landmark("kirkjufell", "Kirkjufell", "IS", nil, 64.9417, -23.3069, .peak),
        Landmark("stbasil", "St Basil's Cathedral", "RU", nil, 55.7525, 37.6231, .dome, city: "Moscow"),
        Landmark("hagiasophia", "Hagia Sophia", "TR", nil, 41.0086, 28.9802, .dome, city: "Istanbul"),
        // North America
        Landmark("washingtonmonument", "Washington Monument", "US", nil, 38.8895, -77.0353, .spire),
        Landmark("liberty", "Statue of Liberty", "US", "NY", 40.6892, -74.0445, .statue, city: "New York"),
        Landmark("goldengate", "Golden Gate Bridge", "US", "CA", 37.8080, -122.4750, .bridge, city: "San Francisco"),
        Landmark("gatewayarch", "Gateway Arch", "US", "MO", 38.6247, -90.1848, .gate, city: "St. Louis"),
        Landmark("spaceneedle", "Space Needle", "US", "WA", 47.6205, -122.3493, .spire, city: "Seattle"),
        Landmark("cloudgate", "Cloud Gate", "US", "IL", 41.8827, -87.6233, .dome, city: "Chicago"),
        Landmark("vegassign", "Welcome to Las Vegas Sign", "US", "NV", 36.0820, -115.1728, .gate, city: "Las Vegas"),
        Landmark("grandcanyon", "Grand Canyon", "US", "AZ", 36.1069, -112.1129, .peak),
        Landmark("rushmore", "Mount Rushmore", "US", "SD", 43.8791, -103.4591, .peak),
        Landmark("yellowstone", "Old Faithful", "US", "WY", 44.4605, -110.8281, .peak),
        Landmark("denali", "Denali", "US", "AK", 63.0695, -151.0070, .peak),
        Landmark("diamondhead", "Diamond Head", "US", "HI", 21.2610, -157.8030, .peak),
        Landmark("cntower", "CN Tower", "CA", "ON", 43.6426, -79.3871, .spire, city: "Toronto"),
        Landmark("niagara", "Niagara Falls", "CA", "ON", 43.0896, -79.0849, .sails),
        Landmark("whistler", "Whistler", "CA", "BC", 50.1163, -122.9574, .peak),
        Landmark("lakelouise", "Lake Louise", "CA", "AB", 51.4254, -116.1773, .peak),
        Landmark("chichenitza", "Chichén Itzá", "MX", "YUC", 20.6843, -88.5678, .pyramid),
        Landmark("angel", "Ángel de la Independencia", "MX", nil, 19.4270, -99.1677, .statue, city: "Mexico City"),
        // South America
        Landmark("christ", "Christ the Redeemer", "BR", "RJ", -22.9519, -43.2105, .statue, city: "Rio de Janeiro"),
        Landmark("machupicchu", "Machu Picchu", "PE", nil, -13.1631, -72.5450, .peak),
        Landmark("obelisco", "Obelisco", "AR", nil, -34.6037, -58.3816, .spire),
        Landmark("iguazu", "Iguazú Falls", "AR", nil, -25.6953, -54.4367, .peak, city: "Puerto Iguazú"),
        Landmark("torresdelpaine", "Torres del Paine", "CL", nil, -50.9423, -72.9489, .peak),
        // Africa & Middle East
        Landmark("giza", "Pyramids of Giza", "EG", nil, 29.9792, 31.1342, .pyramid, city: "Giza"),
        Landmark("tablemountain", "Table Mountain", "ZA", nil, -33.9628, 18.4098, .peak),
        Landmark("kilimanjaro", "Kilimanjaro", "TZ", nil, -3.0674, 37.3556, .peak),
        Landmark("mountkenya", "Mount Kenya", "KE", nil, -0.1521, 37.3084, .peak),
        Landmark("petra", "Petra", "JO", nil, 30.3285, 35.4444, .temple),
        Landmark("burj", "Burj Khalifa", "AE", nil, 25.1972, 55.2744, .spire, city: "Dubai"),
        // Asia
        Landmark("tajmahal", "Taj Mahal", "IN", nil, 27.1751, 78.0421, .dome, city: "Agra"),
        Landmark("greatwall", "Great Wall", "CN", nil, 40.4319, 116.5704, .wall),
        Landmark("fuji", "Mount Fuji", "JP", nil, 35.3606, 138.7274, .peak),
        Landmark("fushimiinari", "Fushimi Inari Shrine", "JP", nil, 34.9671, 135.7727, .gate, city: "Kyoto"),
        Landmark("sensoji", "Sensō-ji", "JP", nil, 35.7148, 139.7967, .pagoda, city: "Tokyo"),
        Landmark("itsukushima", "Itsukushima Shrine", "JP", nil, 34.2955, 132.3193, .gate, city: "Hatsukaichi"),
        Landmark("gyeongbokgung", "Gyeongbokgung", "KR", nil, 37.5796, 126.9770, .pagoda, city: "Seoul"),
        Landmark("taipei101", "Taipei 101", "TW", nil, 25.0340, 121.5645, .pagoda, city: "Taipei"),
        Landmark("angkor", "Angkor Wat", "KH", nil, 13.4125, 103.8670, .pagoda),
        Landmark("grandpalace", "Grand Palace", "TH", nil, 13.7500, 100.4913, .pagoda, city: "Bangkok"),
        Landmark("halongbay", "Ha Long Bay", "VN", nil, 20.9513, 107.0766, .peak),
        Landmark("borobudur", "Borobudur", "ID", nil, -7.6079, 110.2038, .pagoda),
        Landmark("petronas", "Petronas Towers", "MY", nil, 3.1579, 101.7116, .spire, city: "Kuala Lumpur"),
        Landmark("marinabaysands", "Marina Bay Sands", "SG", nil, 1.2836, 103.8607, .sails, city: "Singapore"),
        Landmark("chocolatehills", "Chocolate Hills", "PH", nil, 9.8300, 124.1700, .peak),
        // Oceania
        Landmark("operahouse", "Sydney Opera House", "AU", "NSW", -33.8568, 151.2153, .sails, city: "Sydney"),
        Landmark("twelveapostles", "Twelve Apostles", "AU", "VIC", -38.6619, 143.1051, .peak),
        Landmark("cradlemountain", "Cradle Mountain", "AU", "TAS", -41.6848, 145.9514, .peak),
        Landmark("milfordsound", "Milford Sound", "NZ", nil, -44.6414, 167.8974, .peak),
    ]
}

/// A country's flag: dropped on the location of the country's FIRST located
/// entry at the moment that entry appears, showing the country flag with the
/// entry's month and year under it. ONE flag per country, ever (owner ruling
/// 2026-11-28 16:54 PT, reversing round 4's flag-per-entry: repeat entries
/// into a country plant nothing). Shortly after dropping, the flag settles
/// into a small persistent dot that stays on the map for the rest of the
/// playback, so flags never pile up in dense regions. The home country gets
/// no flag at all: it is home, not a discovery.
struct EntryFlag: Identifiable, Equatable, Sendable {
    /// Index into `TimelinePlayback.stops` of the entry the flag drops with.
    let stopIndex: Int
    let countryCode: String
    let coordinate: GeoPoint
    let date: Date
    /// True once the flag has settled into its persistent dot form. Set by
    /// `TimelinePlayback.visibleEntryFlags` from the playback position; the
    /// flag itself (as computed by `entryFlags`) is never settled.
    var settled: Bool = false

    /// How many further stops may reveal before a dropped flag settles into
    /// its dot: the flag stands while its own stop and the next
    /// `settleAfterStops - 1` stops play, then becomes a dot.
    static let settleAfterStops = 3

    var id: Int { stopIndex }
    var flag: String { CountryFlag.emoji(for: countryCode) }
    /// "MM/YY" of the entry's date, captioned under the flag.
    var dateLabel: String { Self.monthYearLabel(for: date) }

    static func monthYearLabel(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .year], from: date)
        return String(format: "%02d/%02d", parts.month ?? 0, (parts.year ?? 0) % 100)
    }
}

extension TimelinePlayback {
    /// One flag per country, at that country's first LOCATED entry, in stop
    /// order. An entry with no known location plants no flag and does not
    /// claim the country: a later located entry into the same country still
    /// gets its flag. Repeat entries into an already-flagged country plant
    /// nothing. The home country (when known) is excluded entirely.
    var entryFlags: [EntryFlag] {
        var flagged = Set<String>()
        return stops.enumerated().compactMap { index, stop in
            guard let coordinate = stop.coordinate,
                  stop.countryCode != homeCountryCode,
                  flagged.insert(stop.countryCode).inserted else { return nil }
            return EntryFlag(stopIndex: index, countryCode: stop.countryCode, coordinate: coordinate, date: stop.date)
        }
    }

    /// Flags whose entry has appeared; grows monotonically as playback advances,
    /// and a dropped flag never leaves the map. A flag shows in full while it
    /// is fresh (its own stop plus the next `EntryFlag.settleAfterStops - 1`
    /// stops) and as a settled dot from then on.
    var visibleEntryFlags: [EntryFlag] {
        entryFlags.compactMap { flag in
            guard revealedCount > flag.stopIndex else { return nil }
            var flag = flag
            flag.settled = revealedCount - 1 - flag.stopIndex >= EntryFlag.settleAfterStops
            return flag
        }
    }
}
