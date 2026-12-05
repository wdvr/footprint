import SwiftData
import XCTest
@testable import Footprint

/// "On This Day" date matching (same month/day across years, leap day, multi-day stays) and the
/// memories built from on-device `VisitedPlace` / `Visit` data, including the empty state.
@MainActor
final class OnThisDayTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self, EarnedMedal.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
    }

    override func tearDown() async throws {
        container = nil
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func stay(_ arrived: Date, _ departed: Date? = nil) -> OnThisDay.Stay {
        OnThisDay.Stay(arrivedAt: arrived, departedAt: departed)
    }

    private func years(_ stay: OnThisDay.Stay, on today: Date) -> [Int] {
        OnThisDay.matchingYears(of: stay, today: today, calendar: utc)
    }

    // MARK: - Same month/day across years

    func testSameMonthAndDayInEarlierYearsMatch() {
        let today = date(2026, 12, 5)
        XCTAssertEqual(years(stay(date(2025, 12, 5)), on: today), [2025])
        XCTAssertEqual(years(stay(date(2016, 12, 5, hour: 0)), on: today), [2016])
        XCTAssertEqual(years(stay(date(2016, 12, 5, hour: 23)), on: today), [2016])
    }

    func testOtherDaysAndTheCurrentYearDoNotMatch() {
        let today = date(2026, 12, 5)
        XCTAssertEqual(years(stay(date(2025, 12, 4)), on: today), [])
        XCTAssertEqual(years(stay(date(2025, 12, 6)), on: today), [])
        XCTAssertEqual(years(stay(date(2025, 11, 5)), on: today), [])
        XCTAssertEqual(years(stay(date(2026, 12, 5)), on: today), [], "Today is not a memory")
        XCTAssertEqual(years(stay(date(2026, 1, 5)), on: today), [])
    }

    func testMultiDayStayMatchesEveryDayItCovers() {
        let trip = stay(date(2023, 12, 1), date(2023, 12, 10))
        XCTAssertEqual(years(trip, on: date(2026, 12, 1)), [2023])
        XCTAssertEqual(years(trip, on: date(2026, 12, 5)), [2023])
        XCTAssertEqual(years(trip, on: date(2026, 12, 10, hour: 23)), [2023])
        XCTAssertEqual(years(trip, on: date(2026, 11, 30)), [])
        XCTAssertEqual(years(trip, on: date(2026, 12, 11)), [])
    }

    func testStaySpanningNewYearMatchesInBothYears() {
        let trip = stay(date(2023, 12, 28), date(2024, 1, 3))
        XCTAssertEqual(years(trip, on: date(2026, 12, 30)), [2023])
        XCTAssertEqual(years(trip, on: date(2026, 1, 2)), [2024])
        XCTAssertEqual(years(trip, on: date(2026, 6, 1)), [])
    }

    func testDepartureBeforeArrivalIsTreatedAsASingleDay() {
        let bad = stay(date(2023, 5, 10), date(2023, 5, 1))
        XCTAssertEqual(years(bad, on: date(2026, 5, 10)), [2023])
        XCTAssertEqual(years(bad, on: date(2026, 5, 5)), [])
    }

    // MARK: - Leap day

    func testLeapDayVisitShowsOnFeb28InCommonYears() {
        let leapDay = stay(date(2024, 2, 29))
        XCTAssertEqual(years(leapDay, on: date(2025, 2, 28)), [2024])
        XCTAssertEqual(years(leapDay, on: date(2027, 2, 28)), [2024])
        XCTAssertEqual(years(leapDay, on: date(2025, 3, 1)), [], "Never rolls over to Mar 1")
    }

    func testLeapDayVisitShowsOnFeb29InLeapYears() {
        let leapDay = stay(date(2020, 2, 29))
        XCTAssertEqual(years(leapDay, on: date(2028, 2, 29)), [2020])
        XCTAssertEqual(years(leapDay, on: date(2028, 2, 28)), [], "Feb 29 exists this year: wait for it")
    }

    func testFeb28VisitDoesNotShowOnLeapDay() {
        XCTAssertEqual(years(stay(date(2023, 2, 28)), on: date(2028, 2, 29)), [])
        XCTAssertEqual(years(stay(date(2023, 2, 28)), on: date(2028, 2, 28)), [2023])
    }

    func testOnLeapDayOnlyEarlierLeapYearsMatch() {
        let trip = stay(date(2023, 2, 20), date(2023, 3, 10))
        XCTAssertEqual(years(trip, on: date(2028, 2, 29)), [], "2023 had no Feb 29")
        XCTAssertEqual(years(stay(date(2024, 2, 20), date(2024, 3, 10)), on: date(2028, 2, 29)), [2024])
    }

    func testEraBasedCalendarComparesGregorianYears() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = utc.timeZone
        // Heisei 30 (2018) is before Reiwa 8 (2026), though 30 > 8.
        XCTAssertEqual(OnThisDay.matchingYears(of: stay(date(2018, 12, 5)), today: date(2026, 12, 5), calendar: japanese),
                       [2018])
        XCTAssertEqual(OnThisDay.matches([(key: "JP", stay: stay(date(2018, 12, 5)))],
                                         today: date(2026, 12, 5), calendar: japanese).map(\.yearsAgo), [8])
    }

    func testAnniversaryDays() {
        XCTAssertEqual(OnThisDay.anniversaryDays(on: date(2027, 2, 28), calendar: utc).map(\.day), [28, 29])
        XCTAssertEqual(OnThisDay.anniversaryDays(on: date(2028, 2, 28), calendar: utc).map(\.day), [28])
        XCTAssertEqual(OnThisDay.anniversaryDays(on: date(2028, 2, 29), calendar: utc).map(\.day), [29])
        XCTAssertEqual(OnThisDay.anniversaryDays(on: date(2026, 12, 5), calendar: utc).map(\.day), [5])
    }

    // MARK: - Matches

    func testOneMatchPerKeyAndYearMostRecentYearFirst() {
        let today = date(2026, 7, 14)
        let matches = OnThisDay.matches([
            (key: "FR", stay: stay(date(2019, 7, 14))),
            (key: "FR", stay: stay(date(2023, 7, 10), date(2023, 7, 20))),
            (key: "FR", stay: stay(date(2023, 7, 14))),
            (key: "JP", stay: stay(date(2023, 7, 12), date(2023, 7, 15))),
            (key: "IT", stay: stay(date(2023, 8, 1))),
        ], today: today, calendar: utc)
        XCTAssertEqual(matches.map(\.key), ["FR", "JP", "FR"])
        XCTAssertEqual(matches.map(\.year), [2023, 2023, 2019])
        XCTAssertEqual(matches.map(\.yearsAgo), [3, 3, 7])
        XCTAssertEqual(matches[0].stay.arrivedAt, date(2023, 7, 10), "Earliest arrival wins for a place and year")
    }

    func testSameArrivalKeepsTheStayThatKnowsItsDeparture() {
        let arrival = date(2023, 7, 14, hour: 9)
        let matches = OnThisDay.matches([
            (key: "FR", stay: stay(arrival)),
            (key: "FR", stay: stay(arrival, date(2023, 7, 18))),
            (key: "FR", stay: stay(arrival)),
        ], today: date(2026, 7, 14), calendar: utc)
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches[0].stay.departedAt, date(2023, 7, 18))
    }

    func testNoStaysMeansNoMatches() {
        XCTAssertTrue(OnThisDay.matches([(key: String, stay: OnThisDay.Stay)](), today: date(2026, 1, 1), calendar: utc).isEmpty)
    }

    // MARK: - Memories from on-device data

    @discardableResult
    private func insertPlace(
        _ code: String, type: VisitedPlace.RegionType = .country, visited: Date?, departed: Date? = nil,
        status: VisitedPlace.PlaceStatus = .visited, visitType: VisitedPlace.VisitType = .visited
    ) -> VisitedPlace {
        let place = VisitedPlace(regionType: type, regionCode: code, regionName: code, status: status,
                                 visitType: visitType, visitedDate: visited, departureDate: departed)
        context.insert(place)
        return place
    }

    @discardableResult
    private func insertVisit(
        _ country: String, subdivision: String? = nil, arrived: Date, departed: Date? = nil,
        kind: DetectedVisitKind = .visited, dateKnown: Bool = true
    ) -> Visit {
        let visit = Visit(DetectedVisit(
            level: subdivision == nil ? .country : .subdivision, countryCode: country, subdivisionCode: subdivision,
            kind: kind, arrivedAt: arrived, departedAt: departed ?? arrived.addingTimeInterval(3600),
            centroidLatitude: 0, centroidLongitude: 0, sampleCount: 10, source: .gps
        ))
        visit.isDateKnown = dateKnown
        context.insert(visit)
        return visit
    }

    private func memories(on today: Date) throws -> [OnThisDayMemory] {
        try context.save()
        return OnThisDayService.memories(
            visitedPlaces: try context.fetch(FetchDescriptor<VisitedPlace>()),
            visits: try context.fetch(FetchDescriptor<Visit>()),
            today: today, calendar: utc
        )
    }

    func testEmptyStateWithNoData() throws {
        XCTAssertTrue(try memories(on: date(2026, 12, 5)).isEmpty)
    }

    func testEmptyStateWhenNothingHappenedOnThisDate() throws {
        insertPlace("FR", visited: date(2024, 6, 1))
        insertPlace("JP", visited: date(2026, 12, 5))
        insertPlace("IT", visited: nil)
        insertVisit("FR", arrived: date(2025, 12, 4))
        XCTAssertTrue(try memories(on: date(2026, 12, 5)).isEmpty)
    }

    func testBucketListTransitAndUndatedEvidenceNeverMatch() throws {
        insertPlace("PE", visited: date(2020, 12, 5), status: .bucketList)
        insertPlace("QA", visited: date(2021, 12, 5), visitType: .transit)
        let place = insertPlace("DE", visited: nil)
        insertVisit("DE", arrived: date(2022, 12, 5), kind: .transit)
        insertVisit("DE", arrived: date(2023, 12, 5), dateKnown: false)
        XCTAssertTrue(try memories(on: date(2026, 12, 5)).isEmpty, "No memory for \(place.regionCode)")
    }

    func testPlaceVisitRangeAndVisitLogRowsBothProduceMemories() throws {
        let france = insertPlace("FR", visited: date(2018, 12, 3), departed: date(2018, 12, 8))
        let japan = insertPlace("JP", visited: date(2015, 4, 1))
        let california = insertPlace("CA", type: .usState, visited: date(2010, 1, 1))
        insertVisit("JP", arrived: date(2023, 12, 5, hour: 9))
        insertVisit("US", subdivision: "CA", arrived: date(2023, 12, 4), departed: date(2023, 12, 6))
        // Same place and year as the visit range: one memory, not two.
        insertVisit("FR", arrived: date(2018, 12, 5))

        let result = try memories(on: date(2026, 12, 5))
        XCTAssertEqual(result.map(\.year), [2023, 2023, 2018])
        XCTAssertEqual(Set(result.prefix(2).map(\.place.id)), [japan.id, california.id])
        XCTAssertEqual(result[2].place.id, france.id)
        XCTAssertEqual(result[2].yearsAgo, 8)
        XCTAssertEqual(result[2].arrivedAt, date(2018, 12, 3))
        XCTAssertEqual(result[2].departedAt, date(2018, 12, 8))
        XCTAssertEqual(Set(result.map(\.id)).count, result.count, "Memory ids are unique per place and year")
    }

    func testLayoverDateOfAnUpgradedPlaceIsNotAMemory() throws {
        // Layover in 2022 dated the place; a later full visit upgraded it without redating it.
        insertPlace("QA", visited: date(2022, 12, 5, hour: 6))
        insertVisit("QA", arrived: date(2022, 12, 5, hour: 6), kind: .transit)
        insertVisit("QA", arrived: date(2024, 3, 1))
        XCTAssertTrue(try memories(on: date(2026, 12, 5)).isEmpty)
        XCTAssertEqual(try memories(on: date(2026, 3, 1)).map(\.year), [2024])
    }

    func testGrandfatheredMirrorOfASupersededDateIsNotAMemory() throws {
        // Sync moved the place's date; its grandfathered log mirror still carries the old one.
        insertPlace("NZ", visited: date(2021, 3, 1))
        insertVisit("NZ", arrived: date(2019, 12, 5)).evidenceRaw = VisitEvidenceKind.grandfathered.rawValue
        XCTAssertTrue(try memories(on: date(2026, 12, 5)).isEmpty)
        XCTAssertEqual(try memories(on: date(2026, 3, 1)).map(\.year), [2021])
    }

    func testRepeatVisitsInDifferentYearsAreSeparateMemories() throws {
        insertPlace("PT", visited: date(2019, 2, 28))
        insertVisit("PT", arrived: date(2024, 2, 29))
        let result = try memories(on: date(2027, 2, 28))
        XCTAssertEqual(result.map(\.year), [2024, 2019])
        XCTAssertEqual(result.map(\.yearsAgo), [3, 8])
    }

    func testMemoryDescriptionIsLocalizedAndNamesThePlace() throws {
        insertPlace("Tokyo", type: .city, visited: date(2023, 12, 5))
        insertPlace("Lisbon", type: .city, visited: date(2025, 12, 5))
        let result = try memories(on: date(2026, 12, 5))
        XCTAssertEqual(result.map(\.yearsAgo), [1, 3])
        XCTAssertTrue(result[0].description.contains("Lisbon"))
        XCTAssertTrue(result[1].description.contains("Tokyo"))
        XCTAssertTrue(result[1].description.contains("3"))
        XCTAssertFalse(result[0].description.hasPrefix("on_this_day."), "String should be localized, not key")
    }
}
