import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// What the Home and Lock Screen widgets show (issue #113): aggregate counts, one most recent
/// place, the new-place streak and the next bucket-list destination. Never coordinates or the
/// visit history itself.
///
/// This file is compiled into BOTH the app target (which writes the snapshot) and the widget
/// target (which reads it), so it must stay free of app-only dependencies.
struct FootprintWidgetSnapshot: Codable, Equatable, Sendable {
    struct Place: Codable, Equatable, Sendable {
        var name: String
        /// ISO country code of the place (its parent for a subdivision), for the flag.
        var countryCode: String?
        var date: Date?
    }

    struct Streak: Codable, Equatable, Sendable {
        var current = 0
        var longest = 0
        /// When `current` drops to zero if no new place is visited before then; nil when there
        /// is no live streak.
        var aliveUntil: Date?

        func current(at date: Date) -> Int {
            guard let aliveUntil else { return 0 }
            return date < aliveUntil ? current : 0
        }
    }

    var countriesVisited = 0
    var totalCountries = FootprintWidgetSnapshot.defaultTotalCountries
    /// US states and Canadian provinces, matching the Stats tab.
    var statesVisited = 0
    var totalStates = FootprintWidgetSnapshot.defaultTotalStates
    var recentPlace: Place?
    var monthStreak = Streak()
    var weekStreak = Streak()
    var nextBucketListPlace: Place?
    var bucketListCount = 0
    var updatedAt: Date?

    static let defaultTotalCountries = 195
    /// 50 US states + DC + 13 Canadian provinces and territories.
    static let defaultTotalStates = 64

    static let placeholder = FootprintWidgetSnapshot(
        countriesVisited: 25,
        statesVisited: 15,
        recentPlace: Place(name: "Japan", countryCode: "JP", date: nil),
        monthStreak: Streak(current: 3, longest: 5, aliveUntil: .distantFuture),
        weekStreak: Streak(current: 1, longest: 4, aliveUntil: .distantFuture),
        nextBucketListPlace: Place(name: "Iceland", countryCode: "IS", date: nil),
        bucketListCount: 8
    )
}

/// The snapshot in the shared app group container.
enum FootprintWidgetStore {
    static let appGroup = "group.com.wouterdevriendt.footprint"
    static let snapshotKey = "widgetSnapshot.v1"
    /// Keys written by builds before the snapshot existed.
    static let legacyCountriesKey = "countriesVisited"
    static let legacyStatesKey = "statesVisited"

    static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load(from defaults: UserDefaults?) -> FootprintWidgetSnapshot {
        guard let defaults else { return FootprintWidgetSnapshot() }
        if let data = defaults.data(forKey: snapshotKey),
           let snapshot = try? JSONDecoder().decode(FootprintWidgetSnapshot.self, from: data) {
            return snapshot
        }
        return FootprintWidgetSnapshot(
            countriesVisited: defaults.integer(forKey: legacyCountriesKey),
            statesVisited: defaults.integer(forKey: legacyStatesKey)
        )
    }

    /// Writes the snapshot; returns false when it was already stored, so the caller can skip
    /// reloading the widgets.
    @discardableResult
    static func save(_ snapshot: FootprintWidgetSnapshot, to defaults: UserDefaults?) -> Bool {
        guard let defaults else { return false }
        var unstamped = load(from: defaults)
        unstamped.updatedAt = snapshot.updatedAt
        if defaults.data(forKey: snapshotKey) != nil, unstamped == snapshot { return false }
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey: snapshotKey)
        defaults.removeObject(forKey: legacyCountriesKey)
        defaults.removeObject(forKey: legacyStatesKey)
        return true
    }

    static func clear(_ defaults: UserDefaults?) {
        defaults?.removeObject(forKey: snapshotKey)
        defaults?.removeObject(forKey: legacyCountriesKey)
        defaults?.removeObject(forKey: legacyStatesKey)
    }
}

/// One widget timeline entry: the snapshot as it reads at `date`.
struct FootprintEntry: Equatable, Sendable {
    let date: Date
    let countriesVisited: Int
    let totalCountries: Int
    let statesVisited: Int
    let totalStates: Int
    /// Whole percent of the world's countries visited, 0...100.
    let percentage: Int
    let recentPlace: FootprintWidgetSnapshot.Place?
    let monthStreak: Int
    let longestMonthStreak: Int
    let weekStreak: Int
    let nextBucketListPlace: FootprintWidgetSnapshot.Place?
    let bucketListCount: Int

    init(date: Date, snapshot: FootprintWidgetSnapshot) {
        self.date = date
        countriesVisited = max(0, snapshot.countriesVisited)
        totalCountries = max(0, snapshot.totalCountries)
        statesVisited = max(0, snapshot.statesVisited)
        totalStates = max(0, snapshot.totalStates)
        percentage = totalCountries > 0 ? min(100, countriesVisited * 100 / totalCountries) : 0
        recentPlace = snapshot.recentPlace
        monthStreak = snapshot.monthStreak.current(at: date)
        longestMonthStreak = snapshot.monthStreak.longest
        weekStreak = snapshot.weekStreak.current(at: date)
        nextBucketListPlace = snapshot.nextBucketListPlace
        bucketListCount = max(0, snapshot.bucketListCount)
    }

    var countryProgress: Double {
        totalCountries > 0 ? Double(countriesVisited) / Double(totalCountries) : 0
    }
}

#if canImport(WidgetKit)
extension FootprintEntry: TimelineEntry {}
#endif

enum FootprintTimeline {
    /// The app reloads the widgets whenever the snapshot changes; this is only a safety net.
    static let refreshInterval: TimeInterval = 3600

    /// An entry for now plus one at each streak expiry before the next refresh, so a lapsed
    /// streak reads zero on time without the app running.
    static func entries(for snapshot: FootprintWidgetSnapshot, now: Date) -> [FootprintEntry] {
        let refresh = refreshDate(after: now)
        let expiries = [snapshot.monthStreak.aliveUntil, snapshot.weekStreak.aliveUntil]
            .compactMap { $0 }
            .filter { $0 > now && $0 < refresh }
        return ([now] + Set(expiries).sorted()).map { FootprintEntry(date: $0, snapshot: snapshot) }
    }

    static func refreshDate(after now: Date) -> Date {
        now.addingTimeInterval(refreshInterval)
    }

    static func flag(for countryCode: String?) -> String {
        guard let code = countryCode?.uppercased(), code.count == 2,
              code.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.uppercaseLetters.contains($0) })
        else { return "" }
        return code.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
    }
}
