import XCTest

@testable import Footprint

/// Landmark catalog stage 1 (owner feedback on build 2026112815, Nov 28 2026:
/// "more landmarks like I see none in sant Petersburg or Moscow etc. At least
/// 1000 landmarks total is the end goal"). The catalog grew 79 -> 393 and moved
/// from an inline array to a generated file whose source of truth is
/// scripts/landmarks_catalog.py; the generator geocode-validates the dataset
/// against the bundled world_landmarks.json / world_cities.json. These tests
/// pin the shape of the data (size, tiers, ids), the flagship Saint Petersburg
/// and Moscow coverage, the unchanged 15 km earning rule, and that the display
/// selector stays pile-up-free at world zoom with the full catalog.
final class LandmarkCatalogTests: XCTestCase {

    private var catalog: [Landmark] { Landmark.catalog }
    private var byID: [String: Landmark] {
        Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    }

    // MARK: - Size and shape

    func testCatalogStage1Size() {
        // Stage 1 band: raise the lower bound as later stages land (1000+ end goal).
        XCTAssertGreaterThanOrEqual(catalog.count, 300)
        XCTAssertLessThanOrEqual(catalog.count, 450)
    }

    func testCatalogIDsAreUniqueAndWellFormed() {
        XCTAssertEqual(Set(catalog.map(\.id)).count, catalog.count, "duplicate landmark ids")
        for landmark in catalog {
            XCTAssertTrue(landmark.id.allSatisfy { $0.isLowercase || $0.isNumber },
                          "id \(landmark.id) must stay lowercase alphanumeric")
            XCTAssertFalse(landmark.name.isEmpty)
        }
    }

    func testCatalogCoordinatesAndCountryCodesAreValid() {
        for landmark in catalog {
            XCTAssertTrue((-90.0...90.0).contains(landmark.coordinate.latitude), landmark.id)
            XCTAssertTrue((-180.0...180.0).contains(landmark.coordinate.longitude), landmark.id)
            XCTAssertEqual(landmark.countryCode.count, 2, landmark.id)
            XCTAssertTrue(landmark.countryCode.allSatisfy { $0.isUppercase }, landmark.id)
        }
    }

    func testPreExpansionLandmarksStillExist() {
        // The 79 that shipped in build 2026112815 must never silently vanish:
        // ids are stable (saved data and other tests key on them).
        for id in ["eiffel", "kinderdijk", "atomium", "stbasil", "colosseum", "sagrada",
                   "brandenburg", "parthenon", "liberty", "goldengate", "grandcanyon",
                   "christ", "machupicchu", "giza", "petra", "burj", "tajmahal",
                   "greatwall", "fuji", "angkor", "operahouse", "milfordsound"] {
            XCTAssertNotNil(byID[id], "missing pre-expansion landmark \(id)")
        }
    }

    // MARK: - Tier distribution (far zoom shows country tier only: keep it sparse)

    func testTierDistributionStage1() {
        let tiers = Dictionary(grouping: catalog, by: \.tier)
        XCTAssertGreaterThanOrEqual(tiers[.city]?.count ?? 0, 200)
        XCTAssertGreaterThanOrEqual(tiers[.subdivision]?.count ?? 0, 20)
        let country = tiers[.country]?.count ?? 0
        XCTAssertTrue((60...120).contains(country), "country tier was \(country)")
    }

    // MARK: - Saint Petersburg & Moscow (the owner's named gaps)

    private func assertLandmark(_ id: String, near center: GeoPoint, withinMeters: Double) {
        guard let landmark = byID[id] else { return XCTFail("missing landmark \(id)") }
        let distance = landmark.coordinate.distanceMeters(to: center)
        XCTAssertLessThanOrEqual(distance, withinMeters,
                                 "\(id) is \(distance) m from its city center")
    }

    func testSaintPetersburgMajors() {
        let center = GeoPoint(latitude: 59.9343, longitude: 30.3351)
        // The four the owner named, plus the rest of the stage-1 SPb set.
        // Peterhof and the Catherine Palace are palace suburbs (~25 km out).
        for id in ["hermitage", "palacesquare", "spilledblood", "peterhof",
                   "stisaacs", "kazancathedral", "peterandpaul", "catherinepalace"] {
            assertLandmark(id, near: center, withinMeters: 35_000)
        }
    }

    func testMoscowMajors() {
        let center = GeoPoint(latitude: 55.7558, longitude: 37.6173)
        for id in ["kremlin", "redsquare", "bolshoi", "gum", "stbasil", "christthesaviour"] {
            assertLandmark(id, near: center, withinMeters: 20_000)
        }
    }

    // MARK: - Earning rule unchanged (15 km, spatial only)

    func testEarningRuleUnchanged() {
        XCTAssertEqual(Landmark.earningRadiusMeters, 15_000)
        guard let hermitage = byID["hermitage"] else { return XCTFail("missing hermitage") }
        let visit = VisitPoint(coordinate: hermitage.coordinate,
                               date: Date(timeIntervalSince1970: 1_200_000_000))
        XCTAssertNotNil(hermitage.earnedDate(among: [visit]))
        // ~38 km away in the same city region: not a visit to the Hermitage.
        let far = VisitPoint(coordinate: GeoPoint(latitude: 59.70, longitude: 30.80),
                             date: Date(timeIntervalSince1970: 1_200_000_000))
        XCTAssertNil(hermitage.earnedDate(among: [far]))
    }

    // MARK: - Selector with the full catalog

    private func assertNoPileUp(_ shown: [Landmark], latitudeDelta: Double, longitudeDelta: Double) {
        for (index, a) in shown.enumerated() {
            for b in shown.dropFirst(index + 1) {
                let dLat = abs(a.coordinate.latitude - b.coordinate.latitude) / latitudeDelta
                let rawDLon = abs(a.coordinate.longitude - b.coordinate.longitude)
                let dLon = min(rawDLon, 360 - rawDLon) / longitudeDelta
                XCTAssertFalse(dLat < LandmarkDisplaySelector.spacingYFraction
                               && dLon < LandmarkDisplaySelector.spacingXFraction,
                               "\(a.id) and \(b.id) would overlap on screen")
            }
        }
    }

    func testSelectorAtWorldZoomShowsOnlyCountryTierWithoutPileUp() {
        let shown = LandmarkDisplaySelector.select(catalog, center: GeoPoint(latitude: 20, longitude: 0),
                                                   latitudeDelta: 120, longitudeDelta: 120)
        XCTAssertFalse(shown.isEmpty)
        XCTAssertLessThanOrEqual(shown.count, LandmarkDisplaySelector.maxShown)
        XCTAssertTrue(shown.allSatisfy { $0.tier == .country })
        assertNoPileUp(shown, latitudeDelta: 120, longitudeDelta: 120)
    }

    func testSelectorAtEuropeZoomWithoutPileUp() {
        let shown = LandmarkDisplaySelector.select(catalog, center: GeoPoint(latitude: 50, longitude: 15),
                                                   latitudeDelta: 60, longitudeDelta: 60)
        XCTAssertFalse(shown.isEmpty)
        XCTAssertLessThanOrEqual(shown.count, LandmarkDisplaySelector.maxShown)
        XCTAssertTrue(shown.allSatisfy { $0.tier == .country })
        assertNoPileUp(shown, latitudeDelta: 60, longitudeDelta: 60)
    }

    func testSelectorAtParisCloseZoomShowsParisCityLandmarks() {
        let shown = LandmarkDisplaySelector.select(catalog, center: GeoPoint(latitude: 48.8566, longitude: 2.3522),
                                                   latitudeDelta: 5, longitudeDelta: 5)
        XCTAssertTrue(shown.contains { $0.cityName == "Paris" },
                      "expected a Paris city landmark, got \(shown.map(\.id))")
        assertNoPileUp(shown, latitudeDelta: 5, longitudeDelta: 5)
    }

    func testSelectorScalesAcrossWorldGrid() {
        // Smoke: the full catalog through the selector on a world grid of
        // centers and zooms; the cap must hold everywhere (no pile-up, no blow-up).
        for lat in stride(from: -60.0, through: 70.0, by: 26.0) {
            for lon in stride(from: -180.0, through: 180.0, by: 36.0) {
                for span in [120.0, 40.0, 12.0, 4.0] {
                    let shown = LandmarkDisplaySelector.select(
                        catalog, center: GeoPoint(latitude: lat, longitude: lon),
                        latitudeDelta: span, longitudeDelta: span)
                    XCTAssertLessThanOrEqual(shown.count, LandmarkDisplaySelector.maxShown)
                }
            }
        }
    }
}
