import AVFoundation
import XCTest

@testable import Footprint

/// Fix round 2 (owner review of build 2824, Nov 29 2026):
/// 1. Pyramids in empty countryside: mis-styled catalog entries (a basin,
///    a tree, desert parks all drew as the snow-capped peak; a Cleveland
///    museum drew as Giza) promoted by the representative rules, plus
///    duplicate places entered twice. Pins: the data audit and the
///    glyph/dot restraint.
/// 2/5. Landmarks and flags disappearing, and no Mount Rushmore: tier
///    gates removed whole tiers by zoom and the representative promotion
///    stopped at the widest gate. Pins: representatives are glyphs at
///    every zoom, everything else earned stands as a dot, flags never
///    leave, and the iconic US landmarks are present, earnable and shown.
/// 3. Truncated date chips: the flag image sizes to its content now.
/// 6. Export frame reuse: the cache contract and an end-to-end export
///    that reuses watched frames and renders only the gaps.
@MainActor
final class PlaybackFixRound2Tests: XCTestCase {
    private let byID = Dictionary(uniqueKeysWithValues: Landmark.catalog.map { ($0.id, $0) })

    // MARK: - 1. The pyramid audit

    func testNoUnitedStatesPyramidsAndNoLyingGlyphs() {
        // The only US .pyramid was a Cleveland museum; a pyramid glyph in
        // the US is always a data bug (the real pyramids are elsewhere).
        XCTAssertFalse(Landmark.catalog.contains { $0.countryCode == "US" && $0.style == .pyramid })
        // The entries that drew snow-capped peaks over the desert Southwest
        // and other wrong places, with their corrected glyphs.
        XCTAssertEqual(byID["badwaterbasin"]?.style, .dune)   // a salt-flat basin
        XCTAssertEqual(byID["joshuatree"]?.style, .dune)      // a desert park
        XCTAssertEqual(byID["generalsherman"]?.style, .tree)  // a giant sequoia
        XCTAssertEqual(byID["napalicoast"]?.style, .island)   // a coastline
        XCTAssertEqual(byID["kenaifjords"]?.style, .water)    // fjords
        XCTAssertEqual(byID["greatsmokymountains"]?.style, .tree) // a forested range
        XCTAssertEqual(byID["rockandrollhall"]?.style, .dome) // a museum
        // Genuine peaks keep the peak.
        XCTAssertEqual(byID["rushmore"]?.style, .peak)
        XCTAssertEqual(byID["denali"]?.style, .peak)
        XCTAssertEqual(byID["mountrainier"]?.style, .peak)
    }

    func testNoPlaceIsInTheCatalogTwice() {
        // The same sight entered once as a curated landmark and once as a
        // UNESCO bulk import drew two icons (or crowded its own twin out).
        let names = Landmark.catalog.map { "\($0.countryCode)|\($0.name)" }
        let duplicates = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys
        XCTAssertTrue(duplicates.isEmpty, "duplicate places: \(duplicates.sorted())")
        for removed in ["lakebaikalru", "ngorongorotz", "serengetinationalpark",
                        "olympicnationalpark", "evergladesnationalpark",
                        "carlsbadcavernsnationalpark", "grosmornenationalpark",
                        "galapagosislands", "kakadunationalpark",
                        "hawaiivolcanoesnationalpark", "redwoodnationalandstateparks",
                        "summerpalaceanimperialgardenin"] {
            XCTAssertNil(byID[removed], "\(removed) is a duplicate and must stay removed")
        }
    }

    // MARK: - 2/5. Persistence and the iconic landmarks

    /// Iconic US landmarks: present in the catalog at the right place,
    /// earnable from where a visitor actually stands, and shown on the map.
    func testIconicUSLandmarksArePresentEarnableAndShown() {
        let cases: [(id: String, lat: Double, lon: Double, standLat: Double, standLon: Double)] = [
            // Keystone, SD: the town a Rushmore visitor actually stays in.
            ("rushmore", 43.8791, -103.4591, 43.8956, -103.4186),
            // The South Rim visitor area.
            ("grandcanyon", 36.1069, -112.1129, 36.0619, -112.1077),
            // Old Faithful's own boardwalk.
            ("yellowstone", 44.4605, -110.8281, 44.4605, -110.8281),
            // Liberty Island.
            ("liberty", 40.6892, -74.0445, 40.6892, -74.0445),
            // The bridge's south-east viewing area.
            ("goldengate", 37.8080, -122.4750, 37.8075, -122.4747),
        ]
        for c in cases {
            let landmark = try? XCTUnwrap(byID[c.id], "missing landmark \(c.id)")
            guard let landmark else { continue }
            XCTAssertEqual(landmark.coordinate.latitude, c.lat, accuracy: 0.001, c.id)
            XCTAssertEqual(landmark.coordinate.longitude, c.lon, accuracy: 0.001, c.id)
            let stand = VisitPoint(coordinate: GeoPoint(latitude: c.standLat, longitude: c.standLon),
                                   date: Date(timeIntervalSince1970: 1_600_000_000))
            XCTAssertNotNil(landmark.earnedDate(among: [stand]),
                            "\(c.id) is not earnable from where its visitors stand")
        }
    }

    func testRushmoreIsTheSouthDakotaFaceAtContinentalZoom() {
        // The owner's exact complaint: no Mount Rushmore on the wide US
        // view. Rushmore is South Dakota's representative, and
        // representatives are glyphs at every gate now.
        let selection = LandmarkDisplaySelector.selection(
            Landmark.catalog, center: GeoPoint(latitude: 39.8, longitude: -98.5),
            latitudeDelta: 50, longitudeDelta: 60)
        XCTAssertTrue(selection.glyphs.contains { $0.id == "rushmore" },
                      "Rushmore missing from the continental glyphs: \(selection.glyphs.map(\.id))")
        // Badlands, 100 km east, loses the glyph spacing pass against
        // Rushmore but must not disappear: it stands as a dot.
        XCTAssertTrue(selection.dots.contains { $0.id == "badlands" },
                      "Badlands vanished instead of standing as a dot")
    }

    func testIconicLandmarksShowAsGlyphsAtRegionalZoom() {
        let framings: [(id: String, lat: Double, lon: Double, span: Double)] = [
            ("grandcanyon", 36.1069, -112.1129, 12),
            ("yellowstone", 44.4605, -110.8281, 12),
            ("liberty", 40.6892, -74.0445, 8),
            ("goldengate", 37.8080, -122.4750, 8),
        ]
        for f in framings {
            let glyphs = LandmarkDisplaySelector.select(
                Landmark.catalog, center: GeoPoint(latitude: f.lat, longitude: f.lon),
                latitudeDelta: f.span, longitudeDelta: f.span)
            XCTAssertTrue(glyphs.contains { $0.id == f.id },
                          "\(f.id) is not a glyph at its own regional framing: \(glyphs.map(\.id))")
        }
    }

    func testEveryEarnedLandmarkInFrameStandsInSomeForm() {
        // The persistence contract: at any framing, an earned landmark in
        // the region is a glyph or a dot, never nothing (up to the dot cap,
        // which this framing stays under).
        let center = GeoPoint(latitude: 47, longitude: 10)
        let selection = LandmarkDisplaySelector.selection(
            Landmark.catalog, center: center, latitudeDelta: 9, longitudeDelta: 9)
        let standing = Set(selection.glyphs.map(\.id)).union(selection.dots.map(\.id))
        let inRegion = Landmark.catalog.filter {
            abs($0.coordinate.latitude - center.latitude) <= 9 * 0.6
                && abs($0.coordinate.longitude - center.longitude) <= 9 * 0.6
        }
        XCTAssertLessThanOrEqual(inRegion.count, selection.glyphs.count + LandmarkDisplaySelector.maxDots)
        for landmark in inRegion {
            XCTAssertTrue(standing.contains(landmark.id), "\(landmark.id) earned a place but stands in no form")
        }
    }

    // MARK: - 2/3. Flags: persistence, the label rule, the chip size

    func testFlagDateLabelDropsOnlyWhenZoomedFarOut() {
        XCTAssertTrue(EntryFlagPresentation.showsDateLabel(latitudeDelta: 10))
        XCTAssertTrue(EntryFlagPresentation.showsDateLabel(latitudeDelta: 30))
        XCTAssertFalse(EntryFlagPresentation.showsDateLabel(latitudeDelta: 30.1))
        XCTAssertFalse(EntryFlagPresentation.showsDateLabel(latitudeDelta: 90))
    }

    func testFlagChipSizesToItsDate() {
        let flag = EntryFlag(stopIndex: 0, countryCode: "FR",
                             coordinate: GeoPoint(latitude: 48.85, longitude: 2.35),
                             date: Date(timeIntervalSince1970: 1_493_000_000)) // 04/2017
        XCTAssertEqual(flag.dateLabel, "04/2017")
        let image = try? XCTUnwrap(EntryFlagAnnotationView.image(for: flag))
        guard let image else { return }
        // The old fixed canvas was 44 pt wide and ellipsized the caption to
        // "04/2...". The content-sized canvas must be wider than that.
        XCTAssertGreaterThan(image.size.width, 44,
                             "flag chip is still the truncating fixed canvas: \(image.size)")
        // And the bare (far-zoom) form keeps the flag, at the pole's width.
        let bare = EntryFlagAnnotationView.image(for: flag, showsLabel: false)
        XCTAssertNotNil(bare)
        XCTAssertEqual(bare?.size.width ?? 0, 40, accuracy: 1)
    }

    // MARK: - 6. Frame cache and export reuse

    private func solidImage(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.setFillColor(UIColor.systemGreen.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testFrameCacheFindsNearestWithinTolerance() {
        let cache = PlaybackFrameCache(pixelSize: CGSize(width: 200, height: 400))
        XCTAssertNil(cache.frame(nearPlaybackTime: 10, tolerance: 0.05))
        cache.store(solidImage(CGSize(width: 200, height: 400)), atPlaybackTime: 10)
        cache.store(solidImage(CGSize(width: 200, height: 400)), atPlaybackTime: 20)
        // Storing encodes and writes off-thread; give it a moment.
        let deadline = Date().addingTimeInterval(5)
        while cache.count < 2, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertEqual(cache.count, 2)
        XCTAssertNotNil(cache.frame(nearPlaybackTime: 10.04, tolerance: 0.05))
        XCTAssertNotNil(cache.frame(nearPlaybackTime: 19.9, tolerance: 0.2))
        XCTAssertNil(cache.frame(nearPlaybackTime: 15, tolerance: 0.2), "5 s away is a miss, not a reuse")
        cache.clear()
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.frame(nearPlaybackTime: 10, tolerance: 1))
    }

    /// The export of the standard 8 s fixture with a cache holding every
    /// planned frame (a full watch at the export speed): it must finish
    /// with the planned duration, and its wall time is logged for the
    /// round's before/after record.
    func testExportReusingWatchedFrames() async throws {
        let url = try await exportFixtureWithCache(fillEveryFrame: true)
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 10)
        try await assertVideo(url, expectedDuration: plan.videoDuration)
    }

    /// The same export with only every third frame cached (a scrubbed or
    /// partly watched timeline): the gaps render on the fallback path and
    /// the result is still the planned video.
    func testExportReusingPartialCacheRendersGaps() async throws {
        let url = try await exportFixtureWithCache(fillEveryFrame: false)
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 10)
        try await assertVideo(url, expectedDuration: plan.videoDuration)
    }

    private func exportFixtureWithCache(fillEveryFrame: Bool) async throws -> URL {
        let t0 = Date(timeIntervalSince1970: 1_600_000_000)
        func stop(_ code: String, day: Int, at point: GeoPoint) -> TimelineStop {
            TimelineStop(id: "country:\(code)", date: t0.addingTimeInterval(Double(day) * 86_400),
                         regionType: VisitedPlace.RegionType.country.rawValue, regionCode: code,
                         regionName: code, countryCode: code, coordinate: point)
        }
        let playback = TimelinePlayback(stops: [
            stop("FR", day: 0, at: GeoPoint(latitude: 48.85, longitude: 2.35)),
            stop("JP", day: 30, at: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
        let size = CGSize(width: 300, height: 300)
        let cache = PlaybackFrameCache(pixelSize: size)
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 10)
        for frame in 0..<plan.frameCount where fillEveryFrame || frame % 3 == 0 {
            cache.store(solidImage(size), atPlaybackTime: plan.playbackTime(atFrame: frame))
        }
        let deadline = Date().addingTimeInterval(10)
        while cache.count < (fillEveryFrame ? plan.frameCount : (plan.frameCount + 2) / 3),
              Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = 10
        exporter.settleMilliseconds = 5
        let start = Date()
        await exporter.export(playback: playback, speed: .normal,
                              size: size, scale: 1, trailMode: .keep, frameCache: cache)
        NSLog("REPRO export-cache: fillEvery=\(fillEveryFrame) frames=\(plan.frameCount) "
            + "wallSeconds=\(Date().timeIntervalSince(start))")
        guard case .finished(let url) = exporter.phase else {
            XCTFail("export did not finish: \(exporter.phase)")
            throw ExportWithCacheError.didNotFinish
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func assertVideo(_ url: URL, expectedDuration: Double) async throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, expectedDuration, accuracy: 0.3)
    }

    private enum ExportWithCacheError: Error { case didNotFinish }
}
