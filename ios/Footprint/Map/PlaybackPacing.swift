import Foundation

/// How playback time is shared over a timeline's stops: position advances by geographic
/// progress, not by calendar time. Each leg (one stop to the next) is priced from three
/// saturating parts: a per-stop beat (so a dense road-trip cluster, with many stops, earns
/// a lot of screen time), a calendar-gap term that flattens out after a few weeks (so a
/// six-month silence costs about the same as a short hop, never minutes), and a distance
/// term (a long flight earns a little more than a drive across town, but not proportionally
/// more). Pure and value-typed, so the pacing can be tested without a clock or a map.
struct PlaybackPacing: Equatable, Sendable {
    /// The beat every stop arrival gets, before gap and distance are added.
    static let beatSeconds = 1.5
    /// The lead-in before the first stop appears.
    static let introSeconds = 0.9
    /// Most a calendar gap can add to a leg, however long the silence.
    static let maxGapSeconds = 1.2
    /// Days over which the gap term approaches its cap (exponential saturation).
    static let gapSaturationDays = 21.0
    /// Most a leg's distance can add, however far the flight.
    static let maxDistanceSeconds = 1.0
    /// Kilometres over which the distance term approaches its cap.
    static let distanceSaturationKm = 1_500.0
    /// The whole movie at 1x never runs shorter or longer than this.
    static let totalRange: ClosedRange<Double> = 8...240

    /// Seconds at 1x for each leg: leg 0 is the lead-in to the first stop, leg i the
    /// travel from stop i-1 to stop i. Scaled together so the total sits in `totalRange`.
    let legDurations: [Double]
    /// Cumulative leg start times: `legStartTimes[i]` is when leg i begins; the last
    /// element is the total duration.
    let legStartTimes: [Double]

    init(stops: [TimelineStop]) {
        var legs: [Double] = []
        legs.reserveCapacity(stops.count)
        for index in stops.indices {
            legs.append(index == 0
                ? Self.introSeconds
                : Self.legDuration(from: stops[index - 1], to: stops[index]))
        }
        let rawTotal = legs.reduce(0, +)
        if rawTotal > 0 {
            let clamped = min(max(rawTotal, Self.totalRange.lowerBound), Self.totalRange.upperBound)
            if clamped != rawTotal { legs = legs.map { $0 * clamped / rawTotal } }
        }
        legDurations = legs
        var starts: [Double] = [0]
        starts.reserveCapacity(legs.count + 1)
        for leg in legs { starts.append(starts.last! + leg) }
        legStartTimes = starts
    }

    /// Seconds at 1x for the whole timeline.
    var totalDuration: Double { legStartTimes.last ?? 0 }

    /// One leg's price: the beat, plus the saturating gap and distance terms.
    static func legDuration(from earlier: TimelineStop, to later: TimelineStop) -> Double {
        let days = max(0, later.date.timeIntervalSince(earlier.date) / 86_400)
        let gap = maxGapSeconds * (1 - exp(-days / gapSaturationDays))
        var distance = 0.0
        if let a = earlier.coordinate, let b = later.coordinate {
            distance = maxDistanceSeconds * (1 - exp(-a.distanceKm(to: b) / distanceSaturationKm))
        }
        return beatSeconds + gap + distance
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
