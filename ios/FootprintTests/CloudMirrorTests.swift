import SwiftData
import XCTest
@testable import Footprint

/// The CloudKit mirror (§5.3, Phase 6) against an in-memory private database: keys-only
/// projection, last-write-wins per record, soft deletes, two-device convergence and erase.
@MainActor
final class CloudMirrorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    // MARK: - Projection and privacy

    func testVisitRecordIsKeysOnly() throws {
        let device = try MirrorDevice()
        let visit = device.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(3600))
        visit.centroidLat = 48.8566
        visit.centroidLon = 2.3522
        visit.sampleCount = 42

        let record = CloudMirror.record(for: visit)
        XCTAssertEqual(record.kind, .visit)
        XCTAssertEqual(record.name, "visit.\(visit.id.uuidString)")
        XCTAssertTrue(Set(record.fields.keys).isSubset(of: CloudMirrorRules.VisitFields.all), "\(record.fields.keys)")
        XCTAssertEqual(record.string(CloudMirrorRules.VisitFields.countryCode), "FR")
        XCTAssertEqual(record.date(CloudMirrorRules.VisitFields.arrivedAt), at(0))
        XCTAssertEqual(record.date(CloudMirrorRules.VisitFields.departedAt), at(3600))
        XCTAssertEqual(record.string(CloudMirrorRules.VisitFields.source), SampleSource.gps.rawValue)
        XCTAssertFalse(record.fingerprint.contains("48.8566"))
        XCTAssertFalse(record.fingerprint.contains("2.3522"))
    }

    func testSamplesAndGrandfatheredVisitsNeverLeaveTheDevice() async throws {
        let transport = InMemoryMirrorTransport()
        let device = try MirrorDevice(transport: transport)
        device.context.insert(LocationSample(timestamp: at(0), latitude: 48.8566, longitude: 2.3522, horizontalAccuracy: 10))
        let grandfathered = device.addVisit(country: "ES", arrivedAt: at(0), departedAt: nil)
        grandfathered.evidenceRaw = VisitEvidenceKind.grandfathered.rawValue
        let detected = device.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))

        await device.mirror.sync()

        let names = await transport.recordNames()
        XCTAssertEqual(names, ["visit.\(detected.id.uuidString)"])
        XCTAssertNil(device.mirror.error)
    }

    // MARK: - Two-device convergence

    func testDisjointOfflineEditsConverge() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)

        phone.addPlace("FR", visitedDate: at(-86_400), modifiedAt: at(10))
        phone.addMedal("countries.10", modifiedAt: at(10))
        phone.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))
        pad.addPlace("JP", visitedDate: at(-3600), modifiedAt: at(20))
        pad.addMedal("continents.3", modifiedAt: at(20))

        await phone.mirror.sync()
        await pad.mirror.sync()
        await phone.mirror.sync()

        XCTAssertEqual(phone.snapshot(), pad.snapshot())
        XCTAssertEqual(phone.snapshot().count, 5)
        let restoredVisit = try XCTUnwrap(try pad.context.fetch(FetchDescriptor<Visit>()).first)
        XCTAssertFalse(restoredVisit.hasCentroid)
        XCTAssertEqual(restoredVisit.centroidLat, 0)
        XCTAssertNil(phone.mirror.error)
        XCTAssertNil(pad.mirror.error)
    }

    func testNewDeviceRestoresFromMirrorAlone() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(-86_400), modifiedAt: at(10))
        phone.addPlace("US-CA", type: .usState, visitedDate: nil, modifiedAt: at(11))
        phone.addMedal("countries.10", modifiedAt: at(10))
        await phone.mirror.sync()

        let newPhone = try MirrorDevice(transport: transport)
        await newPhone.mirror.sync()

        XCTAssertEqual(newPhone.snapshot(), phone.snapshot())
        let medal = try XCTUnwrap(try newPhone.context.fetch(FetchDescriptor<EarnedMedal>()).first)
        XCTAssertEqual(medal.tierHistory.map(\.level), ["bronze"])
    }

    // MARK: - Last-write-wins

    func testNewerEditWinsEitherWay() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), notes: "phone", modifiedAt: at(10))
        await phone.mirror.sync()
        await pad.mirror.sync()

        // Offline on both; the pad's edit is newer.
        try phone.place("FR").notes = "phone again"
        try phone.place("FR").lastModifiedAt = at(20)
        try pad.place("FR").notes = "pad"
        try pad.place("FR").lastModifiedAt = at(30)

        await phone.mirror.sync()
        await pad.mirror.sync()
        await phone.mirror.sync()

        XCTAssertEqual(try phone.place("FR").notes, "pad")
        XCTAssertEqual(try pad.place("FR").notes, "pad")
        XCTAssertEqual(phone.snapshot(), pad.snapshot())
    }

    func testOlderPushLosesToServerCopy() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        pad.addPlace("FR", visitedDate: at(0), notes: "pad", modifiedAt: at(30))
        await pad.mirror.sync()

        // The phone never pulled; its copy is older and must not overwrite the mirror.
        phone.addPlace("FR", visitedDate: at(0), notes: "phone", modifiedAt: at(20))
        await phone.mirror.sync()

        XCTAssertEqual(try phone.place("FR").notes, "pad")
        let server = await transport.record(named: "place.country.FR")
        XCTAssertEqual(server?.string(CloudMirrorRules.PlaceFields.notes), "pad")
    }

    func testTieKeepsServerCopy() {
        let server = MirrorRecord(kind: .place, key: "country.FR", modifiedAt: at(10), fields: ["notes": .string("a")])
        let incoming = MirrorRecord(kind: .place, key: "country.FR", modifiedAt: at(10), fields: ["notes": .string("b")])
        XCTAssertFalse(CloudMirrorRules.incomingWins(incoming, over: server))
        XCTAssertTrue(CloudMirrorRules.remoteWins(server, over: incoming))
        XCTAssertFalse(CloudMirrorRules.remoteWins(server, over: server))
    }

    func testEarlierFirstVisitDateSurvivesNewerRemoteEdit() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(1000), modifiedAt: at(30))
        await phone.mirror.sync()
        pad.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))

        await pad.mirror.sync()
        await phone.mirror.sync()

        // Same rule as SyncManager.mergedVisitedDate: the earlier date is kept on both.
        XCTAssertEqual(try pad.place("FR").visitedDate, at(0))
        XCTAssertEqual(try phone.place("FR").visitedDate, at(0))
        XCTAssertEqual(phone.snapshot(), pad.snapshot())
    }

    // MARK: - Deletes

    func testSoftDeletedPlacePropagates() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()
        await pad.mirror.sync()

        try phone.place("FR").isDeleted = true
        try phone.place("FR").lastModifiedAt = at(20)
        await phone.mirror.sync()
        await pad.mirror.sync()

        XCTAssertEqual(try pad.deletedPlaceCodes(), ["FR"])
        let server = await transport.record(named: "place.country.FR")
        XCTAssertTrue(server?.bool(CloudMirrorRules.PlaceFields.isDeleted) ?? false)
    }

    func testRemovedVisitIsDeletedOnOtherDevice() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        let visit = phone.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))
        await phone.mirror.sync()
        await pad.mirror.sync()
        XCTAssertEqual(try pad.context.fetchCount(FetchDescriptor<Visit>()), 1)

        phone.context.delete(visit)
        await phone.mirror.sync()
        await pad.mirror.sync()

        XCTAssertEqual(try pad.context.fetchCount(FetchDescriptor<Visit>()), 0)
        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty)
    }

    func testPlaceTombstoneNeverMirroredIsNotUploaded() {
        let tombstone = MirrorRecord(kind: .place, key: "country.FR", modifiedAt: at(0), fields: [
            CloudMirrorRules.PlaceFields.isDeleted: .bool(true),
        ])
        XCTAssertTrue(CloudMirrorRules.plan(local: [tombstone], manifest: [:]).save.isEmpty)
        XCTAssertEqual(CloudMirrorRules.plan(local: [tombstone], manifest: [tombstone.name: "older"]).save, [tombstone])
    }

    // MARK: - Account deletion

    func testEraseLeavesZeroRecordsAndStopsOtherDevices() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        phone.addMedal("countries.10", modifiedAt: at(10))
        phone.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))
        await phone.mirror.sync()
        await pad.mirror.sync()

        // Account deletion on the phone: local rows go (as in clearAllData), then the mirror.
        for place in try phone.context.fetch(FetchDescriptor<VisitedPlace>()) {
            place.isDeleted = true
            place.lastModifiedAt = at(20)
        }
        try phone.context.delete(model: EarnedMedal.self)
        try phone.context.delete(model: Visit.self)
        await phone.mirror.eraseMirror()
        await phone.mirror.sync()

        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty, "residual records: \(names)")

        // The pad does not re-upload what the user deleted.
        await pad.mirror.sync()
        let afterPad = await transport.recordNames()
        XCTAssertTrue(afterPad.isEmpty, "residual records: \(afterPad)")
        XCTAssertFalse(pad.mirror.isEnabled)
        XCTAssertNotNil(pad.mirror.error)
    }

    func testEraseRetriedWhenOffline() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()

        await transport.setOffline(true)
        await phone.mirror.eraseMirror()
        XCTAssertTrue(phone.mirror.state.pendingErase)
        let whileOffline = await transport.recordNames()
        XCTAssertFalse(whileOffline.isEmpty)

        await transport.setOffline(false)
        try phone.context.delete(model: VisitedPlace.self)
        await phone.mirror.sync()
        XCTAssertFalse(phone.mirror.state.pendingErase)
        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty)
    }

    func testDisabledMirrorUploadsNothing() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        phone.mirror.isEnabled = false
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()
        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty)
    }

    // MARK: - Review round 1

    func testOlderRemoteEarlierFirstVisitDateIsKept() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()
        // The pad's edit is newer but carries a later first-visit date.
        pad.addPlace("FR", visitedDate: at(1000), notes: "pad", modifiedAt: at(30))
        await pad.mirror.sync()
        await phone.mirror.sync()

        XCTAssertEqual(try pad.place("FR").visitedDate, at(0))
        XCTAssertEqual(try pad.place("FR").notes, "pad")
        XCTAssertEqual(try phone.place("FR").visitedDate, at(0))
        XCTAssertEqual(phone.snapshot(), pad.snapshot())
    }

    func testDismissingAnOlderTierDoesNotEraseNewerTiers() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        let pad = try MirrorDevice(transport: transport)
        let medal = phone.addMedal("countries.10", modifiedAt: at(10))
        medal.tierHistory += [EarnedMedalTier(level: "silver", earnedAt: at(20), trigger: "JP")]
        medal.tierLevel = "silver"
        medal.lastModifiedAt = at(20)
        await phone.mirror.sync()

        // The pad only knows bronze and dismisses it later, offline.
        let old = pad.addMedal("countries.10", modifiedAt: at(10))
        old.surfacedAt = at(40)
        old.lastModifiedAt = at(40)
        await pad.mirror.sync()
        await phone.mirror.sync()
        await pad.mirror.sync()

        for device in [phone, pad] {
            let row = try XCTUnwrap(try device.context.fetch(FetchDescriptor<EarnedMedal>()).first)
            XCTAssertEqual(row.tierHistory.map(\.level), ["bronze", "silver"])
            XCTAssertEqual(row.tierLevel, "silver")
        }
        XCTAssertEqual(phone.snapshot(), pad.snapshot())
    }

    func testPeerEraseAfterPullIsNotUndone() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()

        // Another device erased the mirror; the phone's next upload must not re-create it.
        try await transport.eraseAll()
        phone.addPlace("JP", visitedDate: at(0), modifiedAt: at(20))
        do {
            _ = try await transport.save([CloudMirror.record(for: try phone.place("JP"), isDeleted: false)], createZone: false)
            XCTFail("save into an erased zone must throw")
        } catch CloudMirrorError.zoneMissing {}
        await phone.mirror.sync()
        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty, "residual records: \(names)")
        XCTAssertFalse(phone.mirror.isEnabled)
    }

    func testAccountSwitchStopsUploads() async throws {
        let transport = InMemoryMirrorTransport()
        let phone = try MirrorDevice(transport: transport)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()

        await transport.setAccount("user-2")
        try await transport.eraseAll()
        phone.addPlace("JP", visitedDate: at(0), modifiedAt: at(20))
        await phone.mirror.sync()

        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty, "uploaded into another account: \(names)")
        XCTAssertFalse(phone.mirror.isEnabled)
    }


    func testRestoredVisitAddsNoTrackDistance() {
        var entry = VisitLogEntry(
            level: .country, countryCode: "FR", subdivisionCode: nil, kind: .visited,
            arrivedAt: at(0), departedAt: at(60), centroidLatitude: 0, centroidLongitude: 0, source: .gps
        )
        XCTAssertTrue(entry.hasTrackPoint)
        entry.hasCentroid = false
        XCTAssertFalse(entry.hasTrackPoint)
    }

    func testVisitModificationFallsBackToLatestDate() throws {
        let device = try MirrorDevice()
        let visit = device.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))
        visit.lastModifiedAt = at(100)
        XCTAssertEqual(visit.mirrorModifiedAt, at(100))
        visit.lastModifiedAt = nil
        XCTAssertEqual(visit.mirrorModifiedAt, at(60))
    }
}

// MARK: - Database reset

extension CloudMirrorTests {
    func testDatabaseResetRestoresFromICloudInsteadOfDeleting() async throws {
        let transport = InMemoryMirrorTransport()
        let stateURL = FileManager.default.temporaryDirectory.appending(path: "mirror-\(UUID().uuidString).json")
        let phone = try MirrorDevice(transport: transport, stateURL: stateURL)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        _ = phone.addVisit(country: "FR", arrivedAt: at(0), departedAt: at(60))
        await phone.mirror.sync()

        CloudMirror.forgetMirroredRecords(stateURL: stateURL)
        let fresh = try MirrorDevice(transport: transport, stateURL: stateURL)
        await fresh.mirror.sync()

        XCTAssertEqual(try fresh.context.fetchCount(FetchDescriptor<Visit>()), 1)
        XCTAssertEqual(fresh.snapshot(), phone.snapshot())
        let names = await transport.recordNames()
        XCTAssertEqual(names.count, 2)
    }

    func testDatabaseResetAfterErasureElsewhereDoesNotReupload() async throws {
        let transport = InMemoryMirrorTransport()
        let stateURL = FileManager.default.temporaryDirectory.appending(path: "mirror-\(UUID().uuidString).json")
        let phone = try MirrorDevice(transport: transport, stateURL: stateURL)
        phone.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await phone.mirror.sync()

        try await transport.eraseAll()
        CloudMirror.forgetMirroredRecords(stateURL: stateURL)
        let fresh = try MirrorDevice(transport: transport, stateURL: stateURL)
        fresh.addPlace("FR", visitedDate: at(0), modifiedAt: at(10))
        await fresh.mirror.sync()

        let names = await transport.recordNames()
        XCTAssertTrue(names.isEmpty, "re-uploaded after erase: \(names)")
        XCTAssertFalse(fresh.mirror.isEnabled)
    }
}

// MARK: - Fixtures

@MainActor
private final class MirrorDevice {
    let container: ModelContainer
    let context: ModelContext
    let mirror: CloudMirror

    init(transport: (any CloudMirrorTransport)? = nil, stateURL: URL? = nil) throws {
        container = try ModelContainer(
            for: Schema([VisitedPlace.self, LocationSample.self, Visit.self, EarnedMedal.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        context = container.mainContext
        let suite = "CloudMirrorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let stateURL = stateURL ?? FileManager.default.temporaryDirectory.appending(path: "\(suite).json")
        mirror = CloudMirror(transport: transport, stateURL: stateURL, defaults: defaults)
        mirror.isEnabled = true
        mirror.configure(modelContext: context)
    }

    @discardableResult
    func addPlace(
        _ code: String, type: VisitedPlace.RegionType = .country, visitedDate: Date?, notes: String? = nil, modifiedAt: Date
    ) -> VisitedPlace {
        let place = VisitedPlace(
            regionType: type, regionCode: code, regionName: code, visitedDate: visitedDate, notes: notes,
            markedAt: modifiedAt, lastModifiedAt: modifiedAt
        )
        context.insert(place)
        return place
    }

    @discardableResult
    func addVisit(country: String, arrivedAt: Date, departedAt: Date?) -> Visit {
        let visit = Visit(DetectedVisit(
            level: .country, countryCode: country, subdivisionCode: nil, kind: .visited,
            arrivedAt: arrivedAt, departedAt: departedAt ?? arrivedAt,
            centroidLatitude: 10, centroidLongitude: 20, sampleCount: 5, source: .gps
        ))
        visit.departedAt = departedAt
        visit.lastModifiedAt = departedAt ?? arrivedAt
        context.insert(visit)
        return visit
    }

    @discardableResult
    func addMedal(_ medalId: String, modifiedAt: Date) -> EarnedMedal {
        let medal = EarnedMedal(medalId: medalId, tierLevel: "bronze", earnedAt: modifiedAt, isRetroactive: false,
                                catalogVersion: 1, triggerName: "FR")
        medal.tierHistory = [EarnedMedalTier(level: "bronze", earnedAt: modifiedAt, trigger: "FR")]
        medal.lastModifiedAt = modifiedAt
        context.insert(medal)
        return medal
    }

    func place(_ code: String) throws -> VisitedPlace {
        try XCTUnwrap(try context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { $0.regionCode == code })).first)
    }

    func deletedPlaceCodes() throws -> [String] {
        try context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { $0.isDeleted })).map(\.regionCode).sorted()
    }

    /// Every mirrored record's content, visit names aside (each device keeps the mirrored id).
    func snapshot() -> [String] {
        CloudMirror.localRecords(in: context).map(\.fingerprint).sorted()
    }
}

/// An in-memory CloudKit private database with a change feed and the server's
/// last-write-wins check.
private actor InMemoryMirrorTransport: CloudMirrorTransport {
    struct Offline: Error {}

    private var records: [String: MirrorRecord] = [:]
    private var changedAt: [String: Int] = [:]
    private var deletedAt: [String: Int] = [:]
    private var sequence = 0
    private var zoneExists = false
    private var offline = false

    func setOffline(_ value: Bool) { offline = value }
    func recordNames() -> [String] { records.keys.sorted() }
    func record(named name: String) -> MirrorRecord? { records[name] }

    private(set) var account = "user-1"
    func setAccount(_ value: String) { account = value }
    func accountID() async -> String? { offline ? nil : account }

    func fetchChanges(since token: Data?) async throws -> CloudMirrorChanges {
        if offline { throw Offline() }
        guard zoneExists else { return CloudMirrorChanges(zoneMissing: true) }
        let from = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        return CloudMirrorChanges(
            records: records.values.filter { changedAt[$0.name, default: 0] > from }.sorted { $0.name < $1.name },
            deletedNames: deletedAt.filter { $0.value > from && records[$0.key] == nil }.map(\.key).sorted(),
            token: Data(String(sequence).utf8)
        )
    }

    func save(_ incoming: [MirrorRecord], createZone: Bool) async throws -> [MirrorRecord] {
        if offline { throw Offline() }
        if createZone { zoneExists = true }
        guard zoneExists else { throw CloudMirrorError.zoneMissing }
        var serverWins: [MirrorRecord] = []
        for record in incoming {
            if let server = records[record.name], !CloudMirrorRules.incomingWins(record, over: server) {
                if server.fingerprint != record.fingerprint { serverWins.append(server) }
                continue
            }
            sequence += 1
            records[record.name] = record
            changedAt[record.name] = sequence
            deletedAt[record.name] = nil
        }
        return serverWins
    }

    func delete(_ names: [String]) async throws {
        if offline { throw Offline() }
        for name in names where records[name] != nil {
            sequence += 1
            records[name] = nil
            changedAt[name] = nil
            deletedAt[name] = sequence
        }
    }

    func eraseAll() async throws {
        if offline { throw Offline() }
        records = [:]
        changedAt = [:]
        deletedAt = [:]
        zoneExists = false
    }
}
