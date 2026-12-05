import XCTest
import SwiftData
@testable import Footprint

/// Phase 6 (§5.3): keys-only Visit and EarnedMedal sync, last-write-wins, two-device convergence.
@MainActor
final class RecordSyncTests: XCTestCase {
    private let tiers = ["bronze", "silver", "gold"]
    private func rank(_ level: String) -> Int { tiers.firstIndex(of: level) ?? -1 }

    /// One simulated device: its own store, defaults and record watermark.
    @MainActor
    final class Device {
        let container: ModelContainer
        let defaults: UserDefaults
        var since: Date?
        var context: ModelContext { container.mainContext }

        init(_ name: String) throws {
            container = try ModelContainer(
                for: Schema([VisitedPlace.self, Visit.self, LocationSample.self, EarnedMedal.self]),
                configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
            )
            defaults = UserDefaults(suiteName: "RecordSyncTests.\(name).\(UUID().uuidString)")!
        }
    }

    /// Mirrors backend `/sync/records`: LWW on last_modified_at, server time watermark.
    @MainActor
    final class FakeServer {
        var visits: [String: (RecordSync.VisitRecord, Double)] = [:]
        var medals: [String: (RecordSync.MedalRecord, Double)] = [:]
        private var clock = Date().timeIntervalSinceReferenceDate

        func handle(_ request: RecordSync.Request) -> RecordSync.Response {
            clock = max(clock + 0.001, Date().timeIntervalSinceReferenceDate)
            var lost = 0
            for visit in request.visits {
                if let existing = visits[visit.recordId], existing.0.lastModifiedAt > visit.lastModifiedAt { lost += 1; continue }
                visits[visit.recordId] = (visit, clock)
            }
            for medal in request.medals {
                if let existing = medals[medal.medalId], existing.0.lastModifiedAt > medal.lastModifiedAt { lost += 1; continue }
                medals[medal.medalId] = (medal, clock)
            }
            let since = request.lastSyncAt ?? -.infinity
            return RecordSync.Response(
                visits: visits.values.filter { $0.1 > since }.map(\.0),
                medals: medals.values.filter { $0.1 > since }.map(\.0),
                syncedAt: clock, conflictsResolved: lost
            )
        }
    }

    private func sync(_ device: Device, with server: FakeServer) {
        let request = RecordSync.pendingRequest(in: device.context, since: device.since, defaults: device.defaults)
        let response = server.handle(request)
        RecordSync.apply(response, in: device.context, rank: rank)
        device.defaults.removeObject(forKey: RecordSync.visitTombstonesKey)
        device.since = Date(timeIntervalSinceReferenceDate: response.syncedAt)
    }

    @discardableResult
    private func addVisit(_ device: Device, country: String, subdivision: String? = nil, arrived: Date, modified: Date = Date()) -> Visit {
        let visit = Visit(DetectedVisit(
            level: subdivision == nil ? .country : .subdivision, countryCode: country, subdivisionCode: subdivision,
            kind: .visited, arrivedAt: arrived, departedAt: arrived.addingTimeInterval(86_400),
            centroidLatitude: 48.85, centroidLongitude: 2.35, sampleCount: 12, source: .gps
        ))
        visit.lastModifiedAt = modified
        device.context.insert(visit)
        try? device.context.save()
        return visit
    }

    @discardableResult
    private func addMedal(_ device: Device, id: String, tiers history: [(String, Date)], modified: Date = Date()) -> EarnedMedal {
        let medal = EarnedMedal(medalId: id, tierLevel: history.last!.0, earnedAt: history.first!.1,
                                isRetroactive: false, catalogVersion: 1, triggerName: "t")
        medal.tierHistory = history.map { EarnedMedalTier(level: $0.0, earnedAt: $0.1, trigger: "t") }
        medal.lastModifiedAt = modified
        device.context.insert(medal)
        try? device.context.save()
        return medal
    }

    private func date(_ year: Int) -> Date {
        DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"), year: year, month: 6, day: 1).date!
    }

    private func visitState(_ device: Device) -> [String] {
        ((try? device.context.fetch(FetchDescriptor<Visit>())) ?? []).filter(RecordSync.isSyncable)
            .map { "\($0.id)|\($0.levelRaw)|\($0.countryCode ?? "")|\($0.subdivisionCode ?? "")|\($0.arrivedAt.timeIntervalSinceReferenceDate)" }
            .sorted()
    }

    private func medalState(_ device: Device) -> [String] {
        ((try? device.context.fetch(FetchDescriptor<EarnedMedal>())) ?? [])
            .map { medal in
                "\(medal.medalId)|\(medal.tierLevel)|\(medal.earnedAt.timeIntervalSinceReferenceDate)|"
                    + medal.tierHistory.map { "\($0.level)@\($0.earnedAt.timeIntervalSinceReferenceDate)" }.joined(separator: ",")
            }
            .sorted()
    }

    // MARK: - Keys-only payload

    func testVisitPayloadIsKeysOnly() throws {
        let device = try Device("payload")
        addVisit(device, country: "US", subdivision: "CA", arrived: date(2024))
        let request = RecordSync.pendingRequest(in: device.context, since: nil, defaults: device.defaults)
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let json = try XCTUnwrap(String(data: encoder.encode(request), encoding: .utf8))
        XCTAssertTrue(json.contains("\"subdivision_code\":\"CA\""))
        for forbidden in ["centroid", "latitude", "longitude", "sample_count", "48.85", "2.35"] {
            XCTAssertFalse(json.contains(forbidden), "visit payload leaks \(forbidden)")
        }
    }

    func testGrandfatheredVisitsAndSamplesDoNotSync() throws {
        let device = try Device("grandfathered")
        let visit = addVisit(device, country: "FR", arrived: date(2020))
        visit.evidenceRaw = VisitEvidenceKind.grandfathered.rawValue
        device.context.insert(LocationSample(timestamp: date(2024), latitude: 1, longitude: 2, horizontalAccuracy: 5))
        try device.context.save()
        let request = RecordSync.pendingRequest(in: device.context, since: nil, defaults: device.defaults)
        XCTAssertTrue(request.visits.isEmpty)
    }

    // MARK: - Conflict fixtures (last-write-wins)

    func testNewerServerVisitReplacesLocalAndOlderDoesNot() throws {
        let device = try Device("lww")
        let visit = addVisit(device, country: "US", subdivision: "CA", arrived: date(2024), modified: date(2024))
        var record = RecordSync.record(visit)
        record.subdivisionCode = "NV"
        record.lastModifiedAt = date(2023).timeIntervalSinceReferenceDate
        RecordSync.apply(.init(visits: [record], medals: [], syncedAt: 1, conflictsResolved: 0), in: device.context, rank: rank)
        XCTAssertEqual(visit.subdivisionCode, "CA", "older server copy must lose")

        record.lastModifiedAt = date(2025).timeIntervalSinceReferenceDate
        RecordSync.apply(.init(visits: [record], medals: [], syncedAt: 2, conflictsResolved: 0), in: device.context, rank: rank)
        XCTAssertEqual(visit.subdivisionCode, "NV", "newer server copy must win")
        XCTAssertEqual(visit.centroidLat, 48.85, "a local row keeps its own centroid")
    }

    func testReceivedVisitIsSyncedCopyWithoutTrackPoint() throws {
        let device = try Device("copy")
        let record = RecordSync.VisitRecord(
            recordId: UUID().uuidString, level: "country", countryCode: "JP", kind: "visited", source: "gps",
            evidence: "detected", arrivedAt: date(2024).timeIntervalSinceReferenceDate,
            departedAt: date(2024).addingTimeInterval(3600).timeIntervalSinceReferenceDate,
            lastModifiedAt: date(2024).timeIntervalSinceReferenceDate
        )
        let applied = RecordSync.apply(.init(visits: [record], medals: [], syncedAt: 1, conflictsResolved: 0), in: device.context, rank: rank)
        XCTAssertEqual(applied.visitsInserted, 1)
        let row = try XCTUnwrap(device.context.fetch(FetchDescriptor<Visit>()).first)
        XCTAssertTrue(row.isSyncedCopy)
        XCTAssertEqual(row.countryCode, "JP")
        XCTAssertFalse(row.logEntry.hasTrackPoint, "no centroid, so no distance or map track")
        XCTAssertTrue(RecordSync.pendingRequest(in: device.context, since: nil, defaults: device.defaults).visits.isEmpty,
                      "synced copies are not echoed back")
    }

    func testMergeTiersIsUnionWithEarliestDates() {
        let a = [EarnedMedalTier(level: "bronze", earnedAt: date(2020), trigger: "a")]
        let b = [EarnedMedalTier(level: "bronze", earnedAt: date(2022), trigger: "b"),
                 EarnedMedalTier(level: "silver", earnedAt: date(2021), trigger: "b")]
        let merged = RecordSync.mergeTiers(a, b, rank: rank)
        XCTAssertEqual(merged.map(\.level), ["bronze", "silver"])
        XCTAssertEqual(merged.first?.earnedAt, date(2020))
        XCTAssertEqual(RecordSync.mergeTiers(b, a, rank: rank), merged, "order independent")
    }

    func testDeviceReuploadsTiersMissingFromNewerServerCopy() throws {
        let device = try Device("missing-tier")
        let medal = addMedal(device, id: "countries", tiers: [("bronze", date(2020)), ("silver", date(2021))], modified: date(2022))
        let server = RecordSync.MedalRecord(
            medalId: "countries", tierLevel: "bronze", earnedAt: date(2020).timeIntervalSinceReferenceDate,
            tierHistory: [.init(level: "bronze", earnedAt: date(2020).timeIntervalSinceReferenceDate, trigger: "t")],
            lastModifiedAt: date(2023).timeIntervalSinceReferenceDate
        )
        RecordSync.apply(.init(visits: [], medals: [server], syncedAt: 1, conflictsResolved: 0), in: device.context, rank: rank, now: date(2024))
        XCTAssertEqual(medal.tierLevel, "silver")
        XCTAssertEqual(medal.lastModifiedAt, date(2024), "queued so the server learns the silver tier")
    }

    func testTombstoneCarriesRemovalTime() throws {
        let device = try Device("tombstone-time")
        RecordSync.addVisitTombstones(["abc"], at: date(2020), defaults: device.defaults)
        let request = RecordSync.pendingRequest(in: device.context, since: nil, defaults: device.defaults, now: date(2025))
        XCTAssertEqual(request.visits.first?.lastModifiedAt, date(2020).timeIntervalSinceReferenceDate)
    }

    func testAccountSwitchDoesNotUploadPreviousAccountRecords() throws {
        let defaults = try Device("owner").defaults
        XCTAssertTrue(RecordSync.mayUpload(for: "alice", defaults: defaults), "first owner claims the store")
        XCTAssertTrue(RecordSync.mayUpload(for: "alice", defaults: defaults))
        XCTAssertFalse(RecordSync.mayUpload(for: "bob", defaults: defaults), "first sync after a switch only pulls")
        XCTAssertTrue(RecordSync.mayUpload(for: "bob", defaults: defaults))
        XCTAssertFalse(RecordSync.mayUpload(for: nil, defaults: defaults))
    }

    // MARK: - Acceptance: disjoint offline edits converge

    func testTwoDevicesConvergeFromDisjointOfflineEdits() throws {
        let server = FakeServer()
        let a = try Device("A"), b = try Device("B")
        addVisit(a, country: "FR", arrived: date(2020))
        addMedal(a, id: "countries", tiers: [("bronze", date(2020))])
        addVisit(b, country: "US", subdivision: "CA", arrived: date(2021))
        addMedal(b, id: "countries", tiers: [("bronze", date(2022)), ("silver", date(2021))])
        addMedal(b, id: "continents", tiers: [("bronze", date(2021))])

        // Round 2 merges medal tiers on A, round 3 carries the merge to B.
        for _ in 0..<3 {
            sync(a, with: server)
            sync(b, with: server)
        }

        XCTAssertEqual(visitState(a), visitState(b))
        XCTAssertEqual(visitState(a).count, 2)
        XCTAssertEqual(medalState(a), medalState(b))
        let countries = try XCTUnwrap(a.context.fetch(FetchDescriptor<EarnedMedal>()).first { $0.medalId == "countries" })
        XCTAssertEqual(countries.tierLevel, "silver")
        XCTAssertEqual(countries.earnedAt, date(2020), "earliest tier date survives the merge")
    }

    func testTombstoneRemovesVisitOnOtherDevice() throws {
        let server = FakeServer()
        let a = try Device("A2"), b = try Device("B2")
        let visit = addVisit(a, country: "FR", arrived: date(2020))
        sync(a, with: server)
        sync(b, with: server)
        XCTAssertEqual(visitState(b).count, 1)

        RecordSync.addVisitTombstones([visit.id.uuidString], defaults: a.defaults)
        a.context.delete(visit)
        try a.context.save()
        sync(a, with: server)
        sync(b, with: server)
        XCTAssertTrue(visitState(b).isEmpty)
    }
}
