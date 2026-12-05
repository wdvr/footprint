import AVFoundation
import CoreGraphics
import XCTest
@testable import Footprint

/// Track C (Dec 1 2026): the export overhaul's pinned behaviors.
/// Segments + manifest resume, the segment math, the playback jump the
/// lanes rely on, and the branding stamp placement the merged
/// pixel-buffer pass depends on.
final class PlaybackExportResumeTests: XCTestCase {

    // MARK: - Segment math

    func testSegmentRangesCoverThePlanExactly() {
        for (frames, size) in [(1, 300), (300, 300), (301, 300), (7201, 300), (81, 30), (60, 30)] {
            let count = PlaybackExportSegments.count(totalFrames: frames, segmentSize: size)
            let ranges = (0..<count).map {
                PlaybackExportSegments.range(index: $0, totalFrames: frames, segmentSize: size)
            }
            XCTAssertEqual(ranges.first?.lowerBound, 0)
            XCTAssertEqual(ranges.last?.upperBound, frames)
            XCTAssertEqual(ranges.reduce(0) { $0 + $1.count }, frames, "frames=\(frames) size=\(size)")
            for pair in zip(ranges, ranges.dropFirst()) {
                XCTAssertEqual(pair.0.upperBound, pair.1.lowerBound, "gap or overlap at frames=\(frames)")
            }
        }
        XCTAssertEqual(PlaybackExportSegments.count(totalFrames: 0, segmentSize: 300), 0)
    }

    // MARK: - Manifest + job store

    private func makeStore() -> (PlaybackExportJobStore, PlaybackExportManifest) {
        let fingerprint = "test-\(UUID().uuidString)"
        let store = PlaybackExportJobStore(fingerprint: fingerprint)
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 10)
        let manifest = store.manifest(forPlan: plan, segmentSize: 30)
        return (store, manifest)
    }

    func testManifestRoundTripAndMissingSegmentFileUnmarks() throws {
        let pair = makeStore()
        let store = pair.0
        var manifest = pair.1
        XCTAssertEqual(manifest.segments.count, 3)   // 81 frames / 30
        XCTAssertEqual(manifest.segments[2].frameCount, 21)
        XCTAssertFalse(manifest.isFullyRendered)

        // A segment is only complete when its file exists: mark all
        // three, but write a file for just the first two.
        for index in 0..<2 {
            try Data("x".utf8).write(to: store.segmentURL(index))
        }
        manifest.segments[0].isComplete = true
        manifest.segments[1].isComplete = true
        manifest.segments[2].isComplete = true
        store.saveManifest(manifest)

        let loaded = try XCTUnwrap(store.loadManifest())
        XCTAssertTrue(loaded.segments[0].isComplete)
        XCTAssertTrue(loaded.segments[1].isComplete)
        XCTAssertFalse(loaded.segments[2].isComplete, "no file on disk, so not complete")
        XCTAssertEqual(loaded.completedFrames, 60)
        XCTAssertFalse(loaded.isFullyRendered)

        // The fingerprint is part of the job identity: a manifest for a
        // different plan does not load.
        let other = PlaybackExportJobStore(fingerprint: "test-other-\(UUID().uuidString)")
        XCTAssertNil(other.loadManifest())
        store.discard()
        XCTAssertNil(store.loadManifest())
    }

    func testFingerprintChangesWithSettings() {
        let playback = makePlayback()
        let base = PlaybackExportFingerprint.make(
            playback: playback, speed: .normal, trailMode: .keep,
            size: CGSize(width: 300, height: 300), scale: 1, framesPerSecond: 10)
        let faster = PlaybackExportFingerprint.make(
            playback: playback, speed: .double, trailMode: .keep,
            size: CGSize(width: 300, height: 300), scale: 1, framesPerSecond: 10)
        let faded = PlaybackExportFingerprint.make(
            playback: playback, speed: .normal, trailMode: .fade,
            size: CGSize(width: 300, height: 300), scale: 1, framesPerSecond: 10)
        XCTAssertNotEqual(base, faster)
        XCTAssertNotEqual(base, faded)
        XCTAssertEqual(base, PlaybackExportFingerprint.make(
            playback: playback, speed: .normal, trailMode: .keep,
            size: CGSize(width: 300, height: 300), scale: 1, framesPerSecond: 10),
            "same settings, same fingerprint (that is what makes resume find the job)")
    }

    // MARK: - Playback jump (the lane segment start)

    /// A lane starts a segment by rewinding and jumping straight to the
    /// segment's start time. That must land in exactly the state small
    /// steps reach, or segment boundaries would show a different frame
    /// than a continuous render.
    func testJumpAdvanceMatchesSteppedAdvance() {
        var stepped = makePlayback()
        var jumped = makePlayback()
        stepped.rewind()
        jumped.rewind()
        let target = stepped.duration * 0.6
        var t = 0.0
        while t < target {
            let step = min(0.5, target - t)
            stepped.advance(by: step)
            t += step
        }
        jumped.advance(by: target)
        XCTAssertEqual(stepped.revealedCount, jumped.revealedCount)
        XCTAssertEqual(stepped.journeyTrail.count, jumped.journeyTrail.count)
        XCTAssertEqual(stepped.journeyTip?.latitude ?? -999, jumped.journeyTip?.latitude ?? -999, accuracy: 1e-9)
        XCTAssertEqual(stepped.journeyTip?.longitude ?? -999, jumped.journeyTip?.longitude ?? -999, accuracy: 1e-9)
        XCTAssertEqual(stepped.visibleCountryCodes, jumped.visibleCountryCodes)
    }

    // MARK: - Branding stamp placement

    /// The merged pixel-buffer pass draws the base image full-frame and
    /// the stamps into sub-rects of the raw buffer. This test settles
    /// the orientation question: the wordmark stamp (drawn at the
    /// bottom-left as a player sees it) must land in the buffer's high
    /// memory rows. If the platform flips sub-rect draws, this fails
    /// and the stamp rect math in `pixelBuffer(from:pool:stamps:...)`
    /// must be flipped with it.
    func testWordmarkStampLandsAtBottomLeft() throws {
        let size = CGSize(width: 100, height: 80)
        let pool = try makePool(width: 100, height: 80)
        // Base: solid black. Stamp: an ASYMMETRIC canvas (magenta on
        // its top half, cyan on its bottom half) at the wordmark rect,
        // so the test pins the stamp's internal orientation too, not
        // just its bounding box: a vertically flipped stamp swaps the
        // halves and fails.
        let base = solidImage(width: 100, height: 80, red: 0, green: 0, blue: 0)
        let stampImage = UIGraphicsImageRenderer(
            size: CGSize(width: 30, height: 10),
            format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; return f }()
        ).image { context in
            UIColor(red: 1, green: 0, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 5))
            UIColor(red: 0, green: 1, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 5, width: 30, height: 5))
        }
        let stamps = BrandingStamps(
            wordmark: BrandingStamps.Stamp(image: stampImage,
                                           pointRect: CGRect(x: 16, y: 80 - 16 - 10 - 6, width: 30, height: 10)),
            finalLine: nil)
        let buffer = try XCTUnwrap(PlaybackFrameEncoder.pixelBuffer(
            from: base, pool: pool, stamps: stamps, isFinalFrame: false, scale: 1))
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let baseAddress = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        func pixel(x: Int, yFromTop: Int) -> (b: Int, g: Int, r: Int) {
            let p = baseAddress.advanced(by: yFromTop * bytesPerRow + x * 4)
            return (Int(p.load(as: UInt8.self)), Int(p.advanced(by: 1).load(as: UInt8.self)),
                    Int(p.advanced(by: 2).load(as: UInt8.self)))
        }
        // The stamp's rect in points is y 48..58 from the top of an
        // 80pt image; as a player sees it, that is the bottom-left.
        // The canvas's TOP half (magenta) must sit in the rect's upper
        // rows (48..52) and its bottom half (cyan) in the lower rows.
        let magentaPixel = pixel(x: 20, yFromTop: 50)
        XCTAssertGreaterThan(magentaPixel.r, 200, "stamp top half (magenta) should be at the rect's upper rows")
        XCTAssertLessThan(magentaPixel.g, 60)
        XCTAssertGreaterThan(magentaPixel.b, 200)
        let cyanPixel = pixel(x: 20, yFromTop: 55)
        XCTAssertLessThan(cyanPixel.r, 60, "stamp bottom half (cyan) should be at the rect's lower rows")
        XCTAssertGreaterThan(cyanPixel.g, 200)
        XCTAssertGreaterThan(cyanPixel.b, 200)
        let topPixel = pixel(x: 20, yFromTop: 5)
        XCTAssertLessThan(topPixel.r, 60, "nothing should be stamped at the top")
    }

    // MARK: - End-to-end resume

    /// The core Track C promise: an export stopped mid-job keeps its
    /// finished segments, and the next export renders only the rest.
    /// One lane and a one-segment budget make the stop deterministic.
    /// (@MainActor like the existing suite's export calls: the exporter
    /// is main-actor bound, and a nonisolated test sending it across an
    /// await is a Swift 6 error.)
    @MainActor
    func testExportResumesFromSavedSegments() async throws {
        let playback = makePlayback()
        let size = CGSize(width: 300, height: 300)
        let fingerprint = PlaybackExportFingerprint.make(
            playback: playback, speed: .normal, trailMode: .keep,
            size: size, scale: 1, framesPerSecond: 10)
        let store = PlaybackExportJobStore(fingerprint: fingerprint)
        store.discard()

        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = 10
        exporter.settleMilliseconds = 5
        exporter.segmentFrameCount = 30     // 81 frames -> 3 segments
        exporter.laneCount = 1
        exporter.maxSegmentsPerRun = 1

        await exporter.export(playback: playback, speed: .normal, size: size,
                              scale: 1, trailMode: .keep)
        guard case .paused = exporter.phase else {
            return XCTFail("first run should pause after one segment, got \(exporter.phase)")
        }
        let afterFirst = try XCTUnwrap(store.loadManifest())
        XCTAssertEqual(afterFirst.segments.filter(\.isComplete).count, 1)
        XCTAssertEqual(afterFirst.completedFrames, 30)
        XCTAssertEqual(exporter.progress, 30.0 / 81.0, accuracy: 0.001)
        let segmentZero = store.segmentURL(0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: segmentZero.path))
        let segmentZeroModified = try FileManager.default
            .attributesOfItem(atPath: segmentZero.path)[.modificationDate] as? Date

        // Second run, same budget: renders exactly one more segment,
        // and the first run's segment file is NOT touched.
        await exporter.export(playback: playback, speed: .normal, size: size,
                              scale: 1, trailMode: .keep)
        guard case .paused = exporter.phase else {
            return XCTFail("second run should pause after its segment, got \(exporter.phase)")
        }
        let afterSecond = try XCTUnwrap(store.loadManifest())
        XCTAssertEqual(afterSecond.segments.filter(\.isComplete).count, 2)
        XCTAssertEqual(afterSecond.completedFrames, 60)
        let segmentZeroModifiedAfterResume = try FileManager.default
            .attributesOfItem(atPath: segmentZero.path)[.modificationDate] as? Date
        XCTAssertEqual(segmentZeroModified, segmentZeroModifiedAfterResume,
                       "a resume must not re-render a finished segment")

        exporter.maxSegmentsPerRun = .max
        await exporter.export(playback: playback, speed: .normal, size: size,
                              scale: 1, trailMode: .keep)
        guard case .finished(let url) = exporter.phase else {
            return XCTFail("third run should finish, got \(exporter.phase)")
        }
        // The movie covers the whole plan (the existing suite's shape).
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let plan = PlaybackExportPlan(duration: playback.duration, speed: .normal, framesPerSecond: 10)
        XCTAssertEqual(duration, plan.videoDuration, accuracy: 0.3)
        // A finished job cleans up after itself.
        XCTAssertNil(store.loadManifest())
    }

    // MARK: - Fixtures

    /// The same fixture shape as PlaybackExportTests: two located stops
    /// 30 days apart, which the pacing prices at exactly 8 s.
    private func makePlayback() -> TimelinePlayback {
        let t0 = Date(timeIntervalSince1970: 1_600_000_000)
        let country = VisitedPlace.RegionType.country.rawValue
        return TimelinePlayback(stops: [
            TimelineStop(id: "country:FR", date: t0,
                         regionType: country, regionCode: "FR", regionName: "FR",
                         countryCode: "FR",
                         coordinate: GeoPoint(latitude: 48.85, longitude: 2.35)),
            TimelineStop(id: "country:JP", date: t0.addingTimeInterval(30 * 86_400),
                         regionType: country, regionCode: "JP", regionName: "JP",
                         countryCode: "JP",
                         coordinate: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
    }

    private func solidImage(width: Int, height: Int, red: Int, green: Int, blue: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .image { context in
                UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255,
                        blue: CGFloat(blue) / 255, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
    }

    private func makePool(width: Int, height: Int) throws -> CVPixelBufferPool {
        var pool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(
            nil,
            [kCVPixelBufferPoolMinimumBufferCountKey: 1] as CFDictionary,
            [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
             kCVPixelBufferWidthKey: width,
             kCVPixelBufferHeightKey: height] as CFDictionary,
            &pool)
        XCTAssertEqual(status, kCVReturnSuccess)
        return try XCTUnwrap(pool)
    }
}
