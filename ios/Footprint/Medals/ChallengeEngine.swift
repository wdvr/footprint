import Foundation

/// On-device challenges and streaks (#111): a pure function from the `Visit` log to progress,
/// evaluated in the device's local calendar so a visit late on the 31st counts for that month
/// wherever the user is. Like `MedalEngine`, it is retroactive and idempotent: nothing is stored,
/// every evaluation replays the same history.
enum ChallengeEngine {
    /// First-class city evidence (`Visit` rows at the city level).
    struct CityVisitFact: Sendable, Equatable {
        let cityId: String
        let date: Date
    }

    enum Metric: String, Sendable {
        /// Places (any log level) first visited in the period.
        case newPlaces
        /// Countries first visited in the period.
        case newCountries
        /// Most distinct cities visited within one trip window inside the period.
        case citiesInTripWindow
    }

    enum Period: String, Sendable {
        case month
        case quarter
        case year
    }

    struct Definition: Sendable, Equatable, Identifiable {
        let id: String
        let metric: Metric
        let period: Period
        let target: Int
        let icon: String
        /// Length of a trip window in local calendar days (`citiesInTripWindow` only).
        var tripWindowDays = 7
    }

    /// The built-in challenges. They renew every period, so there is always one to work on.
    static let builtIn: [Definition] = [
        Definition(id: "new_places_month", metric: .newPlaces, period: .month, target: 3, icon: "mappin.and.ellipse"),
        Definition(id: "new_country_quarter", metric: .newCountries, period: .quarter, target: 1, icon: "flag.fill"),
        Definition(id: "city_hopper_year", metric: .citiesInTripWindow, period: .year, target: 5, icon: "building.2.fill", tripWindowDays: 7),
        Definition(id: "new_places_year", metric: .newPlaces, period: .year, target: 12, icon: "globe.europe.africa.fill"),
    ]

    struct Progress: Sendable, Equatable, Identifiable {
        var id: String { definition.id }
        let definition: Definition
        /// The current period the challenge runs in.
        let period: DateInterval
        let value: Int
        /// When the target was reached inside the period; nil while in progress.
        let completedAt: Date?

        var isComplete: Bool { completedAt != nil }
        var fraction: Double { definition.target > 0 ? min(1, Double(value) / Double(definition.target)) : 0 }
    }

    struct StreakStatus: Sendable, Equatable {
        let cadence: VisitLog.Cadence
        let streak: VisitLog.Streak
        /// The current period already has a new place.
        let isSecured: Bool
        /// Exclusive end of the last period that can still keep the current streak alive; nil
        /// when there is no current streak.
        let deadline: Date?
    }

    struct Summary: Sendable, Equatable {
        var weeks: StreakStatus
        var months: StreakStatus
        var challenges: [Progress]

        var completedCount: Int { challenges.filter(\.isComplete).count }
    }

    // MARK: - Evaluation

    static func evaluate(
        entries: [VisitLogEntry],
        cities: [CityVisitFact] = [],
        definitions: [Definition] = builtIn,
        calendar: Calendar = .current,
        asOf now: Date = Date()
    ) -> Summary {
        let firstVisits = VisitLog.firstVisits(entries)
        return Summary(
            weeks: streakStatus(entries, firstVisits: firstVisits, cadence: .week, calendar: calendar, asOf: now),
            months: streakStatus(entries, firstVisits: firstVisits, cadence: .month, calendar: calendar, asOf: now),
            challenges: definitions.compactMap {
                progress($0, firstVisits: firstVisits, cities: cities, calendar: calendar, asOf: now)
            }
        )
    }

    static func streakStatus(
        _ entries: [VisitLogEntry],
        firstVisits: [VisitLog.PlaceID: Date]? = nil,
        cadence: VisitLog.Cadence,
        calendar: Calendar = .current,
        asOf now: Date = Date()
    ) -> StreakStatus {
        let streak = VisitLog.newPlaceStreak(entries, cadence: cadence, calendar: calendar, asOf: now)
        guard let current = calendar.dateInterval(of: cadence.component, for: now) else {
            return StreakStatus(cadence: cadence, streak: streak, isSecured: false, deadline: nil)
        }
        let dates = (firstVisits ?? VisitLog.firstVisits(entries)).values
        let secured = dates.contains { current.contains($0) && $0 < current.end }
        var deadline: Date?
        if streak.current > 0 {
            // Secured: the next period still keeps it alive. Otherwise it ends with this period.
            deadline = secured
                ? calendar.date(byAdding: cadence.component, value: 1, to: current.start)
                    .flatMap { calendar.dateInterval(of: cadence.component, for: $0)?.end }
                : current.end
        }
        return StreakStatus(cadence: cadence, streak: streak, isSecured: secured, deadline: deadline)
    }

    static func progress(
        _ definition: Definition,
        firstVisits: [VisitLog.PlaceID: Date],
        cities: [CityVisitFact],
        calendar: Calendar = .current,
        asOf now: Date = Date()
    ) -> Progress? {
        guard let period = interval(definition.period, containing: now, calendar: calendar) else { return nil }
        let inPeriod = { (date: Date) in date >= period.start && date < period.end }

        switch definition.metric {
        case .newPlaces, .newCountries:
            let dates = firstVisits
                .filter { definition.metric == .newPlaces || $0.key.level == .country }
                .values.filter(inPeriod).sorted()
            let completedAt = definition.target > 0 && dates.count >= definition.target ? dates[definition.target - 1] : nil
            return Progress(definition: definition, period: period, value: dates.count, completedAt: completedAt)

        case .citiesInTripWindow:
            let visits = cities.filter { inPeriod($0.date) }.sorted { $0.date < $1.date }
            var best = 0
            var completedAt: Date?
            // Every window that matters ends at a visit: count the distinct cities in the
            // `tripWindowDays` local days ending on that visit's day.
            for (index, visit) in visits.enumerated() {
                let day = calendar.startOfDay(for: visit.date)
                guard let windowStart = calendar.date(byAdding: .day, value: -(definition.tripWindowDays - 1), to: day) else { continue }
                let distinct = Set(visits[...index].filter { $0.date >= windowStart }.map(\.cityId)).count
                best = max(best, distinct)
                if completedAt == nil, definition.target > 0, distinct >= definition.target {
                    completedAt = visit.date
                }
            }
            return Progress(definition: definition, period: period, value: best, completedAt: completedAt)
        }
    }

    /// The local-calendar period containing `date`. Quarters are built from months: Foundation's
    /// `.quarter` intervals are not reliable across platforms.
    static func interval(_ period: Period, containing date: Date, calendar: Calendar) -> DateInterval? {
        switch period {
        case .month:
            return calendar.dateInterval(of: .month, for: date)
        case .year:
            return calendar.dateInterval(of: .year, for: date)
        case .quarter:
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let month = parts.month,
                  let start = calendar.date(from: DateComponents(year: year, month: (month - 1) / 3 * 3 + 1, day: 1)),
                  let threeMonths = calendar.date(byAdding: .month, value: 3, to: start),
                  let year = calendar.dateInterval(of: .year, for: date)
            else { return nil }
            // Calendars with 13 months (Hebrew) leave a short last quarter rather than spilling into the next year.
            return DateInterval(start: start, end: min(threeMonths, year.end))
        }
    }
}
