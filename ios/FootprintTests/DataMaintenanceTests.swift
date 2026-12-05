import XCTest
import SwiftData
@testable import Footprint

/// Phase 6 (§5.4): maintenance repairs a corrupted store; account deletion leaves nothing behind.
@MainActor
final class DataMaintenanceTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, Visit.self, LocationSample.self, EarnedMedal.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        defaults = UserDefaults(suiteName: "DataMaintenanceTests.\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        container = nil
        defaults = nil
    }

    private func date(_ year: Int) -> Date {
        DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"), year: year, month: 6, day: 1).date!
    }

    private func rank(_ level: String) -> Int { ["bronze", "silver", "gold"].firstIndex(of: level) ?? -1 }

    private func visit(country: String, arrived: Date) -> Visit {
        Visit(DetectedVisit(level: .country, countryCode: country, subdivisionCode: nil, kind: .visited,
                            arrivedAt: arrived, departedAt: arrived.addingTimeInterval(86_400),
                            centroidLatitude: 1, centroidLongitude: 2, sampleCount: 5, source: .gps))
    }

    /// Duplicate places (live and tombstone), bad counts and dates, duplicate visits and medals.
    private func seedCorruptedStore() throws {
        context.insert(VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France",
                                    visitedDate: date(2022), notes: "Paris", markedAt: date(2022)))
        let dup = VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France",
                               visitedDate: date(2019), notes: "Lyon", markedAt: date(2023))
        dup.visitCount = 3
        context.insert(dup)
        context.insert(VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France", isDeleted: true))
        let broken = VisitedPlace(regionType: .country, regionCode: "JP", regionName: "Japan",
                                  visitedDate: date(2024), departureDate: date(2023))
        broken.visitCount = 0
        context.insert(broken)
        context.insert(VisitedPlace(regionType: .country, regionCode: "QQ", regionName: "Nowhere"))

        context.insert(visit(country: "FR", arrived: date(2019)))
        context.insert(visit(country: "FR", arrived: date(2019)))
        let backwards = visit(country: "JP", arrived: date(2024))
        backwards.departedAt = date(2023)
        context.insert(backwards)

        for (level, year) in [("bronze", 2020), ("silver", 2021)] {
            let medal = EarnedMedal(medalId: "countries", tierLevel: level, earnedAt: date(year),
                                    isRetroactive: false, catalogVersion: 1, triggerName: "t")
            medal.tierHistory = [EarnedMedalTier(level: level, earnedAt: date(year), trigger: "t")]
            context.insert(medal)
        }
        try context.save()
    }

    func testMaintenanceRepairsCorruptedStore() throws {
        try seedCorruptedStore()
        let report = DataMaintenance.run(in: context, now: date(2026), rank: rank, defaults: defaults)

        XCTAssertEqual(report.placeDuplicatesMerged, 1)
        XCTAssertEqual(report.placeTombstonesPurged, 1)
        XCTAssertEqual(report.placesRepaired, 1)
        XCTAssertEqual(report.visitDuplicatesRemoved, 1)
        XCTAssertEqual(report.visitsRepaired, 1)
        XCTAssertEqual(report.medalDuplicatesMerged, 1)
        XCTAssertEqual(report.issues, ["Unknown place code country:QQ"])

        let france = try context.fetch(FetchDescriptor<VisitedPlace>()).filter { $0.regionCode == "FR" }
        XCTAssertEqual(france.count, 1)
        XCTAssertEqual(france.first?.visitedDate, date(2019), "earliest visit date kept")
        XCTAssertEqual(france.first?.visitCount, 3, "max visit count kept")
        XCTAssertEqual(france.first?.notes, "Paris\n\nLyon", "notes unioned")

        let japan = try XCTUnwrap(context.fetch(FetchDescriptor<VisitedPlace>()).first { $0.regionCode == "JP" })
        XCTAssertEqual(japan.visitCount, 1)
        XCTAssertNil(japan.departureDate)

        let medals = try context.fetch(FetchDescriptor<EarnedMedal>())
        XCTAssertEqual(medals.count, 1)
        XCTAssertEqual(medals.first?.tierLevel, "silver")
        XCTAssertEqual(medals.first?.earnedAt, date(2020))
        XCTAssertEqual(medals.first?.tierHistory.map(\.level), ["bronze", "silver"])

        XCTAssertEqual(RecordSync.pendingVisitTombstones(defaults).count, 1, "removed synced duplicate is tombstoned")
        XCTAssertEqual(DataMaintenance.lastReport(defaults), report)
    }

    func testMaintenanceIsIdempotent() throws {
        try seedCorruptedStore()
        DataMaintenance.run(in: context, now: date(2026), rank: rank, defaults: defaults)
        let second = DataMaintenance.run(in: context, now: date(2026), rank: rank, defaults: defaults)
        XCTAssertEqual(second.fixedCount, 0)
    }

    func testReportExportHasNoCoordinatesOrNotes() throws {
        try seedCorruptedStore()
        let report = DataMaintenance.run(in: context, now: date(2026), rank: rank, defaults: defaults)
        let json = try XCTUnwrap(String(data: report.exportData(), encoding: .utf8))
        XCTAssertTrue(json.contains("placeDuplicatesMerged"))
        for forbidden in ["latitude", "longitude", "centroid", "Paris", "Lyon"] {
            XCTAssertFalse(json.contains(forbidden))
        }
    }

    // MARK: - Account deletion (local side)

    func testAccountErasureLeavesNoLocalRecords() throws {
        try seedCorruptedStore()
        context.insert(LocationSample(timestamp: date(2024), latitude: 1, longitude: 2, horizontalAccuracy: 5))
        try context.save()

        LocalDataEraser.eraseAccountData(in: context)

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<VisitedPlace>()), 0, "no soft-delete tombstones either")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Visit>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LocationSample>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<EarnedMedal>()), 0)
    }

    func testDeletingLocationHistoryOnlyKeepsDerivedData() throws {
        try seedCorruptedStore()
        context.insert(LocationSample(timestamp: date(2024), latitude: 1, longitude: 2, horizontalAccuracy: 5))
        context.insert(LocationSample(timestamp: date(2024), latitude: 3, longitude: 4, horizontalAccuracy: 5))
        try context.save()
        let places = try context.fetchCount(FetchDescriptor<VisitedPlace>())

        XCTAssertEqual(LocalDataEraser.eraseLocationSamples(in: context), 2)

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LocationSample>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<VisitedPlace>()), places)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Visit>()), 3)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<EarnedMedal>()), 2)
    }
}
