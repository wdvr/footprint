import ImageIO
import PDFKit
import XCTest

@testable import Footprint

@MainActor
final class ScratchPosterTests: XCTestCase {
    private func content(countries: Set<String>, states: Set<String> = [],
                         subdivisionScope: ScratchPosterSubdivisionScope = .world) -> ScratchPosterContent {
        ScratchPosterContent(title: "Test", visitedCountryCodes: countries, visitedStateCodes: states,
                             subdivisionScope: subdivisionScope, continents: [],
                             date: Date(timeIntervalSince1970: 1_800_000_000))
    }

    // MARK: - Projection and layout

    func testRobinsonProjection() {
        XCTAssertEqual(RobinsonProjection.project(latitude: 0, longitude: 0), .zero)
        XCTAssertEqual(RobinsonProjection.project(latitude: 0, longitude: 180).x, 0.8487 * .pi, accuracy: 1e-9)
        XCTAssertEqual(RobinsonProjection.project(latitude: 90, longitude: 0).y, 1.3523, accuracy: 1e-9)
        XCTAssertEqual(RobinsonProjection.project(latitude: -45, longitude: 10).y,
                       -RobinsonProjection.project(latitude: 45, longitude: 10).y, accuracy: 1e-12)
        // Meridians converge toward the poles.
        XCTAssertLessThan(RobinsonProjection.project(latitude: 60, longitude: 90).x,
                          RobinsonProjection.project(latitude: 0, longitude: 90).x)
    }

    func testLayoutFitsTheMapOnThePage() {
        for size in ScratchPosterSize.allCases {
            let page = size.pointSize
            let layout = ScratchPosterLayout(pageSize: page)
            XCTAssertTrue(CGRect(origin: .zero, size: page).contains(layout.mapRect), size.rawValue)
            XCTAssertGreaterThan(layout.mapRect.width, page.width * 0.6, size.rawValue)
            XCTAssertLessThanOrEqual(layout.titleRect.maxY, layout.mapRect.minY, size.rawValue)
            XCTAssertLessThanOrEqual(layout.mapRect.maxY, layout.footerRect.minY, size.rawValue)
            let center = layout.point(latitude: 0, longitude: 0)
            XCTAssertEqual(center.x, layout.mapRect.midX, accuracy: 0.01)
            let corner = layout.point(latitude: 84, longitude: -180)
            XCTAssertEqual(corner.y, layout.mapRect.minY, accuracy: 0.01)
        }
    }

    func testPaperSizes() {
        XCTAssertEqual(ScratchPosterSize.a2.pointSize, CGSize(width: 1684, height: 1191))
        XCTAssertEqual(ScratchPosterSize.in24x36.pointSize, CGSize(width: 2592, height: 1728))
        let a3 = ScratchPosterSize.a3.printImage
        XCTAssertEqual(a3.dpi, 300)
        XCTAssertEqual(a3.size, CGSize(width: 4961, height: 3508))
        for size in ScratchPosterSize.allCases {
            let image = size.printImage
            XCTAssertLessThanOrEqual(image.size.width * image.size.height, ScratchPosterSize.maxPixels * 1.001, size.rawValue)
            XCTAssertGreaterThanOrEqual(image.dpi, 150, size.rawValue)
        }
    }

    func testRevealColoursAreStableAndVaried() {
        XCTAssertTrue(ScratchPosterTheme.revealColor(for: "FR") == ScratchPosterTheme.revealColor(for: "FR"))
        let colours = Set(["FR", "DE", "ES", "IT", "BE", "NL", "CH", "AT", "PL", "CZ", "PT", "GB", "IE", "DK", "SE", "NO"]
            .map { "\(ScratchPosterTheme.revealColor(for: $0))" })
        XCTAssertGreaterThanOrEqual(colours.count, 5)
    }

    // MARK: - Content

    func testContentFromPlaces() {
        let places = [
            VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France"),
            VisitedPlace(regionType: .country, regionCode: "US", regionName: "United States"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
            VisitedPlace(regionType: .country, regionCode: "JP", regionName: "Japan", status: .bucketList),
            VisitedPlace(regionType: .country, regionCode: "DE", regionName: "Germany", isDeleted: true),
            VisitedPlace(regionType: .usCounty, regionCode: "06075", regionName: "San Francisco County"),
        ]
        let content = ScratchPosterContent.make(title: "Ours", places: places)
        XCTAssertEqual(content.visitedCountryCodes, ["FR", "US"])
        XCTAssertEqual(content.visitedStateCodes, ["US-CA"])
        XCTAssertEqual(content.continentCount, 2)
        XCTAssertEqual(content.summary, "2 countries scratched · 1% of the world · 2 continents")
    }

    func testTerritoriesAreRevealedButNotCountedAsCountries() {
        let content = ScratchPosterContent.make(title: "Ice", places: [
            VisitedPlace(regionType: .country, regionCode: "GL", regionName: "Greenland"),
        ])
        XCTAssertEqual(content.visitedCountryCodes, ["GL"])
        XCTAssertEqual(content.countryCount, 0)
        XCTAssertEqual(content.worldPercent, 0)

        let listed = ScratchPosterContent.make(title: "Listed", places: ["XS", "TW", "UA"].map {
            VisitedPlace(regionType: .country, regionCode: $0, regionName: $0)
        })
        XCTAssertEqual(listed.countryCount, 1)
    }

    func testWorldProgressDenominatorMatchesTheContinentLists() {
        let all = LocalContinentStats.continentData.reduce(Set<String>()) { $0.union($1.codes) }
        XCTAssertEqual(all.subtracting(ScratchPosterContent.uncountedTerritories).count, ScratchPosterContent.worldCountryCount)
    }

    func testAntarcticaCountsAsAContinent() {
        let content = ScratchPosterContent.make(title: "South", places: [
            VisitedPlace(regionType: .country, regionCode: "AQ", regionName: "Antarctica"),
            VisitedPlace(regionType: .country, regionCode: "AR", regionName: "Argentina"),
        ])
        XCTAssertEqual(content.continentCount, 2)
        XCTAssertEqual(content.countryCount, 1)
        XCTAssertTrue(content.continents.contains { $0.name == "Antarctica" && $0.visited == 1 })
    }

    // MARK: - Rendering

    func testPDFIsOnePageAtPaperSize() throws {
        let data = ScratchPosterRenderer.renderPDF(content(countries: ["FR"]), theme: .gold, size: .a2)
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 1)
        let bounds = try XCTUnwrap(document.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(bounds.size, ScratchPosterSize.a2.pointSize)
    }

    func testVisitedCountryIsScratchedOff() throws {
        let france = (latitude: 46.6, longitude: 2.4)
        let revealed = ScratchPosterTheme.revealColor(for: "FR")
        let visited = try pixel(content(countries: ["FR"]), at: france)
        let unvisited = try pixel(content(countries: []), at: france)
        XCTAssertLessThan(distance(visited, revealed), 0.06)
        XCTAssertGreaterThan(distance(unvisited, revealed), 0.2)
    }

    func testOnlyVisitedStatesAreScratchedOff() throws {
        let poster = content(countries: ["US"], states: ["US-CA"])
        let california = try pixel(poster, at: (36.8, -119.4))
        let texas = try pixel(poster, at: (31.0, -99.0))
        XCTAssertLessThan(distance(california, ScratchPosterTheme.revealColor(for: "US-CA")), 0.06)
        XCTAssertGreaterThan(distance(texas, ScratchPosterTheme.revealColor(for: "US-TX")), 0.2)
        XCTAssertGreaterThan(distance(texas, ScratchPosterTheme.revealColor(for: "US")), 0.2)
    }

    func testStatePostersKeepTheWholeCountryUnderTheFoil() {
        let parts = ScratchPosterRenderer.partition(content(countries: ["US"], states: ["US-CA"]))
        XCTAssertTrue(parts.foil.contains { $0.code == "US" })
        XCTAssertTrue(parts.foil.contains { $0.code == "US-TX" })
        XCTAssertEqual(parts.revealed.filter { $0.code.hasPrefix("US") }.map(\.code), ["US-CA"])
    }

    func testPNGCarriesItsPrintResolution() throws {
        let image = ScratchPosterRenderer.renderImage(content(countries: ["FR"]), theme: .silver, size: .a3, pixelWidth: 400)
        let data = try XCTUnwrap(ScratchPosterRenderer.pngData(image, dpi: 300))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(try XCTUnwrap(properties[kCGImagePropertyDPIWidth] as? Double), 300, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(properties[kCGImagePropertyPixelWidth] as? Int), 400)
    }

    // MARK: - State and country scopes

    func testContentCollectsSubdivisionsForEveryCountry() {
        let places = [
            VisitedPlace(regionType: .germanState, regionCode: "BY", regionName: "Bavaria"),
            VisitedPlace(regionType: .frenchRegion, regionCode: "75", regionName: "Paris"),
            VisitedPlace(regionType: .japanesePrefecture, regionCode: "13", regionName: "Tokyo"),
            VisitedPlace(regionType: .spanishCommunity, regionCode: "BA", regionName: "Badajoz"),
            VisitedPlace(regionType: .ukCountry, regionCode: "ABE", regionName: "Aberdeen"),
            VisitedPlace(regionType: .usCounty, regionCode: "06075", regionName: "San Francisco County"),
            VisitedPlace(regionType: .germanState, regionCode: "BE", regionName: "Berlin", status: .bucketList),
        ]
        let content = ScratchPosterContent.make(title: "All", places: places, subdivisionScope: .world)
        XCTAssertEqual(content.visitedStateCodes, ["DE-BY", "FR-75", "JP-13", "ES-BA", "GB-ABE"])
        XCTAssertEqual(ScratchPosterContent.subdivisionCountry(forRegionType: "german_state"), "DE")
        XCTAssertEqual(ScratchPosterContent.subdivisionCountry(forRegionType: "norwegian_county"), "NO")
        XCTAssertNil(ScratchPosterContent.subdivisionCountry(forRegionType: "us_county"))
        XCTAssertNil(ScratchPosterContent.subdivisionCountry(forRegionType: "country"))
    }

    func testWorldPosterRevealsSubdivisionsBeyondTheUSAndCanada() {
        let parts = ScratchPosterRenderer.partition(content(countries: [], states: ["FR-75"]))
        XCTAssertEqual(parts.revealed.map(\.code), ["FR-75"])
        XCTAssertTrue(parts.foil.contains { $0.code == "FR" })
        XCTAssertTrue(parts.foil.contains { $0.code == "FR-69" })
    }

    func testPosterCountriesAreTheOnesWithBundledBoundaries() {
        let codes = Set(ScratchPosterScope.posterCountries.map(\.code))
        XCTAssertEqual(codes, ["US", "CA", "AR", "BE", "CN", "CZ", "ES", "FR", "GB", "ID", "IN", "IT", "JP", "KR", "NL", "NO", "PL", "RU", "SE", "TR"])
        // Subdivisions are tracked for these, but no boundary polygons are bundled yet.
        for code in ["DE", "AU", "MX", "BR"] {
            XCTAssertFalse(GeoJSONParser.hasStateBoundaries(forCountry: code), code)
            XCTAssertFalse(codes.contains(code), code)
        }
        XCTAssertTrue(GeoJSONParser.hasStateBoundaries(forCountry: "US"))
        XCTAssertTrue(GeoJSONParser.hasStateBoundaries(forCountry: "JP"))
    }

    func testCountryScopeContentTalliesSubdivisions() {
        let places = [
            VisitedPlace(regionType: .country, regionCode: "US", regionName: "United States"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
            VisitedPlace(regionType: .usState, regionCode: "TX", regionName: "Texas"),
            VisitedPlace(regionType: .germanState, regionCode: "BY", regionName: "Bavaria"),
        ]
        let content = ScratchPosterContent.make(title: "USA", places: places, scope: .country("US"))
        XCTAssertEqual(content.scope, .country("US"))
        XCTAssertEqual(content.subdivisions.count, 51)
        XCTAssertEqual(content.subdivisionsVisited, 2)
        XCTAssertEqual(content.subdivisions.filter(\.visited).map(\.code), ["US-CA", "US-TX"])
        XCTAssertEqual(content.summary, "2 of 51 states scratched · 4% of United States")
        XCTAssertEqual(content.footerTallies, [ScratchPosterContent.Continent(name: "states", visited: 2, total: 51)])
    }

    func testCountryPartitionRevealsOnlyVisitedStates() {
        let content = ScratchPosterContent.make(title: "USA", places: [
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ], scope: .country("US"))
        let parts = ScratchPosterRenderer.countryPartition(content)
        XCTAssertEqual(parts.revealed.map(\.code), ["US-CA"])
        XCTAssertTrue(parts.base.contains { $0.code == "US" })
        XCTAssertTrue(parts.foil.contains { $0.code == "US-TX" })
        XCTAssertEqual(parts.borders.count, 51)
    }

    func testCountryVisitedWithoutSubdivisionsScratchesTheWholeCountry() {
        let content = ScratchPosterContent.make(title: "France", places: [
            VisitedPlace(regionType: .country, regionCode: "FR", regionName: "France"),
        ], scope: .country("FR"), subdivisionScope: .world)
        let parts = ScratchPosterRenderer.countryPartition(content)
        XCTAssertEqual(parts.revealed.map(\.code), ["FR"])
        XCTAssertTrue(parts.foil.contains { $0.code == "FR-75" })
    }

    func testCountryPosterScratchesVisitedState() throws {
        let content = ScratchPosterContent.make(title: "USA", places: [
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ], scope: .country("US"))
        let california = try pixel(content, at: (36.8, -119.4))
        let texas = try pixel(content, at: (31.0, -99.0))
        XCTAssertLessThan(distance(california, ScratchPosterTheme.revealColor(for: "US-CA")), 0.06)
        XCTAssertGreaterThan(distance(texas, ScratchPosterTheme.revealColor(for: "US-TX")), 0.2)
    }

    func testFittedLayoutKeepsTheCountryOnThePage() {
        let content = ScratchPosterContent.make(title: "France", places: [], scope: .country("FR"))
        for size in [ScratchPosterSize.a2, .in18x24] {
            let page = size.pointSize
            let layout = ScratchPosterRenderer.layout(for: content, pageSize: page)
            XCTAssertTrue(CGRect(origin: .zero, size: page).contains(layout.mapRect), size.rawValue)
            XCTAssertLessThanOrEqual(layout.titleRect.maxY, layout.mapRect.minY, size.rawValue)
            XCTAssertLessThanOrEqual(layout.mapRect.maxY, layout.footerRect.minY, size.rawValue)
            // Paris, Lyon, Marseille and Cayenne (French Guiana is in the bundled
            // boundaries) all land inside the fitted map.
            for coordinate in [(48.85, 2.35), (45.76, 4.83), (43.30, 5.37), (4.92, -52.31)] {
                let point = layout.point(latitude: coordinate.0, longitude: coordinate.1)
                XCTAssertTrue(layout.mapRect.contains(point), "\(size.rawValue) \(coordinate)")
            }
        }
    }

    // MARK: - Divide into states setting

    /// The segmented subdivision control never shows its picker title on screen,
    /// so the setting's visible label is a separate Text pinned to this constant.
    func testSubdivisionSettingHasATitle() {
        XCTAssertEqual(ScratchPosterView.subdivisionSettingTitle, "States/Provinces")
    }

    func testSubdivisionScopeDefaultsToUSAndCanadaAndKeepsSubdivisions() {
        let content = ScratchPosterContent.make(title: "On", places: [
            VisitedPlace(regionType: .country, regionCode: "US", regionName: "United States"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ])
        XCTAssertEqual(content.subdivisionScope, .usAndCanada)
        XCTAssertEqual(content.visitedStateCodes, ["US-CA"])
        XCTAssertEqual(content.summary, "1 country scratched · 1% of the world · 1 continent")
    }

    func testWholeCountryModeCollectsCountriesNotStates() {
        let content = ScratchPosterContent.make(title: "Whole", places: [
            VisitedPlace(regionType: .country, regionCode: "US", regionName: "United States"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
            VisitedPlace(regionType: .usState, regionCode: "TX", regionName: "Texas"),
            VisitedPlace(regionType: .frenchRegion, regionCode: "75", regionName: "Paris"),
        ], subdivisionScope: .none)
        XCTAssertEqual(content.subdivisionScope, .none)
        XCTAssertEqual(content.visitedStateCodes, [])
        // France counts as visited through its region alone.
        XCTAssertEqual(content.visitedCountryCodes, ["US", "FR"])
        XCTAssertEqual(content.countryCount, 2)
        XCTAssertEqual(content.summary, "2 countries scratched · 1% of the world · 2 continents")
    }

    func testWholeCountryPartitionRevealsWholeCountriesOnly() {
        var poster = content(countries: ["US", "FR"], states: ["US-CA", "FR-75"])
        poster.subdivisionScope = .none
        let parts = ScratchPosterRenderer.partition(poster)
        XCTAssertEqual(Set(parts.revealed.map(\.code)), ["US", "FR"])
        XCTAssertFalse(parts.revealed.contains { $0.code.contains("-") })
        XCTAssertFalse(parts.foil.contains { $0.code == "US" || $0.code.hasPrefix("US-") })
    }

    func testWholeCountryModeScratchesTheWholeCountry() throws {
        let content = ScratchPosterContent.make(title: "Whole", places: [
            VisitedPlace(regionType: .country, regionCode: "US", regionName: "United States"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ], subdivisionScope: .none)
        let whole = ScratchPosterTheme.revealColor(for: "US")
        let california = try pixel(content, at: (36.8, -119.4))
        let texas = try pixel(content, at: (31.0, -99.0))
        XCTAssertLessThan(distance(california, whole), 0.06)
        XCTAssertLessThan(distance(texas, whole), 0.06)
        XCTAssertGreaterThan(distance(texas, ScratchPosterTheme.revealColor(for: "US-TX")), 0.2)
    }

    func testCountryScopeWholeCountryMode() {
        let content = ScratchPosterContent.make(title: "USA", places: [
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ], scope: .country("US"), subdivisionScope: .none)
        // A state visit alone scratches the whole country poster.
        XCTAssertEqual(content.summary, "United States scratched")
        XCTAssertEqual(content.footerTallies,
                       [ScratchPosterContent.Continent(name: "United States", visited: 1, total: 1)])
        let parts = ScratchPosterRenderer.countryPartition(content)
        XCTAssertEqual(parts.revealed.map(\.code), ["US"])
        XCTAssertTrue(parts.foil.isEmpty)
        XCTAssertTrue(parts.borders.isEmpty)
    }

    func testCountryScopeWholeCountryModeUnvisited() {
        let content = ScratchPosterContent.make(title: "USA", places: [],
                                                scope: .country("US"), subdivisionScope: .none)
        XCTAssertEqual(content.summary, "United States not scratched yet")
        XCTAssertEqual(content.footerTallies,
                       [ScratchPosterContent.Continent(name: "United States", visited: 0, total: 1)])
        let parts = ScratchPosterRenderer.countryPartition(content)
        XCTAssertTrue(parts.revealed.isEmpty)
        XCTAssertEqual(parts.foil.map(\.code), ["US"])
        XCTAssertTrue(parts.borders.isEmpty)
    }

    // MARK: - Subdivision scope (world / US / US+CA / no)

    /// One subdivision visit each in France, the US and Canada.
    private var threeSubdivisionVisits: [VisitedPlace] {
        [
            VisitedPlace(regionType: .frenchRegion, regionCode: "75", regionName: "Paris"),
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
            VisitedPlace(regionType: .canadianProvince, regionCode: "ON", regionName: "Ontario"),
        ]
    }

    func testSubdivisionScopeWorldRevealsAllSubdivisions() {
        let content = ScratchPosterContent.make(title: "World", places: threeSubdivisionVisits, subdivisionScope: .world)
        XCTAssertEqual(content.visitedStateCodes, ["FR-75", "US-CA", "CA-ON"])
        XCTAssertEqual(content.visitedCountryCodes, [])
        let revealed = Set(ScratchPosterRenderer.partition(content).revealed.map(\.code))
        XCTAssertTrue(revealed.isSuperset(of: ["FR-75", "US-CA", "CA-ON"]))
    }

    func testSubdivisionScopeUSRevealsOnlyUSSubdivisions() {
        let content = ScratchPosterContent.make(title: "US", places: threeSubdivisionVisits, subdivisionScope: .us)
        XCTAssertEqual(content.visitedStateCodes, ["US-CA"])
        // France and Canada are promoted to whole-country visits.
        XCTAssertEqual(content.visitedCountryCodes, ["FR", "CA"])
        let revealed = Set(ScratchPosterRenderer.partition(content).revealed.map(\.code))
        XCTAssertTrue(revealed.isSuperset(of: ["US-CA", "FR", "CA"]))
        XCTAssertFalse(revealed.contains("FR-75"))
        XCTAssertFalse(revealed.contains("CA-ON"))
    }

    func testSubdivisionScopeUSAndCanadaRevealsUSAndCanadianSubdivisions() {
        let content = ScratchPosterContent.make(title: "US+CA", places: threeSubdivisionVisits, subdivisionScope: .usAndCanada)
        XCTAssertEqual(content.visitedStateCodes, ["US-CA", "CA-ON"])
        XCTAssertEqual(content.visitedCountryCodes, ["FR"])
        let revealed = Set(ScratchPosterRenderer.partition(content).revealed.map(\.code))
        XCTAssertTrue(revealed.isSuperset(of: ["US-CA", "CA-ON", "FR"]))
        XCTAssertFalse(revealed.contains("FR-75"))
    }

    func testSubdivisionScopeNoneRevealsWholeCountriesOnly() {
        let content = ScratchPosterContent.make(title: "No", places: threeSubdivisionVisits, subdivisionScope: .none)
        XCTAssertEqual(content.visitedStateCodes, [])
        XCTAssertEqual(content.visitedCountryCodes, ["FR", "US", "CA"])
        let parts = ScratchPosterRenderer.partition(content)
        XCTAssertEqual(Set(parts.revealed.map(\.code)), ["FR", "US", "CA"])
    }

    func testSubdivisionScopeDefaultEqualsUSAndCanada() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let implicit = ScratchPosterContent.make(title: "D", places: threeSubdivisionVisits, date: date)
        let explicit = ScratchPosterContent.make(title: "D", places: threeSubdivisionVisits, subdivisionScope: .usAndCanada, date: date)
        XCTAssertEqual(implicit.subdivisionScope, .usAndCanada)
        XCTAssertEqual(implicit, explicit)
        // Under the default, US and Canadian subdivisions are kept and France is promoted whole.
        XCTAssertEqual(implicit.visitedStateCodes, ["US-CA", "CA-ON"])
        XCTAssertEqual(implicit.visitedCountryCodes, ["FR"])
    }

    func testCountryPosterForCountryOutsideScopeRendersWhole() {
        // France under the US setting: the France poster renders France whole.
        let whole = ScratchPosterContent.make(title: "France", places: [
            VisitedPlace(regionType: .frenchRegion, regionCode: "75", regionName: "Paris"),
        ], scope: .country("FR"), subdivisionScope: .us)
        XCTAssertEqual(whole.summary, "France scratched")
        let wholeParts = ScratchPosterRenderer.countryPartition(whole)
        XCTAssertEqual(wholeParts.revealed.map(\.code), ["FR"])
        XCTAssertTrue(wholeParts.borders.isEmpty)

        // The same visit under the world setting subdivides France.
        let divided = ScratchPosterContent.make(title: "France", places: [
            VisitedPlace(regionType: .frenchRegion, regionCode: "75", regionName: "Paris"),
        ], scope: .country("FR"), subdivisionScope: .world)
        let dividedParts = ScratchPosterRenderer.countryPartition(divided)
        XCTAssertEqual(dividedParts.revealed.map(\.code), ["FR-75"])
        XCTAssertFalse(dividedParts.borders.isEmpty)
    }

    func testCountryPosterUSUnderNoneRendersWhole() {
        let content = ScratchPosterContent.make(title: "USA", places: [
            VisitedPlace(regionType: .usState, regionCode: "CA", regionName: "California"),
        ], scope: .country("US"), subdivisionScope: .none)
        XCTAssertEqual(content.summary, "United States scratched")
        let parts = ScratchPosterRenderer.countryPartition(content)
        XCTAssertEqual(parts.revealed.map(\.code), ["US"])
        XCTAssertTrue(parts.borders.isEmpty)
    }

    func testDirectContentPartitionHonoursScope() {
        // Content built directly (not via make): a subdivision visit to a country
        // outside the scope reveals that country whole, never the subdivision.
        let poster = content(countries: [], states: ["FR-75", "US-CA", "CA-ON"], subdivisionScope: .us)
        let revealed = Set(ScratchPosterRenderer.partition(poster).revealed.map(\.code))
        XCTAssertTrue(revealed.isSuperset(of: ["US-CA", "FR", "CA"]))
        XCTAssertFalse(revealed.contains("FR-75"))
        XCTAssertFalse(revealed.contains("CA-ON"))
    }

    // MARK: - Country fit legibility

    /// West and east anchors on each poster country's main landmass. A country poster
    /// whose fit is stretched by far-flung territories shrinks the mainland between the
    /// anchors to a speck; the span must stay a legible share of the map width.
    func testCountryPosterMainlandSpansStayLegible() {
        let anchors: [(code: String, west: (Double, Double), east: (Double, Double))] = [
            ("US", (37.77, -122.42), (40.71, -74.01)),
            ("CA", (49.28, -123.12), (44.65, -63.57)),
            ("AR", (-32.89, -68.85), (-34.60, -58.38)),
            ("BE", (51.23, 2.92), (49.68, 5.81)),
            ("ES", (43.36, -8.40), (41.98, 2.82)),
            ("FR", (48.39, -4.49), (48.57, 7.75)),
            ("GB", (50.12, -5.54), (52.48, 1.75)),
            ("IT", (44.11, 7.68), (45.63, 13.78)),
            ("JP", (31.59, 130.56), (45.40, 141.67)),
            ("KR", (35.18, 126.85), (35.18, 129.08)),
            ("NL", (51.35, 3.36), (52.25, 7.03)),
            ("NO", (58.97, 5.73), (70.98, 25.97)),
            ("RU", (59.93, 30.34), (43.12, 131.89)),
            ("TR", (41.01, 28.98), (38.50, 43.38)),
            ("SE", (55.60, 13.00), (67.85, 20.23)),
            ("CN", (39.47, 75.99), (45.75, 126.65)),
            ("IN", (23.03, 72.58), (26.14, 91.74)),
            ("ID", (5.55, 95.32), (-2.57, 140.67)),
            ("PL", (53.43, 14.55), (50.04, 22.00)),
            ("CZ", (50.08, 12.37), (49.82, 18.26)),
        ]
        for anchor in anchors {
            let content = ScratchPosterContent.make(title: anchor.code, places: [], scope: .country(anchor.code))
            let layout = ScratchPosterRenderer.layout(for: content, pageSize: ScratchPosterSize.a2.pointSize)
            let west = layout.point(latitude: anchor.west.0, longitude: anchor.west.1)
            let east = layout.point(latitude: anchor.east.0, longitude: anchor.east.1)
            XCTAssertGreaterThan(east.x - west.x, layout.mapRect.width * 0.07,
                                 "\(anchor.code) mainland span is a speck on its poster")
        }
    }

    func testNetherlandsPosterFitsTheMainlandNotTheCaribbean() {
        let content = ScratchPosterContent.make(title: "Netherlands", places: [], scope: .country("NL"))
        let layout = ScratchPosterRenderer.layout(for: content, pageSize: ScratchPosterSize.a2.pointSize)
        // Mainland cities land inside the fitted map: Amsterdam, Groningen,
        // Maastricht, Rotterdam.
        for coordinate in [(52.37, 4.90), (53.22, 6.57), (50.85, 5.69), (51.92, 4.47)] {
            let point = layout.point(latitude: coordinate.0, longitude: coordinate.1)
            XCTAssertTrue(layout.mapRect.contains(point), "\(coordinate)")
        }
        // And the mainland fills it: Vlissingen to Enschede covers most of the width.
        let west = layout.point(latitude: 51.35, longitude: 3.36)
        let east = layout.point(latitude: 52.25, longitude: 7.03)
        XCTAssertGreaterThan(east.x - west.x, layout.mapRect.width * 0.5)
        // Bonaire, whose inclusion in the fit caused the bug, falls off the page.
        let bonaire = layout.point(latitude: 12.20, longitude: -68.27)
        XCTAssertFalse(layout.mapRect.contains(bonaire))
    }

    func testNetherlandsPosterScratchesVisitedProvince() throws {
        let content = ScratchPosterContent.make(title: "Netherlands", places: [
            VisitedPlace(regionType: .dutchProvince, regionCode: "NH", regionName: "North Holland"),
        ], scope: .country("NL"), subdivisionScope: .world)
        let amsterdam = try pixel(content, at: (52.37, 4.90))
        let groningen = try pixel(content, at: (53.22, 6.57))
        XCTAssertLessThan(distance(amsterdam, ScratchPosterTheme.revealColor(for: "NL-NH")), 0.06)
        XCTAssertGreaterThan(distance(groningen, ScratchPosterTheme.revealColor(for: "NL-GR")), 0.2)
    }

    // MARK: - United States poster insets

    /// The owner's screenshot, 2026-11-28: at true positions Alaska sprawled
    /// across the top of the US poster, Hawaii was a speck and the mainland
    /// shrank into the right half. The poster must use the conventional
    /// composition instead: mainland large, Alaska and Hawaii as insets below.
    func testUnitedStatesPosterComposesTheMainlandLargeWithInsetsBelow() {
        let content = ScratchPosterContent.make(title: "United States", places: [], scope: .country("US"))
        let layout = ScratchPosterRenderer.layout(for: content, pageSize: ScratchPosterSize.a2.pointSize)
        let map = layout.mapRect
        XCTAssertEqual(layout.insets.count, 2)

        // The mainland fills the frame: San Francisco and the Maine coast sit
        // near its edges (the true-position fit put San Francisco past the
        // middle), and the San Francisco to New York span covers most of it.
        let sanFrancisco = layout.point(latitude: 37.77, longitude: -122.42)
        let maineCoast = layout.point(latitude: 44.80, longitude: -66.95)
        XCTAssertLessThan(sanFrancisco.x - map.minX, map.width * 0.10)
        XCTAssertLessThan(map.maxX - maineCoast.x, map.width * 0.10)
        let newYork = layout.point(latitude: 40.71, longitude: -74.01)
        XCTAssertGreaterThan(newYork.x - sanFrancisco.x, map.width * 0.5)

        // Alaska is an inset at a fraction of its true span (at true scale
        // Attu to Juneau spans nearly as wide as the whole mainland), placed
        // in the lower left of the map.
        let attu = layout.point(latitude: 52.85, longitude: -173.18)
        let juneau = layout.point(latitude: 58.30, longitude: -134.42)
        let anchorage = layout.point(latitude: 61.22, longitude: -149.90)
        let alaskaSpan = juneau.x - attu.x
        XCTAssertGreaterThan(alaskaSpan, map.width * 0.10)
        XCTAssertLessThan(alaskaSpan, (maineCoast.x - sanFrancisco.x) * 0.45)
        XCTAssertLessThan(anchorage.x, map.midX)
        XCTAssertGreaterThan(anchorage.y, map.midY)
        XCTAssertGreaterThan(attu.y, map.midY)

        // Hawaii is present as an inset beside Alaska, in the same bottom band.
        let honolulu = layout.point(latitude: 21.31, longitude: -157.86)
        XCTAssertTrue(map.contains(honolulu))
        XCTAssertGreaterThan(honolulu.x, juneau.x)
        XCTAssertGreaterThan(honolulu.y, map.midY)

        // Neither inset overlaps the mainland: both inset rectangles sit
        // entirely below the mainland's southernmost point (Key West), inside
        // the map, and Alaska's clears the compass rose drawn in the map's
        // lower-left corner (a tenth across, a fifth up from that corner).
        let keyWest = layout.point(latitude: 24.55, longitude: -81.78)
        XCTAssertEqual(layout.insetPageRects.count, 2)
        for rect in layout.insetPageRects {
            XCTAssertGreaterThan(rect.minY, keyWest.y)
            XCTAssertTrue(map.contains(rect))
        }
        XCTAssertGreaterThan(layout.insetPageRects[0].minX, map.minX + map.width * 0.12)
    }

    /// Alaska and Hawaii keep their scratch state and colours in their insets:
    /// a visited Alaska scratches off in the inset, and the mainland is
    /// untouched by the move.
    func testUnitedStatesInsetsKeepTheirScratchState() throws {
        let content = ScratchPosterContent.make(title: "United States", places: [
            VisitedPlace(regionType: .usState, regionCode: "AK", regionName: "Alaska"),
            VisitedPlace(regionType: .usState, regionCode: "HI", regionName: "Hawaii"),
        ], scope: .country("US"), subdivisionScope: .world)
        let fairbanks = try pixel(content, at: (64.84, -147.72))
        XCTAssertLessThan(distance(fairbanks, ScratchPosterTheme.revealColor(for: "US-AK")), 0.06)
        let bigIsland = try pixel(content, at: (19.90, -155.58))
        XCTAssertLessThan(distance(bigIsland, ScratchPosterTheme.revealColor(for: "US-HI")), 0.06)
        let texas = try pixel(content, at: (31.00, -100.00))
        XCTAssertGreaterThan(distance(texas, ScratchPosterTheme.revealColor(for: "US-TX")), 0.2)
    }

    /// The insets belong to the United States poster alone: the world poster
    /// and every other country poster keep their true-position layouts.
    func testInsetsAreExclusiveToTheUnitedStatesPoster() {
        let world = ScratchPosterContent.make(title: "World", places: [], scope: .world)
        XCTAssertTrue(ScratchPosterRenderer.layout(for: world, pageSize: ScratchPosterSize.a2.pointSize).insets.isEmpty)
        for code in ["CA", "FR", "NL"] {
            let content = ScratchPosterContent.make(title: code, places: [], scope: .country(code))
            XCTAssertTrue(ScratchPosterRenderer.layout(for: content, pageSize: ScratchPosterSize.a2.pointSize).insets.isEmpty, code)
        }
    }

    // MARK: - Helpers

    private func pixel(_ content: ScratchPosterContent, at coordinate: (Double, Double)) throws -> ScratchPosterTheme.RGB {
        let size = ScratchPosterSize.a3
        let width: CGFloat = 1600
        let image = try XCTUnwrap(ScratchPosterRenderer.renderImage(content, theme: .gold, size: size, pixelWidth: width).cgImage)
        let layout = ScratchPosterRenderer.layout(for: content, pageSize: size.pointSize)
        let scale = CGFloat(image.width) / size.pointSize.width
        let point = layout.point(latitude: coordinate.0, longitude: coordinate.1)
        let x = Int(point.x * scale), y = Int(point.y * scale)
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (Double(bytes[0]) / 255, Double(bytes[1]) / 255, Double(bytes[2]) / 255)
    }

    private func distance(_ a: ScratchPosterTheme.RGB, _ b: ScratchPosterTheme.RGB) -> Double {
        max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b))
    }
}
