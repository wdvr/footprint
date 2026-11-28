import Foundation

/// How playback time is shared over a timeline's stops, v2: every leg is a DWELL at the
/// stop just reached plus a TRANSIT to the next one, instead of v1's single per-leg price.
///
/// Dwell: the head sits on a stop before moving on, so the arrivals ticker, the landmark
/// and the "little pictures" for that place get screen time. Dwell grows with the stop's
/// weight (a country arrival outweighs a subdivision, repeat visits and longer stays add
/// weight, a transit/layover stop weighs least) and with the size of the trip cluster the
/// stop belongs to (stops no more than `clusterWindowDays` apart are one trip; a cluster
/// of four or more stretches every dwell in it, up to double). That is what makes the
/// Australia chapter hang: the country stop weighs 1.75, its states arrive inside one
/// cluster, and the chapter total is the sum of those dwells plus the long-haul transit.
///
/// Transit: v1's saturating calendar-gap and distance terms, plus a hard speed cap.
/// The transit for a leg never implies travel faster than `maxSpeedKmPerSecond`, so a
/// sparse stretch (one long flight after months of silence) cannot whip past: a
/// 12,000 km leg takes at least 4.8 s on screen however empty the calendar around it.
/// A single transit is also capped at `maxTransitSeconds`, which bounds the effective
/// speed of even an antipodal leg.
///
/// Budget: at 1x the whole movie targets the raw sum of dwells and transits, clamped to
/// `totalRange` (8...240 s) exactly as in v1; when clamping scales, it scales every leg
/// together, so dwell ratios (Australia vs a pass-through) survive. On the owner's
/// modelled timeline (62 stops, 28 countries, 2004-2026; see DATA-ANALYSIS for the
/// dataset and its limits) the raw v2 total is about 199 s against v1's 155 s.
/// Pure and value-typed, so the pacing can be tested without a clock or a map.
struct PlaybackPacing: Equatable, Sendable {
    /// The lead-in before the first stop appears.
    static let introSeconds = 0.9
    /// Dwell floor: even the lightest stop is sat on for this long.
    static let dwellBaseSeconds = 0.55
    /// Most that stop weight can add to a dwell, before the cluster multiplier.
    static let dwellExtraSeconds = 2.2
    /// Weight above 1 over which the dwell term approaches its cap.
    static let dwellWeightScale = 1.2
    /// No single dwell exceeds this, however heavy the stop or large its cluster.
    static let maxDwellSeconds = 3.5
    /// Stops at most this many days apart belong to one trip cluster.
    static let clusterWindowDays = 45.0
    /// Base price of any transit, before gap and distance are added (v1's beat, now
    /// transit-only; the per-stop beat moved into the dwell).
    static let beatSeconds = 0.8
    /// Most a calendar gap can add to a transit, however long the silence.
    static let maxGapSeconds = 1.2
    /// Days over which the gap term approaches its cap (exponential saturation).
    static let gapSaturationDays = 21.0
    /// Most a leg's distance can add, however far the flight.
    static let maxDistanceSeconds = 1.0
    /// Kilometres over which the distance term approaches its cap.
    static let distanceSaturationKm = 1_500.0
    /// Fastest the journey head may ever travel on screen, kilometres per second.
    static let maxSpeedKmPerSecond = 2_500.0
    /// No single transit exceeds this.
    static let maxTransitSeconds = 8.0
    /// The whole movie at 1x never runs shorter or longer than this.
    static let totalRange: ClosedRange<Double> = 8...240
    /// FOLLOW-UP (build 2806): the guaranteed minimum EFFECTIVE dwell of a major
    /// stop, in seconds at 1x, measured AFTER the total clamp scaling. A major stop
    /// (see `isMajor`) is sat on for at least this long however the movie is scaled
    /// and however little spatial extent the stop has: the guarantee is priced from
    /// the stop's days and weight, never from distance, so a stop whose every photo
    /// and place shares one coordinate (the owner's Australia report) still gets it.
    static let majorDwellFloorSeconds = 2.5
    /// A country stop spanning at least this many days is major.
    static let majorSpanDays = 7
    /// A country stop weighing at least this (repeat visits, long stays) is major.
    static let majorWeight = 2.0
    /// A stop of any kind spanning at least this many days is major on span alone.
    static let majorSpanAloneDays = 14

    /// Seconds at 1x for each leg: leg 0 is the lead-in to the first stop, leg i the
    /// dwell on stop i-1 plus the transit from stop i-1 to stop i. Scaled together so
    /// the total sits in `totalRange`.
    let legDurations: [Double]
    /// Raw (pre-clamp) dwell priced for each stop, in stop order.
    let dwellDurations: [Double]
    /// Raw (pre-clamp) transit priced for each leg, in leg order; element 0 is 0.
    let transitDurations: [Double]
    /// Cumulative leg start times: `legStartTimes[i]` is when leg i begins; the last
    /// element is the total duration.
    let legStartTimes: [Double]
    /// Effective dwell portion of each leg, in leg order (element 0 is 0): the share
    /// of `legDurations[i]` the head spends sitting on stop i-1, AFTER the total
    /// clamp scaling and the major-stop guarantee. This (not the raw dwell) is what
    /// `TimelinePlayback.journeyTip` times the head's departure by, and what the
    /// guarantee is asserted on in tests.
    let legDwellDurations: [Double]
    /// Effective transit portion of each leg, in leg order (element 0 is 0): the
    /// share of `legDurations[i]` spent travelling to stop i, after clamp scaling.
    let legTransitDurations: [Double]

    /// Whether a stop is major: a country arrival that spanned a real stay
    /// (`majorSpanDays`), carries real weight (`majorWeight`: repeat visits and
    /// long stays already feed the weight), or any stop spanning
    /// `majorSpanAloneDays`. Deliberately independent of coordinates and leg
    /// distances, so a collapsed-point stop qualifies exactly like a spread-out one.
    static func isMajor(_ stop: TimelineStop) -> Bool {
        if stop.spanDays >= majorSpanAloneDays { return true }
        return stop.isCountry && (stop.spanDays >= majorSpanDays || stop.weight >= majorWeight)
    }

    init(stops: [TimelineStop]) {
        let clusters = Self.clusterSizes(for: stops)
        let dwells = stops.enumerated().map {
            Self.dwellDuration(weight: $0.element.weight, clusterSize: clusters[$0.offset])
        }
        dwellDurations = dwells
        var transits = [Double](repeating: 0, count: stops.count)
        for index in stops.indices where index > 0 {
            transits[index] = Self.transitDuration(from: stops[index - 1], to: stops[index])
        }
        transitDurations = transits
        var legs = stops.indices.map { index in
            index == 0 ? Self.introSeconds : dwells[index - 1] + transits[index]
        }
        let rawTotal = legs.reduce(0, +)
        if rawTotal > 0 {
            let clamped = min(max(rawTotal, Self.totalRange.lowerBound), Self.totalRange.upperBound)
            if clamped != rawTotal { legs = legs.map { $0 * clamped / rawTotal } }
        }
        // Effective dwell/transit split of each leg, from the raw shares of the
        // scaled leg (scaling preserves shares).
        var legDwells = [Double](repeating: 0, count: legs.count)
        var legTransits = [Double](repeating: 0, count: legs.count)
        for index in legs.indices where index > 0 {
            let raw = dwells[index - 1] + transits[index]
            if raw > 0 {
                legDwells[index] = legs[index] * dwells[index - 1] / raw
                legTransits[index] = legs[index] - legDwells[index]
            }
        }
        // The major-stop guarantee, applied AFTER the clamp: a major stop whose
        // effective dwell the scaling squeezed below the floor gets its leg
        // extended by the shortfall, credited to the dwell. The total can exceed
        // `totalRange.upperBound` by at most one floor per major stop; the
        // guarantee wins over the budget, because the budget was exactly what
        // squeezed Australia to a fraction of a second on a long timeline.
        for index in legs.indices where index > 0 {
            if Self.isMajor(stops[index - 1]), legDwells[index] < Self.majorDwellFloorSeconds {
                let shortfall = Self.majorDwellFloorSeconds - legDwells[index]
                legs[index] += shortfall
                legDwells[index] += shortfall
            }
        }
        legDwellDurations = legDwells
        legTransitDurations = legTransits
        legDurations = legs
        var starts: [Double] = [0]
        starts.reserveCapacity(legs.count + 1)
        for leg in legs { starts.append(starts.last! + leg) }
        legStartTimes = starts
    }

    /// Seconds at 1x for the whole timeline.
    var totalDuration: Double { legStartTimes.last ?? 0 }

    /// Size of the trip cluster each stop belongs to: maximal runs of stops no more
    /// than `clusterWindowDays` apart.
    static func clusterSizes(for stops: [TimelineStop]) -> [Int] {
        guard !stops.isEmpty else { return [] }
        var sizes = [Int](repeating: 1, count: stops.count)
        var start = 0
        for index in 1...stops.count {
            let boundary = index == stops.count
                || stops[index].date.timeIntervalSince(stops[index - 1].date) / 86_400 > clusterWindowDays
            if boundary {
                for member in start..<index { sizes[member] = index - start }
                start = index
            }
        }
        return sizes
    }

    /// How long playback sits on a stop of the given weight inside a cluster of the
    /// given size, before the clamp scaling in `init` (which preserves ratios).
    static func dwellDuration(weight: Double, clusterSize: Int) -> Double {
        let base = dwellBaseSeconds
            + dwellExtraSeconds * (1 - exp(-max(0, weight - 1) / dwellWeightScale))
        let multiplier = clusterSize >= 4 ? 1 + min(1, Double(clusterSize - 4) / 6) : 1
        return min(maxDwellSeconds, base * multiplier)
    }

    /// One leg's transit price: the base, plus the saturating gap and distance terms,
    /// raised to the speed-cap floor and capped at `maxTransitSeconds`.
    static func transitDuration(from earlier: TimelineStop, to later: TimelineStop) -> Double {
        let days = max(0, later.date.timeIntervalSince(earlier.date) / 86_400)
        let gap = maxGapSeconds * (1 - exp(-days / gapSaturationDays))
        var distance = 0.0
        var kilometres = 0.0
        if let a = earlier.coordinate, let b = later.coordinate {
            kilometres = a.distanceKm(to: b)
            distance = maxDistanceSeconds * (1 - exp(-kilometres / distanceSaturationKm))
        }
        return min(maxTransitSeconds, max(beatSeconds + gap + distance, kilometres / maxSpeedKmPerSecond))
    }

    /// v1-compatible name for one leg's transit price (dwell is priced separately in v2).
    static func legDuration(from earlier: TimelineStop, to later: TimelineStop) -> Double {
        transitDuration(from: earlier, to: later)
    }

    /// The playback time at 1x at which `position` (stop units; -1 before the first stop)
    /// is reached.
    func time(atPosition position: Double) -> Double {
        guard !legDurations.isEmpty else { return 0 }
        let clamped = min(Double(legDurations.count - 1), max(-1, position))
        let leg = min(legDurations.count - 1, max(0, Int(floor(clamped)) + 1))
        return legStartTimes[leg] + (clamped - Double(leg - 1)) * legDurations[leg]
    }

    /// The position reached `seconds` into playback at 1x: the inverse of `time(atPosition:)`.
    func position(atTime seconds: Double) -> Double {
        guard !legDurations.isEmpty else { return -1 }
        let clamped = min(totalDuration, max(0, seconds))
        var leg = legDurations.count - 1
        while leg > 0, legStartTimes[leg] > clamped { leg -= 1 }
        return Double(leg - 1) + (clamped - legStartTimes[leg]) / legDurations[leg]
    }
}

extension GeoPoint {
    /// Great-circle distance in kilometres.
    func distanceKm(to other: GeoPoint) -> Double {
        let earthRadiusKm = 6_371.0
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusKm * asin(min(1, sqrt(h)))
    }
}
