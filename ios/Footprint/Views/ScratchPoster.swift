import CoreGraphics
import Foundation

/// Paper sizes for the printable scratch-map poster, always landscape.
enum ScratchPosterSize: String, CaseIterable, Identifiable, Sendable {
    case a3, a2, a1, cm50x70, in18x24, in24x36

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .a3: "A3"
        case .a2: "A2"
        case .a1: "A1"
        case .cm50x70: "50 × 70 cm"
        case .in18x24: "18 × 24 in"
        case .in24x36: "24 × 36 in"
        }
    }

    /// Long side by short side, in millimetres.
    var millimetres: (long: Double, short: Double) {
        switch self {
        case .a3: (420, 297)
        case .a2: (594, 420)
        case .a1: (841, 594)
        case .cm50x70: (700, 500)
        case .in18x24: (609.6, 457.2)
        case .in24x36: (914.4, 609.6)
        }
    }

    /// Landscape page size in PDF points (1/72 in).
    var pointSize: CGSize {
        let mm = millimetres
        return CGSize(width: (mm.long / 25.4 * 72).rounded(), height: (mm.short / 25.4 * 72).rounded())
    }

    /// Largest PNG export, in pixels; beyond this phones run out of memory.
    static let maxPixels = 36_000_000.0

    /// Pixel size and the resolution it gives: 300 dpi when that fits under `maxPixels`.
    var printImage: (size: CGSize, dpi: Int) {
        let mm = millimetres
        let inches = (long: mm.long / 25.4, short: mm.short / 25.4)
        let dpi = min(300, (Self.maxPixels / (inches.long * inches.short)).squareRoot().rounded(.down))
        return (CGSize(width: (inches.long * dpi).rounded(), height: (inches.short * dpi).rounded()), Int(dpi))
    }
}

/// Foil and ink colours, as RGB components so the renderer can run off the main actor.
enum ScratchPosterTheme: String, CaseIterable, Identifiable, Sendable {
    case gold, silver, copper, roseGold

    typealias RGB = (r: Double, g: Double, b: Double)

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gold: "Gold"
        case .silver: "Silver"
        case .copper: "Copper"
        case .roseGold: "Rose Gold"
        }
    }

    /// Light, mid and dark foil tones for the unscratched land.
    var foil: (light: RGB, mid: RGB, dark: RGB) {
        switch self {
        case .gold: ((0.98, 0.90, 0.62), (0.85, 0.70, 0.36), (0.62, 0.47, 0.20))
        case .silver: ((0.95, 0.96, 0.97), (0.76, 0.78, 0.80), (0.52, 0.54, 0.58))
        case .copper: ((0.97, 0.76, 0.60), (0.80, 0.50, 0.32), (0.55, 0.30, 0.17))
        case .roseGold: ((0.99, 0.85, 0.80), (0.88, 0.63, 0.58), (0.66, 0.42, 0.40))
        }
    }

    var ocean: RGB {
        switch self {
        case .gold: (0.07, 0.13, 0.25)
        case .silver: (0.10, 0.12, 0.15)
        case .copper: (0.06, 0.18, 0.17)
        case .roseGold: (0.18, 0.10, 0.20)
        }
    }

    /// Page around the map.
    var frame: RGB {
        switch self {
        case .gold: (0.04, 0.08, 0.16)
        case .silver: (0.06, 0.07, 0.09)
        case .copper: (0.03, 0.11, 0.10)
        case .roseGold: (0.11, 0.06, 0.12)
        }
    }

    /// Colours revealed under the foil: saturated, and clear of every foil tone.
    static let revealPalette: [RGB] = [
        (0.94, 0.33, 0.36), (0.10, 0.68, 0.64), (0.25, 0.45, 0.90), (0.40, 0.75, 0.30),
        (0.85, 0.30, 0.62), (0.55, 0.40, 0.85), (0.20, 0.78, 0.85), (0.75, 0.15, 0.25),
    ]

    /// Stable per-place colour, so a reprint looks the same.
    static func revealColor(for code: String) -> RGB {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in code.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return revealPalette[Int(hash % UInt64(revealPalette.count))]
    }
}

/// What a poster shows: the whole world, or one country drawn large with its
/// states/provinces as the scratch-off regions.
enum ScratchPosterScope: Sendable, Equatable {
    case world
    case country(String)

    /// Stable identifier for pickers and render keys.
    var key: String {
        switch self {
        case .world: "world"
        case .country(let code): "country-\(code)"
        }
    }

    static func fromKey(_ key: String) -> ScratchPosterScope {
        key.hasPrefix("country-") ? .country(String(key.dropFirst("country-".count))) : .world
    }

    /// A country a country poster can draw.
    struct PosterCountry: Sendable, Equatable, Identifiable {
        let code: String
        let name: String
        var id: String { code }
    }

    /// Countries a country poster can draw: the app tracks their subdivisions
    /// (GeographicData) and boundary polygons are bundled. AU, MX, BR and DE are tracked
    /// but have no bundled boundaries yet; they join this list automatically once a
    /// `XX_states.geojson` lands in the bundle.
    static var posterCountries: [PosterCountry] {
        GeographicData.countries
            .filter { GeographicData.regionType(for: $0.id) != nil && GeoJSONParser.hasStateBoundaries(forCountry: $0.id) }
            .map { PosterCountry(code: $0.id, name: $0.name) }
            .sorted { $0.name < $1.name }
    }

    /// Plural name for a country's first-level subdivisions, as printed on its poster.
    static func subdivisionLabel(for countryCode: String) -> String {
        switch countryCode {
        case "CA", "AR", "NL", "BE", "ES", "KR", "TR", "CN", "ID": "provinces"
        case "FR", "IT", "CZ": "regions"
        case "JP": "prefectures"
        case "NO", "SE": "counties"
        case "PL": "voivodeships"
        case "GB": "council areas"
        case "RU": "federal subjects"
        default: "states"
        }
    }
}

/// Robinson projection, the classic wall-map look. Output is in units where the equator spans
/// `-π * 0.8487 ... π * 0.8487` and the poles sit at `±1.3523`; y grows north.
enum RobinsonProjection {
    private static let x: [Double] = [1.0000, 0.9986, 0.9954, 0.9900, 0.9822, 0.9730, 0.9600, 0.9427, 0.9216, 0.8962,
                                      0.8679, 0.8350, 0.7986, 0.7597, 0.7186, 0.6732, 0.6213, 0.5722, 0.5322]
    private static let y: [Double] = [0.0000, 0.0620, 0.1240, 0.1860, 0.2480, 0.3100, 0.3720, 0.4340, 0.4958, 0.5571,
                                      0.6176, 0.6769, 0.7346, 0.7903, 0.8435, 0.8936, 0.9394, 0.9761, 1.0000]

    static func project(latitude: Double, longitude: Double) -> CGPoint {
        let lat = min(90, max(-90, latitude))
        let position = abs(lat) / 5
        let i = min(Int(position), 17)
        let f = position - Double(i)
        let px = x[i] + (x[i + 1] - x[i]) * f
        let py = y[i] + (y[i + 1] - y[i]) * f
        let lon = min(180, max(-180, longitude)) * .pi / 180
        return CGPoint(x: 0.8487 * px * lon, y: 1.3523 * py * (lat < 0 ? -1 : 1))
    }
}

/// Where the map sits on the page and how coordinates land on it. Shared by the renderer and tests.
struct ScratchPosterLayout: Sendable {
    let pageSize: CGSize
    let latitudeRange: ClosedRange<Double>
    let mapRect: CGRect
    let titleRect: CGRect
    let footerRect: CGRect
    /// Robinson-projected bounds a single-country poster fits into `mapRect`; nil on a
    /// world poster, where the map is the whole world.
    let fitBounds: CGRect?
    /// Parts of a country poster drawn away from their true projected position
    /// (Alaska and Hawaii on the United States poster). Empty on every other layout.
    let insets: [Inset]

    init(pageSize: CGSize, includeAntarctica: Bool = false) {
        self.pageSize = pageSize
        fitBounds = nil
        insets = []
        latitudeRange = (includeAntarctica ? -86 : -58)...84
        let margin = pageSize.width * 0.035
        titleRect = CGRect(x: margin, y: margin, width: pageSize.width - 2 * margin, height: pageSize.height * 0.11)
        footerRect = CGRect(x: margin, y: pageSize.height - margin - pageSize.height * 0.10,
                            width: pageSize.width - 2 * margin, height: pageSize.height * 0.10)
        let available = CGRect(x: margin, y: titleRect.maxY + margin * 0.3, width: pageSize.width - 2 * margin,
                               height: footerRect.minY - titleRect.maxY - margin * 0.6)
        let top = RobinsonProjection.project(latitude: latitudeRange.upperBound, longitude: 0).y
        let bottom = RobinsonProjection.project(latitude: latitudeRange.lowerBound, longitude: 0).y
        let worldWidth = 2 * RobinsonProjection.project(latitude: 0, longitude: 180).x
        let aspect = worldWidth / (top - bottom)
        let width = min(available.width, available.height * aspect)
        let height = width / aspect
        mapRect = CGRect(x: available.midX - width / 2, y: available.midY - height / 2, width: width, height: height)
    }

    /// A single-country layout: the country's shapes, projected with the same Robinson
    /// projection, fitted into the map area instead of the whole world.
    init(pageSize: CGSize, projectedBounds bounds: CGRect, insets: [Inset] = []) {
        self.pageSize = pageSize
        self.insets = insets
        latitudeRange = -90...90
        var bounds = bounds
        bounds = bounds.insetBy(dx: -max(bounds.width * 0.03, 0.005), dy: -max(bounds.height * 0.03, 0.005))
        fitBounds = bounds
        let margin = pageSize.width * 0.035
        titleRect = CGRect(x: margin, y: margin, width: pageSize.width - 2 * margin, height: pageSize.height * 0.11)
        footerRect = CGRect(x: margin, y: pageSize.height - margin - pageSize.height * 0.10,
                            width: pageSize.width - 2 * margin, height: pageSize.height * 0.10)
        let available = CGRect(x: margin, y: titleRect.maxY + margin * 0.3, width: pageSize.width - 2 * margin,
                               height: footerRect.minY - titleRect.maxY - margin * 0.6)
        let aspect = bounds.width / bounds.height
        let width = min(available.width, available.height * aspect)
        let height = width / aspect
        mapRect = CGRect(x: available.midX - width / 2, y: available.midY - height / 2, width: width, height: height)
    }

    func point(latitude: Double, longitude: Double) -> CGPoint {
        if let fitBounds {
            var projected = RobinsonProjection.project(latitude: latitude, longitude: longitude)
            for inset in insets where inset.contains(latitude: latitude, longitude: longitude) {
                // Part of the source data wraps the region past the antimeridian
                // (the far Aleutians at +179° in the world boundaries); project
                // those points from the other side so they join the rest of the
                // region inside its inset.
                if inset.wrapsAntimeridian, longitude > 170 {
                    projected = RobinsonProjection.project(latitude: latitude, longitude: longitude - 360)
                }
                projected = inset.warp(projected)
                break
            }
            return CGPoint(x: mapRect.minX + (projected.x - fitBounds.minX) / fitBounds.width * mapRect.width,
                           y: mapRect.minY + (fitBounds.maxY - projected.y) / fitBounds.height * mapRect.height)
        }
        let p = RobinsonProjection.project(latitude: latitude, longitude: longitude)
        let top = RobinsonProjection.project(latitude: latitudeRange.upperBound, longitude: 0).y
        let bottom = RobinsonProjection.project(latitude: latitudeRange.lowerBound, longitude: 0).y
        let halfWidth = RobinsonProjection.project(latitude: 0, longitude: 180).x
        return CGPoint(x: mapRect.minX + (p.x + halfWidth) / (2 * halfWidth) * mapRect.width,
                       y: mapRect.minY + (top - p.y) / (top - bottom) * mapRect.height)
    }

    /// A part of the map drawn away from its true projected position: points
    /// inside a geographic region are scaled and translated in projected space
    /// before the layout's fit is applied.
    struct Inset: Sendable {
        let latitudeRange: ClosedRange<Double>
        let longitudeRange: ClosedRange<Double>
        /// The region's source data wraps part of it past the antimeridian
        /// (the far Aleutians appear at +179° in the world boundaries): points
        /// there match too, and are projected from 181° west instead.
        let wrapsAntimeridian: Bool
        /// The region's Robinson-projected bounds at its true position.
        let sourceBounds: CGRect
        /// How much the region shrinks (or grows) inside its inset.
        let scale: CGFloat
        /// Where the source bounds' min corner lands, in projected space.
        let targetOrigin: CGPoint

        func contains(latitude: Double, longitude: Double) -> Bool {
            latitudeRange.contains(latitude)
                && (longitudeRange.contains(longitude) || (wrapsAntimeridian && longitude > 170))
        }

        func warp(_ projected: CGPoint) -> CGPoint {
            CGPoint(x: targetOrigin.x + (projected.x - sourceBounds.minX) * scale,
                    y: targetOrigin.y + (projected.y - sourceBounds.minY) * scale)
        }

        /// The region's bounds once warped, in projected space.
        var warpedBounds: CGRect {
            CGRect(origin: targetOrigin,
                   size: CGSize(width: sourceBounds.width * scale, height: sourceBounds.height * scale))
        }
    }

    /// The conventional United States poster composition: the mainland fitted
    /// large and centred, Alaska shrunk to about a third of its true scale in
    /// an inset at the lower left, Hawaii at its true relative scale beside
    /// it. At their true positions Alaska spans the top of the page, Hawaii
    /// shrinks to a speck and the mainland is squeezed into a corner, which
    /// is not how a United States poster is drawn. The arguments are the
    /// Robinson-projected bounds of the three parts.
    static func unitedStates(pageSize: CGSize, mainland: CGRect, alaska: CGRect, hawaii: CGRect) -> ScratchPosterLayout {
        let alaskaScale: CGFloat = 0.35
        let gap = mainland.width * 0.03
        let bandHeight = max(alaska.height * alaskaScale, hawaii.height)
        let bandBottom = mainland.minY - gap - bandHeight
        // The compass rose sits in the map's lower-left corner (a tenth of the
        // way across, a fifth up from the bottom); Alaska's inset starts east
        // of it.
        let alaskaOrigin = CGPoint(x: mainland.minX + mainland.width * 0.14, y: bandBottom)
        let hawaiiOrigin = CGPoint(x: alaskaOrigin.x + alaska.width * alaskaScale + gap, y: bandBottom)
        let insets = [
            Inset(latitudeRange: 50.5...90, longitudeRange: -180...(-129), wrapsAntimeridian: true,
                  sourceBounds: alaska, scale: alaskaScale, targetOrigin: alaskaOrigin),
            Inset(latitudeRange: 10...30, longitudeRange: -180...(-154), wrapsAntimeridian: false,
                  sourceBounds: hawaii, scale: 1, targetOrigin: hawaiiOrigin),
        ]
        let bounds = insets.reduce(mainland) { $0.union($1.warpedBounds) }
        return ScratchPosterLayout(pageSize: pageSize, projectedBounds: bounds, insets: insets)
    }

    /// Where each inset lands on the page, in the order of `insets`.
    var insetPageRects: [CGRect] {
        guard let fitBounds else { return [] }
        return insets.map { inset in
            let warped = inset.warpedBounds
            return CGRect(
                x: mapRect.minX + (warped.minX - fitBounds.minX) / fitBounds.width * mapRect.width,
                y: mapRect.minY + (fitBounds.maxY - warped.maxY) / fitBounds.height * mapRect.height,
                width: warped.width / fitBounds.width * mapRect.width,
                height: warped.height / fitBounds.height * mapRect.height)
        }
    }
}

/// Which countries split into their states/provinces as separate scratch regions
/// on the poster: the owner's single "Divide into states" setting.
/// - world: every country that has subdivision geometry.
/// - us: only the United States; every other country renders whole.
/// - usAndCanada: only the United States and Canada (the default).
/// - none: no subdivisions anywhere; countries only.
enum ScratchPosterSubdivisionScope: String, CaseIterable, Identifiable, Sendable {
    case world, us, usAndCanada, none

    var id: String { rawValue }

    /// The owner's labels for the four choices.
    var displayName: String {
        switch self {
        case .world: "World"
        case .us: "US"
        case .usAndCanada: "US+CA"
        case .none: "No"
        }
    }

    /// Countries allowed to subdivide, or nil when every country with
    /// subdivision geometry may (the world case).
    var allowedCountryCodes: Set<String>? {
        switch self {
        case .world: nil
        case .us: ["US"]
        case .usAndCanada: ["US", "CA"]
        case .none: []
        }
    }

    func allows(_ countryCode: String) -> Bool {
        allowedCountryCodes?.contains(countryCode) ?? true
    }
}

/// Everything printed on the poster.
struct ScratchPosterContent: Sendable, Equatable {
    var title: String
    var visitedCountryCodes: Set<String>
    /// "US-CA" style codes for every country with subdivisions; a country listed here is
    /// revealed state by state.
    var visitedStateCodes: Set<String>
    /// Which countries split into their states/provinces as separate scratch regions.
    /// Countries the scope does not allow are single regions that reveal whole when
    /// visited, and none of their codes appear in `visitedStateCodes`.
    var subdivisionScope: ScratchPosterSubdivisionScope = .usAndCanada
    var continents: [Continent]
    /// World map, or one country drawn large. See `ScratchPosterScope`.
    var scope: ScratchPosterScope = .world
    /// The focused country's subdivisions, in GeographicData order (country scope only).
    var subdivisions: [Subdivision] = []
    var date: Date
    /// Visited countries among the 195 counted for world progress (territories such as Greenland
    /// are revealed on the map but not counted).
    var countryCount = 0

    struct Subdivision: Sendable, Equatable {
        /// "US-CA" style code, matching the renderer's shape codes.
        let code: String
        let name: String
        let visited: Bool
    }

    struct Continent: Sendable, Equatable {
        let name: String
        let visited: Int
        let total: Int
    }

    static let worldCountryCount = 195
    /// In the continent lists (197 entries) but outside the 195 counted for world progress.
    static let uncountedTerritories: Set<String> = ["TW", "XS"]

    var worldPercent: Int { Int((Double(countryCount) / Double(Self.worldCountryCount) * 100).rounded()) }

    var continentCount: Int { continents.filter { $0.visited > 0 }.count }

    /// Whether this country may split into subdivisions under the current setting.
    func subdivides(_ countryCode: String) -> Bool { subdivisionScope.allows(countryCode) }

    var subdivisionsVisited: Int { subdivisions.filter(\.visited).count }

    /// Whether the focused country (country scope) counts as visited: a country visit, or
    /// any of its subdivisions visited (all a whole-country poster can show anyway).
    var focusedCountryVisited: Bool {
        guard case .country(let code) = scope else { return false }
        return visitedCountryCodes.contains(code) || subdivisionsVisited > 0
    }

    /// What the footer's tallies show: continents on a world poster, the one subdivision
    /// tally on a country poster.
    var footerTallies: [Continent] {
        if case .country(let code) = scope {
            if !subdivisionScope.allows(code) {
                let name = GeographicData.countries.first { $0.id == code }?.name ?? code
                return [Continent(name: name, visited: focusedCountryVisited ? 1 : 0, total: 1)]
            }
            return [Continent(name: ScratchPosterScope.subdivisionLabel(for: code),
                              visited: subdivisionsVisited, total: subdivisions.count)]
        }
        return continents
    }

    var summary: String {
        if case .country(let code) = scope {
            let name = GeographicData.countries.first { $0.id == code }?.name ?? code
            if !subdivisionScope.allows(code) {
                return focusedCountryVisited ? "\(name) scratched" : "\(name) not scratched yet"
            }
            let total = subdivisions.count
            let percent = total > 0 ? Int((Double(subdivisionsVisited) / Double(total) * 100).rounded()) : 0
            return "\(subdivisionsVisited) of \(total) \(ScratchPosterScope.subdivisionLabel(for: code)) scratched · \(percent)% of \(name)"
        }
        let countries = countryCount == 1 ? "1 country" : "\(countryCount) countries"
        let continentsText = continentCount == 1 ? "1 continent" : "\(continentCount) continents"
        return "\(countries) scratched · \(worldPercent)% of the world · \(continentsText)"
    }

    /// Country code for a subdivision region type ("german_state" -> "DE"), from the
    /// canonical GeographicData table. Counties, cities and other types have none.
    static func subdivisionCountry(forRegionType regionType: String) -> String? {
        subdivisionCountryByType[regionType]
    }

    private static let subdivisionCountryByType: [String: String] = {
        var map: [String: String] = [:]
        for country in GeographicData.countries {
            if let type = GeographicData.regionType(for: country.id) { map[type.rawValue] = country.id }
        }
        return map
    }()

    /// Visited countries and visited first-level subdivisions of every country that has
    /// them (not counties or the bucket list). Subdivision codes are kept only for
    /// countries `subdivisionScope` allows to subdivide; a subdivision visit to any
    /// other country promotes that country to a whole-country visit instead.
    static func make(title: String, places: [VisitedPlace], scope: ScratchPosterScope = .world,
                     subdivisionScope: ScratchPosterSubdivisionScope = .usAndCanada, date: Date = Date()) -> ScratchPosterContent {
        let visited = places.filter { !$0.isDeleted && $0.isVisited }
        var countries = Set(visited.filter { $0.regionType == VisitedPlace.RegionType.country.rawValue }.map(\.regionCode))
        var states = Set<String>()
        for place in visited {
            if let country = subdivisionCountry(forRegionType: place.regionType) {
                states.insert("\(country)-\(place.regionCode)")
            }
        }
        let keptStates = states.filter { subdivisionScope.allows(String($0.split(separator: "-").first ?? "")) }
        countries.formUnion(states.subtracting(keptStates).compactMap { $0.split(separator: "-").first.map(String.init) })
        var continents = LocalContinentStats.calculateStats(visitedCountries: Array(countries))
            .map { Continent(name: $0.name, visited: $0.visited, total: $0.total) }
        let countryCount = countries.subtracting(uncountedTerritories)
            .filter { code in LocalContinentStats.continentData.contains { $0.codes.contains(code) } }.count
        if countries.contains("AQ") { continents.append(Continent(name: "Antarctica", visited: 1, total: 1)) }
        var subdivisions: [Subdivision] = []
        if case .country(let code) = scope {
            subdivisions = GeographicData.states(for: code).map {
                let fullCode = "\(code)-\($0.id)"
                return Subdivision(code: fullCode, name: $0.name, visited: states.contains(fullCode))
            }
        }
        return ScratchPosterContent(title: title, visitedCountryCodes: countries,
                                    visitedStateCodes: keptStates,
                                    subdivisionScope: subdivisionScope,
                                    continents: continents, scope: scope, subdivisions: subdivisions, date: date,
                                    countryCount: countryCount)
    }
}
