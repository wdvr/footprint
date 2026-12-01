import CryptoKit
import Foundation

/// Route diagnostics (Track B, Dec 1 2026): explains WHY the playback route
/// flies where it flies, built after the owner watched his full-history
/// playback bounce Australia -> Taiwan -> Australia near the end and could
/// not tell whether a photo, a date, or the pipeline was lying.
///
/// Every time playback is prepared, the exact inputs that built the route
/// are frozen into a `RouteTrace`: each stop with the date it plays at and
/// WHERE that date came from (the place's recorded first-visit date, or the
/// day the row was marked when it has none), the visit point that planted
/// the stop (a photo cluster: grid cell, photo count, earliest photo date;
/// or a gazetteer city), plus every long leg and every A -> B -> A reversal
/// the analyzer finds. One look at the trace names the offending record.
///
/// Privacy (the owner's terms, Dec 1 2026: "upload everything you need from
/// MY phone, not from everyone's"):
/// - The trace is ALWAYS built and stored on device only. It never leaves
///   the phone by itself.
/// - Upload is OFF by default for everyone (`AppSettings.
///   routeDiagnosticsUploadEnabled`). With the toggle on, the anonymized
///   payload goes to the owner's own backend as an authenticated feedback
///   item (the account's existing session; the payload itself carries no
///   name, no email, no user id).
/// - The uploaded payload is a redacted projection of the on-device trace:
///   coordinates rounded to 3 decimals (~110 m, enough to tell clusters
///   apart, not an address), photo asset identifiers replaced by a
///   truncated SHA-256 (the full local identifier stays on device, where
///   the owner can find the photo), no photo content, ever.
/// - Auto-upload is throttled by content hash: the same route never
///   uploads twice. The Settings button sends on demand.

// MARK: - Trace model

struct RouteTrace: Codable, Equatable, Sendable {
    /// Content hash (16 hex chars of SHA-256 over the stop list): the same
    /// route always produces the same id, which is what throttles uploads.
    var traceID: String
    var generatedAt: Date
    var appBuild: String
    var stopCount: Int
    var pointCount: Int
    var stops: [RouteTraceStop]
    var legs: [RouteTraceLeg]
    var reversals: [RouteTraceReversal]
    /// Candidate evidence points for the regions involved in a flagged leg
    /// or reversal: the records a human needs to judge which one is wrong.
    var flaggedPoints: [RouteTracePoint]
}

struct RouteTraceStop: Codable, Equatable, Sendable {
    var index: Int
    var stopID: String
    var regionType: String
    var regionCode: String
    var regionName: String
    var countryCode: String
    /// The date the stop plays at.
    var date: Date
    /// "visitedDate" when the place row carries a first-visit date,
    /// "entryPoint" when the stop plays at the date of the visit point
    /// that planted it (the row itself is undated), "markedAt" when
    /// playback fell back to the day the row was marked.
    var dateSource: String
    /// The place row behind the stop, as recorded (nil fields = not set).
    var placeVisitedDate: Date?
    var placeDepartureDate: Date?
    var placeMarkedAt: Date?
    var visitCount: Int
    var spanDays: Int
    var latitude: Double?
    var longitude: Double?
    /// The visit point that planted this stop, when it has a coordinate.
    var entry: RouteTraceProvenance?
}

struct RouteTraceProvenance: Codable, Equatable, Sendable {
    /// "photoCluster" or "city".
    var source: String
    /// The winning point's own date; nil = the point carries no date
    /// (it sorted after every dated point).
    var pointDate: Date?
    var pointCountryCode: String?
    var pointSubdivisionKey: String?
    var gridKey: String?
    var photoCount: Int?
    /// Truncated SHA-256 of the cluster's first photo asset identifier.
    var assetHash: String?
    /// The full asset local identifier. ON DEVICE ONLY: the anonymized
    /// upload projection always nils this out.
    var assetID: String?
    var cityID: String?
}

struct RouteTraceLeg: Codable, Equatable, Sendable {
    var fromIndex: Int
    var toIndex: Int
    var fromCountry: String
    var toCountry: String
    var kilometers: Double
    var isLong: Bool
}

struct RouteTraceReversal: Codable, Equatable, Sendable {
    /// The country the route returns to (A in A -> B -> A).
    var country: String
    var viaCountry: String
    /// Stop indices [first A, B, returning A] in the full stop list.
    var stopIndices: [Int]
}

struct RouteTracePoint: Codable, Equatable, Sendable {
    var stopIndex: Int
    var source: String
    var date: Date?
    var latitude: Double
    var longitude: Double
    var countryCode: String?
    var subdivisionKey: String?
    var gridKey: String?
    var photoCount: Int?
    var assetHash: String?
    /// ON DEVICE ONLY, stripped before upload (see RouteTraceProvenance).
    var assetID: String?
    var cityID: String?
    var isEntryPoint: Bool
}

// MARK: - Hashing

enum DiagnosticsHash {
    /// First 16 hex chars of the SHA-256 of `value`: enough to match a
    /// record across the trace and the owner's library without exposing
    /// the identifier itself.
    static func truncatedSHA256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Jump analysis

/// Pure analysis over the located stop sequence: long legs and returns.
/// Kept separate from the builder so tests can pin the rules directly.
enum RouteJumpAnalyzer {
    /// A leg at or beyond this is worth a human look (a flight, not a drive).
    static let longLegKilometers = 1500.0

    static func legs(for stops: [TimelineStop]) -> [RouteTraceLeg] {
        let located = stops.enumerated().filter { $0.element.coordinate != nil }
        guard located.count > 1 else { return [] }
        return zip(located, located.dropFirst()).map { a, b in
            let km = (a.element.coordinate!.distanceMeters(to: b.element.coordinate!) / 1000)
                .rounded(toPlaces: 1)
            return RouteTraceLeg(
                fromIndex: a.offset, toIndex: b.offset,
                fromCountry: a.element.countryCode, toCountry: b.element.countryCode,
                kilometers: km, isLong: km >= longLegKilometers)
        }
    }

    /// A -> B -> A over consecutive LOCATED stops, both legs long: the
    /// Australia -> Taiwan -> Australia shape. A same-country run broken
    /// by subdivision stops of the same country is not a reversal (the
    /// country sequence is what the viewer sees flying).
    static func reversals(for stops: [TimelineStop]) -> [RouteTraceReversal] {
        let located = stops.enumerated().filter { $0.element.coordinate != nil }
        guard located.count > 2 else { return [] }
        let legs = self.legs(for: stops)
        var found: [RouteTraceReversal] = []
        for i in 0..<(located.count - 2) {
            let a = located[i], b = located[i + 1], c = located[i + 2]
            guard a.element.countryCode == c.element.countryCode,
                  a.element.countryCode != b.element.countryCode else { continue }
            let legAB = legs.first { $0.fromIndex == a.offset && $0.toIndex == b.offset }
            let legBC = legs.first { $0.fromIndex == b.offset && $0.toIndex == c.offset }
            guard legAB?.isLong == true, legBC?.isLong == true else { continue }
            found.append(RouteTraceReversal(
                country: a.element.countryCode, viaCountry: b.element.countryCode,
                stopIndices: [a.offset, b.offset, c.offset]))
        }
        return found
    }
}

// MARK: - Trace building

enum RouteTraceBuilder {
    /// Mirrors `RegionEntryPoints` ordering: dated points first, earliest
    /// first; undated points last.
    static func orderedPoints(_ points: [AttributedVisitPoint]) -> [AttributedVisitPoint] {
        points.sorted { a, b in
            let aUndated = a.date == .distantPast, bUndated = b.date == .distantPast
            if aUndated != bUndated { return !aUndated }
            return a.date < b.date
        }
    }

    static func build(stops: [TimelineStop], places: [VisitedPlace],
                      points: [AttributedVisitPoint], appBuild: String,
                      generatedAt: Date = Date()) -> RouteTrace {
        let placeByStop = winningPlaces(from: places)
        let ordered = orderedPoints(points)
        let legs = RouteJumpAnalyzer.legs(for: stops)
        let reversals = RouteJumpAnalyzer.reversals(for: stops)

        var entries: [RouteTraceStop] = []
        entries.reserveCapacity(stops.count)
        for (index, stop) in stops.enumerated() {
            let place = placeByStop[stop.id]
            entries.append(RouteTraceStop(
                index: index,
                stopID: stop.id,
                regionType: stop.regionType,
                regionCode: stop.regionCode,
                regionName: stop.regionName,
                countryCode: stop.countryCode,
                date: stop.date,
                dateSource: stop.dateSource.rawValue,
                placeVisitedDate: place?.visitedDate,
                placeDepartureDate: place?.departureDate,
                placeMarkedAt: place?.markedAt,
                visitCount: place?.visitCount ?? 1,
                spanDays: stop.spanDays,
                latitude: stop.coordinate?.latitude,
                longitude: stop.coordinate?.longitude,
                entry: stop.coordinate.flatMap { coordinate in
                    winningProvenance(for: stop, coordinate: coordinate, in: ordered)
                }))
        }

        // Regions a human needs evidence for: both ends of every long leg
        // and every stop in a reversal.
        var flaggedStops = Set<Int>()
        for leg in legs where leg.isLong {
            flaggedStops.insert(leg.fromIndex)
            flaggedStops.insert(leg.toIndex)
        }
        for reversal in reversals { flaggedStops.formUnion(reversal.stopIndices) }
        var flaggedPoints: [RouteTracePoint] = []
        for index in flaggedStops.sorted() {
            flaggedPoints += candidates(for: stops[index], stopIndex: index, in: ordered)
        }

        return RouteTrace(
            traceID: contentHash(of: entries),
            generatedAt: generatedAt,
            appBuild: appBuild,
            stopCount: stops.count,
            pointCount: points.count,
            stops: entries,
            legs: legs,
            reversals: reversals,
            flaggedPoints: flaggedPoints)
    }

    /// The place row `TimelineStop.stops(from:)` would have kept per stop
    /// id: same filter, same (date, id) order, first row wins.
    private static func winningPlaces(from places: [VisitedPlace]) -> [String: VisitedPlace] {
        let eligible = places.filter { place in
            !place.isDeleted && place.isVisited
                && (place.regionType == VisitedPlace.RegionType.country.rawValue
                    || TimelineStop.regionTypeToCountry[place.regionType] != nil)
        }
        let sorted = eligible.sorted {
            ($0.visitedDate ?? $0.markedAt, "\($0.regionType):\($0.regionCode)")
                < ($1.visitedDate ?? $1.markedAt, "\($1.regionType):\($1.regionCode)")
        }
        var byID: [String: VisitedPlace] = [:]
        for place in sorted where byID["\(place.regionType):\(place.regionCode)"] == nil {
            byID["\(place.regionType):\(place.regionCode)"] = place
        }
        return byID
    }

    /// The point `RegionEntryPoints` planted the stop with, re-derived:
    /// the earliest ordered point at the stop's exact coordinate that is
    /// attributed to the stop's region, else the earliest unattributed
    /// point there (a containment win), else the earliest point there.
    private static func winningProvenance(for stop: TimelineStop, coordinate: GeoPoint,
                                          in ordered: [AttributedVisitPoint]) -> RouteTraceProvenance {
        let atCoordinate = ordered.filter { $0.coordinate == coordinate }
        let winner = atCoordinate.first { point in
            stop.isCountry
                ? point.countryCode == stop.countryCode
                : point.subdivisionKey == "\(stop.countryCode)-\(stop.regionCode)"
        } ?? atCoordinate.first { $0.countryCode == nil && $0.subdivisionKey == nil }
            ?? atCoordinate.first
        guard let winner else {
            return RouteTraceProvenance(source: "unknown", pointDate: nil, pointCountryCode: nil,
                                        pointSubdivisionKey: nil, gridKey: nil, photoCount: nil,
                                        assetHash: nil, assetID: nil, cityID: nil)
        }
        return provenance(of: winner)
    }

    private static func provenance(of point: AttributedVisitPoint) -> RouteTraceProvenance {
        RouteTraceProvenance(
            source: point.source.rawValue,
            pointDate: point.date == .distantPast ? nil : point.date,
            pointCountryCode: point.countryCode,
            pointSubdivisionKey: point.subdivisionKey,
            gridKey: point.clusterGridKey,
            photoCount: point.photoCount,
            assetHash: point.firstAssetHash,
            assetID: point.firstAssetID,
            cityID: point.cityID)
    }

    /// Up to 10 earliest points attributed to the stop's region: the
    /// evidence window a human judges the stop's date and entry against.
    private static func candidates(for stop: TimelineStop, stopIndex: Int,
                                   in ordered: [AttributedVisitPoint]) -> [RouteTracePoint] {
        let matching = ordered.filter { point in
            stop.isCountry
                ? point.countryCode == stop.countryCode
                : point.subdivisionKey == "\(stop.countryCode)-\(stop.regionCode)"
        }
        return matching.prefix(10).map { point in
            RouteTracePoint(
                stopIndex: stopIndex,
                source: point.source.rawValue,
                date: point.date == .distantPast ? nil : point.date,
                latitude: point.coordinate.latitude,
                longitude: point.coordinate.longitude,
                countryCode: point.countryCode,
                subdivisionKey: point.subdivisionKey,
                gridKey: point.clusterGridKey,
                photoCount: point.photoCount,
                assetHash: point.firstAssetHash,
                assetID: point.firstAssetID,
                cityID: point.cityID,
                isEntryPoint: stop.coordinate == point.coordinate)
        }
    }

    private static func contentHash(of stops: [RouteTraceStop]) -> String {
        let canonical = stops.map {
            "\($0.stopID)|\($0.date.timeIntervalSince1970)|\($0.latitude ?? 0)|\($0.longitude ?? 0)"
        }.joined(separator: ";")
        return DiagnosticsHash.truncatedSHA256(canonical)
    }
}

// MARK: - Upload projection

extension RouteTrace {
    /// What may leave the phone: coordinates rounded to 3 decimals, full
    /// asset identifiers dropped (the truncated hash stays), nothing else
    /// added or hidden. Pure, so tests pin the redaction.
    func anonymized() -> RouteTrace {
        var copy = self
        copy.stops = stops.map { stop in
            var stop = stop
            stop.latitude = stop.latitude.map { $0.rounded(toPlaces: 3) }
            stop.longitude = stop.longitude.map { $0.rounded(toPlaces: 3) }
            stop.entry?.assetID = nil
            return stop
        }
        copy.flaggedPoints = flaggedPoints.map { point in
            var point = point
            point.latitude = point.latitude.rounded(toPlaces: 3)
            point.longitude = point.longitude.rounded(toPlaces: 3)
            point.assetID = nil
            return point
        }
        return copy
    }

    /// JSON for the upload, slimmed if it would swamp the feedback field:
    /// unflagged stops lose their place-row detail and entry provenance
    /// beyond source + date (the route order and dates always stay).
    func uploadJSON(maxBytes: Int = 28_000) -> String {
        let full = jsonString(of: anonymized())
        if full.utf8.count <= maxBytes { return full }
        var slim = anonymized()
        let flagged = Set(reversals.flatMap(\.stopIndices))
            .union(legs.filter(\.isLong).flatMap { [$0.fromIndex, $0.toIndex] })
        slim.stops = slim.stops.map { stop in
            guard !flagged.contains(stop.index) else { return stop }
            var stop = stop
            stop.placeDepartureDate = nil
            stop.placeMarkedAt = nil
            if var entry = stop.entry {
                entry.gridKey = nil
                entry.photoCount = nil
                entry.assetHash = nil
                entry.pointSubdivisionKey = nil
                stop.entry = entry
            }
            return stop
        }
        slim.flaggedPoints = []
        let slimmed = jsonString(of: slim)
        if slimmed.utf8.count <= maxBytes { return slimmed }
        // Last resort: the flagged core only (header counts stay honest).
        var core = slim
        core.stops = slim.stops.filter { flagged.contains($0.index) }
        return jsonString(of: core)
    }

    private func jsonString(of trace: RouteTrace) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(trace) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - Store + recorder + uploader

/// The latest trace, kept on device (Application Support). Full precision,
/// full asset identifiers: it is the owner's own debugging record and it
/// never leaves the phone except as the anonymized projection above.
enum RouteTraceStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("route-trace-latest.json")
    }

    static func save(_ trace: RouteTrace) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(trace) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }

    static func load() -> RouteTrace? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RouteTrace.self, from: data)
    }
}

@MainActor
enum RouteDiagnostics {
    private static let lastUploadedHashKey = "routeDiagnosticsLastUploadedHash"

    /// Freeze the route that was just prepared. Cheap and synchronous (the
    /// inputs are already built); the upload, when enabled, runs detached
    /// so playback never waits on it.
    static func record(stops: [TimelineStop], places: [VisitedPlace], points: [AttributedVisitPoint]) {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let trace = RouteTraceBuilder.build(stops: stops, places: places, points: points, appBuild: build)
        RouteTraceStore.save(trace)
        Log.app.info("Route trace \(trace.traceID, privacy: .public): \(trace.stopCount) stops, \(trace.reversals.count) reversals, \(trace.legs.filter(\.isLong).count) long legs")
        guard AppSettings.shared.routeDiagnosticsUploadEnabled else { return }
        Task.detached { await uploadIfNeeded(trace) }
    }

    /// Auto-upload: toggle-gated at the call site, hash-throttled here, so
    /// replaying the same route never sends the same trace twice.
    static func uploadIfNeeded(_ trace: RouteTrace) async {
        guard UserDefaults.standard.string(forKey: lastUploadedHashKey) != trace.traceID else { return }
        if await send(trace) {
            UserDefaults.standard.set(trace.traceID, forKey: lastUploadedHashKey)
        }
    }

    /// Manual send from Settings (the owner's explicit tap): sends the
    /// stored trace even if it was already auto-uploaded.
    @discardableResult
    static func sendStoredTraceNow() async -> Bool {
        guard let trace = RouteTraceStore.load() else { return false }
        let sent = await send(trace)
        if sent {
            UserDefaults.standard.set(trace.traceID, forKey: lastUploadedHashKey)
        }
        return sent
    }

    /// The one upload path: an authenticated feedback item on the owner's
    /// own backend, type "bug", the anonymized trace JSON as the body.
    private static func send(_ trace: RouteTrace) async -> Bool {
        do {
            try await FeedbackAPI.submitFeedback(
                type: .bug,
                title: "Route diagnostics \(trace.traceID.prefix(8)) (build \(trace.appBuild))",
                description: trace.uploadJSON())
            Log.app.info("Route diagnostics uploaded: \(trace.traceID, privacy: .public)")
            return true
        } catch {
            Log.app.error("Route diagnostics upload failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
