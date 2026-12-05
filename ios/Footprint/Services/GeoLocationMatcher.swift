import CoreLocation
import Foundation
import MapKit

/// Thread-safe storage for loaded boundary data
/// Uses a class with nonisolated(unsafe) to allow concurrent read access after initial load
private final class BoundaryStorage: @unchecked Sendable {
    static let shared = BoundaryStorage()

    /// Countries that have state/province GeoJSON data available
    static let countriesWithStates = ["US", "CA", "RU", "FR", "DE", "ES", "IT", "NL", "BE", "GB", "AR", "TR", "SE", "CN", "IN", "ID", "PL", "CZ"]

    // These are only written once during initialization, then read-only
    nonisolated(unsafe) private(set) var countryBoundaries: [GeoJSONParser.CountryBoundary] = []
    nonisolated(unsafe) private(set) var stateBoundariesByCountry: [String: [GeoJSONParser.StateBoundary]] = [:]
    nonisolated(unsafe) private(set) var isLoaded = false

    /// One renderer per boundary polygon, built once at load time. Creating an
    /// MKPolygonRenderer (and its CGPath) per point test was the dominant cost of
    /// matching: a single coordinate used to build hundreds of renderers.
    nonisolated(unsafe) private(set) var polygonRenderers: [ObjectIdentifier: MKPolygonRenderer] = [:]

    /// Memoized exact-match results on a ~22 m grid, so repeated matching of the
    /// same area (location samples cluster tightly) skips the polygon scan
    /// entirely. Guarded by `cacheLock`; cleared wholesale when it outgrows its cap.
    struct CachedMatch {
        let result: GeoLocationMatcher.MatchResult?
    }
    private var matchCache: [Int64: CachedMatch] = [:]
    private let cacheLock = NSLock()
    private static let matchCacheCap = 50_000
    /// Grid steps per degree for the match cache (~0.0002 degrees, about 22 m).
    private static let cacheStepsPerDegree = 5_000.0

    private let loadLock = NSLock()

    private init() {}

    /// Cache key for a coordinate's grid cell, or nil when out of range.
    func cacheKey(for coordinate: CLLocationCoordinate2D) -> Int64? {
        guard coordinate.latitude >= -90, coordinate.latitude <= 90,
              coordinate.longitude >= -180, coordinate.longitude <= 180 else { return nil }
        let latCell = Int64((coordinate.latitude + 90) * Self.cacheStepsPerDegree)
        let lonCell = Int64((coordinate.longitude + 180) * Self.cacheStepsPerDegree)
        return latCell * 2_000_000 + lonCell
    }

    func cachedMatch(forKey key: Int64) -> CachedMatch? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return matchCache[key]
    }

    func storeMatch(_ result: GeoLocationMatcher.MatchResult?, forKey key: Int64) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if matchCache.count >= Self.matchCacheCap { matchCache.removeAll() }
        matchCache[key] = CachedMatch(result: result)
    }

    /// The prebuilt renderer for a boundary polygon, if load built one.
    func renderer(for polygon: MKPolygon) -> MKPolygonRenderer? {
        polygonRenderers[ObjectIdentifier(polygon)]
    }

    /// Thread-safe boundary loading - only loads once
    func loadIfNeeded() {
        // Fast path: already loaded
        if isLoaded { return }

        // Slow path: acquire lock and load
        loadLock.lock()
        defer { loadLock.unlock() }

        // Double-check after acquiring lock
        if isLoaded { return }

        countryBoundaries = GeoJSONParser.parseCountries()

        // Load state boundaries for all countries that have them
        for countryCode in Self.countriesWithStates {
            let states = GeoJSONParser.parseStates(forCountry: countryCode)
            if !states.isEmpty {
                stateBoundariesByCountry[countryCode] = states
            }
        }

        // Prebuild one renderer per polygon (and touch its path) so no match
        // ever pays renderer/path construction. Load runs on whatever thread
        // first needs boundaries; app code preloads it off the main thread.
        var renderers: [ObjectIdentifier: MKPolygonRenderer] = [:]
        func collect(_ multiPolygon: MKMultiPolygon) {
            for polygon in multiPolygon.polygons {
                let renderer = MKPolygonRenderer(polygon: polygon)
                _ = renderer.path
                renderers[ObjectIdentifier(polygon)] = renderer
            }
        }
        for country in countryBoundaries { collect(country.overlay) }
        for states in stateBoundariesByCountry.values {
            for state in states { collect(state.overlay) }
        }
        polygonRenderers = renderers

        isLoaded = true

        let totalStates = stateBoundariesByCountry.values.reduce(0) { $0 + $1.count }
        let countryCount = countryBoundaries.count
        let stateCountryCount = stateBoundariesByCountry.count
        Log.geoMatcher.info("Loaded \(countryCount) countries, \(totalStates) states/provinces across \(stateCountryCount) countries")
    }
}

/// Utility for matching coordinates to countries/states using on-device GeoJSON boundaries.
/// Used as a fallback when reverse geocoding fails (e.g., for coastal locations).
@MainActor
final class GeoLocationMatcher {
    static let shared = GeoLocationMatcher()

    private init() {}

    /// Load boundary data (call once at startup or before first use)
    func loadBoundariesIfNeeded() {
        BoundaryStorage.shared.loadIfNeeded()
    }

    /// Loads boundary data from any thread. The cold parse builds every boundary
    /// polygon and renderer, which takes seconds: never let it land on the main
    /// thread. App startup and the photo import preload call this off-main.
    static nonisolated func preloadBoundaries() {
        BoundaryStorage.shared.loadIfNeeded()
    }

    /// Result of a location match
    struct MatchResult: Sendable {
        let countryCode: String
        let countryName: String
        let stateCode: String?
        let stateName: String?
    }

    /// Find which country (and optionally state) contains the given coordinate.
    /// This uses point-in-polygon testing against GeoJSON boundaries.
    /// - Parameter coordinate: The coordinate to match
    /// - Returns: MatchResult if found, nil if coordinate is not in any known boundary
    func matchCoordinate(_ coordinate: CLLocationCoordinate2D) -> MatchResult? {
        Self.matchCoordinateNonisolated(coordinate)
    }

    /// Nonisolated version for parallel processing
    static nonisolated func matchCoordinateNonisolated(_ coordinate: CLLocationCoordinate2D) -> MatchResult? {
        let storage = BoundaryStorage.shared
        storage.loadIfNeeded()

        // Memoized results: location evidence clusters in a small area, so most
        // lookups after the first in a grid cell are free.
        let cacheKey = storage.cacheKey(for: coordinate)
        if let cacheKey, let cached = storage.cachedMatch(forKey: cacheKey) {
            return cached.result
        }

        let result = matchCoordinateUncached(coordinate, storage: storage)
        if let cacheKey {
            storage.storeMatch(result, forKey: cacheKey)
        }
        return result
    }

    private static nonisolated func matchCoordinateUncached(
        _ coordinate: CLLocationCoordinate2D,
        storage: BoundaryStorage
    ) -> MatchResult? {
        let mapPoint = MKMapPoint(coordinate)

        // First, check countries
        for country in storage.countryBoundaries {
            if isPoint(mapPoint, inside: country.overlay) {
                // Found country, now check for state/province if available
                var stateCode: String?
                var stateName: String?

                if let stateBoundaries = storage.stateBoundariesByCountry[country.id] {
                    for state in stateBoundaries {
                        if isPoint(mapPoint, inside: state.overlay) {
                            stateCode = state.id
                            stateName = state.name
                            break
                        }
                    }
                }

                return MatchResult(
                    // Canonical: the outlines call Taiwan "CN-TW";
                    // every consumer downstream speaks "TW" (see
                    // CountryCode, Dec 1 2026).
                    countryCode: CountryCode.canonical(country.id),
                    countryName: country.name,
                    stateCode: stateCode,
                    stateName: stateName
                )
            }
        }

        return nil
    }

    /// Territories the app tracks separately from the country a geocoder reports for them.
    private nonisolated static let territoriesByGeocoderCountry: [String: String] = ["UA": "XS", "RU": "XS"]

    /// Replaces a geocoder country code with the app's own territory code when the
    /// coordinate lies inside that territory's boundary (e.g. Sevastopol → `XS`).
    static nonisolated func appCountryCode(forGeocoded code: String, at coordinate: CLLocationCoordinate2D) -> String {
        guard let territory = territoriesByGeocoderCountry[code] else { return code }
        let storage = BoundaryStorage.shared
        storage.loadIfNeeded()
        guard let boundary = storage.countryBoundaries.first(where: { $0.id == territory }),
              isPoint(MKMapPoint(coordinate), inside: boundary.overlay)
        else { return code }
        return territory
    }

    /// Whether a bounding rect is selective enough to reject points with.
    /// Antimeridian-crossing boundaries (Russia, Fiji, Aleutians) get rects that
    /// span much of the world; for those, skipping the rect check keeps the
    /// renderer's verdict authoritative, exactly as before this optimization.
    private static nonisolated func isSelective(_ rect: MKMapRect) -> Bool {
        rect.size.width < MKMapSize.world.width / 2
    }

    /// Check if a point is inside a multi-polygon. The bounding-rect test rejects
    /// almost every boundary arithmetically; the path test only runs for the one
    /// or two boundaries whose rect actually contains the point.
    private static nonisolated func isPoint(_ point: MKMapPoint, inside multiPolygon: MKMultiPolygon) -> Bool {
        let rect = multiPolygon.boundingMapRect
        if isSelective(rect), !rect.contains(point) { return false }
        for polygon in multiPolygon.polygons {
            if isPoint(point, insidePolygon: polygon) {
                return true
            }
        }
        return false
    }

    /// Check if a point is inside a polygon using the prebuilt renderer's path
    private static nonisolated func isPoint(_ point: MKMapPoint, insidePolygon polygon: MKPolygon) -> Bool {
        let rect = polygon.boundingMapRect
        if isSelective(rect), !rect.contains(point) { return false }
        let renderer = BoundaryStorage.shared.renderer(for: polygon) ?? MKPolygonRenderer(polygon: polygon)
        let mapPoint = renderer.point(for: point)
        return renderer.path?.contains(mapPoint) ?? false
    }

    /// Find country with a tolerance buffer (useful for coastal locations).
    /// If the exact coordinate is not in any country, try nearby points.
    /// - Parameters:
    ///   - coordinate: The coordinate to match
    ///   - toleranceMeters: Distance in meters to search around the point
    /// - Returns: MatchResult if found within tolerance, nil otherwise
    func matchCoordinateWithTolerance(
        _ coordinate: CLLocationCoordinate2D,
        toleranceMeters: Double = 500
    ) -> MatchResult? {
        Self.matchCoordinateWithToleranceNonisolated(coordinate, toleranceMeters: toleranceMeters)
    }

    /// Nonisolated version for parallel processing - can be called from any thread
    static nonisolated func matchCoordinateWithToleranceNonisolated(
        _ coordinate: CLLocationCoordinate2D,
        toleranceMeters: Double = 500
    ) -> MatchResult? {
        // First try exact match
        if let result = matchCoordinateNonisolated(coordinate) {
            return result
        }

        // Try nearby points (N, S, E, W) at the tolerance distance
        let metersPerDegreeLatitude = 111_320.0
        let metersPerDegreeLongitude = metersPerDegreeLatitude * cos(coordinate.latitude * .pi / 180)

        let latOffset = toleranceMeters / metersPerDegreeLatitude
        let lonOffset = toleranceMeters / metersPerDegreeLongitude

        let nearbyOffsets: [(Double, Double)] = [
            (latOffset, 0),      // North
            (-latOffset, 0),     // South
            (0, lonOffset),      // East
            (0, -lonOffset),     // West
            (latOffset, lonOffset),    // NE
            (latOffset, -lonOffset),   // NW
            (-latOffset, lonOffset),   // SE
            (-latOffset, -lonOffset),  // SW
        ]

        for (latOff, lonOff) in nearbyOffsets {
            let nearbyCoord = CLLocationCoordinate2D(
                latitude: coordinate.latitude + latOff,
                longitude: coordinate.longitude + lonOff
            )
            if let result = matchCoordinateNonisolated(nearbyCoord) {
                return result
            }
        }

        return nil
    }
}
