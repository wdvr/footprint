import CoreLocation
import MapKit
import XCTest

@testable import Footprint

/// Issue #109 subdivision layers: Turkey, Sweden, China, India, Indonesia, Poland, Czech Republic.
final class SubdivisionRegionsTests: XCTestCase {

    private static let countries = ["TR", "SE", "CN", "IN", "ID", "PL", "CZ"]

    /// Points well inside a known subdivision: (country, subdivision, latitude, longitude).
    private static let samples: [(cc: String, code: String, lat: Double, lon: Double)] = [
        ("TR", "06", 39.93, 32.86), ("TR", "34", 41.01, 28.98), ("TR", "35", 38.42, 27.14), ("TR", "65", 38.50, 43.38),
        ("SE", "AB", 59.33, 18.07), ("SE", "O", 57.71, 11.97), ("SE", "M", 55.60, 13.00), ("SE", "BD", 67.85, 20.23),
        ("SE", "I", 57.64, 18.30),
        ("CN", "BJ", 39.90, 116.40), ("CN", "SH", 31.23, 121.47), ("CN", "SC", 30.66, 104.07), ("CN", "XZ", 29.65, 91.12),
        ("CN", "XJ", 43.83, 87.62), ("CN", "GD", 23.13, 113.26), ("CN", "HI", 20.04, 110.34),
        ("IN", "DL", 28.61, 77.21), ("IN", "MH", 19.12, 72.90), ("IN", "KA", 12.97, 77.59), ("IN", "TG", 17.39, 78.49),
        ("IN", "LA", 34.16, 77.58), ("IN", "WB", 22.57, 88.36), ("IN", "JK", 34.08, 74.80), ("IN", "LD", 10.566, 72.642), ("CN", "YN", 24.00139, 97.86499),
        ("ID", "JK", -6.20, 106.85), ("ID", "JB", -6.91, 107.61), ("ID", "BA", -8.65, 115.22), ("ID", "KU", 2.84, 117.37),
        ("ID", "KI", -0.50, 117.15), ("ID", "PS", -8.49, 140.40), ("ID", "PT", -3.37, 135.50), ("ID", "PE", -4.10, 138.95),
        ("ID", "PD", -0.95, 131.40), ("ID", "PA", -2.57, 140.67), ("ID", "PB", -0.86, 134.06), ("ID", "SA", 1.49, 125.27),
        ("PL", "14", 52.23, 21.01), ("PL", "12", 50.06, 19.94), ("PL", "02", 51.11, 17.04), ("PL", "22", 54.35, 18.65), ("PL", "28", 54.35, 22.75),
        ("CZ", "10", 50.08, 14.44), ("CZ", "64", 49.20, 16.61), ("CZ", "80", 49.82, 18.26), ("CZ", "32", 49.75, 13.38),
    ]

    func testCountriesTrackSubdivisionsWithBundledBoundaries() {
        for cc in Self.countries {
            let country = GeographicData.countries.first { $0.id == cc }
            XCTAssertEqual(country?.hasStates, true, cc)
            XCTAssertTrue(GeoJSONParser.hasStateBoundaries(forCountry: cc), cc)
            // Count derived from the bundled boundary file, not a literal.
            let boundaryCount = Set(GeoJSONParser.parseStates(forCountry: cc).map(\.id)).count
            XCTAssertGreaterThan(boundaryCount, 0, cc)
            XCTAssertEqual(GeographicData.states(for: cc).count, boundaryCount, cc)
        }
    }

    func testEverySampleCountryAndSubdivisionHasASample() {
        XCTAssertEqual(Set(Self.samples.map(\.cc)), Set(Self.countries))
        for sample in Self.samples {
            XCTAssertTrue(GeographicData.states(for: sample.cc).contains { $0.id == sample.code }, "\(sample.cc)-\(sample.code)")
        }
    }

    func testRegionTypesMapBackToTheirCountry() {
        for cc in Self.countries {
            let type = GeographicData.regionType(for: cc)
            XCTAssertNotNil(type, cc)
            guard let type else { continue }
            XCTAssertEqual(RegionResolver.subdivisionCountries[type.rawValue], cc, cc)
            XCTAssertFalse(type.displayName.isEmpty, cc)
        }
    }

    /// The location matcher (photo import, visit pipeline) resolves each sample to its subdivision.
    func testBoundaryMatcherResolvesSubdivisions() {
        for sample in Self.samples {
            let match = GeoLocationMatcher.matchCoordinateNonisolated(
                CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon))
            XCTAssertEqual(match?.countryCode, sample.cc, "\(sample.cc)-\(sample.code)")
            XCTAssertEqual(match?.stateCode, "\(sample.cc)-\(sample.code)", "\(sample.cc)-\(sample.code)")
            let name = GeographicData.states(for: sample.cc).first { $0.id == sample.code }?.name
            XCTAssertEqual(match?.stateName, name, "\(sample.cc)-\(sample.code)")
        }
    }

    /// Map tap detection hit-tests the parsed overlays with MKPolygonRenderer; exactly one
    /// subdivision overlay must contain each sample.
    func testMapOverlaysHitTestToOneSubdivision() {
        for cc in Self.countries {
            let boundaries = GeoJSONParser.parseStates(forCountry: cc)
            XCTAssertFalse(boundaries.isEmpty, cc)
            for boundary in boundaries {
                XCTAssertFalse(boundary.overlay.polygons.isEmpty, boundary.id)
                XCTAssertFalse(boundary.overlay.boundingMapRect.isNull, boundary.id)
            }
            for sample in Self.samples where sample.cc == cc {
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon))
                let hits = boundaries.filter { boundary in
                    boundary.overlay.polygons.contains { polygon in
                        let renderer = MKPolygonRenderer(polygon: polygon)
                        return renderer.path?.contains(renderer.point(for: point)) ?? false
                    }
                }
                XCTAssertEqual(hits.map(\.id), ["\(cc)-\(sample.code)"], "\(cc)-\(sample.code)")
            }
        }
    }

    func testIndonesiaTimeZonesComeFromVisitedProvinces() {
        let type = VisitedPlace.RegionType.indonesianProvince.rawValue
        let provinces = Set(GeographicData.states(for: "ID").map(\.id))
        XCTAssertTrue(Set(TimeZoneLocalStats.indonesianTimeZones.keys).isSubset(of: provinces))

        XCTAssertEqual(TimeZoneLocalStats.calculate(visitedCountries: ["ID"]).visitedZones, [7])
        let stats = TimeZoneLocalStats.calculate(
            visitedCountries: ["ID"], visitedStates: [(type, "JK"), (type, "BA"), (type, "PA")])
        XCTAssertEqual(stats.visitedZones, [7, 8, 9])
    }
}
