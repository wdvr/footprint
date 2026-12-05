import AVFoundation
import XCTest

@testable import Footprint

/// Playback video export (Nov 28 2026): the frame plan's timing math, the
/// exporter's stepping contract, and end-to-end renders on the simulator
/// whose files must come out at the planned duration.
@MainActor
final class PlaybackExportTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_600_000_000)

    private func stop(_ code: String, day: Int, at point: GeoPoint? = nil) -> TimelineStop {
        TimelineStop(id: "country:\(code)", date: t0.addingTimeInterval(Double(day) * 86_400),
                     regionType: VisitedPlace.RegionType.country.rawValue, regionCode: code,
                     regionName: code, countryCode: code, coordinate: point)
    }

    /// Two located stops: the pacing prices this at exactly 8 s (its floor).
    private func fixturePlayback() -> TimelinePlayback {
        TimelinePlayback(stops: [
            stop("FR", day: 0, at: GeoPoint(latitude: 48.85, longitude: 2.35)),
            stop("JP", day: 30, at: GeoPoint(latitude: 35.68, longitude: 139.69)),
        ])
    }

    // MARK: - Plan math

    func testPlanAtNormalSpeed() {
        let plan = PlaybackExportPlan(duration: 40, speed: .normal, framesPerSecond: 30)
        XCTAssertEqual(plan.stepSeconds, 1.0 / 30, accuracy: 1e-9)
        // Frame 0 plus one frame per 1/30 s step over 40 s.
        XCTAssertEqual(plan.frameCount, 1201)
        XCTAssertEqual(plan.videoDuration, 1201.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(plan.playbackTime(atFrame: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(plan.playbackTime(atFrame: 600), 20, accuracy: 1e-9)
        // The last frame sits exactly on the end, never past it.
        XCTAssertEqual(plan.playbackTime(atFrame: plan.frameCount - 1), 40, accuracy: 1e-9)
        XCTAssertEqual(plan.mediaTime(atFrame: 30), 1, accuracy: 1e-9)
    }

    func testPlanAtQuadrupleSpeedRunsFourTimesShorter() {
        let plan = PlaybackExportPlan(duration: 40, speed: .quadruple, framesPerSecond: 30)
        XCTAssertEqual(plan.stepSeconds, 4.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(plan.frameCount, 301)
        XCTAssertEqual(plan.videoDuration, 301.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(plan.playbackTime(atFrame: plan.frameCount - 1), 40, accuracy: 1e-9)
    }

    func testPlanAtHalfSpeedRunsTwiceLonger() {
        let plan = PlaybackExportPlan(duration: 40, speed: .half, framesPerSecond: 30)
        XCTAssertEqual(plan.frameCount, 2401)
        XCTAssertEqual(plan.videoDuration, 2401.0 / 30, accuracy: 1e-9)
    }

    func testPlanWithNoDurationIsASingleFrame() {
        let plan = PlaybackExportPlan(duration: 0, speed: .normal, framesPerSecond: 30)
        XCTAssertEqual(plan.frameCount, 1)
        XCTAssertEqual(plan.playbackTime(atFrame: 0), 0, accuracy: 1e-9)
    }

    // MARK: - Stepping

    /// The exporter's contract: advancing a rewound playback by
    /// `plan.stepSeconds` once per frame (after frame 0) lands exactly on
    /// the end at the last frame, and never runs backwards or past it.
    func testSteppingLandsOnTheEndAtTheLastFrame() {
        let fixture = fixturePlayback()
        XCTAssertEqual(fixture.duration, 8, accuracy: 0.001)
        for speed in PlaybackSpeed.allCases {
            var playback = fixture
            let plan = PlaybackExportPlan(duration: playback.duration, speed: speed, framesPerSecond: 30)
            playback.rewind()
            var lastProgress = playback.progress
            for frame in 1..<plan.frameCount {
                playback.advance(by: plan.stepSeconds)
                XCTAssertGreaterThanOrEqual(playback.progress, lastProgress,
                                            "frame \(frame) at \(speed.label) moved backwards")
                XCTAssertLessThanOrEqual(playback.progress, 1.0 + 1e-9,
                                         "frame \(frame) at \(speed.label) ran past the end")
                lastProgress = playback.progress
                if frame < plan.frameCount - 1 {
                    XCTAssertFalse(playback.isAtEnd, "ended early at frame \(frame) at \(speed.label)")
                }
            }
            XCTAssertTrue(playback.isAtEnd, "not at the end after the last frame at \(speed.label)")
            XCTAssertEqual(playback.progress, 1, accuracy: 1e-9)
        }
    }

    // MARK: - End-to-end renders (simulator)

    /// A real export of the fixture at 1x: the file exists, is the size the
    /// exporter was told to render, and runs for the planned duration.
    func testExportAtNormalSpeedProducesPlannedDuration() async throws {
        let url = try await exportFixture(speed: .normal, framesPerSecond: 10)
        let plan = PlaybackExportPlan(duration: 8, speed: .normal, framesPerSecond: 10)
        try await assertVideo(url, expectedDuration: plan.videoDuration, expectedSize: CGSize(width: 300, height: 300))
    }

    /// The same fixture at 4x must come out four times shorter.
    func testExportAtQuadrupleSpeedProducesPlannedDuration() async throws {
        let url = try await exportFixture(speed: .quadruple, framesPerSecond: 10)
        let plan = PlaybackExportPlan(duration: 8, speed: .quadruple, framesPerSecond: 10)
        try await assertVideo(url, expectedDuration: plan.videoDuration, expectedSize: CGSize(width: 300, height: 300))
    }

    private func exportFixture(speed: PlaybackSpeed, framesPerSecond: Int) async throws -> URL {
        let exporter = PlaybackVideoExporter()
        exporter.framesPerSecond = framesPerSecond
        exporter.settleMilliseconds = 5
        await exporter.export(playback: fixturePlayback(), speed: speed,
                              size: CGSize(width: 300, height: 300), scale: 1,
                              trailMode: .keep)
        guard case .finished(let url) = exporter.phase else {
            XCTFail("export did not finish: \(exporter.phase)")
            throw ExportFixtureError.didNotFinish
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func assertVideo(_ url: URL, expectedDuration: Double, expectedSize: CGSize) async throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, expectedDuration, accuracy: 0.3)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let naturalSize = try await track.load(.naturalSize)
        XCTAssertEqual(naturalSize.width, expectedSize.width, accuracy: 1)
        XCTAssertEqual(naturalSize.height, expectedSize.height, accuracy: 1)
    }

    private enum ExportFixtureError: Error { case didNotFinish }

    // MARK: - Frame orientation (owner defect, Nov 29 2026)

    /// The exported video played back rotated 180 degrees and mirrored
    /// (a vertical flip: the map upside down, text reversed). Every export
    /// frame, rendered or cache-hit, funnels through
    /// `PlaybackFrameEncoder.branded` and `PlaybackFrameEncoder.pixelBuffer`,
    /// so these tests push an asymmetric image (four distinct corner
    /// colours) through that exact conversion and read the pixel buffer
    /// back the way a player does: first row in memory is the top.
    func testPixelBufferConversionKeepsImageUpright() throws {
        let image = Self.asymmetricImage()
        let buffer = try XCTUnwrap(Self.convert(image))
        try Self.assertCorners(buffer, context: "pixelBuffer(from:)")
    }

    func testBrandedFrameKeepsImageUpright() throws {
        let branded = PlaybackFrameEncoder.branded(
            Self.asymmetricImage(), size: Self.asymmetricSize, scale: 1, isFinalFrame: false)
        let buffer = try XCTUnwrap(Self.convert(branded))
        // Wider tolerance than the raw conversion probe: the branding
        // renderer draws on the screen's (wide-gamut) canvas, and the
        // round trip back shifts a saturated secondary like yellow by
        // ~13/255. A flip moves a channel by ~255, so 20 stays decisive.
        try Self.assertCorners(buffer, context: "branded + pixelBuffer(from:)", accuracy: 20)
    }

    private static let asymmetricSize = CGSize(width: 100, height: 80)

    /// Red top-left, green top-right, blue bottom-left, yellow bottom-right.
    private static func asymmetricImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: asymmetricSize, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 50, height: 40))
            UIColor.green.setFill()
            context.fill(CGRect(x: 50, y: 0, width: 50, height: 40))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 40, width: 50, height: 40))
            UIColor.yellow.setFill()
            context.fill(CGRect(x: 50, y: 40, width: 50, height: 40))
        }
    }

    private static func convert(_ image: UIImage) -> CVPixelBuffer? {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(asymmetricSize.width),
            kCVPixelBufferHeightKey as String: Int(asymmetricSize.height),
        ]
        var pool: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
              let pool else { return nil }
        return PlaybackFrameEncoder.pixelBuffer(from: image, pool: pool)
    }

    /// BGRA bytes of one pixel; y = 0 is the first row in memory (the top
    /// of the frame as players and encoders read it).
    private static func assertCorners(_ buffer: CVPixelBuffer, context: String, accuracy: Int = 4) throws {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.bindMemory(to: UInt8.self, capacity: bytesPerRow * CVPixelBufferGetHeight(buffer))
        func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let offset = y * bytesPerRow + x * 4
            return (Int(bytes[offset + 2]), Int(bytes[offset + 1]), Int(bytes[offset]))
        }
        func check(_ x: Int, _ y: Int, _ name: String, _ expected: (Int, Int, Int)) {
            let got = pixel(x, y)
            XCTAssertEqual(got.r, expected.0, accuracy: accuracy, "\(context): \(name) red channel")
            XCTAssertEqual(got.g, expected.1, accuracy: accuracy, "\(context): \(name) green channel")
            XCTAssertEqual(got.b, expected.2, accuracy: accuracy, "\(context): \(name) blue channel")
        }
        check(25, 20, "top-left", (255, 0, 0))
        check(75, 20, "top-right", (0, 255, 0))
        // x=10 stays clear of the wordmark the branding burns in bottom-left.
        check(10, 70, "bottom-left", (0, 0, 255))
        check(75, 60, "bottom-right", (255, 255, 0))
    }
}
