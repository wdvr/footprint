import Foundation

/// The Google Maps Timeline export layouts the importer understands.
enum GoogleTimelineFormat: String, Sendable, CaseIterable {
    /// `Timeline.json` from Android (Settings > Location > Timeline > Export): an object with
    /// `semanticSegments` (and optionally `rawSignals`), coordinates as "51.05°, 3.71°".
    case androidDevice
    /// `location-history.json` from Google Maps on iOS (Your Timeline > Export): a top-level array
    /// of segments, numbers as strings, coordinates as "geo:51.05,3.71".
    case iOSDevice
    /// Pre-2024 Takeout "Semantic Location History" month files: `timelineObjects` with
    /// `placeVisit` / `activitySegment`, coordinates as E7 integers.
    case takeoutSemantic
    /// Pre-2024 Takeout `Records.json`: `locations` with E7 coordinates.
    case takeoutRecords
}

enum GoogleTimelineParseError: Error, Equatable, Sendable {
    /// The file is not JSON (or is truncated).
    case notJSON
    /// Valid JSON, but none of the Timeline layouts.
    case unrecognizedFormat
    /// A Timeline file without a single usable dated coordinate.
    case noLocationData
}

/// What a Timeline file contributed, before any place matching.
struct GoogleTimelineParseResult: Sendable, Equatable {
    var format: GoogleTimelineFormat
    /// Time-ordered evidence for `VisitDetector`. Stays in memory; never stored or uploaded.
    var samples: [EvidenceSample] = []
    var visits = 0
    var activities = 0
    var pathPoints = 0
    var rawPositions = 0
    /// Entries that looked like Timeline data but had no usable date or coordinate.
    var skippedEntries = 0

    var firstDate: Date? { samples.first?.timestamp }
    var lastDate: Date? { samples.last?.timestamp }
}

/// Parses Google Maps Timeline exports into location evidence, entirely on device. Lenient per
/// entry (a bad entry is counted and skipped), strict about the file as a whole.
enum GoogleTimelineParser {
    /// Accuracy given to a place visit: Timeline snaps visits to a place, so they are good stay evidence.
    static let visitAccuracyMeters = 50.0
    /// Accuracy given to activity endpoints and path points, which Timeline does not report.
    static let pathAccuracyMeters = 100.0
    /// Spacing of the fixes filled in across a long visit. Detection treats a silence longer than
    /// `VisitDetectionConfig.maxLayover` as the end of a presence, so a visit's two endpoints alone
    /// would never form a stay; this keeps every gap well inside that.
    static let stayFillInterval: TimeInterval = 6 * 3600

    static func parse(_ data: Data) throws -> GoogleTimelineParseResult {
        var bytes = data
        // Some Takeout files start with a UTF-8 byte order mark, which JSONSerialization rejects.
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        guard let root = try? JSONSerialization.jsonObject(with: bytes, options: [.fragmentsAllowed]) else {
            throw GoogleTimelineParseError.notJSON
        }

        var result: GoogleTimelineParseResult
        if let array = root as? [Any] {
            result = GoogleTimelineParseResult(format: .iOSDevice)
            guard array.isEmpty || array.contains(where: isSegment) else {
                throw GoogleTimelineParseError.unrecognizedFormat
            }
            for entry in array { parseSegment(entry, into: &result) }
        } else if let object = root as? [String: Any] {
            if let segments = object["semanticSegments"] as? [Any] {
                result = GoogleTimelineParseResult(format: .androidDevice)
                for entry in segments { parseSegment(entry, into: &result) }
                for entry in object["rawSignals"] as? [Any] ?? [] { parseRawSignal(entry, into: &result) }
            } else if let objects = object["timelineObjects"] as? [Any] {
                result = GoogleTimelineParseResult(format: .takeoutSemantic)
                for entry in objects { parseTimelineObject(entry, into: &result) }
            } else if let locations = object["locations"] as? [Any] {
                result = GoogleTimelineParseResult(format: .takeoutRecords)
                for entry in locations { parseRecord(entry, into: &result) }
            } else {
                throw GoogleTimelineParseError.unrecognizedFormat
            }
        } else {
            throw GoogleTimelineParseError.unrecognizedFormat
        }

        guard !result.samples.isEmpty else { throw GoogleTimelineParseError.noLocationData }
        result.samples.sort { $0.timestamp < $1.timestamp }
        return result
    }

    /// Parses several files (e.g. one Takeout month file each) into one evidence stream. Files that
    /// fail are reported by index; the rest still import.
    static func parse(files: [Data]) -> (result: GoogleTimelineParseResult?, failures: [Int: GoogleTimelineParseError]) {
        var merged: GoogleTimelineParseResult?
        var failures: [Int: GoogleTimelineParseError] = [:]
        for (index, data) in files.enumerated() {
            do {
                let parsed = try parse(data)
                guard var total = merged else { merged = parsed; continue }
                total.samples += parsed.samples
                total.visits += parsed.visits
                total.activities += parsed.activities
                total.pathPoints += parsed.pathPoints
                total.rawPositions += parsed.rawPositions
                total.skippedEntries += parsed.skippedEntries
                merged = total
            } catch let error as GoogleTimelineParseError {
                failures[index] = error
            } catch {
                failures[index] = .notJSON
            }
        }
        merged?.samples.sort { $0.timestamp < $1.timestamp }
        return (merged, failures)
    }

    // MARK: - On-device exports (Android object / iOS array)

    private static func isSegment(_ entry: Any) -> Bool {
        guard let segment = entry as? [String: Any], segment["startTime"] != nil else { return false }
        return segment["visit"] != nil || segment["activity"] != nil || segment["timelinePath"] != nil
            || segment["timelineMemory"] != nil
    }

    private static func parseSegment(_ entry: Any, into result: inout GoogleTimelineParseResult) {
        guard let segment = entry as? [String: Any] else { result.skippedEntries += 1; return }
        let start = date(segment["startTime"])
        let end = date(segment["endTime"])

        if let visit = segment["visit"] as? [String: Any] {
            let candidate = visit["topCandidate"] as? [String: Any]
            guard let start, let coordinate = coordinate(candidate?["placeLocation"]) else {
                result.skippedEntries += 1
                return
            }
            appendStay(at: coordinate, from: start, to: end, into: &result)
            result.visits += 1
        } else if let activity = segment["activity"] as? [String: Any] {
            let from = coordinate(activity["start"])
            let to = coordinate(activity["end"])
            guard let start, from != nil || to != nil else { result.skippedEntries += 1; return }
            if let from {
                result.samples.append(sample(from, at: start, accuracy: pathAccuracyMeters))
            }
            if let to, let end {
                result.samples.append(sample(to, at: end, accuracy: pathAccuracyMeters))
            }
            result.activities += 1
        } else if let path = segment["timelinePath"] as? [Any] {
            for entry in path {
                guard let point = entry as? [String: Any], let coordinate = coordinate(point["point"]) else {
                    result.skippedEntries += 1
                    continue
                }
                let timestamp: Date?
                if let time = date(point["time"]) {
                    timestamp = time
                } else if let start, let minutes = number(point["durationMinutesOffsetFromStartTime"]), minutes >= 0 {
                    timestamp = start.addingTimeInterval(minutes * 60)
                } else {
                    timestamp = nil
                }
                guard let timestamp else { result.skippedEntries += 1; continue }
                result.samples.append(sample(coordinate, at: timestamp, accuracy: pathAccuracyMeters))
                result.pathPoints += 1
            }
        } else if segment["timelineMemory"] != nil {
            // Trip summaries reference place ids only; the visits they summarize carry the coordinates.
            return
        } else {
            result.skippedEntries += 1
        }
    }

    private static func parseRawSignal(_ entry: Any, into result: inout GoogleTimelineParseResult) {
        // Wi-Fi scans and activity records carry no position; only `position` signals are evidence.
        guard let signal = entry as? [String: Any], let position = signal["position"] as? [String: Any] else { return }
        guard let coordinate = coordinate(position["LatLng"] ?? position["latLng"]),
              let timestamp = date(position["timestamp"])
        else { result.skippedEntries += 1; return }
        let accuracy = number(position["accuracyMeters"]) ?? pathAccuracyMeters
        result.samples.append(sample(coordinate, at: timestamp, accuracy: accuracy))
        result.rawPositions += 1
    }

    // MARK: - Legacy Takeout

    private static func parseTimelineObject(_ entry: Any, into result: inout GoogleTimelineParseResult) {
        guard let object = entry as? [String: Any] else { result.skippedEntries += 1; return }
        if let visit = object["placeVisit"] as? [String: Any] {
            let duration = visit["duration"] as? [String: Any]
            let location = visit["location"] as? [String: Any]
            guard let start = legacyDate(duration, "startTimestamp"),
                  let coordinate = e7Coordinate(location) ?? e7Coordinate(visit, lat: "centerLatE7", lng: "centerLngE7")
            else { result.skippedEntries += 1; return }
            appendStay(at: coordinate, from: start, to: legacyDate(duration, "endTimestamp"), into: &result)
            result.visits += 1
        } else if let segment = object["activitySegment"] as? [String: Any] {
            let duration = segment["duration"] as? [String: Any]
            let start = legacyDate(duration, "startTimestamp")
            let end = legacyDate(duration, "endTimestamp")
            let from = e7Coordinate(segment["startLocation"] as? [String: Any])
            let to = e7Coordinate(segment["endLocation"] as? [String: Any])
            guard let start, from != nil || to != nil else { result.skippedEntries += 1; return }
            if let from { result.samples.append(sample(from, at: start, accuracy: pathAccuracyMeters)) }
            if let to, let end { result.samples.append(sample(to, at: end, accuracy: pathAccuracyMeters)) }
            result.activities += 1
            let points = (segment["simplifiedRawPath"] as? [String: Any])?["points"] as? [Any] ?? []
            for case let point as [String: Any] in points {
                guard let coordinate = e7Coordinate(point, lat: "latE7", lng: "lngE7"),
                      let timestamp = date(point["timestamp"]) ?? date(point["timestampMs"])
                else { continue }
                result.samples.append(sample(coordinate, at: timestamp, accuracy: pathAccuracyMeters))
                result.pathPoints += 1
            }
        } else {
            result.skippedEntries += 1
        }
    }

    private static func parseRecord(_ entry: Any, into result: inout GoogleTimelineParseResult) {
        guard let record = entry as? [String: Any],
              let coordinate = e7Coordinate(record),
              let timestamp = date(record["timestamp"]) ?? date(record["timestampMs"])
        else { result.skippedEntries += 1; return }
        let accuracy = number(record["accuracy"]) ?? pathAccuracyMeters
        result.samples.append(sample(coordinate, at: timestamp, accuracy: accuracy))
        result.rawPositions += 1
    }

    // MARK: - Values

    struct Coordinate: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    private static func appendStay(at coordinate: Coordinate, from start: Date, to end: Date?,
                                   into result: inout GoogleTimelineParseResult) {
        result.samples.append(sample(coordinate, at: start, accuracy: visitAccuracyMeters))
        guard let end, end > start else { return }
        var fill = start.addingTimeInterval(stayFillInterval)
        while fill < end {
            result.samples.append(sample(coordinate, at: fill, accuracy: visitAccuracyMeters))
            fill.addTimeInterval(stayFillInterval)
        }
        result.samples.append(sample(coordinate, at: end, accuracy: visitAccuracyMeters))
    }

    private static func sample(_ coordinate: Coordinate, at timestamp: Date, accuracy: Double) -> EvidenceSample {
        EvidenceSample(timestamp: timestamp, latitude: coordinate.latitude, longitude: coordinate.longitude,
                       horizontalAccuracy: accuracy, source: .timeline)
    }

    /// "51.0543°, 3.7174°" (Android), "geo:51.0543,3.7174" (iOS), or `{"latLng": ...}`.
    static func coordinate(_ value: Any?) -> Coordinate? {
        if let wrapper = value as? [String: Any] {
            return coordinate(wrapper["latLng"] ?? wrapper["LatLng"])
        }
        guard var text = value as? String else { return nil }
        text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("geo:") { text.removeFirst(4) }
        // A geo URI may carry parameters (";u=35").
        text = String(text.split(separator: ";", maxSplits: 1).first ?? "")
        let parts = text.replacingOccurrences(of: "°", with: "").split(separator: ",")
        guard parts.count >= 2,
              let latitude = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let longitude = Double(parts[1].trimmingCharacters(in: .whitespaces))
        else { return nil }
        return validated(latitude, longitude)
    }

    private static func e7Coordinate(_ object: [String: Any]?, lat: String = "latitudeE7", lng: String = "longitudeE7") -> Coordinate? {
        guard let object, let latE7 = number(object[lat]), let lngE7 = number(object[lng]) else { return nil }
        return validated(latE7 / 1e7, lngE7 / 1e7)
    }

    private static func validated(_ latitude: Double, _ longitude: Double) -> Coordinate? {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude),
              // (0, 0) is how a missing fix shows up in exports, not a visit to the Gulf of Guinea.
              !(latitude == 0 && longitude == 0)
        else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    /// Numbers arrive as JSON numbers (Android) or strings (iOS).
    static func number(_ value: Any?) -> Double? {
        if let string = value as? String { return Double(string.trimmingCharacters(in: .whitespaces)) }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return (value as? NSNumber)?.doubleValue
    }

    private static func legacyDate(_ duration: [String: Any]?, _ key: String) -> Date? {
        date(duration?[key]) ?? date(duration?[key + "Ms"])
    }

    /// Anything outside this range is a malformed value (e.g. a bare `5` read as 1970), not history.
    static let plausibleDates = Date(timeIntervalSince1970: 946_684_800)...Date(timeIntervalSince1970: 4_102_444_800)

    /// ISO 8601 with or without fractional seconds and offset, or epoch milliseconds.
    static func date(_ value: Any?) -> Date? {
        guard let date = parseDate(value), plausibleDates.contains(date) else { return nil }
        return date
    }

    private static func parseDate(_ value: Any?) -> Date? {
        // Bounded before the Int64 conversion, which traps on out-of-range values.
        let numeric = number(value).flatMap { $0.isFinite && abs($0) < 1e15 ? String(Int64($0)) : nil }
        guard let text = value as? String ?? numeric else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber), let millis = Double(trimmed) {
            // Epoch milliseconds; a 10-digit value is seconds.
            return Date(timeIntervalSince1970: trimmed.count <= 10 ? millis : millis / 1000)
        }
        return fractionalISO.date(from: trimmed) ?? plainISO.date(from: trimmed)
    }

    // ISO8601DateFormatter is thread-safe; these are configured once and never mutated.
    private nonisolated(unsafe) static let fractionalISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private nonisolated(unsafe) static let plainISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
