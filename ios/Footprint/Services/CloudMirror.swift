import Foundation
import SwiftData

/// CloudKit private-database mirror of the synced records (§5.3, Phase 6): `VisitedPlace`, the
/// keys-only form of detected `Visit` rows, and `EarnedMedal`.
///
/// The local SwiftData store is the truth. The mirror and the backend (`SyncManager`) are both
/// projections of it; the backend stays the only path for anything social. Conflicts resolve
/// last-write-wins per record on `lastModifiedAt`, as in `SyncManager`; places are soft-deleted.
/// `LocationSample` rows and visit centroids never leave the device (§6.2).
@MainActor
@Observable
final class CloudMirror {
    static let shared = CloudMirror(transport: CloudMirror.isRunningTests ? nil : CloudKitMirrorTransport())

    nonisolated static let enabledKey = "cloudMirrorEnabled"

    var isSyncing = false
    var lastMirrorAt: Date?
    var error: String?
    /// nil until the iCloud account was checked.
    var isAccountAvailable: Bool?
    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { error = nil }
        }
    }

    struct State: Codable, Equatable {
        var token: Data?
        /// Record name -> fingerprint of the copy last known to be in the mirror.
        var manifest: [String: String] = [:]
        var lastMirrorAt: Date?
        /// The iCloud account this state (and the records it describes) belongs to.
        var accountID: String?
        /// An erase that has not reached iCloud yet (e.g. offline); retried before any upload.
        var pendingErase = false
        /// This device has mirrored before, so a missing zone means it was erased elsewhere.
        var hasMirrored = false
    }

    /// For a local store that was deleted (Reset Database): forget what the mirror holds, so the
    /// next sync restores from iCloud instead of uploading deletions, but keep the account
    /// binding, a pending erase and the knowledge that this device has mirrored before.
    nonisolated static func forgetMirroredRecords(stateURL: URL = defaultStateURL, defaults: UserDefaults = .standard) {
        guard let data = try? Data(contentsOf: stateURL),
              var state = try? JSONDecoder().decode(State.self, from: data)
        else { return }
        state.hasMirrored = state.hasMirrored || !state.manifest.isEmpty
        state.manifest = [:]
        state.token = nil
        do {
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            // The mirror stops until the user turns it back on (a fresh opt-in for the current
            // account). A pending erase keeps its state, whose manifest is already empty;
            // otherwise the stale manifest goes, so it cannot turn the emptied store into deletions.
            defaults.set(false, forKey: enabledKey)
            if !state.pendingErase { try? FileManager.default.removeItem(at: stateURL) }
        }
    }

    private let transport: (any CloudMirrorTransport)?
    private let stateURL: URL
    private let defaults: UserDefaults
    private var modelContext: ModelContext?
    private(set) var state: State
    /// Bumped by `eraseMirror()` so a sync in flight drops its results.
    private var generation = 0

    init(
        transport: (any CloudMirrorTransport)?,
        stateURL: URL = CloudMirror.defaultStateURL,
        defaults: UserDefaults = .standard
    ) {
        self.transport = transport
        self.stateURL = stateURL
        self.defaults = defaults
        // Opt-in: travel records leave the device only after the user turns the mirror on.
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? false
        let saved = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(State.self, from: $0) }
        self.state = saved ?? State()
        self.lastMirrorAt = state.lastMirrorAt
    }

    nonisolated static var defaultStateURL: URL {
        URL.applicationSupportDirectory.appending(path: "CloudMirrorState.json")
    }

    nonisolated static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func configure(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // MARK: - Sync

    /// Pulls mirror changes into the local store, then pushes local changes. Silent and
    /// opportunistic: without iCloud nothing happens and everything stays queued locally.
    func sync() async {
        guard let transport, let context = modelContext, !isSyncing else { return }
        guard isEnabled || state.pendingErase else { return }
        let generation = self.generation
        isSyncing = true
        defer { isSyncing = false }

        let account = await transport.accountID()
        isAccountAvailable = account != nil
        guard let account, generation == self.generation else { return }
        if let previous = state.accountID, previous != account {
            // A different iCloud account: this device's records belong to the previous one, so
            // nothing uploads until the user turns the mirror back on for this account. A
            // pending erase still targets the previous account: it waits for that account.
            guard !state.pendingErase else {
                error = "iCloud mirror deletion is waiting for the previous iCloud account."
                return
            }
            state = State(accountID: account)
            persist()
            isEnabled = false
            error = "The iCloud account changed. Turn iCloud mirror back on to use it with this account."
            return
        }
        state.accountID = account

        do {
            if state.pendingErase {
                try await transport.eraseAll()
                guard generation == self.generation else { return }
                state.pendingErase = false
                persist()
            }
            guard isEnabled else { return }

            let changes = try await transport.fetchChanges(since: state.token)
            guard generation == self.generation else { return }
            if changes.zoneMissing, !state.manifest.isEmpty || state.hasMirrored {
                // The mirror was erased elsewhere (account deletion on another device, or the
                // user removing Footprint's iCloud data). Re-uploading would undo that, so this
                // device stops mirroring until the user turns it back on.
                state = State()
                persist()
                isEnabled = false
                error = "Your iCloud copy was deleted. Turn iCloud mirror back on to upload this device's data again."
                return
            }
            apply(changes.records, in: context)
            removeLocal(changes.deletedNames, in: context)
            state.token = changes.token
            try context.save()

            let plan = CloudMirrorRules.plan(local: Self.localRecords(in: context), manifest: state.manifest)
            if !plan.save.isEmpty {
                let serverWins = try await transport.save(plan.save, createZone: changes.zoneMissing)
                guard generation == self.generation else { return }
                for record in plan.save { state.manifest[record.name] = record.fingerprint }
                state.hasMirrored = true
                apply(serverWins, in: context)
                try context.save()
            }
            if !plan.delete.isEmpty {
                try await transport.delete(plan.delete)
                guard generation == self.generation else { return }
                for name in plan.delete { state.manifest[name] = nil }
            }

            let now = Date()
            state.lastMirrorAt = now
            lastMirrorAt = now
            error = nil
            persist()
        } catch CloudMirrorError.zoneMissing {
            // Erased by another device since the pull; the next sync sees it and stops.
            state.token = nil
            persist()
        } catch {
            self.error = "iCloud mirror failed: \(error.localizedDescription)"
            persist()
        }
    }

    /// Account deletion (§6.2): hard-deletes every mirrored record and forgets the mirror state.
    /// If iCloud is unreachable the erase is retried on the next sync, before anything uploads.
    /// Local samples are not touched; deleting them is the user's separate choice.
    func eraseMirror() async {
        generation += 1
        state = State(accountID: state.accountID, pendingErase: true)
        lastMirrorAt = nil
        persist()
        guard let transport else { return }
        let generation = self.generation
        do {
            try await transport.eraseAll()
            guard generation == self.generation else { return }
            state.pendingErase = false
            persist()
        } catch {
            self.error = "iCloud mirror erase pending: \(error.localizedDescription)"
        }
    }

    // MARK: - Applying mirror changes

    private func apply(_ records: [MirrorRecord], in context: ModelContext) {
        guard !records.isEmpty else { return }
        let local = Dictionary(Self.localRecords(in: context).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for remote in records {
            // The copy this device last mirrored of a row it has since deleted locally (the
            // feed echoes this device's own saves): the delete uploads next, nothing restores.
            if local[remote.name] == nil, state.manifest[remote.name] == remote.fingerprint { continue }
            if CloudMirrorRules.remoteWins(remote, over: local[remote.name]) {
                switch remote.kind {
                case .place: Self.applyPlace(remote, in: context)
                case .visit: Self.applyVisit(remote, in: context)
                case .medal: Self.applyMedal(remote, in: context)
                }
            } else if remote.kind == .place {
                // The local edit wins, but the earlier first-visit date survives either side.
                Self.keepEarlierVisitedDate(of: remote, in: context)
            }
            // What the mirror holds now. A losing (older) remote copy therefore differs from the
            // local record, which the push step sends.
            state.manifest[remote.name] = remote.fingerprint
        }
    }

    private func removeLocal(_ names: [String], in context: ModelContext) {
        for name in names {
            state.manifest[name] = nil
            switch MirrorRecord.Kind(recordName: name) {
            case .visit:
                guard let id = UUID(uuidString: String(name.dropFirst(MirrorRecord.Kind.visit.namePrefix.count))) else { continue }
                let rows = (try? context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.id == id }))) ?? []
                for row in rows { context.delete(row) }
            case .medal:
                let medalId = String(name.dropFirst(MirrorRecord.Kind.medal.namePrefix.count))
                let rows = (try? context.fetch(FetchDescriptor<EarnedMedal>(predicate: #Predicate { $0.medalId == medalId }))) ?? []
                for row in rows { context.delete(row) }
            case .place, nil:
                // Places are soft-deleted through their record; a hard delete only follows an erase.
                continue
            }
        }
    }

    static func applyPlace(_ remote: MirrorRecord, in context: ModelContext) {
        typealias F = CloudMirrorRules.PlaceFields
        guard let typeRaw = remote.string(F.regionType), let code = remote.string(F.regionCode),
              let type = VisitedPlace.RegionType(rawValue: typeRaw)
        else { return }
        var rows = (try? context.fetch(FetchDescriptor<VisitedPlace>(
            predicate: #Predicate { $0.regionType == typeRaw && $0.regionCode == code }
        ))) ?? []
        let isNew = rows.isEmpty
        if isNew {
            let place = VisitedPlace(regionType: type, regionCode: code, regionName: remote.string(F.regionName) ?? code)
            context.insert(place)
            rows = [place]
        }
        let remoteDate = remote.date(F.visitedDate)
        for place in rows {
            // Same rule as `SyncManager`: the earlier first-visit date survives either side.
            let merged = isNew ? remoteDate : SyncManager.mergedVisitedDate(local: place.visitedDate, server: remoteDate)
            place.regionName = remote.string(F.regionName) ?? place.regionName
            place.status = remote.string(F.status) ?? VisitedPlace.PlaceStatus.visited.rawValue
            place.visitType = remote.string(F.visitType) ?? VisitedPlace.VisitType.visited.rawValue
            place.visitedDate = merged
            place.departureDate = remote.date(F.departureDate)
            place.visitCount = remote.int(F.visitCount) ?? 1
            place.notes = remote.string(F.notes)
            place.markedAt = remote.date(F.markedAt) ?? place.markedAt
            place.isDeleted = remote.bool(F.isDeleted)
            // A kept earlier local date is a local edit on top of the remote copy: it must win the
            // next round, so it gets a newer timestamp.
            place.lastModifiedAt = merged == remoteDate ? remote.modifiedAt : max(Date(), remote.modifiedAt.addingTimeInterval(0.001))
            place.isSynced = false
        }
    }

    static func keepEarlierVisitedDate(of remote: MirrorRecord, in context: ModelContext) {
        typealias F = CloudMirrorRules.PlaceFields
        guard let remoteDate = remote.date(F.visitedDate), let typeRaw = remote.string(F.regionType),
              let code = remote.string(F.regionCode)
        else { return }
        let rows = (try? context.fetch(FetchDescriptor<VisitedPlace>(
            predicate: #Predicate { $0.regionType == typeRaw && $0.regionCode == code }
        ))) ?? []
        let deletedIDs = storedDeletedPlaceIDs(in: context)
        guard let speaker = representative(of: rows, isDeleted: { deletedIDs.contains($0.persistentModelID) }),
              speaker.visitedDate.map({ remoteDate < $0 }) ?? true
        else { return }
        for place in rows where place.visitedDate.map({ remoteDate < $0 }) ?? true {
            place.visitedDate = remoteDate
        }
        // Only the row the projection mirrors is re-stamped, so it stays the one that speaks.
        speaker.lastModifiedAt = max(Date(), speaker.lastModifiedAt.addingTimeInterval(0.001))
        speaker.isSynced = false
    }

    /// Ids of places whose stored `isDeleted` flag is set. `VisitedPlace.isDeleted` shadows
    /// `PersistentModel.isDeleted`, which saved rows can report instead; the store query reads
    /// the stored flag.
    static func storedDeletedPlaceIDs(in context: ModelContext) -> Set<PersistentIdentifier> {
        try? context.save()
        return Set(((try? context.fetch(FetchDescriptor<VisitedPlace>(
            predicate: #Predicate { $0.isDeleted }
        ))) ?? []).map(\.persistentModelID))
    }

    /// Duplicate rows of one place: the live, most recently edited row speaks for it.
    static func representative(of rows: [VisitedPlace], isDeleted: (VisitedPlace) -> Bool) -> VisitedPlace? {
        var best: VisitedPlace?
        for place in rows {
            guard let current = best else { best = place; continue }
            if (isDeleted(current) && !isDeleted(place))
                || (isDeleted(current) == isDeleted(place) && place.lastModifiedAt > current.lastModifiedAt) {
                best = place
            }
        }
        return best
    }

    static func applyVisit(_ remote: MirrorRecord, in context: ModelContext) {
        typealias F = CloudMirrorRules.VisitFields
        guard let id = UUID(uuidString: String(remote.name.dropFirst(MirrorRecord.Kind.visit.namePrefix.count))) else { return }
        let row: Visit
        if let existing = (try? context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.id == id })))?.first {
            row = existing
        } else {
            row = Visit(DetectedVisit(
                level: .country, countryCode: "", subdivisionCode: nil, kind: .visited,
                arrivedAt: .distantPast, departedAt: .distantPast,
                centroidLatitude: 0, centroidLongitude: 0, sampleCount: 0, source: .gps
            ))
            row.id = id
            // The centroid stayed on the device that recorded this stay.
            row.hasCentroid = false
            context.insert(row)
        }
        row.arrivedAt = remote.date(F.arrivedAt) ?? .distantPast
        row.departedAt = remote.date(F.departedAt)
        row.levelRaw = remote.string(F.level) ?? PlaceLevel.country.rawValue
        row.kindRaw = remote.string(F.kind) ?? DetectedVisitKind.visited.rawValue
        row.countryCode = remote.string(F.countryCode)
        row.subdivisionCode = remote.string(F.subdivisionCode)
        row.countyFips = remote.string(F.countyFips)
        row.cityId = remote.string(F.cityId)
        row.regionIds = remote[F.regionIds]?.stringsValue ?? []
        row.sourceRaw = remote.string(F.source) ?? SampleSource.gps.rawValue
        row.isDateKnown = remote.bool(F.isDateKnown)
        row.evidenceRaw = VisitEvidenceKind.detected.rawValue
        row.lastModifiedAt = remote.modifiedAt
    }

    static func applyMedal(_ remote: MirrorRecord, in context: ModelContext) {
        typealias F = CloudMirrorRules.MedalFields
        guard let medalId = remote.string(F.medalId) else { return }
        var rows = (try? context.fetch(FetchDescriptor<EarnedMedal>(predicate: #Predicate { $0.medalId == medalId }))) ?? []
        let isNew = rows.isEmpty
        if isNew {
            let medal = EarnedMedal(medalId: medalId, tierLevel: remote.string(F.tierLevel) ?? MedalTierLevel.bronze.rawValue,
                                    earnedAt: remote.date(F.earnedAt) ?? .distantPast, isRetroactive: remote.bool(F.isRetroactive),
                                    catalogVersion: remote.int(F.catalogVersion) ?? 1, triggerName: remote.string(F.triggerName))
            context.insert(medal)
            rows = [medal]
        }
        let remoteData = remote[F.tierHistory]?.dataValue
        let remoteHistory = remoteData.flatMap { try? JSONDecoder().decode([EarnedMedalTier].self, from: $0) } ?? []
        for medal in rows {
            // Medals are never revoked: tiers earned on either side survive (as first-visit dates
            // do for places), and a dismissal stays dismissed unless a higher tier arrived.
            let localHistory = isNew ? [] : medal.tierHistory
            let merged = mergedTierHistory(local: localHistory, remote: remoteHistory)
            let remoteSurfacedAt = remote.date(F.surfacedAt)
            let keptSurfacedAt = merged.last?.level != remoteHistory.last?.level
                || (remoteSurfacedAt == nil && medal.surfacedAt != nil && merged.last?.level == localHistory.last?.level)
            medal.tierLevel = merged.last?.level ?? remote.string(F.tierLevel) ?? medal.tierLevel
            medal.earnedAt = merged.map(\.earnedAt).min() ?? remote.date(F.earnedAt) ?? medal.earnedAt
            medal.isRetroactive = remote.bool(F.isRetroactive)
            if !keptSurfacedAt { medal.surfacedAt = remoteSurfacedAt }
            medal.catalogVersion = remote.int(F.catalogVersion) ?? medal.catalogVersion
            medal.triggerName = remote.string(F.triggerName)
            if merged == remoteHistory {
                medal.tierHistoryData = remoteData
                medal.tierLevel = remote.string(F.tierLevel) ?? medal.tierLevel
                medal.earnedAt = remote.date(F.earnedAt) ?? medal.earnedAt
            } else {
                medal.tierHistory = merged
            }
            medal.lastModifiedAt = merged == remoteHistory && medal.surfacedAt == remoteSurfacedAt
                ? remote.modifiedAt : max(Date(), remote.modifiedAt.addingTimeInterval(0.001))
        }
    }

    /// The winning remote history plus any tier level only the local side has earned, lowest
    /// tier first. Remote awards keep their dates, so a newer date repair is not undone.
    static func mergedTierHistory(local: [EarnedMedalTier], remote: [EarnedMedalTier]) -> [EarnedMedalTier] {
        let remoteLevels = Set(remote.map(\.level))
        var localOnly: [String: EarnedMedalTier] = [:]
        for award in local where !remoteLevels.contains(award.level)
            && (localOnly[award.level].map { award.earnedAt < $0.earnedAt } ?? true) {
            localOnly[award.level] = award
        }
        guard !localOnly.isEmpty else { return remote }
        let byLevel = remote + localOnly.values
        let rank = { (level: String) in MedalTierLevel.allCases.firstIndex { $0.rawValue == level } ?? Int.max }
        return byLevel.sorted { (rank($0.level), $0.earnedAt) < (rank($1.level), $1.earnedAt) }
    }

    // MARK: - Local projection

    /// The mirror's view of the local store: one record per place key, per detected visit and
    /// per medal. Grandfathered visit rows are not mirrored: every device derives them from the
    /// mirrored places (`VisitLogBackfill`).
    static func localRecords(in context: ModelContext) -> [MirrorRecord] {
        let deletedIDs = storedDeletedPlaceIDs(in: context)
        let places = (try? context.fetch(FetchDescriptor<VisitedPlace>())) ?? []
        let isDeleted = { (place: VisitedPlace) in deletedIDs.contains(place.persistentModelID) }
        let visits = (try? context.fetch(FetchDescriptor<Visit>())) ?? []
        let medals = (try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? []

        let placeByKey = Dictionary(grouping: places) { placeKey(type: $0.regionType, code: $0.regionCode) }
            .compactMapValues { representative(of: $0, isDeleted: isDeleted) }
        var medalById: [String: EarnedMedal] = [:]
        for medal in medals where medalById[medal.medalId].map({ medal.lastModifiedAt > $0.lastModifiedAt }) ?? true {
            medalById[medal.medalId] = medal
        }

        return placeByKey.values.map { record(for: $0, isDeleted: isDeleted($0)) }
            + visits.filter { $0.evidence == .detected }.map(record(for:))
            + medalById.values.map(record(for:))
    }

    static func placeKey(type: String, code: String) -> String { "\(type).\(code)" }

    static func record(for place: VisitedPlace, isDeleted: Bool) -> MirrorRecord {
        typealias F = CloudMirrorRules.PlaceFields
        return MirrorRecord(kind: .place, key: placeKey(type: place.regionType, code: place.regionCode), modifiedAt: place.lastModifiedAt, fields: [
            F.regionType: .string(place.regionType),
            F.regionCode: .string(place.regionCode),
            F.regionName: .string(place.regionName),
            F.status: .string(place.status),
            F.visitType: .string(place.visitType),
            F.visitedDate: .optional(place.visitedDate),
            F.departureDate: .optional(place.departureDate),
            F.visitCount: .count(place.visitCount),
            F.notes: .optional(place.notes),
            F.markedAt: .date(place.markedAt),
            F.isDeleted: .bool(isDeleted),
        ])
    }

    /// Keys-only (§5.3): place keys, dates and source. No centroid, no sample count.
    static func record(for visit: Visit) -> MirrorRecord {
        typealias F = CloudMirrorRules.VisitFields
        return MirrorRecord(kind: .visit, key: visit.id.uuidString, modifiedAt: visit.mirrorModifiedAt, fields: [
            F.level: .string(visit.levelRaw),
            F.kind: .string(visit.kindRaw),
            F.countryCode: .optional(visit.countryCode),
            F.subdivisionCode: .optional(visit.subdivisionCode),
            F.countyFips: .optional(visit.countyFips),
            F.cityId: .optional(visit.cityId),
            F.regionIds: .strings(visit.regionIds),
            F.arrivedAt: .date(visit.arrivedAt),
            F.departedAt: .optional(visit.departedAt),
            F.source: .string(visit.sourceRaw),
            F.isDateKnown: .bool(visit.isDateKnown),
        ])
    }

    static func record(for medal: EarnedMedal) -> MirrorRecord {
        typealias F = CloudMirrorRules.MedalFields
        return MirrorRecord(kind: .medal, key: medal.medalId, modifiedAt: medal.lastModifiedAt, fields: [
            F.medalId: .string(medal.medalId),
            F.tierLevel: .string(medal.tierLevel),
            F.earnedAt: .date(medal.earnedAt),
            F.isRetroactive: .bool(medal.isRetroactive),
            F.surfacedAt: .optional(medal.surfacedAt),
            F.catalogVersion: .count(medal.catalogVersion),
            F.triggerName: .optional(medal.triggerName),
            F.tierHistory: medal.tierHistoryData.map(MirrorValue.data),
        ])
    }

    // MARK: - State

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            self.error = "iCloud mirror state not saved: \(error.localizedDescription)"
        }
    }
}

extension Visit {
    /// Rows written before `lastModifiedAt` existed fall back to their latest date.
    var mirrorModifiedAt: Date { lastModifiedAt ?? departedAt ?? arrivedAt }
}
