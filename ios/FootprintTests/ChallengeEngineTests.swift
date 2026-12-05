import XCTest
@testable import Footprint

/// Challenges and streaks evaluated from the `Visit` log in the device's local calendar.
final class ChallengeEngineTests: XCTestCase {
    private func calendar(_ zone: String, firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private lazy var utc = calendar("UTC")

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0, in calendar: Calendar? = nil) -> Date {
        (calendar ?? utc).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func entry(
        _ code: String, _ arrivedAt: Date, level: PlaceLevel = .country, subdivision: String? = nil,
        kind: DetectedVisitKind = .visited, isDateKnown: Bool = true
    ) -> VisitLogEntry {
        VisitLogEntry(
            level: level, countryCode: code, subdivisionCode: subdivision, kind: kind,
            arrivedAt: arrivedAt, departedAt: arrivedAt.addingTimeInterval(3600),
            centroidLatitude: 0, centroidLongitude: 0, source: .gps, isDateKnown: isDateKnown
        )
    }

    private func city(_ id: String, _ date: Date) -> ChallengeEngine.CityVisitFact {
        ChallengeEngine.CityVisitFact(cityId: id, date: date)
    }

    private func definition(_ id: String) -> ChallengeEngine.Definition {
        ChallengeEngine.builtIn.first { $0.id == id }!
    }

    private func progress(
        _ id: String, _ entries: [VisitLogEntry], cities: [ChallengeEngine.CityVisitFact] = [],
        calendar: Calendar? = nil, asOf now: Date
    ) -> ChallengeEngine.Progress {
        ChallengeEngine.evaluate(entries: entries, cities: cities, definitions: [definition(id)],
                                 calendar: calendar ?? utc, asOf: now).challenges[0]
    }

    // MARK: - Built-in set

    func testBuiltInChallengesHaveUniqueIdsAndPositiveTargets() {
        let ids = ChallengeEngine.builtIn.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(ChallengeEngine.builtIn.allSatisfy { $0.target > 0 && $0.tripWindowDays > 0 })
        XCTAssertEqual(definition("new_places_month").target, 3)
        XCTAssertEqual(definition("new_country_quarter").target, 1)
        XCTAssertEqual(definition("city_hopper_year").target, 5)
    }

    // MARK: - New places this month

    func testMonthlyChallengeCompletesOnTheThirdNewPlace() {
        let log = [
            entry("FR", date(2026, 3, 2)),
            entry("US", date(2026, 3, 5), level: .subdivision, subdivision: "CA"),
            entry("BE", date(2026, 3, 9)),
            entry("NL", date(2026, 3, 20)),
        ]
        let result = progress("new_places_month", log, asOf: date(2026, 3, 25))
        XCTAssertEqual(result.value, 4)
        XCTAssertEqual(result.completedAt, date(2026, 3, 9))
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.fraction, 1)
        XCTAssertEqual(result.period, DateInterval(start: date(2026, 3, 1, hour: 0), end: date(2026, 4, 1, hour: 0)))
    }

    func testMonthlyChallengeInProgressIgnoresRevisitsTransitAndEarlierFirstVisits() {
        let log = [
            entry("FR", date(2026, 2, 10)),
            entry("FR", date(2026, 3, 3)), // revisit: first visit was in February
            entry("QA", date(2026, 3, 4), kind: .transit),
            entry("BE", date(2026, 3, 6), isDateKnown: false),
            entry("NL", date(2026, 3, 8)),
            entry("DE", date(2026, 3, 9)),
        ]
        let result = progress("new_places_month", log, asOf: date(2026, 3, 10))
        XCTAssertEqual(result.value, 2)
        XCTAssertNil(result.completedAt)
        XCTAssertEqual(result.fraction, 2.0 / 3.0, accuracy: 1e-9)
    }

    func testMonthlyChallengeResetsWhenTheMonthTurns() {
        let log = [entry("FR", date(2026, 3, 2)), entry("BE", date(2026, 3, 9)), entry("NL", date(2026, 3, 20))]
        XCTAssertTrue(progress("new_places_month", log, asOf: date(2026, 3, 31, hour: 23, minute: 59)).isComplete)
        let april = progress("new_places_month", log, asOf: date(2026, 4, 1, hour: 0))
        XCTAssertEqual(april.value, 0)
        XCTAssertFalse(april.isComplete)
    }

    // MARK: - Time-zone edges (device local calendar)

    func testLateNightVisitCountsForTheLocalMonthNotTheUTCMonth() {
        let losAngeles = calendar("America/Los_Angeles")
        // 23:30 on Jan 31 in Los Angeles is already Feb 1 in UTC.
        let lateVisit = date(2026, 1, 31, hour: 23, minute: 30, in: losAngeles)
        let log = [
            entry("FR", date(2026, 1, 5, in: losAngeles)),
            entry("BE", date(2026, 1, 12, in: losAngeles)),
            entry("NL", lateVisit),
        ]
        let local = progress("new_places_month", log, calendar: losAngeles, asOf: lateVisit.addingTimeInterval(60))
        XCTAssertEqual(local.value, 3)
        XCTAssertEqual(local.completedAt, lateVisit)

        // The same history read in UTC puts the third visit in February.
        let inUTC = progress("new_places_month", log, calendar: utc, asOf: date(2026, 1, 31, hour: 20))
        XCTAssertEqual(inUTC.value, 2)
        XCTAssertNil(inUTC.completedAt)
    }

    func testEarlyMorningVisitEastOfUTCStartsTheNewLocalMonth() {
        let auckland = calendar("Pacific/Auckland")
        // 00:30 on Mar 1 in Auckland is still Feb 28 in UTC.
        let visit = date(2026, 3, 1, hour: 0, minute: 30, in: auckland)
        let log = [entry("NZ", visit)]
        XCTAssertEqual(progress("new_places_month", log, calendar: auckland, asOf: visit.addingTimeInterval(60)).value, 1)
        XCTAssertEqual(progress("new_places_month", log, calendar: auckland, asOf: visit.addingTimeInterval(-3600)).value, 0)
    }

    // MARK: - New country this quarter

    func testNewCountryQuarterCountsCountriesOnly() {
        let log = [
            entry("US", date(2026, 1, 1)),
            entry("US", date(2026, 4, 2), level: .subdivision, subdivision: "NV"),
        ]
        XCTAssertFalse(progress("new_country_quarter", log, asOf: date(2026, 4, 10)).isComplete)

        let withCountry = log + [entry("MX", date(2026, 5, 15))]
        let result = progress("new_country_quarter", withCountry, asOf: date(2026, 6, 30, hour: 23))
        XCTAssertEqual(result.value, 1)
        XCTAssertEqual(result.completedAt, date(2026, 5, 15))
        XCTAssertEqual(result.period, DateInterval(start: date(2026, 4, 1, hour: 0), end: date(2026, 7, 1, hour: 0)))
    }

    func testQuarterBoundaryFollowsTheLocalCalendar() {
        let tokyo = calendar("Asia/Tokyo")
        // 08:00 on Apr 1 in Tokyo is still Mar 31 in UTC: a Q2 country locally.
        let visit = date(2026, 4, 1, hour: 8, in: tokyo)
        let log = [entry("KR", visit)]
        XCTAssertTrue(progress("new_country_quarter", log, calendar: tokyo, asOf: visit).isComplete)
        XCTAssertFalse(progress("new_country_quarter", log, calendar: tokyo, asOf: date(2026, 3, 31, hour: 23, in: tokyo)).isComplete)
        XCTAssertTrue(progress("new_country_quarter", log, calendar: utc, asOf: date(2026, 3, 31, hour: 23, minute: 30)).isComplete)
    }

    func testQuarterIntervals() {
        for (month, startMonth) in [(1, 1), (3, 1), (4, 4), (8, 7), (12, 10)] {
            let interval = ChallengeEngine.interval(.quarter, containing: date(2026, month, 15), calendar: utc)
            XCTAssertEqual(interval?.start, date(2026, startMonth, 1, hour: 0), "month \(month)")
        }
        XCTAssertEqual(ChallengeEngine.interval(.quarter, containing: date(2026, 11, 15), calendar: utc)?.end,
                       date(2027, 1, 1, hour: 0))
    }

    // MARK: - Cities in one trip window

    func testCityHopperCompletesWithFiveCitiesInSevenLocalDays() {
        let cities = [
            city("paris", date(2026, 6, 1, hour: 9)),
            city("lyon", date(2026, 6, 2)),
            city("lyon", date(2026, 6, 3)), // same city twice counts once
            city("geneva", date(2026, 6, 4)),
            city("turin", date(2026, 6, 6)),
            city("milan", date(2026, 6, 7, hour: 20)),
        ]
        let result = progress("city_hopper_year", [], cities: cities, asOf: date(2026, 6, 10))
        XCTAssertEqual(result.value, 5)
        XCTAssertEqual(result.completedAt, date(2026, 6, 7, hour: 20))
    }

    func testCityHopperWindowIsSevenDaysNotEight() {
        let cities = [
            city("paris", date(2026, 6, 1, hour: 23)),
            city("lyon", date(2026, 6, 3)),
            city("geneva", date(2026, 6, 4)),
            city("turin", date(2026, 6, 6)),
            city("milan", date(2026, 6, 8, hour: 1)),
        ]
        let result = progress("city_hopper_year", [], cities: cities, asOf: date(2026, 6, 10))
        XCTAssertEqual(result.value, 4)
        XCTAssertNil(result.completedAt)
    }

    func testCityHopperTripWindowUsesLocalDays() {
        let losAngeles = calendar("America/Los_Angeles")
        // Day 1 (Jun 1) to day 7 (Jun 7) in Los Angeles; the last visit is Jun 8 in UTC.
        let cities = [
            city("sf", date(2026, 6, 1, hour: 6, in: losAngeles)),
            city("la", date(2026, 6, 2, in: losAngeles)),
            city("sd", date(2026, 6, 3, in: losAngeles)),
            city("lv", date(2026, 6, 5, in: losAngeles)),
            city("phx", date(2026, 6, 7, hour: 22, in: losAngeles)),
        ]
        XCTAssertTrue(progress("city_hopper_year", [], cities: cities, calendar: losAngeles, asOf: date(2026, 6, 10)).isComplete)
        XCTAssertFalse(progress("city_hopper_year", [], cities: cities, calendar: utc, asOf: date(2026, 6, 10)).isComplete)
    }

    func testCityHopperOnlyCountsVisitsInsideThePeriod() {
        let cities = [
            city("a", date(2025, 12, 29)),
            city("b", date(2025, 12, 30)),
            city("c", date(2025, 12, 31)),
            city("d", date(2026, 1, 1)),
            city("e", date(2026, 1, 2)),
        ]
        XCTAssertTrue(progress("city_hopper_year", [], cities: cities, asOf: date(2025, 12, 31, hour: 23)).value == 3)
        let january = progress("city_hopper_year", [], cities: cities, asOf: date(2026, 1, 3))
        XCTAssertEqual(january.value, 2)
        XCTAssertFalse(january.isComplete)
    }

    // MARK: - Streaks

    func testMonthlyStreakSecuredWhenTheCurrentMonthHasANewPlace() {
        let log = [entry("FR", date(2026, 1, 10)), entry("BE", date(2026, 2, 10)), entry("NL", date(2026, 3, 2))]
        let summary = ChallengeEngine.evaluate(entries: log, calendar: utc, asOf: date(2026, 3, 15))
        XCTAssertEqual(summary.months.streak, VisitLog.Streak(longest: 3, current: 3))
        XCTAssertTrue(summary.months.isSecured)
        // Secured this month: April still keeps it alive.
        XCTAssertEqual(summary.months.deadline, date(2026, 5, 1, hour: 0))
    }

    func testMonthlyStreakAtRiskUntilTheEndOfTheCurrentMonth() {
        let log = [entry("FR", date(2026, 1, 10)), entry("BE", date(2026, 2, 10))]
        let atRisk = ChallengeEngine.evaluate(entries: log, calendar: utc, asOf: date(2026, 3, 31, hour: 23, minute: 59))
        XCTAssertEqual(atRisk.months.streak.current, 2)
        XCTAssertFalse(atRisk.months.isSecured)
        XCTAssertEqual(atRisk.months.deadline, date(2026, 4, 1, hour: 0))

        // The month ends without a new place: the streak breaks.
        let broken = ChallengeEngine.evaluate(entries: log, calendar: utc, asOf: date(2026, 4, 1, hour: 0))
        XCTAssertEqual(broken.months.streak, VisitLog.Streak(longest: 2, current: 0))
        XCTAssertNil(broken.months.deadline)
    }

    func testWeeklyStreakBreaksAtTheLocalWeekBoundary() {
        let losAngeles = calendar("America/Los_Angeles", firstWeekday: 2)
        // Mondays 2026-06-01 and 2026-06-08; Sunday 23:00 local is still the first week.
        let log = [
            entry("FR", date(2026, 5, 25, in: losAngeles)),
            entry("BE", date(2026, 6, 7, hour: 23, in: losAngeles)),
        ]
        let sunday = ChallengeEngine.streakStatus(log, cadence: .week, calendar: losAngeles, asOf: date(2026, 6, 7, hour: 23, minute: 30, in: losAngeles))
        XCTAssertEqual(sunday.streak, VisitLog.Streak(longest: 2, current: 2))
        XCTAssertTrue(sunday.isSecured)

        // In UTC that Sunday-night visit falls in the next week, leaving a gap.
        let inUTC = ChallengeEngine.streakStatus(log, cadence: .week, calendar: utc, asOf: date(2026, 6, 8, hour: 7))
        XCTAssertEqual(inUTC.streak.longest, 1)

        let twoWeeksLater = ChallengeEngine.streakStatus(log, cadence: .week, calendar: losAngeles, asOf: date(2026, 6, 22, hour: 0, in: losAngeles))
        XCTAssertEqual(twoWeeksLater.streak.current, 0)
        XCTAssertFalse(twoWeeksLater.isSecured)
    }

    func testEmptyLogHasNoStreakAndNoProgress() {
        let summary = ChallengeEngine.evaluate(entries: [], calendar: utc, asOf: date(2026, 6, 1))
        XCTAssertEqual(summary.weeks.streak, VisitLog.Streak())
        XCTAssertNil(summary.weeks.deadline)
        XCTAssertEqual(summary.challenges.count, ChallengeEngine.builtIn.count)
        XCTAssertEqual(summary.completedCount, 0)
        XCTAssertTrue(summary.challenges.allSatisfy { $0.value == 0 })
    }

    func testQuarterNeverSpillsIntoNextYearOnThirteenMonthCalendar() throws {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        // Elul is month 13 in Foundation's Hebrew calendar; the year ends with it.
        let elul = try XCTUnwrap(hebrew.date(from: DateComponents(year: 5786, month: 13, day: 10)))
        let quarter = try XCTUnwrap(ChallengeEngine.interval(.quarter, containing: elul, calendar: hebrew))
        let year = try XCTUnwrap(hebrew.dateInterval(of: .year, for: elul))
        XCTAssertTrue(quarter.contains(elul))
        XCTAssertEqual(quarter.end, year.end)
    }
}
