import Foundation
import SwiftData

/// Sync of the evidence records (§5.3): `Visit` in keys-only form and `EarnedMedal`, through the
/// backend's `/sync/records`. Same contract as places: last-write-wins per record on
/// `lastModifiedAt`, soft deletes as tombstones. A visit's centroid never leaves the device.
enum RecordSync {
    /// Apple reference-date seconds, as the API encoder sends dates.
    typealias Seconds = Double

    struct VisitRecord: Codable, Equatable, Sendable {
        var recordId: String
        var level: String
        var countryCode: String?
        var subdivisionCode: String?
        var countyFips: String?
        var cityId: String?
        var regionIds: [String] = []
        var kind: String
        var source: String
        var evidence: String
        var arrivedAt: Seconds
        var departedAt: Seconds?
        var isDateKnown: Bool = true
        var isDeleted: Bool = false
        var lastModifiedAt: Seconds
    }

    struct MedalTierRecord: Codable, Equatable, Sendable {
        var level: String
        var earnedAt: Seconds
        var trigger: String
        var isLegacy: Bool = false
    }

    struct MedalRecord: Codable, Equatable, Sendable {
        var medalId: String
        var tierLevel: String
        var earnedAt: Seconds
        var isRetroactive: Bool = false
        var surfacedAt: Seconds?
        var catalogVersion: Int = 1
        var triggerName: String?
        var tierHistory: [MedalTierRecord] = []
        var isDeleted: Bool = false
        var lastModifiedAt: Seconds
    }

    struct Request: Encodable, Sendable {
        var lastSyncAt: Seconds?
        var visits: [VisitRecord]
        var medals: [MedalRecord]
    }

    struct Response: Decodable, Sendable {
        var visits: [VisitRecord]
        var medals: [MedalRecord]
        var syncedAt: Seconds
        var conflictsResolved: Int
    }

    struct Applied: Equatable, Sendable {
        var visitsInserted = 0
        var visitsUpdated = 0
        var visitsDeleted = 0
        var medalsChanged = 0
        var medalsDeleted = 0
    }

    static let lastSyncDefaultsKey = "lastRecordSyncAt"
    /// Account the local records were last synced with. After an account switch the first sync
    /// only pulls, so the previous account's visits and medals are not uploaded to the new one;
    /// the watermark it leaves keeps them out of later incremental uploads too.
    static let ownerDefaultsKey = "recordSync.ownerUserId"

    /// Whether local changes may be uploaded for `userId`. Claims the store for a first owner, and
    /// on a different account re-owns it but refuses this one upload.
    static func mayUpload(for userId: String?, defaults: UserDefaults = .standard) -> Bool {
        guard let userId else { return false }
        let owner = defaults.string(forKey: ownerDefaultsKey)
        defaults.set(userId, forKey: ownerDefaultsKey)
        return owner == nil || owner == userId
    }
    static let visitTombstonesKey = "recordSync.visitTombstones"

    // MARK: - Pure rules

    /// Last-write-wins: a server copy replaces the local row only when it is strictly newer.
    static func serverWins(server: Seconds, local: Seconds) -> Bool { server > local }

    /// Tiers are never taken away and a tier's date only moves earlier (§4.1 merge rule), so two
    /// devices' histories merge into their union regardless of which record the server kept.
    static func mergeTiers(_ a: [EarnedMedalTier], _ b: [EarnedMedalTier], rank: (String) -> Int) -> [EarnedMedalTier] {
        var byLevel: [String: EarnedMedalTier] = [:]
        for tier in a + b {
            if let existing = byLevel[tier.level] {
                if tier.earnedAt < existing.earnedAt {
                    byLevel[tier.level] = EarnedMedalTier(
                        level: tier.level, earnedAt: tier.earnedAt, trigger: tier.trigger,
                        isLegacy: tier.isLegacy && existing.isLegacy
                    )
                } else if !tier.isLegacy, existing.isLegacy {
                    byLevel[tier.level]?.isLegacy = false
                }
            } else {
                byLevel[tier.level] = tier
            }
        }
        return byLevel.values.sorted { (rank($0.level), $0.earnedAt) < (rank($1.level), $1.earnedAt) }
    }

    /// Only detected stays sync. Grandfathered rows mirror `VisitedPlace`, which syncs on its own,
    /// and every device re-derives them (`VisitLogBackfill`).
    static func isSyncable(_ visit: Visit) -> Bool {
        visit.evidence == .detected
    }

    static func record(_ visit: Visit) -> VisitRecord {
        VisitRecord(
            recordId: visit.id.uuidString, level: visit.levelRaw, countryCode: visit.countryCode,
            subdivisionCode: visit.subdivisionCode, countyFips: visit.countyFips, cityId: visit.cityId,
            regionIds: visit.regionIds, kind: visit.kindRaw, source: visit.sourceRaw, evidence: visit.evidenceRaw,
            arrivedAt: visit.arrivedAt.timeIntervalSinceReferenceDate,
            departedAt: visit.departedAt?.timeIntervalSinceReferenceDate,
            isDateKnown: visit.isDateKnown, lastModifiedAt: visit.lastModifiedAt.timeIntervalSinceReferenceDate
        )
    }

    static func record(_ medal: EarnedMedal) -> MedalRecord {
        MedalRecord(
            medalId: medal.medalId, tierLevel: medal.tierLevel, earnedAt: medal.earnedAt.timeIntervalSinceReferenceDate,
            isRetroactive: medal.isRetroactive, surfacedAt: medal.surfacedAt?.timeIntervalSinceReferenceDate,
            catalogVersion: medal.catalogVersion, triggerName: medal.triggerName,
            tierHistory: medal.tierHistory.map {
                MedalTierRecord(level: $0.level, earnedAt: $0.earnedAt.timeIntervalSinceReferenceDate,
                                trigger: $0.trigger, isLegacy: $0.isLegacy)
            },
            lastModifiedAt: medal.lastModifiedAt.timeIntervalSinceReferenceDate
        )
    }

    // MARK: - Tombstones

    /// Synced visits this device removed (maintenance dedupe) → removal time, sent as tombstones.
    /// The tombstone carries the removal time, not the upload time, so a deletion queued while
    /// offline cannot win over an edit another device made after it.
    static func pendingVisitTombstones(_ defaults: UserDefaults = .standard) -> [String: Seconds] {
        defaults.dictionary(forKey: visitTombstonesKey) as? [String: Seconds] ?? [:]
    }

    static func addVisitTombstones(_ ids: [String], at date: Date = Date(), defaults: UserDefaults = .standard) {
        guard !ids.isEmpty else { return }
        var all = pendingVisitTombstones(defaults)
        for id in ids { all[id] = date.timeIntervalSinceReferenceDate }
        defaults.set(all, forKey: visitTombstonesKey)
    }

    // MARK: - SwiftData

    /// Local records changed after `since` (everything on a first sync), plus pending tombstones.
    @MainActor
    static func pendingRequest(in context: ModelContext, since: Date?, defaults: UserDefaults = .standard, now: Date = Date()) -> Request {
        let cutoff = since ?? .distantPast
        let visits = ((try? context.fetch(FetchDescriptor<Visit>())) ?? [])
            .filter { isSyncable($0) && !$0.isSyncedCopy && (since == nil || $0.lastModifiedAt > cutoff) }
            .map { record($0) }
        let tombstones = pendingVisitTombstones(defaults).sorted { $0.key < $1.key }.map { id, removedAt in
            VisitRecord(recordId: id, level: "", kind: "", source: "", evidence: "", arrivedAt: 0,
                        isDeleted: true, lastModifiedAt: removedAt)
        }
        let medals = ((try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? [])
            .filter { since == nil || $0.lastModifiedAt > cutoff }
            .map { record($0) }
        return Request(lastSyncAt: since?.timeIntervalSinceReferenceDate, visits: visits + tombstones, medals: medals)
    }

    /// Applies server records: last-write-wins for visits, tier-union merge for medals.
    @MainActor
    @discardableResult
    static func apply(_ response: Response, in context: ModelContext, rank: (String) -> Int, now: Date = Date()) -> Applied {
        var applied = Applied()
        var visits = Dictionary(((try? context.fetch(FetchDescriptor<Visit>())) ?? []).map { ($0.id.uuidString, $0) },
                                uniquingKeysWith: { first, _ in first })
        for server in response.visits {
            let local = visits[server.recordId]
            if server.isDeleted {
                if let local {
                    context.delete(local)
                    visits[server.recordId] = nil
                    applied.visitsDeleted += 1
                }
                continue
            }
            if let local {
                guard serverWins(server: server.lastModifiedAt, local: local.lastModifiedAt.timeIntervalSinceReferenceDate)
                else { continue }
                write(server, into: local)
                applied.visitsUpdated += 1
            } else {
                guard let id = UUID(uuidString: server.recordId) else { continue }
                let row = Visit(DetectedVisit(
                    level: .country, countryCode: server.countryCode ?? "", subdivisionCode: nil, kind: .visited,
                    arrivedAt: .distantPast, departedAt: .distantPast, centroidLatitude: 0, centroidLongitude: 0,
                    sampleCount: 0, source: .gps
                ))
                row.id = id
                row.isSyncedCopy = true
                write(server, into: row)
                context.insert(row)
                visits[server.recordId] = row
                applied.visitsInserted += 1
            }
        }

        var medals = Dictionary(((try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? []).map { ($0.medalId, $0) },
                                uniquingKeysWith: { first, _ in first })
        for server in response.medals {
            let local = medals[server.medalId]
            if server.isDeleted {
                if let local, serverWins(server: server.lastModifiedAt, local: local.lastModifiedAt.timeIntervalSinceReferenceDate) {
                    context.delete(local)
                    medals[server.medalId] = nil
                    applied.medalsDeleted += 1
                }
                continue
            }
            let serverTiers = server.tierHistory.map {
                EarnedMedalTier(level: $0.level, earnedAt: Date(timeIntervalSinceReferenceDate: $0.earnedAt),
                                trigger: $0.trigger, isLegacy: $0.isLegacy)
            }
            let previousTop = local?.tierLevel
            let row: EarnedMedal
            let before: [EarnedMedalTier]
            if let local {
                row = local
                before = local.tierHistory
            } else {
                row = EarnedMedal(medalId: server.medalId, tierLevel: server.tierLevel,
                                  earnedAt: Date(timeIntervalSinceReferenceDate: server.earnedAt),
                                  isRetroactive: server.isRetroactive, catalogVersion: server.catalogVersion,
                                  triggerName: server.triggerName)
                context.insert(row)
                medals[server.medalId] = row
                before = []
            }
            let merged = mergeTiers(before, serverTiers, rank: rank)
            // Tiers this device holds that the server copy lacks must be uploaded again, even when
            // the server copy is newer, or the server would keep the incomplete history.
            let serverHasAll = mergeTiers(serverTiers, merged, rank: rank) == mergeTiers(serverTiers, [], rank: rank)
            if local != nil, merged == before {
                if !serverHasAll { row.lastModifiedAt = now }
                // Nothing new; still adopt the newer "seen" mark so the sheet does not resurface.
                if let surfaced = server.surfacedAt, row.surfacedAt == nil, rank(row.tierLevel) <= rank(server.tierLevel) {
                    row.surfacedAt = Date(timeIntervalSinceReferenceDate: surfaced)
                }
                continue
            }
            if !merged.isEmpty { row.tierHistory = merged }
            if let top = merged.last { row.tierLevel = top.level }
            if let first = merged.min(by: { $0.earnedAt < $1.earnedAt }) {
                row.earnedAt = first.earnedAt
                row.triggerName = first.trigger
            }
            row.isRetroactive = local.map { $0.isRetroactive && server.isRetroactive } ?? server.isRetroactive
            row.catalogVersion = max(row.catalogVersion, server.catalogVersion)
            let serverSurfaced = server.tierLevel == row.tierLevel
                ? server.surfacedAt.map { Date(timeIntervalSinceReferenceDate: $0) } : nil
            if previousTop != row.tierLevel {
                // A new top tier: "seen" only if the device that earned it already showed it.
                row.surfacedAt = serverSurfaced
            } else if row.surfacedAt == nil {
                row.surfacedAt = serverSurfaced
            }
            // A merge that added to the server's copy is a local change the server has not seen yet.
            row.lastModifiedAt = serverHasAll ? Date(timeIntervalSinceReferenceDate: server.lastModifiedAt) : now
            applied.medalsChanged += 1
        }
        try? context.save()
        return applied
    }

    @MainActor
    private static func write(_ server: VisitRecord, into row: Visit) {
        row.levelRaw = server.level
        row.countryCode = server.countryCode
        row.subdivisionCode = server.subdivisionCode
        row.countyFips = server.countyFips
        row.cityId = server.cityId
        row.regionIds = server.regionIds
        row.kindRaw = server.kind
        row.sourceRaw = server.source
        row.evidenceRaw = server.evidence
        row.arrivedAt = Date(timeIntervalSinceReferenceDate: server.arrivedAt)
        row.departedAt = server.departedAt.map { Date(timeIntervalSinceReferenceDate: $0) }
        row.isDateKnown = server.isDateKnown
        row.lastModifiedAt = Date(timeIntervalSinceReferenceDate: server.lastModifiedAt)
    }
}
