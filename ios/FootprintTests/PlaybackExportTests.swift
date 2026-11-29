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
}
