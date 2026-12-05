import Foundation

/// The frame plan for rendering a `TimelinePlayback` into a video file:
/// how many frames the movie has, how far the playback advances per frame,
/// and how long the finished movie runs. Pure arithmetic, so the exporter's
/// timing is testable without a map or a writer (owner ask, Nov 28 2026:
/// export the playback to socials, with a speed option).
struct PlaybackExportPlan: Equatable, Sendable {
    /// Seconds of playback (at 1x) the movie covers: `TimelinePlayback.duration`.
    let duration: Double
    /// The speed picked for the export; one frame advances the playback by
    /// `speed / framesPerSecond` playback seconds.
    let speed: PlaybackSpeed
    let framesPerSecond: Int

    init(duration: Double, speed: PlaybackSpeed, framesPerSecond: Int = 30) {
        self.duration = max(0, duration)
        self.speed = speed
        self.framesPerSecond = max(1, framesPerSecond)
    }

    /// Playback seconds one frame advances.
    var stepSeconds: Double { speed.rawValue / Double(framesPerSecond) }

    /// Frames in the movie: frame 0 is the untouched start, then one frame
    /// per step, and the last frame sits exactly on the end of the playback
    /// (the stepper clamps there), so a plan always ends on the final state.
    var frameCount: Int {
        guard duration > 0 else { return 1 }
        return Int(ceil(duration / stepSeconds)) + 1
    }

    /// Seconds of finished video (every frame is on screen for 1/fps).
    var videoDuration: Double { Double(frameCount) / Double(framesPerSecond) }

    /// Playback time (seconds at 1x) the frame at `index` shows.
    func playbackTime(atFrame index: Int) -> Double {
        min(duration, Double(index) * stepSeconds)
    }

    /// Media time (seconds into the video) of the frame at `index`.
    func mediaTime(atFrame index: Int) -> Double {
        Double(index) / Double(framesPerSecond)
    }
}

/// Branding burned into exported playback videos (owner ask, Nov 28 2026:
/// "a hashtag footprint or link subtle"). Kept deliberately quiet: a small
/// wordmark at low opacity in a bottom corner on every frame, and the app's
/// name/link line on the final frame only.
enum PlaybackExportBranding {
    /// Shown on every frame.
    static let wordmark = "#footprint"
    /// Shown on the final frame only. The codebase carries no canonical
    /// App Store / host link string, so this is the app's name alone for
    /// now (flagged in the export round's SUMMARY).
    static let finalFrameLine = "Footprint"
}
