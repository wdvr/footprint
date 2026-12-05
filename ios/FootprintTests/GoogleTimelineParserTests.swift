import XCTest
@testable import Footprint

/// Google Maps Timeline export parsing (#107) against realistic fixtures of each export layout.
final class GoogleTimelineParserTests: XCTestCase {
    private static var fixtureDirectory: URL {
        if let root = ProcessInfo.processInfo.environment["FOOTPRINT_REPO_ROOT"] {
            return URL(fileURLWithPath: root).appendingPathComponent("ios/FootprintTests/Fixtures/Timeline")
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Timeline")
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Self.fixtureDirectory.appendingPathComponent(name))
    }

    private func date(_ iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: iso) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: iso)!
    }

    // MARK: - Current on-device exports

    func testAndroidTimelineExport() throws {
        let result = try GoogleTimelineParser.parse(fixture("android_timeline.json"))

        XCTAssertEqual(result.format, .androidDevice)
        XCTAssertEqual(result.visits, 2)
        XCTAssertEqual(result.activities, 2)
        XCTAssertEqual(result.pathPoints, 2)
        XCTAssertEqual(result.rawPositions, 1)
        // Visit without a location, unparseable path point, out-of-range raw position.
        XCTAssertEqual(result.skippedEntries, 3)
        // Endpoints plus 6-hourly fills across the 86 h and 78 h visits.
        XCTAssertEqual(result.samples.count, 37)
        XCTAssertTrue(result.samples.allSatisfy { $0.source == .timeline })
        XCTAssertEqual(result.samples.map(\.timestamp), result.samples.map(\.timestamp).sorted())

        let first = try XCTUnwrap(result.samples.first)
        XCTAssertEqual(first.timestamp, date("2024-06-01T16:02:11Z"))
        XCTAssertEqual(first.latitude, 51.0543422, accuracy: 1e-9)
        XCTAssertEqual(first.longitude, 3.7174243, accuracy: 1e-9)
        XCTAssertEqual(first.horizontalAccuracy, GoogleTimelineParser.visitAccuracyMeters)
        XCTAssertEqual(result.lastDate, date("2024-06-08T16:31:00Z"))

        let raw = try XCTUnwrap(result.samples.first { $0.timestamp == date("2024-06-06T09:44:37Z") })
        XCTAssertEqual(raw.horizontalAccuracy, 13)
        XCTAssertEqual(raw.latitude, 48.8583701, accuracy: 1e-9)
    }

    func testIOSLocationHistoryExport() throws {
        let result = try GoogleTimelineParser.parse(fixture("ios_location_history.json"))

        XCTAssertEqual(result.format, .iOSDevice)
        XCTAssertEqual(result.visits, 2)
        XCTAssertEqual(result.activities, 1)
        // Path offsets are minutes from the segment start; a point without one is skipped.
        XCTAssertEqual(result.pathPoints, 2)
        XCTAssertEqual(result.skippedEntries, 2)
        XCTAssertEqual(result.samples.count, 13)
        XCTAssertEqual(result.firstDate, date("2023-09-14T02:40:00Z"))

        let pathPoint = try XCTUnwrap(result.samples.first { $0.timestamp == date("2023-09-14T16:24:00Z") })
        XCTAssertEqual(pathPoint.latitude, 37.7, accuracy: 1e-9)
        XCTAssertEqual(pathPoint.longitude, -122.4, accuracy: 1e-9)
    }

    // MARK: - Legacy Takeout

    func testTakeoutSemanticLocationHistory() throws {
        let result = try GoogleTimelineParser.parse(fixture("takeout_semantic_2019_APRIL.json"))

        XCTAssertEqual(result.format, .takeoutSemantic)
        XCTAssertEqual(result.visits, 2)
        XCTAssertEqual(result.activities, 1)
        XCTAssertEqual(result.pathPoints, 1)
        XCTAssertEqual(result.skippedEntries, 2)
        XCTAssertEqual(result.samples.count, 15)

        let prague = try XCTUnwrap(result.samples.first)
        XCTAssertEqual(prague.timestamp, Date(timeIntervalSince1970: 1_554_272_037))
        XCTAssertEqual(prague.latitude, 50.0506312, accuracy: 1e-9)
        XCTAssertEqual(prague.longitude, 14.3439906, accuracy: 1e-9)
        XCTAssertEqual(result.lastDate, date("2019-04-06T09:00:00Z"))
    }

    func testTakeoutRecords() throws {
        let result = try GoogleTimelineParser.parse(fixture("takeout_records.json"))

        XCTAssertEqual(result.format, .takeoutRecords)
        XCTAssertEqual(result.rawPositions, 2)
        // (0, 0) and a record without coordinates.
        XCTAssertEqual(result.skippedEntries, 2)
        XCTAssertEqual(result.samples.map(\.timestamp), [date("2016-03-01T14:00:00Z"), date("2016-03-01T15:00:00Z")])
        XCTAssertEqual(result.samples.map(\.horizontalAccuracy), [12, 8])
    }

    func testByteOrderMarkIsIgnored() throws {
        let result = try GoogleTimelineParser.parse(fixture("takeout_semantic_with_bom.json"))
        XCTAssertEqual(result.format, .takeoutSemantic)
        XCTAssertEqual(result.samples.count, 3)
    }

    // MARK: - Malformed input

    func testTruncatedFileIsNotJSON() throws {
        XCTAssertThrowsError(try GoogleTimelineParser.parse(fixture("malformed_truncated.json"))) {
            XCTAssertEqual($0 as? GoogleTimelineParseError, .notJSON)
        }
    }

    func testOtherJSONIsUnrecognized() throws {
        XCTAssertThrowsError(try GoogleTimelineParser.parse(fixture("not_timeline.json"))) {
            XCTAssertEqual($0 as? GoogleTimelineParseError, .unrecognizedFormat)
        }
        for json in ["[1, 2, 3]", "[{\"foo\": 1}]", "\"text\"", "42", "null"] {
            XCTAssertThrowsError(try GoogleTimelineParser.parse(Data(json.utf8)), json) {
                XCTAssertEqual($0 as? GoogleTimelineParseError, .unrecognizedFormat, json)
            }
        }
    }

    func testExportWithoutLocationsHasNoData() throws {
        XCTAssertThrowsError(try GoogleTimelineParser.parse(fixture("empty_timeline.json"))) {
            XCTAssertEqual($0 as? GoogleTimelineParseError, .noLocationData)
        }
        XCTAssertThrowsError(try GoogleTimelineParser.parse(Data("[]".utf8))) {
            XCTAssertEqual($0 as? GoogleTimelineParseError, .noLocationData)
        }
    }

    func testEmptyAndBinaryInputIsNotJSON() {
        for data in [Data(), Data([0xFF, 0xD8, 0xFF, 0xE0]), Data([0xEF, 0xBB, 0xBF])] {
            XCTAssertThrowsError(try GoogleTimelineParser.parse(data)) {
                XCTAssertEqual($0 as? GoogleTimelineParseError, .notJSON)
            }
        }
    }

    func testWrongTypesAreSkippedNotFatal() throws {
        let json = """
        {"semanticSegments": [
          42, "segment", null,
          {"startTime": 5, "visit": {"topCandidate": {"placeLocation": {"latLng": "10°, 10°"}}}},
          {"startTime": "2024-01-01T10:00:00Z", "visit": {"topCandidate": {"placeLocation": {"latLng": [10, 10]}}}},
          {"startTime": "2024-01-01T10:00:00Z", "activity": {"start": "nowhere", "end": null}},
          {"startTime": "2024-01-01T10:00:00Z", "timelinePath": "oops"},
          {"startTime": "2024-01-01T12:00:00Z", "endTime": "2024-01-01T11:00:00Z",
           "visit": {"topCandidate": {"placeLocation": {"latLng": "52.37°, 4.89°"}}}}
        ]}
        """
        let result = try GoogleTimelineParser.parse(Data(json.utf8))
        // Only the last visit is usable; its end precedes its start, so it yields one sample.
        XCTAssertEqual(result.visits, 1)
        XCTAssertEqual(result.samples.count, 1)
        XCTAssertEqual(result.skippedEntries, 7)
    }

    // MARK: - Values

    func testCoordinateFormats() {
        let degrees = GoogleTimelineParser.coordinate("51.0543422°, 3.7174243°")
        XCTAssertEqual(degrees?.latitude ?? 0, 51.0543422, accuracy: 1e-9)
        XCTAssertEqual(degrees?.longitude ?? 0, 3.7174243, accuracy: 1e-9)
        let geo = GoogleTimelineParser.coordinate("geo:-33.8688,151.2093;u=35")
        XCTAssertEqual(geo?.latitude ?? 0, -33.8688, accuracy: 1e-9)
        XCTAssertEqual(geo?.longitude ?? 0, 151.2093, accuracy: 1e-9)
        XCTAssertNotNil(GoogleTimelineParser.coordinate(["latLng": "1.5°, -2.5°"]))
        XCTAssertNotNil(GoogleTimelineParser.coordinate(["LatLng": "1.5°, -2.5°"]))

        for invalid: Any? in [nil, "", "51.05", "abc, def", "91°, 0°", "0°, 181°", "0°, 0°", "nan, 1", 51.05, ["lat": 1]] {
            XCTAssertNil(GoogleTimelineParser.coordinate(invalid), "\(String(describing: invalid))")
        }
    }

    func testDateFormats() {
        XCTAssertEqual(GoogleTimelineParser.date("2024-06-01T18:02:11.000+02:00"), date("2024-06-01T16:02:11Z"))
        XCTAssertEqual(GoogleTimelineParser.date("2024-06-01T16:02:11Z"), date("2024-06-01T16:02:11Z"))
        XCTAssertEqual(GoogleTimelineParser.date("1554272037000"), Date(timeIntervalSince1970: 1_554_272_037))
        XCTAssertEqual(GoogleTimelineParser.date("1554272037"), Date(timeIntervalSince1970: 1_554_272_037))
        XCTAssertEqual(GoogleTimelineParser.date(1_554_272_037_000), Date(timeIntervalSince1970: 1_554_272_037))
        for invalid: Any? in [nil, "", "yesterday", "2024-13-45T99:00:00Z", ["time": "x"], 5, "1970-01-01T00:00:00Z",
                              1e300, -9.3e18, "99999999999999999999", Double.nan] {
            XCTAssertNil(GoogleTimelineParser.date(invalid), "\(String(describing: invalid))")
        }
    }

    func testLongVisitIsFilledSoNoGapExceedsTheFillInterval() throws {
        let json = """
        {"semanticSegments": [{"startTime": "2024-01-01T00:00:00Z", "endTime": "2024-01-04T01:00:00Z",
          "visit": {"topCandidate": {"placeLocation": {"latLng": "52.37°, 4.89°"}}}}]}
        """
        let samples = try GoogleTimelineParser.parse(Data(json.utf8)).samples
        XCTAssertEqual(samples.first?.timestamp, date("2024-01-01T00:00:00Z"))
        XCTAssertEqual(samples.last?.timestamp, date("2024-01-04T01:00:00Z"))
        let gaps = zip(samples.dropFirst(), samples).map { $0.timestamp.timeIntervalSince($1.timestamp) }
        XCTAssertEqual(samples.count, 14)
        XCTAssertTrue(gaps.allSatisfy { $0 > 0 && $0 <= GoogleTimelineParser.stayFillInterval })
    }

    // MARK: - Multiple files

    func testMultipleFilesMergeAndReportFailures() throws {
        let files = try [
            fixture("takeout_semantic_2019_APRIL.json"),
            fixture("malformed_truncated.json"),
            fixture("takeout_semantic_with_bom.json"),
            fixture("not_timeline.json"),
        ]
        let (result, failures) = GoogleTimelineParser.parse(files: files)

        let merged = try XCTUnwrap(result)
        XCTAssertEqual(merged.samples.count, 18)
        XCTAssertEqual(merged.visits, 3)
        XCTAssertEqual(merged.samples.map(\.timestamp), merged.samples.map(\.timestamp).sorted())
        XCTAssertEqual(failures, [1: .notJSON, 3: .unrecognizedFormat])
    }

    func testAllFilesFailing() throws {
        let (result, failures) = GoogleTimelineParser.parse(files: [try fixture("empty_timeline.json")])
        XCTAssertNil(result)
        XCTAssertEqual(failures, [0: .noLocationData])
    }
}
