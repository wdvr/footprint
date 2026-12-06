import Foundation
import SwiftData

/// Visits derived from a Timeline export: boundary levels plus gazetteer cities.
struct TimelineImportAnalysis: Sendable, Equatable {
    var visits: [DetectedVisit] = []
    var cityVisits: [DetectedCityVisit] = []

    var isEmpty: Bool { visits.isEmpty && cityVisits.isEmpty }
}

/// A place the import would add, listed on the review screen.
struct TimelineImportCandidate: Identifiable, Hashable, Sendable {
    enum Category: Int, CaseIterable, Sendable, Comparable {
        case country, region, county, city

        static func < (lhs: Category, rhs: Category) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let category: Category
    let regionType: String
    let regionCode: String
    let name: String
    let countryCode: String
    let firstVisit: Date
    let visitCount: Int
    /// Only ever passed through (a layover or drive-through): imported as transit (§2.5).
    let isTransitOnly: Bool
    /// Keys of the country and region holding this place; unticking either drops it too.
    var parentIds: [String] = []

    var id: String { TimelineImporter.key(regionType, regionCode) }

    func isIncluded(excluding excluded: Set<String>) -> Bool {
        !excluded.contains(id) && !parentIds.contains(where: excluded.contains)
    }
}

/// What the review screen shows before anything is written.
struct TimelineImportPreview: Sendable {
    var format: GoogleTimelineFormat
    var firstDate: Date?
    var lastDate: Date?
    var analysis: TimelineImportAnalysis
    /// Places not in the user's footprint yet.
    var candidates: [TimelineImportCandidate]
    /// Places already visited whose dates and visit counts the import extends.
    var alreadyVisitedCount: Int
    var skippedEntries: Int
    var failedFiles: Int
}

struct TimelineImportSummary: Sendable, Equatable {
    var placesAdded = 0
    var citiesAdded = 0
    var visitsImported = 0
}

/// Google Maps Timeline import (#107). Everything runs on device: the export is parsed in memory,
/// matched against the bundled boundaries and city gazetteer, and only the derived visits are
/// written. Raw points are never stored and never leave the device; places sync as keys + dates.
enum TimelineImporter {
    static let lastImportDefaultsKey = "lastTimelineImport"
    static let excludedCitiesDefaultsKey = "timelineImport.excludedCityIds"

    /// Cities the user left out of a Timeline import; imported stays never re-derive them.
    static func excludedCityIds(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: excludedCitiesDefaultsKey) ?? [])
    }

    static func key(_ regionType: String, _ regionCode: String) -> String { regionType + ":" + regionCode }

    // MARK: - Analysis (off the main actor)

    /// Live-tracking thresholds, minus the hold-back that waits for evidence an import never gets.
    static let detectionConfig: VisitDetectionConfig = {
        var config = VisitDetectionConfig.default
        config.holdsBackOpenArrivals = false
        return config
    }()

    /// Derives visits with the same detector, thresholds and city rules as live tracking. History
    /// is analyzed per stretch of continuous data: a silence longer than `maxLayover` (missing
    /// months, Timeline paused) separates two trips even when both sides are at the same place.
    static func analyze(
        _ samples: [EvidenceSample],
        resolve: @escaping VisitDetector.Resolver,
        cityMatcher: CityMatcher?,
        config: VisitDetectionConfig = detectionConfig,
        calendar: Calendar = .current
    ) -> TimelineImportAnalysis {
        let memo = MemoizedResolver(resolve)
        var result = TimelineImportAnalysis()
        for stretch in stretches(samples.sorted { $0.timestamp < $1.timestamp }, maxGap: config.maxLayover) {
            result.visits += VisitDetector.analyze(stretch, resolve: memo.resolve, config: config, calendar: calendar).visits
            if let cityMatcher {
                result.cityVisits += CityVisitDetector.detect(
                    stretch, matcher: cityMatcher, resolve: memo.resolve, config: config, calendar: calendar
                )
            }
        }
        return result
    }

    static func stretches(_ sorted: [EvidenceSample], maxGap: TimeInterval) -> [[EvidenceSample]] {
        var stretches: [[EvidenceSample]] = []
        for sample in sorted {
            if let last = stretches.last?.last, sample.timestamp.timeIntervalSince(last.timestamp) <= maxGap {
                stretches[stretches.count - 1].append(sample)
            } else {
                stretches.append([sample])
            }
        }
        return stretches
    }

    /// Timeline exports repeat the same snapped place coordinates (home, work) thousands of times.
    private final class MemoizedResolver {
        private struct Coordinate: Hashable { let latitude: Double, longitude: Double }
        private let base: VisitDetector.Resolver
        private var cache: [Coordinate: PlaceKey?] = [:]

        init(_ base: @escaping VisitDetector.Resolver) { self.base = base }

        func resolve(_ latitude: Double, _ longitude: Double) -> PlaceKey? {
            let coordinate = Coordinate(latitude: latitude, longitude: longitude)
            if let cached = cache[coordinate] { return cached }
            let key = base(latitude, longitude)
            cache[coordinate] = key
            return key
        }
    }

    // MARK: - Review

    struct PlaceRef: Hashable {
        let category: TimelineImportCandidate.Category
        let regionType: String
        let regionCode: String
        let name: String
        let countryCode: String
        var subdivisionCode: String? = nil

        var id: String { TimelineImporter.key(regionType, regionCode) }

        var parentIds: [String] {
            TimelineImporter.parentIds(category == .country ? nil : countryCode,
                                       subdivision: category == .region ? nil : subdivisionCode)
        }
    }

    /// Keys of the country and (when its regions are tracked) the region holding a place.
    static func parentIds(_ countryCode: String?, subdivision: String?) -> [String] {
        guard let countryCode else { return [] }
        var ids = [key(VisitedPlace.RegionType.country.rawValue, countryCode)]
        if let subdivision, let type = GeographicData.regionType(for: countryCode) {
            ids.append(key(type.rawValue, subdivision))
        }
        return ids
    }

    /// The `VisitedPlace` a detected visit lands on, or nil where the pipeline would skip it.
    static func place(for visit: DetectedVisit) -> PlaceRef? {
        switch visit.level {
        case .country:
            guard let country = GeographicData.countries.first(where: { $0.id == visit.countryCode }) else { return nil }
            return PlaceRef(category: .country, regionType: VisitedPlace.RegionType.country.rawValue,
                            regionCode: country.id, name: country.name, countryCode: country.id)
        case .subdivision:
            guard let code = visit.subdivisionCode,
                  let type = GeographicData.regionType(for: visit.countryCode),
                  let state = GeographicData.states(for: visit.countryCode).first(where: { $0.id == code })
            else { return nil }
            return PlaceRef(category: .region, regionType: type.rawValue, regionCode: code,
                            name: state.name, countryCode: visit.countryCode)
        case .county:
            guard let fips = visit.countyFips, let county = CountyIndex.shared?.counties[fips] else { return nil }
            return PlaceRef(category: .county, regionType: VisitedPlace.RegionType.usCounty.rawValue,
                            regionCode: fips, name: county.name, countryCode: visit.countryCode,
                            subdivisionCode: visit.subdivisionCode)
        }
    }

    static func place(for visit: DetectedCityVisit, gazetteer: CityGazetteer?) -> PlaceRef? {
        guard let city = gazetteer?.city(id: visit.cityId) else { return nil }
        return PlaceRef(category: .city, regionType: VisitedPlace.RegionType.city.rawValue,
                        regionCode: city.id, name: city.name, countryCode: visit.countryCode,
                        subdivisionCode: visit.subdivisionCode)
    }

    /// Splits the derived places into new ones (to review) and ones already visited (merged).
    /// Places the user removed only come back for visits after the removal, as with live tracking.
    @MainActor
    static func candidates(
        for analysis: TimelineImportAnalysis,
        gazetteer: CityGazetteer?,
        in context: ModelContext
    ) -> (candidates: [TimelineImportCandidate], alreadyVisited: Int) {
        var stays: [PlaceRef: [(arrivedAt: Date, kind: DetectedVisitKind)]] = [:]
        for visit in analysis.visits {
            guard let ref = place(for: visit) else { continue }
            stays[ref, default: []].append((visit.arrivedAt, visit.kind))
        }
        for visit in analysis.cityVisits {
            guard let ref = place(for: visit, gazetteer: gazetteer) else { continue }
            stays[ref, default: []].append((visit.arrivedAt, visit.kind))
        }

        let existing = (try? context.fetch(FetchDescriptor<VisitedPlace>())) ?? []
        let byKey = Dictionary(grouping: existing) { key($0.regionType, $0.regionCode) }
        var candidates: [TimelineImportCandidate] = []
        var alreadyVisited = 0
        for (ref, visits) in stays {
            let rows = byKey[key(ref.regionType, ref.regionCode)] ?? []
            if rows.contains(where: { !$0.isDeleted && $0.isVisited }) {
                alreadyVisited += 1
                continue
            }
            if !rows.contains(where: { !$0.isDeleted && $0.isBucketList }),
               let removedAt = rows.filter(\.isDeleted).map(\.lastModifiedAt).max(),
               !visits.contains(where: { $0.arrivedAt > removedAt }) {
                continue
            }
            let full = visits.filter { $0.kind == .visited }
            candidates.append(TimelineImportCandidate(
                category: ref.category, regionType: ref.regionType, regionCode: ref.regionCode,
                name: ref.name, countryCode: ref.countryCode,
                firstVisit: (full.isEmpty ? visits : full).map { $0.arrivedAt }.min() ?? Date(),
                visitCount: visits.count, isTransitOnly: full.isEmpty, parentIds: ref.parentIds
            ))
        }
        candidates.sort { ($0.category, $0.name) < ($1.category, $1.name) }
        return (candidates, alreadyVisited)
    }

    /// Drops the visits behind places the user unticked. Unticking a country or region also drops
    /// everything inside it, so no city is added under a country the user left out.
    static func filter(
        _ analysis: TimelineImportAnalysis,
        excluding excluded: Set<String>,
        gazetteer: CityGazetteer?
    ) -> TimelineImportAnalysis {
        guard !excluded.isEmpty else { return analysis }
        func isIncluded(_ ref: PlaceRef?, country: String, subdivision: String?) -> Bool {
            !parentIds(country, subdivision: subdivision).contains(where: excluded.contains)
                && !(ref.map { excluded.contains($0.id) } ?? false)
        }
        var result = analysis
        result.visits = analysis.visits.filter { visit in
            let ref = place(for: visit)
            return isIncluded(ref, country: visit.countryCode, subdivision: visit.level == .country ? nil : visit.subdivisionCode)
        }
        result.cityVisits = analysis.cityVisits.filter { visit in
            isIncluded(place(for: visit, gazetteer: gazetteer), country: visit.countryCode, subdivision: visit.subdivisionCode)
        }
        return result
    }

    // MARK: - Commit

    /// `excludedCities`: cities the user unticked while keeping the country around them. They are
    /// remembered on this device only, so `CityVisitBackfill` does not re-derive them from the
    /// imported country and region stays. Nothing is deleted or synced; a stay imported with the
    /// city ticked, or tracked live, still counts.
    @MainActor
    @discardableResult
    static func commit(
        _ analysis: TimelineImportAnalysis,
        excludedCities: [TimelineImportCandidate] = [],
        pipeline: VisitPipeline = .shared,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> TimelineImportSummary {
        // Never cleared by a later import: that one records its own city stays directly, and the
        // backfill must still not turn the stays left out here into city visits.
        let excluded = excludedCityIds(defaults)
            .union(excludedCities.filter { $0.category == .city }.map(\.regionCode))
        defaults.set(excluded.sorted(), forKey: excludedCitiesDefaultsKey)
        let result = pipeline.importVisits(analysis.visits, cityVisits: analysis.cityVisits, now: now)
        defaults.set(now, forKey: lastImportDefaultsKey)
        return TimelineImportSummary(
            placesAdded: result.places.count,
            citiesAdded: result.cityIds.count,
            visitsImported: analysis.visits.count + analysis.cityVisits.count
        )
    }
}
