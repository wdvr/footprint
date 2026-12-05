import Foundation

/// The fields of a `VisitedPlace` the widget snapshot reads, decoupled from SwiftData.
struct WidgetPlaceRecord: Equatable, Sendable {
    var regionType: String
    var regionCode: String
    var regionName: String
    var status: String = VisitedPlace.PlaceStatus.visited.rawValue
    var visitType: String = VisitedPlace.VisitType.visited.rawValue
    var visitedDate: Date?
    var markedAt: Date

    var isVisited: Bool { status == VisitedPlace.PlaceStatus.visited.rawValue }
    var isBucketList: Bool { status == VisitedPlace.PlaceStatus.bucketList.rawValue }
    var isTransit: Bool { visitType == VisitedPlace.VisitType.transit.rawValue }
}

/// Maps the on-device store to the widget snapshot (issue #113).
enum FootprintWidgetSnapshotBuilder {
    static func snapshot(
        places: [WidgetPlaceRecord],
        log: [VisitLogEntry],
        subdivisionCountry: [String: String],
        totalCountries: Int,
        totalStates: Int,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> FootprintWidgetSnapshot {
        let country = VisitedPlace.RegionType.country.rawValue
        let stateTypes: Set<String> = [
            VisitedPlace.RegionType.usState.rawValue, VisitedPlace.RegionType.canadianProvince.rawValue,
        ]

        /// Country code of a country or subdivision row; nil for other region types.
        func countryCode(of place: WidgetPlaceRecord) -> String? {
            place.regionType == country ? place.regionCode : subdivisionCountry[place.regionType]
        }

        // Same counting as the Stats tab: visited rows, transit included.
        let visited = places.filter(\.isVisited)
        var snapshot = FootprintWidgetSnapshot(
            countriesVisited: visited.filter { $0.regionType == country }.count,
            totalCountries: totalCountries,
            statesVisited: visited.filter { stateTypes.contains($0.regionType) }.count,
            totalStates: totalStates,
            updatedAt: now
        )

        snapshot.recentPlace = recentPlace(in: visited, log: log, countryCode: countryCode)

        snapshot.monthStreak = streak(log, cadence: .month, calendar: calendar, now: now)
        snapshot.weekStreak = streak(log, cadence: .week, calendar: calendar, now: now)

        let bucketList = places.filter {
            $0.isBucketList && ($0.regionType == VisitedPlace.RegionType.region.rawValue || countryCode(of: $0) != nil)
        }
        snapshot.bucketListCount = bucketList.count
        // The first destination added is the one waiting longest.
        snapshot.nextBucketListPlace = bucketList
            .min { ($0.markedAt, $0.regionName) < ($1.markedAt, $1.regionName) }
            .map { FootprintWidgetSnapshot.Place(name: $0.regionName, countryCode: countryCode(of: $0), date: nil) }
        return snapshot
    }

    /// Latest full visit to a country or subdivision. A place's date is its latest dated stay in
    /// the visit log (a return trip adds a new row there, while the place keeps its first
    /// `visitedDate`), else its `visitedDate`. Dated places win over undated ones, whose only
    /// date is when they were marked (often a bulk import); on the same date the subdivision is
    /// more specific than its country.
    private static func recentPlace(
        in visited: [WidgetPlaceRecord],
        log: [VisitLogEntry],
        countryCode: (WidgetPlaceRecord) -> String?
    ) -> FootprintWidgetSnapshot.Place? {
        var latestStay: [VisitLog.PlaceID: Date] = [:]
        for entry in log where entry.kind == .visited && entry.isDateKnown {
            latestStay[entry.placeID] = max(latestStay[entry.placeID] ?? entry.arrivedAt, entry.arrivedAt)
        }
        let country = VisitedPlace.RegionType.country.rawValue
        func visitDate(_ place: WidgetPlaceRecord) -> Date? {
            guard let code = countryCode(place) else { return place.visitedDate }
            let id = place.regionType == country
                ? VisitLog.PlaceID(level: .country, countryCode: code, subdivisionCode: nil)
                : VisitLog.PlaceID(level: .subdivision, countryCode: code,
                                   subdivisionCode: String(place.regionCode.split(separator: "-").last ?? Substring(place.regionCode)))
            return [place.visitedDate, latestStay[id]].compactMap { $0 }.max()
        }

        let candidates = visited.filter { !$0.isTransit && countryCode($0) != nil }
            .map { (place: $0, date: visitDate($0)) }
        let dated = candidates.filter { $0.date != nil }
        let pool = dated.isEmpty ? candidates : dated
        let latest = pool.max { a, b in
            let dateA = a.date ?? a.place.markedAt, dateB = b.date ?? b.place.markedAt
            if dateA != dateB { return dateA < dateB }
            let subA = a.place.regionType != country, subB = b.place.regionType != country
            if subA != subB { return !subA }
            return a.place.regionName > b.place.regionName
        }
        return latest.map {
            FootprintWidgetSnapshot.Place(name: $0.place.regionName, countryCode: countryCode($0.place), date: $0.date)
        }
    }

    /// `VisitLog.newPlaceStreak` plus when it lapses: the end of the period after the last one
    /// with a new place.
    static func streak(
        _ log: [VisitLogEntry],
        cadence: VisitLog.Cadence,
        calendar: Calendar,
        now: Date
    ) -> FootprintWidgetSnapshot.Streak {
        let streak = VisitLog.newPlaceStreak(log, cadence: cadence, calendar: calendar, asOf: now)
        var result = FootprintWidgetSnapshot.Streak(current: streak.current, longest: streak.longest)
        guard streak.current > 0,
              let last = VisitLog.firstVisits(log).values.filter({ $0 <= now }).max(),
              let lastPeriod = calendar.dateInterval(of: cadence.component, for: last)?.start,
              let lapse = calendar.date(byAdding: cadence.component, value: 2, to: lastPeriod)
        else { return result }
        result.aliveUntil = calendar.dateInterval(of: cadence.component, for: lapse)?.start ?? lapse
        return result
    }
}
