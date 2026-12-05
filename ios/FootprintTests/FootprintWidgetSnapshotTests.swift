import XCTest
@testable import Footprint

/// Lock and Home Screen widget data (issue #113): store -> snapshot -> timeline entries.
final class FootprintWidgetSnapshotTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private let subdivisionCountry = [
        VisitedPlace.RegionType.usState.rawValue: "US",
        VisitedPlace.RegionType.canadianProvince.rawValue: "CA",
        VisitedPlace.RegionType.japanesePrefecture.rawValue: "JP",
    ]

    private func place(
        _ type: VisitedPlace.RegionType, _ code: String, _ name: String,
        status: VisitedPlace.PlaceStatus = .visited, visitType: VisitedPlace.VisitType = .visited,
        visited: Date? = nil, marked: Date? = nil
    ) -> WidgetPlaceRecord {
        WidgetPlaceRecord(
            regionType: type.rawValue, regionCode: code, regionName: name, status: status.rawValue,
            visitType: visitType.rawValue, visitedDate: visited, markedAt: marked ?? visited ?? Date(timeIntervalSince1970: 0)
        )
    }

    private func logEntry(_ code: String, _ arrivedAt: Date) -> VisitLogEntry {
        VisitLogEntry(
            level: .country, countryCode: code, subdivisionCode: nil, kind: .visited,
            arrivedAt: arrivedAt, departedAt: arrivedAt.addingTimeInterval(3600),
            centroidLatitude: 0, centroidLongitude: 0, source: .gps
        )
    }

    private func snapshot(
        _ places: [WidgetPlaceRecord], log: [VisitLogEntry] = [], now: Date? = nil
    ) -> FootprintWidgetSnapshot {
        FootprintWidgetSnapshotBuilder.snapshot(
            places: places, log: log, subdivisionCountry: subdivisionCountry,
            totalCountries: 195, totalStates: 64, calendar: utc, now: now ?? date(2026, 6, 15)
        )
    }

    // MARK: - Counts

    func testCountsMatchTheStatsTab() {
        let result = snapshot([
            place(.country, "FR", "France"),
            place(.country, "BE", "Belgium", visitType: .transit),
            place(.country, "IS", "Iceland", status: .bucketList),
            place(.usState, "CA", "California"),
            place(.canadianProvince, "BC", "British Columbia"),
            place(.usState, "VT", "Vermont", status: .bucketList),
            place(.japanesePrefecture, "13", "Tokyo"),
        ])
        XCTAssertEqual(result.countriesVisited, 2, "visited rows count, transit included; bucket list does not")
        XCTAssertEqual(result.statesVisited, 2, "US states and Canadian provinces only")
        XCTAssertEqual(result.totalCountries, 195)
        XCTAssertEqual(result.totalStates, 64)
        XCTAssertEqual(result.updatedAt, date(2026, 6, 15))
    }

    func testEmptyStoreGivesAnEmptySnapshot() {
        let result = snapshot([])
        XCTAssertEqual(result.countriesVisited, 0)
        XCTAssertNil(result.recentPlace)
        XCTAssertNil(result.nextBucketListPlace)
        XCTAssertEqual(result.bucketListCount, 0)
        XCTAssertEqual(result.monthStreak, FootprintWidgetSnapshot.Streak())
    }

    // MARK: - Latest place

    func testRecentPlaceIsTheLatestDatedFullVisit() {
        let result = snapshot([
            place(.country, "FR", "France", visited: date(2026, 3, 1)),
            place(.country, "JP", "Japan", visited: date(2026, 5, 2)),
            place(.country, "SG", "Singapore", visitType: .transit, visited: date(2026, 6, 1)),
            place(.country, "IS", "Iceland", status: .bucketList, marked: date(2026, 6, 10)),
            // Marked later but undated (bulk import): never beats a real visit date.
            place(.country, "DE", "Germany", marked: date(2026, 6, 12)),
            place(.city, "gn:1850147", "Tokyo", visited: date(2026, 6, 2)),
            place(.region, "us-bay-area", "Bay Area", visited: date(2026, 6, 3)),
        ])
        XCTAssertEqual(result.recentPlace, FootprintWidgetSnapshot.Place(name: "Japan", countryCode: "JP", date: date(2026, 5, 2)))
    }

    func testSubdivisionWinsOnTheSameDateAndCarriesItsCountryFlag() {
        let arrived = date(2026, 5, 2)
        let result = snapshot([
            place(.country, "US", "United States", visited: arrived),
            place(.usState, "CA", "California", visited: arrived),
        ])
        XCTAssertEqual(result.recentPlace, FootprintWidgetSnapshot.Place(name: "California", countryCode: "US", date: arrived))
    }

    func testUndatedPlacesFallBackToWhenTheyWereMarked() {
        let result = snapshot([
            place(.country, "FR", "France", marked: date(2026, 1, 1)),
            place(.country, "IT", "Italy", marked: date(2026, 2, 1)),
        ])
        XCTAssertEqual(result.recentPlace, FootprintWidgetSnapshot.Place(name: "Italy", countryCode: "IT", date: nil))
    }

    func testReturnTripInTheVisitLogMakesThePlaceTheLatest() {
        let result = snapshot(
            [
                place(.country, "FR", "France", visited: date(2025, 7, 1)),
                place(.country, "JP", "Japan", visited: date(2026, 3, 1)),
                place(.japanesePrefecture, "13", "Tokyo", visited: date(2026, 3, 1)),
            ],
            log: [
                logEntry("FR", date(2025, 7, 1)),
                logEntry("JP", date(2026, 3, 1)),
                // Back in France: a new detected stay; the place keeps its first visitedDate.
                logEntry("FR", date(2026, 6, 1)),
            ]
        )
        XCTAssertEqual(result.recentPlace, FootprintWidgetSnapshot.Place(name: "France", countryCode: "FR", date: date(2026, 6, 1)))
    }

    func testSubdivisionReturnTripMatchesItsLogRow() {
        var tokyoAgain = logEntry("JP", date(2026, 6, 1))
        tokyoAgain.level = .subdivision
        tokyoAgain.subdivisionCode = "13"
        let result = snapshot(
            [
                place(.country, "FR", "France", visited: date(2026, 4, 1)),
                place(.japanesePrefecture, "JP-13", "Tokyo", visited: date(2026, 3, 1)),
            ],
            log: [tokyoAgain]
        )
        XCTAssertEqual(result.recentPlace?.name, "Tokyo")
        XCTAssertEqual(result.recentPlace?.date, date(2026, 6, 1))
    }

    // MARK: - Bucket list

    func testNextBucketListPlaceIsTheFirstOneAdded() {
        let result = snapshot([
            place(.country, "IS", "Iceland", status: .bucketList, marked: date(2026, 4, 1)),
            place(.region, "us-bay-area", "Bay Area", status: .bucketList, marked: date(2026, 2, 1)),
            place(.usState, "HI", "Hawaii", status: .bucketList, marked: date(2026, 3, 1)),
            place(.city, "gn:2988507", "Paris", status: .bucketList, marked: date(2026, 1, 1)),
            place(.country, "FR", "France", marked: date(2025, 1, 1)),
        ])
        XCTAssertEqual(result.nextBucketListPlace, FootprintWidgetSnapshot.Place(name: "Bay Area", countryCode: nil, date: nil))
        XCTAssertEqual(result.bucketListCount, 3)
    }

    // MARK: - Streaks

    func testMonthStreakLapsesAfterTheMonthFollowingTheLastNewPlace() {
        let log = [logEntry("FR", date(2026, 4, 10)), logEntry("BE", date(2026, 5, 3))]
        let result = snapshot([], log: log, now: date(2026, 6, 15))
        XCTAssertEqual(result.monthStreak.current, 2)
        XCTAssertEqual(result.monthStreak.longest, 2)
        XCTAssertEqual(result.monthStreak.aliveUntil, utc.date(from: DateComponents(year: 2026, month: 7, day: 1)))
        XCTAssertEqual(result.monthStreak.current(at: date(2026, 6, 30, hour: 23)), 2)
        XCTAssertEqual(result.monthStreak.current(at: date(2026, 7, 1, hour: 0)), 0)
    }

    func testBrokenStreakHasNoExpiry() {
        let log = [logEntry("FR", date(2026, 1, 10)), logEntry("BE", date(2026, 2, 3))]
        let result = snapshot([], log: log, now: date(2026, 6, 15))
        XCTAssertEqual(result.monthStreak, FootprintWidgetSnapshot.Streak(current: 0, longest: 2, aliveUntil: nil))
        XCTAssertEqual(result.monthStreak.current(at: date(2026, 6, 15)), 0)
    }

    func testWeekStreakMatchesTheVisitLog() {
        let log = [logEntry("FR", date(2026, 6, 3)), logEntry("BE", date(2026, 6, 10))]
        let now = date(2026, 6, 12)
        let result = snapshot([], log: log, now: now)
        XCTAssertEqual(result.weekStreak.current, VisitLog.newPlaceStreak(log, cadence: .week, calendar: utc, asOf: now).current)
        XCTAssertNotNil(result.weekStreak.aliveUntil)
        XCTAssertGreaterThan(result.weekStreak.aliveUntil!, now)
    }

    // MARK: - Timeline entries

    func testEntryMapsTheSnapshot() {
        var snap = FootprintWidgetSnapshot(countriesVisited: 39, statesVisited: 12)
        snap.recentPlace = .init(name: "Japan", countryCode: "JP", date: nil)
        snap.nextBucketListPlace = .init(name: "Iceland", countryCode: "IS", date: nil)
        snap.bucketListCount = 4
        snap.monthStreak = .init(current: 3, longest: 5, aliveUntil: date(2026, 7, 1))
        let entry = FootprintEntry(date: date(2026, 6, 15), snapshot: snap)
        XCTAssertEqual(entry.countriesVisited, 39)
        XCTAssertEqual(entry.totalCountries, 195)
        XCTAssertEqual(entry.percentage, 20)
        XCTAssertEqual(entry.statesVisited, 12)
        XCTAssertEqual(entry.totalStates, 64)
        XCTAssertEqual(entry.monthStreak, 3)
        XCTAssertEqual(entry.longestMonthStreak, 5)
        XCTAssertEqual(entry.weekStreak, 0)
        XCTAssertEqual(entry.recentPlace?.name, "Japan")
        XCTAssertEqual(entry.nextBucketListPlace?.name, "Iceland")
        XCTAssertEqual(entry.bucketListCount, 4)
    }

    func testPercentageIsClampedAndSafeWithoutATotal() {
        XCTAssertEqual(FootprintEntry(date: .now, snapshot: .init(countriesVisited: 300)).percentage, 100)
        XCTAssertEqual(FootprintEntry(date: .now, snapshot: .init(countriesVisited: 3, totalCountries: 0)).percentage, 0)
        XCTAssertEqual(FootprintEntry(date: .now, snapshot: .init(countriesVisited: 3, totalCountries: 0)).countryProgress, 0)
    }

    func testTimelineAddsAnEntryWhenTheStreakLapsesBeforeTheNextRefresh() {
        let lapse = date(2026, 7, 1, hour: 0)
        var snap = FootprintWidgetSnapshot()
        snap.monthStreak = .init(current: 3, longest: 3, aliveUntil: lapse)
        let now = lapse.addingTimeInterval(-600)
        let entries = FootprintTimeline.entries(for: snap, now: now)
        XCTAssertEqual(entries.map(\.date), [now, lapse])
        XCTAssertEqual(entries.map(\.monthStreak), [3, 0])
        XCTAssertEqual(FootprintTimeline.refreshDate(after: now), now.addingTimeInterval(FootprintTimeline.refreshInterval))
    }

    func testTimelineIsOneEntryWhenNothingLapsesSoon() {
        var snap = FootprintWidgetSnapshot()
        snap.monthStreak = .init(current: 3, longest: 3, aliveUntil: date(2026, 7, 1))
        let entries = FootprintTimeline.entries(for: snap, now: date(2026, 6, 15))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.monthStreak, 3)
    }

    func testFlagEmoji() {
        XCTAssertEqual(FootprintTimeline.flag(for: "JP"), "🇯🇵")
        XCTAssertEqual(FootprintTimeline.flag(for: "us"), "🇺🇸")
        XCTAssertEqual(FootprintTimeline.flag(for: nil), "")
        XCTAssertEqual(FootprintTimeline.flag(for: "gn:1"), "")
    }

    // MARK: - App group store

    private func makeDefaults() -> (UserDefaults, String) {
        let name = "FootprintWidgetSnapshotTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    func testStoreRoundTripsAndSkipsUnchangedWrites() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        var snap = snapshot([place(.country, "JP", "Japan", visited: date(2026, 5, 2))])

        XCTAssertTrue(FootprintWidgetStore.save(snap, to: defaults))
        XCTAssertEqual(FootprintWidgetStore.load(from: defaults), snap)

        snap.updatedAt = date(2026, 6, 16)
        XCTAssertFalse(FootprintWidgetStore.save(snap, to: defaults), "a new timestamp alone does not reload widgets")

        snap.countriesVisited += 1
        XCTAssertTrue(FootprintWidgetStore.save(snap, to: defaults))
        XCTAssertEqual(FootprintWidgetStore.load(from: defaults).countriesVisited, 2)
    }

    func testStoreReadsLegacyCountsAndClearRemovesEverything() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(12, forKey: FootprintWidgetStore.legacyCountriesKey)
        defaults.set(7, forKey: FootprintWidgetStore.legacyStatesKey)
        let legacy = FootprintWidgetStore.load(from: defaults)
        XCTAssertEqual(legacy.countriesVisited, 12)
        XCTAssertEqual(legacy.statesVisited, 7)
        XCTAssertNil(legacy.recentPlace)

        XCTAssertTrue(FootprintWidgetStore.save(snapshot([]), to: defaults))
        XCTAssertNil(defaults.object(forKey: FootprintWidgetStore.legacyCountriesKey))

        FootprintWidgetStore.clear(defaults)
        XCTAssertNil(defaults.data(forKey: FootprintWidgetStore.snapshotKey))
        XCTAssertEqual(FootprintWidgetStore.load(from: defaults), FootprintWidgetSnapshot())
    }

    func testSnapshotHoldsNoCoordinates() throws {
        let snap = snapshot(
            [place(.country, "JP", "Japan", visited: date(2026, 5, 2))],
            log: [logEntry("JP", date(2026, 5, 2))]
        )
        let json = String(decoding: try JSONEncoder().encode(snap), as: UTF8.self)
        XCTAssertFalse(json.lowercased().contains("latitude"))
        XCTAssertFalse(json.lowercased().contains("longitude"))
    }
}
