import CloudKit
import Foundation

/// `CloudMirrorTransport` on the user's CloudKit private database: one custom zone holding one
/// record per mirrored row, named `place.<type>.<code>`, `visit.<uuid>` or `medal.<id>`.
struct CloudKitMirrorTransport: CloudMirrorTransport {
    static let containerIdentifier = "iCloud.com.wouterdevriendt.footprint"
    static let zoneName = "FootprintMirror"
    private static let batchSize = 200

    private var database: CKDatabase { CKContainer(identifier: Self.containerIdentifier).privateCloudDatabase }
    private var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName) }

    func accountID() async -> String? {
        let container = CKContainer(identifier: Self.containerIdentifier)
        guard (try? await container.accountStatus()) == .available else { return nil }
        return try? await container.userRecordID().recordName
    }

    func fetchChanges(since token: Data?) async throws -> CloudMirrorChanges {
        var serverToken = token.flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        var changes = CloudMirrorChanges()
        var moreComing = true
        while moreComing {
            let page: (
                modificationResultsByID: [CKRecord.ID: Result<CKDatabase.RecordZoneChange.Modification, Error>],
                deletions: [CKDatabase.RecordZoneChange.Deletion],
                changeToken: CKServerChangeToken,
                moreComing: Bool
            )
            do {
                page = try await database.recordZoneChanges(inZoneWith: zoneID, since: serverToken)
            } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                return CloudMirrorChanges(zoneMissing: true)
            } catch let error as CKError where error.code == .changeTokenExpired {
                serverToken = nil
                changes = CloudMirrorChanges()
                continue
            }
            for result in page.modificationResultsByID.values {
                if case let .success(modification) = result, let record = Self.mirrorRecord(from: modification.record) {
                    changes.records.append(record)
                }
            }
            changes.deletedNames += page.deletions.map(\.recordID.recordName)
            serverToken = page.changeToken
            moreComing = page.moreComing
        }
        changes.token = serverToken.flatMap {
            try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
        }
        return changes
    }

    func save(_ records: [MirrorRecord], createZone: Bool) async throws -> [MirrorRecord] {
        guard !records.isEmpty else { return [] }
        if createZone {
            _ = try await database.save(CKRecordZone(zoneID: zoneID))
        }
        var serverWins: [MirrorRecord] = []
        do {
            for start in stride(from: 0, to: records.count, by: Self.batchSize) {
                let batch = Array(records[start..<min(start + Self.batchSize, records.count)])
                serverWins += try await saveBatch(batch)
            }
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            throw CloudMirrorError.zoneMissing
        }
        return serverWins
    }

    /// Saves against the current server copies so CloudKit's change tags hold. A server copy
    /// that is newer (or as new) wins and is returned; a record that changed on the server
    /// between the read and the write is re-judged against the new server copy.
    private func saveBatch(_ batch: [MirrorRecord]) async throws -> [MirrorRecord] {
        var pending = batch
        var serverWins: [MirrorRecord] = []
        var serverCopies = try await fetchExisting(pending.map { recordID($0.name) })
        for _ in 0..<3 where !pending.isEmpty {
            var toSave: [CKRecord] = []
            for incoming in pending {
                let server = serverCopies[incoming.name]
                if let server, let serverRecord = Self.mirrorRecord(from: server),
                   !CloudMirrorRules.incomingWins(incoming, over: serverRecord) {
                    if serverRecord.fingerprint != incoming.fingerprint { serverWins.append(serverRecord) }
                    continue
                }
                toSave.append(fill(server ?? CKRecord(recordType: incoming.kind.rawValue, recordID: recordID(incoming.name)), with: incoming))
            }
            guard !toSave.isEmpty else { return serverWins }
            let results = try await database.modifyRecords(
                saving: toSave, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false
            ).saveResults
            var retry: [MirrorRecord] = []
            for incoming in pending {
                guard case let .failure(error)? = results[recordID(incoming.name)] else { continue }
                guard let ckError = error as? CKError, ckError.code == .serverRecordChanged,
                      let latest = ckError.serverRecord
                else { throw error }
                serverCopies[incoming.name] = latest
                retry.append(incoming)
            }
            pending = retry
        }
        return serverWins
    }

    private func fetchExisting(_ ids: [CKRecord.ID]) async throws -> [String: CKRecord] {
        var existing: [String: CKRecord] = [:]
        for (id, result) in try await database.records(for: ids) {
            switch result {
            case let .success(record): existing[id.recordName] = record
            case let .failure(error):
                if (error as? CKError)?.code == .unknownItem { continue }
                throw error
            }
        }
        return existing
    }

    func delete(_ names: [String]) async throws {
        for start in stride(from: 0, to: names.count, by: Self.batchSize) {
            let ids = names[start..<min(start + Self.batchSize, names.count)].map(recordID)
            do {
                let results = try await database.modifyRecords(saving: [], deleting: ids, atomically: false).deleteResults
                for result in results.values {
                    if case let .failure(error) = result, (error as? CKError)?.code != .unknownItem { throw error }
                }
            } catch let error as CKError where error.code == .zoneNotFound {
                return
            }
        }
    }

    func eraseAll() async throws {
        do {
            _ = try await database.deleteRecordZone(withID: zoneID)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            return
        }
    }

    // MARK: - Mapping

    private func recordID(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zoneID) }

    private func fill(_ record: CKRecord, with mirror: MirrorRecord) -> CKRecord {
        for key in record.allKeys() where key != MirrorRecord.modifiedAtKey && mirror.fields[key] == nil {
            record[key] = nil
        }
        record[MirrorRecord.modifiedAtKey] = mirror.modifiedAt as NSDate
        for (key, value) in mirror.fields {
            switch value {
            case let .string(string): record[key] = string as NSString
            case let .int(int): record[key] = NSNumber(value: int)
            case let .date(date): record[key] = date as NSDate
            case let .data(data): record[key] = data as NSData
            case let .strings(list): record[key] = list as NSArray
            }
        }
        return record
    }

    static func mirrorRecord(from record: CKRecord) -> MirrorRecord? {
        let name = record.recordID.recordName
        guard let kind = MirrorRecord.Kind(recordName: name),
              let modifiedAt = record[MirrorRecord.modifiedAtKey] as? Date
        else { return nil }
        var fields: [String: MirrorValue?] = [:]
        for key in record.allKeys() where key != MirrorRecord.modifiedAtKey {
            switch record[key] {
            case let string as String: fields[key] = .string(string)
            case let date as Date: fields[key] = .date(date)
            case let data as Data: fields[key] = .data(data)
            case let list as [String]: fields[key] = .strings(list)
            case let number as NSNumber: fields[key] = .int(number.int64Value)
            default: continue
            }
        }
        return MirrorRecord(kind: kind, name: name, modifiedAt: modifiedAt, fields: fields)
    }
}
