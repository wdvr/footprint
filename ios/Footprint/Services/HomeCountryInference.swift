import Foundation
import Photos

/// Infers the user's home country from their geotagged photos, for when they
/// never answered the onboarding "Where is home?" question (owner spec
/// 2026-11-28). The rule, exactly as implemented:
///
/// 1. Count photos per country (exact per-photo dates where the photo
///    library provides them, see `samples(from:)`).
/// 2. THE MOVE RULE: look at the most recent `recentWindowMonths` (3) months
///    of photos. If that window holds at least `minimumRecentPhotos` (25)
///    photos and one country accounts for at least `recentDominanceShare`
///    (60%) of them, that country is home: a sustained recent cluster in one
///    place means the user lives there now, even if another country still
///    dominates the all-time count (people move).
/// 3. Otherwise home is the all-time mode: the country with the most photos
///    overall. Ties break toward the country with the most recent photo,
///    then by country code, so the result is deterministic.
/// 4. No dated photos at all: nil (no home known; playback flags every
///    country).
enum HomeCountryInference {

    /// One dated bundle of photos in one country: a single photo (count 1,
    /// its exact creation date) from the library adapter, or one photo
    /// cluster (its full count at its earliest known date) as the fallback
    /// when per-photo dates are unavailable.
    struct Sample: Equatable, Sendable {
        let countryCode: String
        let photoCount: Int
        let date: Date
    }

    static let recentWindowMonths = 3
    static let recentDominanceShare = 0.6
    static let minimumRecentPhotos = 25

    static func infer(samples: [Sample], now: Date, calendar: Calendar = .current) -> String? {
        let dated = samples.filter { $0.photoCount > 0 }
        guard !dated.isEmpty else { return nil }

        var totals: [String: Int] = [:]
        var mostRecent: [String: Date] = [:]
        for sample in dated {
            totals[sample.countryCode, default: 0] += sample.photoCount
            mostRecent[sample.countryCode] = max(mostRecent[sample.countryCode] ?? .distantPast, sample.date)
        }

        // The move rule: a dominant country in the recent window wins.
        let windowStart = calendar.date(byAdding: .month, value: -recentWindowMonths, to: now) ?? now
        var recent: [String: Int] = [:]
        var recentTotal = 0
        for sample in dated where sample.date >= windowStart && sample.date <= now {
            recent[sample.countryCode, default: 0] += sample.photoCount
            recentTotal += sample.photoCount
        }
        if recentTotal >= minimumRecentPhotos,
           let top = recent.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }),
           Double(top.value) / Double(recentTotal) >= recentDominanceShare {
            return top.key
        }

        // The all-time mode, with deterministic tie-breaks.
        return totals.max(by: { a, b in
            if a.value != b.value { return a.value < b.value }
            let da = mostRecent[a.key] ?? .distantPast
            let db = mostRecent[b.key] ?? .distantPast
            if da != db { return da < db }
            return a.key > b.key
        })?.key
    }

    // MARK: - Photo library adapter

    /// A photo cluster reduced to what the adapter needs, so it can be built
    /// on the main actor and consumed anywhere.
    struct ClusterInput: Equatable, Sendable {
        let countryCode: String
        let photoCount: Int
        let earliestDate: Date?
        let photoAssetIDs: [String]
    }

    static func clusterInputs(from clusters: [PhotoLocation]) -> [ClusterInput] {
        clusters.compactMap { cluster in
            guard let countryCode = cluster.countryCode else { return nil }
            return ClusterInput(countryCode: countryCode,
                                photoCount: cluster.photoCount,
                                earliestDate: cluster.earliestDate,
                                photoAssetIDs: cluster.photoAssetIDs)
        }
    }

    /// Dated samples for the inference: one per photo at its exact creation
    /// date when the library still has the asset; a cluster whose assets are
    /// all gone (or that never carried IDs) falls back to one sample of its
    /// full count at its earliest known date (distant past when even that is
    /// unknown, so it counts toward the all-time total but never toward the
    /// recent window).
    static func samples(from inputs: [ClusterInput]) -> [Sample] {
        inputs.flatMap { input -> [Sample] in
            var assetDates: [Date] = []
            if !input.photoAssetIDs.isEmpty {
                PHAsset.fetchAssets(withLocalIdentifiers: input.photoAssetIDs, options: nil)
                    .enumerateObjects { asset, _, _ in
                        if let date = asset.creationDate { assetDates.append(date) }
                    }
            }
            if !assetDates.isEmpty {
                return assetDates.map { Sample(countryCode: input.countryCode, photoCount: 1, date: $0) }
            }
            return [Sample(countryCode: input.countryCode,
                           photoCount: input.photoCount,
                           date: input.earliestDate ?? .distantPast)]
        }
    }
}
