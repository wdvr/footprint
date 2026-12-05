import Foundation

/// A field value in the CloudKit mirror. Keys-only by construction: there is no floating-point
/// case, so no coordinate can be mirrored (§5.3, §6.2).
enum MirrorValue: Sendable, Equatable {
    case string(String)
    case int(Int64)
    case date(Date)
    case data(Data)
    case strings([String])

    /// CloudKit stores dates at millisecond precision; values are normalized to it so a record
    /// reads back exactly as it was written.
    static func normalized(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    var stringValue: String? { if case let .string(value) = self { value } else { nil } }
    var intValue: Int64? { if case let .int(value) = self { value } else { nil } }
    var dateValue: Date? { if case let .date(value) = self { value } else { nil } }
    var dataValue: Data? { if case let .data(value) = self { value } else { nil } }
    var stringsValue: [String]? { if case let .strings(value) = self { value } else { nil } }

    fileprivate var fingerprint: String {
        switch self {
        case let .string(value): return "s:\(value)"
        case let .int(value): return "i:\(value)"
        case let .date(value): return "d:\(Int64((value.timeIntervalSince1970 * 1000).rounded()))"
        case let .data(value): return "b:\(value.base64EncodedString())"
        case let .strings(value): return "l:\(value.joined(separator: "\u{1F}"))"
        }
    }
}

/// One mirrored record: a projection of a local row (§5.3: the local store is the truth).
struct MirrorRecord: Sendable, Equatable {
    enum Kind: String, Sendable, CaseIterable {
        case place = "VisitedPlace"
        case visit = "Visit"
        case medal = "EarnedMedal"

        var namePrefix: String {
            switch self {
            case .place: return "place."
            case .visit: return "visit."
            case .medal: return "medal."
            }
        }

        init?(recordName: String) {
            guard let kind = Kind.allCases.first(where: { recordName.hasPrefix($0.namePrefix) }) else { return nil }
            self = kind
        }
    }

    /// Field that carries `modifiedAt` in the CloudKit record (`modificationDate` is reserved).
    static let modifiedAtKey = "modifiedAt"

    let kind: Kind
    let name: String
    let modifiedAt: Date
    let fields: [String: MirrorValue]

    init(kind: Kind, key: String, modifiedAt: Date, fields: [String: MirrorValue?]) {
        self.init(kind: kind, name: kind.namePrefix + key, modifiedAt: modifiedAt, fields: fields)
    }

    init(kind: Kind, name: String, modifiedAt: Date, fields: [String: MirrorValue?]) {
        self.kind = kind
        self.name = name
        self.modifiedAt = MirrorValue.normalized(modifiedAt)
        self.fields = fields.compactMapValues { value in
            switch value {
            case let .date(date)?: return .date(MirrorValue.normalized(date))
            case let .strings(list)? where list.isEmpty: return nil
            default: return value
            }
        }
    }

    /// Content identity: two records with the same fingerprint need no transfer.
    var fingerprint: String {
        let body = fields.keys.sorted().map { "\($0)=\(fields[$0]!.fingerprint)" }.joined(separator: "\u{1E}")
        return "\(kind.rawValue)|\(name)|\(MirrorValue.date(modifiedAt).fingerprint)|\(body)"
    }

    subscript(key: String) -> MirrorValue? { fields[key] }
    func string(_ key: String) -> String? { fields[key]?.stringValue }
    func date(_ key: String) -> Date? { fields[key]?.dateValue }
    func int(_ key: String) -> Int? { fields[key]?.intValue.map(Int.init) }
    func bool(_ key: String) -> Bool { (fields[key]?.intValue ?? 0) != 0 }
}

/// What a fetch from the mirror returned since the last change token.
struct CloudMirrorChanges: Sendable, Equatable {
    var records: [MirrorRecord] = []
    var deletedNames: [String] = []
    /// Opaque token to resume from next time; nil when the zone is gone.
    var token: Data?
    /// The mirror zone does not exist: never created, or erased (account deletion on any device,
    /// or the user removing Footprint's data from iCloud settings).
    var zoneMissing = false
}

/// The remote side of the mirror. The CloudKit implementation is `CloudKitMirrorTransport`;
/// tests use an in-memory one.
protocol CloudMirrorTransport: Sendable {
    /// The signed-in iCloud account's stable id, or nil when iCloud is unavailable.
    func accountID() async -> String?
    func fetchChanges(since token: Data?) async throws -> CloudMirrorChanges
    /// Saves under last-write-wins and returns the server copies that won instead (newer, or
    /// equally new: the server keeps ties so every device converges on one copy). Creates the
    /// mirror zone only when `createZone` is set; otherwise a missing zone (erased by another
    /// device) fails the save with `CloudMirrorError.zoneMissing` instead of re-creating it.
    func save(_ records: [MirrorRecord], createZone: Bool) async throws -> [MirrorRecord]
    func delete(_ names: [String]) async throws
    /// Hard-deletes every mirrored record (account deletion, §6.2).
    func eraseAll() async throws
}

enum CloudMirrorError: Error {
    case zoneMissing
}

/// The pure rules of the mirror, shared by the store, the CloudKit transport and the tests.
enum CloudMirrorRules {
    /// Last-write-wins per record (§5.3). The server copy keeps ties.
    static func incomingWins(_ incoming: MirrorRecord, over server: MirrorRecord) -> Bool {
        incoming.modifiedAt > server.modifiedAt
    }

    /// The same rule seen from a device pulling a server copy.
    static func remoteWins(_ remote: MirrorRecord, over local: MirrorRecord?) -> Bool {
        guard let local else { return true }
        return remote.modifiedAt >= local.modifiedAt && remote.fingerprint != local.fingerprint
    }

    struct Plan: Sendable, Equatable {
        var save: [MirrorRecord] = []
        var delete: [String] = []
    }

    /// What to send: every local record whose content differs from what was last mirrored, and
    /// a delete for every mirrored visit or medal row that no longer exists locally. A place
    /// tombstone the mirror never held is not sent: there is nothing to delete, and after an
    /// erase it would leave a residual record behind.
    static func plan(local: [MirrorRecord], manifest: [String: String]) -> Plan {
        var plan = Plan()
        for record in local where manifest[record.name] != record.fingerprint {
            if record.kind == .place, record.bool(PlaceFields.isDeleted), manifest[record.name] == nil { continue }
            plan.save.append(record)
        }
        let localNames = Set(local.map(\.name))
        plan.delete = manifest.keys.filter { name in
            !localNames.contains(name) && MirrorRecord.Kind(recordName: name) != .place
        }.sorted()
        plan.save.sort { $0.name < $1.name }
        return plan
    }

    enum PlaceFields {
        static let regionType = "regionType"
        static let regionCode = "regionCode"
        static let regionName = "regionName"
        static let status = "status"
        static let visitType = "visitType"
        static let visitedDate = "visitedDate"
        static let departureDate = "departureDate"
        static let visitCount = "visitCount"
        static let notes = "notes"
        static let markedAt = "markedAt"
        static let isDeleted = "isDeleted"
    }

    /// The `Visit` keys-only form (§5.3): place keys and dates. Centroid and sample count stay
    /// on the device that recorded the stay.
    enum VisitFields {
        static let level = "level"
        static let kind = "kind"
        static let countryCode = "countryCode"
        static let subdivisionCode = "subdivisionCode"
        static let countyFips = "countyFips"
        static let cityId = "cityId"
        static let regionIds = "regionIds"
        static let arrivedAt = "arrivedAt"
        static let departedAt = "departedAt"
        static let source = "source"
        static let isDateKnown = "isDateKnown"
        static let all = [level, kind, countryCode, subdivisionCode, countyFips, cityId, regionIds, arrivedAt, departedAt, source, isDateKnown]
    }

    enum MedalFields {
        static let medalId = "medalId"
        static let tierLevel = "tierLevel"
        static let earnedAt = "earnedAt"
        static let isRetroactive = "isRetroactive"
        static let surfacedAt = "surfacedAt"
        static let catalogVersion = "catalogVersion"
        static let triggerName = "triggerName"
        static let tierHistory = "tierHistory"
    }
}

extension MirrorValue {
    static func bool(_ value: Bool) -> MirrorValue { .int(value ? 1 : 0) }
    static func count(_ value: Int) -> MirrorValue { .int(Int64(value)) }
    static func optional(_ value: String?) -> MirrorValue? { value.map(MirrorValue.string) }
    static func optional(_ value: Date?) -> MirrorValue? { value.map(MirrorValue.date) }
}
