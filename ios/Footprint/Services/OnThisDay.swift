//
//  OnThisDay.swift
//  Footprint
//
//  Date matching behind "On This Day": which past stays covered today's calendar date.
//

import Foundation

/// Pure "On This Day" date matching, decoupled from SwiftData so it can be tested on its own.
enum OnThisDay {
    /// One dated stay at a place: a `VisitedPlace` visit range or a `Visit` log row.
    struct Stay: Equatable, Sendable {
        var arrivedAt: Date
        /// nil = a single-day (or ongoing) stay, matched on its arrival day only.
        var departedAt: Date?
    }

    /// A stay that covered today's month and day in an earlier year.
    struct Match<Key: Hashable>: Equatable {
        let key: Key
        let year: Int
        let yearsAgo: Int
        let stay: Stay
    }

    /// The (month, day) pairs that count as "this calendar date" on `today`. A Feb 29 visit
    /// would otherwise only resurface once every four years, so in a common year Feb 28 also
    /// shows Feb 29 visits. On Feb 29 itself only Feb 29 visits match.
    static func anniversaryDays(on today: Date, calendar: Calendar = .current) -> [(month: Int, day: Int)] {
        let calendar = gregorian(calendar)
        let month = calendar.component(.month, from: today)
        let day = calendar.component(.day, from: today)
        var days = [(month: month, day: day)]
        if month == 2, day == 28, calendar.range(of: .day, in: .month, for: today)?.count == 28 {
            days.append((month: 2, day: 29))
        }
        return days
    }

    /// Years before `today`'s year in which `stay` covered today's calendar date, oldest first.
    /// A stay counts on every day from its arrival day through its departure day, so a trip that
    /// spans New Year matches in both years it touches.
    static func matchingYears(of stay: Stay, today: Date, calendar: Calendar = .current) -> [Int] {
        let calendar = gregorian(calendar)
        let todayYear = calendar.component(.year, from: today)
        let start = calendar.startOfDay(for: stay.arrivedAt)
        let end = calendar.startOfDay(for: max(stay.departedAt ?? stay.arrivedAt, stay.arrivedAt))
        let firstYear = calendar.component(.year, from: start)
        let lastYear = min(calendar.component(.year, from: end), todayYear - 1)
        guard firstYear <= lastYear else { return [] }
        let days = anniversaryDays(on: today, calendar: calendar)
        return (firstYear...lastYear).filter { year in
            days.contains { day in
                guard let anniversary = date(year: year, month: day.month, day: day.day, calendar: calendar) else {
                    return false
                }
                return start <= anniversary && anniversary <= end
            }
        }
    }

    /// Every (key, year) whose stays covered today's date in an earlier year, one match per pair
    /// (the earliest arrival wins, then the one that knows its departure), most recent year first. Empty when nothing matches.
    static func matches<Key: Hashable>(
        _ stays: [(key: Key, stay: Stay)],
        today: Date,
        calendar: Calendar = .current
    ) -> [Match<Key>] {
        let calendar = gregorian(calendar)
        let todayYear = calendar.component(.year, from: today)
        var best: [Pair<Key>: Match<Key>] = [:]
        for (key, stay) in stays {
            for year in matchingYears(of: stay, today: today, calendar: calendar) {
                let pair = Pair(key: key, year: year)
                if let existing = best[pair], !isBetter(stay, than: existing.stay) { continue }
                best[pair] = Match(key: key, year: year, yearsAgo: todayYear - year, stay: stay)
            }
        }
        return best.values.sorted {
            if $0.year != $1.year { return $0.year > $1.year }
            return $0.stay.arrivedAt < $1.stay.arrivedAt
        }
    }

    private static func isBetter(_ stay: Stay, than other: Stay) -> Bool {
        if stay.arrivedAt != other.arrivedAt { return stay.arrivedAt < other.arrivedAt }
        return (stay.departedAt ?? stay.arrivedAt) > (other.departedAt ?? other.arrivedAt)
    }

    /// Years are Gregorian whatever calendar the user picked: era-based calendars (Japanese)
    /// restart their year numbers, so Heisei 30 would compare as later than Reiwa 8.
    static func gregorian(_ calendar: Calendar) -> Calendar {
        guard calendar.identifier != .gregorian else { return calendar }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.locale = calendar.locale
        return gregorian
    }

    private struct Pair<Key: Hashable>: Hashable {
        let key: Key
        let year: Int
    }

    /// The date for year/month/day, or nil when it does not exist (Feb 29 in a common year)
    /// instead of the next day that `Calendar` would roll over to.
    private static func date(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.component(.month, from: date) == month,
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }
}
