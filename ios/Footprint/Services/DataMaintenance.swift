import Foundation
import SwiftData

/// What one maintenance pass found and fixed (§5.4). Counts and place codes only: no coordinates,
/// notes or names, so the exported report is safe to share for support.
struct MaintenanceReport: Codable, Equatable, Sendable {
    var ranAt: Date = Date()
    var appVersion: String = ""
    var placesChecked = 0
    var placeDuplicatesMerged = 0
    var placeTombstonesPurged = 0
    var placesRepaired = 0
    var visitsChecked = 0
    var visitDuplicatesRemoved = 0
    var visitsRepaired = 0
    var medalsChecked = 0
    var medalDuplicatesMerged = 0
    var medalsRepaired = 0
    var visitLogRowsChanged = 0
    /// Problems found but not changed automatically, e.g. place codes the bundled data does not know.
    var issues: [String] = []

    var fixedCount: Int {
        placeDuplicatesMerged + placeTombstonesPurged + placesRepaired + visitDuplicatesRemoved
            + visitsRepaired + medalDuplicatesMerged + medalsRepaired + visitLogRowsChanged
    }

    func exportData() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(self)) ?? Data()
    }
}

/// Dedupe and repair of the local store (§5.4), on demand from Settings → Advanced. Idempotent: a
/// second pass over a repaired store changes nothing.
@MainActor
enum DataMaintenance {
    nonisolated static let lastReportDefaultsKey = "dataMaintenance.lastReport"

    @discardableResult
    static func run(
        in context: ModelContext,
        now: Date = Date(),
        rank: ((String) -> Int)? = nil,
        defaults: UserDefaults = .standard
    ) -> MaintenanceReport {
        let catalog = MedalService.shared.catalog
        let rank = rank ?? { catalog?.rank(of: $0) ?? 0 }
        var report = MaintenanceReport(ranAt: now)
        report.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        dedupePlaces(in: context, now: now, report: &report)
        try? context.save()
        repairPlaces(in: context, now: now, report: &report)
        dedupeVisits(in: context, now: now, defaults: defaults, report: &report)
        dedupeMedals(in: context, now: now, rank: rank, report: &report)
        try? context.save()
        let log = VisitLogBackfill.run(in: context)
        report.visitLogRowsChanged = log.inserted + log.updated + log.removed
        try? context.save()
        if let data = try? JSONEncoder().encode(report) {
            defaults.set(data, forKey: lastReportDefaultsKey)
        }
        return report
    }

    nonisolated static func lastReport(_ defaults: UserDefaults = .standard) -> MaintenanceReport? {
        defaults.data(forKey: lastReportDefaultsKey).flatMap { try? JSONDecoder().decode(MaintenanceReport.self, from: $0) }
    }

    // MARK: - Places

    /// Rows sharing (regionType, regionCode) merge into one: earliest visit date, max visit count,
    /// notes unioned, visited beats bucket list and a full visit beats transit. Extra rows are hard
    /// deleted: sync keys places by (type, code), so a soft-deleted duplicate would delete the
    /// survivor on the server.
    private static func dedupePlaces(in context: ModelContext, now: Date, report: inout MaintenanceReport) {
        // Read deletion state through store predicates: `isDeleted` collides with
        // `PersistentModel.isDeleted`, which reads false on saved rows.
        let byDate = [SortDescriptor(\VisitedPlace.markedAt)]
        let liveRows = (try? context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { !$0.isDeleted }, sortBy: byDate))) ?? []
        let deletedRows = (try? context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { $0.isDeleted }, sortBy: byDate))) ?? []
        let tombstoneIDs = Set(deletedRows.map(\.persistentModelID))
        report.placesChecked = liveRows.count + deletedRows.count
        let groups = Dictionary(grouping: liveRows + deletedRows) { "\($0.regionType)|\($0.regionCode)" }
        for (_, rows) in groups where rows.count > 1 {
            let live = rows.filter { !tombstoneIDs.contains($0.persistentModelID) }
            guard let survivor = live.first ?? rows.max(by: { $0.lastModifiedAt < $1.lastModifiedAt }) else { continue }
            for other in rows where other !== survivor {
                if tombstoneIDs.contains(other.persistentModelID) {
                    report.placeTombstonesPurged += 1
                } else {
                    merge(other, into: survivor)
                    report.placeDuplicatesMerged += 1
                }
                context.delete(other)
            }
            survivor.lastModifiedAt = now
            survivor.isSynced = false
        }
    }

    private static func merge(_ other: VisitedPlace, into survivor: VisitedPlace) {
        survivor.visitedDate = SyncManager.mergedVisitedDate(local: survivor.visitedDate, server: other.visitedDate)
        if let a = survivor.departureDate, let b = other.departureDate {
            survivor.departureDate = max(a, b)
        } else {
            survivor.departureDate = survivor.departureDate ?? other.departureDate
        }
        survivor.visitCount = max(survivor.visitCount, other.visitCount)
        survivor.markedAt = min(survivor.markedAt, other.markedAt)
        if other.isVisited { survivor.status = VisitedPlace.PlaceStatus.visited.rawValue }
        if survivor.isVisited, other.isVisited, other.isFullVisit {
            survivor.visitType = VisitedPlace.VisitType.visited.rawValue
        }
        let notes = [survivor.notes, other.notes].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen: [String] = []
        for note in notes where !seen.contains(note) { seen.append(note) }
        survivor.notes = seen.isEmpty ? nil : seen.joined(separator: "\n\n")
    }

    private static func repairPlaces(in context: ModelContext, now: Date, report: inout MaintenanceReport) {
        let places = (try? context.fetch(FetchDescriptor<VisitedPlace>(predicate: #Predicate { !$0.isDeleted }))) ?? []
        for place in places {
            var repaired = false
            if place.visitCount < 1 {
                place.visitCount = 1
                repaired = true
            }
            if let departure = place.departureDate, let arrival = place.visitedDate, departure < arrival {
                place.departureDate = nil
                repaired = true
            }
            if repaired {
                place.lastModifiedAt = now
                place.isSynced = false
                report.placesRepaired += 1
            }
            if !isKnownPlace(place) {
                report.issues.append("Unknown place code \(place.regionType):\(place.regionCode)")
            }
        }
        report.issues.sort()
    }

    /// Data-vs-code audit for stored places (§5.4.3): country and subdivision codes must exist in
    /// `GeographicData`. Other layers (cities, counties, regions) have their own data audits.
    static func isKnownPlace(_ place: VisitedPlace) -> Bool {
        if place.regionType == VisitedPlace.RegionType.country.rawValue {
            return GeographicData.countries.contains { $0.id == place.regionCode }
        }
        guard let country = VisitLogBackfill.subdivisionCountry[place.regionType] else { return true }
        let states = GeographicData.states(for: country)
        guard !states.isEmpty else { return true }
        let code = String(place.regionCode.split(separator: "-").last ?? Substring(place.regionCode))
        return states.contains { $0.id == code || $0.id == place.regionCode }
    }

    // MARK: - Visits

    /// Removes rows with the same id (a sync race) or the same keys and dates (re-derived twice);
    /// the local-origin row is kept over a synced copy. Removed synced ids become tombstones.
    private static func dedupeVisits(in context: ModelContext, now: Date, defaults: UserDefaults, report: inout MaintenanceReport) {
        let visits = (try? context.fetch(FetchDescriptor<Visit>(sortBy: [SortDescriptor(\.arrivedAt)]))) ?? []
        report.visitsChecked = visits.count
        var keptById: [UUID: Visit] = [:]
        var keptByKey: [String: Visit] = [:]
        var tombstones: [String] = []
        let ordered = visits.filter { !$0.isSyncedCopy } + visits.filter(\.isSyncedCopy)
        for visit in ordered {
            if let departed = visit.departedAt, departed < visit.arrivedAt {
                visit.departedAt = visit.arrivedAt
                visit.lastModifiedAt = now
                report.visitsRepaired += 1
            }
            let key = [visit.levelRaw, visit.kindRaw, visit.evidenceRaw, visit.countryCode ?? "", visit.subdivisionCode ?? "",
                       visit.countyFips ?? "", visit.cityId ?? "", "\(visit.arrivedAt.timeIntervalSinceReferenceDate)",
                       "\(visit.departedAt?.timeIntervalSinceReferenceDate ?? -1)"].joined(separator: "|")
            if keptById[visit.id] != nil {
                context.delete(visit)
                report.visitDuplicatesRemoved += 1
                continue
            }
            if keptByKey[key] != nil {
                if RecordSync.isSyncable(visit) { tombstones.append(visit.id.uuidString) }
                context.delete(visit)
                report.visitDuplicatesRemoved += 1
                continue
            }
            keptById[visit.id] = visit
            keptByKey[key] = visit
        }
        RecordSync.addVisitTombstones(tombstones, at: now, defaults: defaults)
    }

    // MARK: - Medals

    /// One row per medal id (tiers unioned), and each row's summary fields agree with its history.
    private static func dedupeMedals(in context: ModelContext, now: Date, rank: (String) -> Int, report: inout MaintenanceReport) {
        let medals = (try? context.fetch(FetchDescriptor<EarnedMedal>(sortBy: [SortDescriptor(\.earnedAt)]))) ?? []
        report.medalsChecked = medals.count
        for (_, rows) in Dictionary(grouping: medals, by: \.medalId) {
            guard let survivor = rows.first else { continue }
            var history = survivor.tierHistory
            for other in rows.dropFirst() {
                history = RecordSync.mergeTiers(history, other.tierHistory, rank: rank)
                survivor.isRetroactive = survivor.isRetroactive && other.isRetroactive
                survivor.surfacedAt = survivor.surfacedAt ?? other.surfacedAt
                context.delete(other)
                report.medalDuplicatesMerged += 1
            }
            let merged = RecordSync.mergeTiers(history, [], rank: rank)
            var changed = rows.count > 1
            if merged != survivor.tierHistory {
                survivor.tierHistory = merged
                changed = true
            }
            if let top = merged.last, survivor.tierLevel != top.level {
                survivor.tierLevel = top.level
                changed = true
            }
            if let first = merged.min(by: { $0.earnedAt < $1.earnedAt }), survivor.earnedAt != first.earnedAt {
                survivor.earnedAt = first.earnedAt
                survivor.triggerName = first.trigger
                changed = true
            }
            if changed {
                survivor.lastModifiedAt = now
                if rows.count == 1 { report.medalsRepaired += 1 }
            }
        }
    }
}

/// Local side of account deletion (§6.2) and the lesser "delete location history only" action.
@MainActor
enum LocalDataEraser {
    /// Hard-deletes every record of every model and the sync watermarks: nothing of the deleted
    /// account stays on the device (Clear All Data keeps soft-delete tombstones; this does not).
    static func eraseAccountData(in context: ModelContext) {
        for place in (try? context.fetch(FetchDescriptor<VisitedPlace>())) ?? [] { context.delete(place) }
        for visit in (try? context.fetch(FetchDescriptor<Visit>())) ?? [] { context.delete(visit) }
        for sample in (try? context.fetch(FetchDescriptor<LocationSample>())) ?? [] { context.delete(sample) }
        for medal in (try? context.fetch(FetchDescriptor<EarnedMedal>())) ?? [] { context.delete(medal) }
        try? context.save()
        UserDefaults.standard.removeObject(forKey: DataMaintenance.lastReportDefaultsKey)
        UserDefaults.standard.removeObject(forKey: RecordSync.visitTombstonesKey)
        UserDefaults.standard.removeObject(forKey: RecordSync.ownerDefaultsKey)
    }

    /// Deletes raw location samples only; visits, places and medals derived from them stay.
    @discardableResult
    static func eraseLocationSamples(in context: ModelContext) -> Int {
        let samples = (try? context.fetch(FetchDescriptor<LocationSample>())) ?? []
        for sample in samples { context.delete(sample) }
        try? context.save()
        return samples.count
    }
}
