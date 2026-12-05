//
//  AppSettings.swift
//  Footprint
//
//  User preferences and app settings
//

import Foundation

/// Manages user preferences and app settings
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    // MARK: - Keys

    private enum Keys {
        static let trackingGranularity = "trackingGranularity"
        static let countryTrackingMode = "countryTrackingMode"
        static let stateTrackingCountries = "stateTrackingCountries"
        static let countiesEnabled = "countiesEnabled"
        static let citiesEnabled = CityLayer.enabledDefaultsKey
        static let playbackTrailMode = "playbackTrailMode"
        static let routeDiagnosticsUploadEnabled = "routeDiagnosticsUploadEnabled"
        static let homeCountryCode = "homeCountryCode"
    }

    // MARK: - Home Country

    /// The home country the user picked in onboarding or Settings (ISO
    /// alpha-2). Nil = never answered; the effective home then falls back to
    /// the photo inference (`resolvedHomeCountryCode`).
    var homeCountryCode: String? = UserDefaults.standard.string(forKey: Keys.homeCountryCode) {
        didSet {
            if let homeCountryCode {
                defaults.set(homeCountryCode, forKey: Keys.homeCountryCode)
            } else {
                defaults.removeObject(forKey: Keys.homeCountryCode)
            }
        }
    }

    /// The home country in effect: the user's own answer when they gave one,
    /// otherwise the country inferred from their photo clusters
    /// (`HomeCountryInference`). Nil when neither knows. Async because the
    /// inference reads photo dates from the library; the fetch and the tally
    /// run off the main actor.
    func resolvedHomeCountryCode() async -> String? {
        if let homeCountryCode { return homeCountryCode }
        let inputs = HomeCountryInference.clusterInputs(from: PhotoLocationStore.shared.load())
        return await Task.detached {
            HomeCountryInference.infer(samples: HomeCountryInference.samples(from: inputs), now: Date())
        }.value
    }

    // MARK: - US Counties

    /// Opt-in completionist layer: record and show US counties. Off by default.
    var countiesEnabled: Bool = UserDefaults.standard.bool(forKey: Keys.countiesEnabled) {
        didSet { defaults.set(countiesEnabled, forKey: Keys.countiesEnabled) }
    }

    /// `countiesEnabled` for code off the main actor (visit pipeline resolver, photo import).
    nonisolated static var isCountiesEnabled: Bool {
        UserDefaults.standard.bool(forKey: Keys.countiesEnabled)
    }

    // MARK: - Cities

    /// City layer: record and show gazetteer cities (map Cities layer, Cities
    /// collection, city medals). On by default; shares its defaults key with the
    /// visit pipeline's `CityLayer` gate, so this is the switch that gate reads.
    var citiesEnabled: Bool = UserDefaults.standard.object(forKey: Keys.citiesEnabled) as? Bool ?? true {
        didSet { defaults.set(citiesEnabled, forKey: Keys.citiesEnabled) }
    }

    /// `citiesEnabled` for code off the main actor.
    nonisolated static var isCitiesEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.citiesEnabled) as? Bool ?? true
    }

    // MARK: - Route Diagnostics

    /// Route diagnostics upload (Track B, Dec 2026): when ON, the
    /// anonymized playback-route trace (stop dates and their sources, the
    /// photo clusters or cities behind each stop, coordinates rounded to
    /// ~110 m, photo identifiers hashed) is sent to the Footprint backend
    /// as a feedback item after playback is prepared, so a wrong route leg
    /// can be traced to the record behind it. OFF by default for everyone;
    /// the trace itself is always kept on device only. See
    /// `RouteDiagnostics` for exactly what leaves the phone.
    var routeDiagnosticsUploadEnabled: Bool = UserDefaults.standard.bool(forKey: Keys.routeDiagnosticsUploadEnabled) {
        didSet { defaults.set(routeDiagnosticsUploadEnabled, forKey: Keys.routeDiagnosticsUploadEnabled) }
    }

    // MARK: - Country Tracking Mode

    /// Controls which countries use state/province-level tracking
    enum CountryTrackingMode: String, CaseIterable {
        case all = "all"         // Track states for all supported countries
        case none = "none"       // Country-only for all (visited country = all states filled)
        case custom = "custom"   // Pick specific countries for state-level tracking

        var displayName: String {
            switch self {
            case .all: return "All Countries"
            case .none: return "None"
            case .custom: return "Custom"
            }
        }

        var description: String {
            switch self {
            case .all: return "Track individual states/provinces for all supported countries"
            case .none: return "Track at country level only. Visiting a country fills all its regions on the map."
            case .custom: return "Choose which countries to track at state/province level"
            }
        }
    }

    /// How timeline playback draws the settled trail (FEATURE-REQUESTS item 4,
    /// the trail keep/fade choice; default keep, the owner's ruling).
    enum PlaybackTrailMode: String, CaseIterable {
        case keep, fade

        var displayName: String {
            switch self {
            case .keep: return "Keep full trail"
            case .fade: return "Fade older legs"
            }
        }

        var shortName: String {
            switch self {
            case .keep: return "Keep"
            case .fade: return "Fade"
            }
        }

        /// The default for new installs and unreadable stored values.
        static let defaultMode: PlaybackTrailMode = .keep
    }

    /// List of countries that support state-level tracking
    static let supportedStateCountries: [(code: String, name: String)] = [
        ("US", "United States"),
        ("CA", "Canada"),
        ("AU", "Australia"),
        ("MX", "Mexico"),
        ("BR", "Brazil"),
        ("DE", "Germany"),
        ("FR", "France"),
        ("ES", "Spain"),
        ("IT", "Italy"),
        ("NL", "Netherlands"),
        ("BE", "Belgium"),
        ("GB", "United Kingdom"),
        ("RU", "Russia"),
        ("AR", "Argentina"),
        ("JP", "Japan"),
        ("KR", "South Korea"),
        ("NO", "Norway"),
        ("TR", "Turkey"),
        ("SE", "Sweden"),
        ("CN", "China"),
        ("IN", "India"),
        ("ID", "Indonesia"),
        ("PL", "Poland"),
        ("CZ", "Czech Republic"),
    ]

    /// Current country tracking mode
    var countryTrackingMode: CountryTrackingMode {
        get {
            if let raw = defaults.string(forKey: Keys.countryTrackingMode),
               let value = CountryTrackingMode(rawValue: raw) {
                return value
            }
            // Migrate from old setting
            if let oldRaw = defaults.string(forKey: Keys.trackingGranularity) {
                if oldRaw == "country" { return .none }
                if oldRaw == "state" { return .all }
            }
            return .all  // Default to state-level tracking for all
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.countryTrackingMode)
            AnalyticsService.shared.trackGranularityChanged(
                granularity: newValue == .none ? .country : .state
            )
        }
    }

    /// Countries selected for state-level tracking in custom mode
    var stateTrackingCountries: Set<String> {
        get {
            if let array = defaults.stringArray(forKey: Keys.stateTrackingCountries) {
                return Set(array)
            }
            // Default: all supported countries
            return Set(Self.supportedStateCountries.map { $0.code })
        }
        set {
            defaults.set(Array(newValue).sorted(), forKey: Keys.stateTrackingCountries)
        }
    }

    // MARK: - Playback Trail

    /// How the playback trail is drawn: keep the full trail, or fade older
    /// legs. Absent or invalid stored values fall back to keep.
    var playbackTrailMode: PlaybackTrailMode = {
        guard let raw = UserDefaults.standard.string(forKey: Keys.playbackTrailMode),
              let mode = PlaybackTrailMode(rawValue: raw) else { return .defaultMode }
        return mode
    }() {
        didSet { defaults.set(playbackTrailMode.rawValue, forKey: Keys.playbackTrailMode) }
    }

    /// Whether to track states/provinces for a specific country
    func shouldTrackStates(for countryCode: String) -> Bool {
        // Only relevant for countries that support state tracking
        guard Self.supportedStateCountries.contains(where: { $0.code == countryCode }) else {
            return false
        }
        switch countryTrackingMode {
        case .all:
            return true
        case .none:
            return false
        case .custom:
            return stateTrackingCountries.contains(countryCode)
        }
    }

    private init() {}
}
