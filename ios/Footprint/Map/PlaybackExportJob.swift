import CryptoKit
import Foundation

/// Persistent, resumable state for one playback video export (Track C,
/// Dec 1 2026). The owner's export crawled for minutes and, once
/// interrupted ("Operation Interrupted" when the app left the foreground),
/// offered only a Try again that restarted from zero. The export now
/// renders in segments of `PlaybackExportSegments.frameCount` frames, each
/// segment its own MP4 on disk, and a manifest records which segments are
/// done. An interrupted export (cancel, failure, app kill, background
/// expiry) keeps its finished segments; the next export with the same
/// fingerprint skips them and renders only what is missing, then
/// concatenates the segments into the final movie.
///
/// The fingerprint names the exact render: the timeline's stops and visit
/// points, the export speed, the trail mode and the output geometry. Any
/// change to those is a different job and starts fresh; the store keeps a
/// single job at a time, so starting a different export discards the old
/// one's segments.

/// How the plan's frames are grouped into independently renderable,
/// independently resumable segments. Pure arithmetic, unit-testable.
enum PlaybackExportSegments {
    /// Frames per segment: 5 seconds of finished video at 30 fps. A
    /// segment is the unit of lost work on an interruption, so it stays
    /// small; it is also the unit the two render lanes divide between
    /// them.
    static let frameCount = 150

    static func count(totalFrames: Int, segmentSize: Int) -> Int {
        guard totalFrames > 0, segmentSize > 0 else { return 0 }
        return (totalFrames + segmentSize - 1) / segmentSize
    }

    /// The frame range `[start, end)` segment `index` covers.
    static func range(index: Int, totalFrames: Int, segmentSize: Int) -> Range<Int> {
        let start = index * segmentSize
        return start..<min(totalFrames, start + segmentSize)
    }
}

/// The identity of one export render, hashed from everything that changes
/// its pixels. Two exports with the same fingerprint produce the same
/// frames, so segments rendered for one are valid for the other.
enum PlaybackExportFingerprint {
    static func make(playback: TimelinePlayback, speed: PlaybackSpeed,
                     trailMode: AppSettings.PlaybackTrailMode,
                     size: CGSize, scale: CGFloat, framesPerSecond: Int) -> String {
        var lines: [String] = []
        lines.append("v1")
        lines.append("duration=\(playback.duration)")
        lines.append("speed=\(speed.rawValue)")
        lines.append("trail=\(trailMode.rawValue)")
        lines.append("size=\(Int(size.width.rounded()))x\(Int(size.height.rounded()))")
        lines.append("scale=\(scale)")
        lines.append("fps=\(framesPerSecond)")
        lines.append("points=\(playback.visitPoints.count)")
        for stop in playback.stops {
            let coord = stop.coordinate.map { "\($0.latitude),\($0.longitude)" } ?? "-"
            lines.append("\(stop.id)|\(stop.date.timeIntervalSince1970)|\(stop.weight)|\(stop.spanDays)|\(coord)")
        }
        let digest = SHA256.hash(data: Data(lines.joined(separator: "\n").utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(24))
    }
}

/// The on-disk manifest of one export job. Written atomically after every
/// completed segment, so a kill at any moment loses at most the segment
/// that was rendering.
struct PlaybackExportManifest: Codable, Equatable, Sendable {
    struct Segment: Codable, Equatable, Sendable {
        var frameStart: Int
        var frameCount: Int
        var isComplete: Bool
    }

    var fingerprint: String
    var totalFrames: Int
    var segmentSize: Int
    var segments: [Segment]
    var createdAt: Date
    var updatedAt: Date

    var completedFrames: Int {
        segments.filter(\.isComplete).reduce(0) { $0 + $1.frameCount }
    }

    var isFullyRendered: Bool { segments.allSatisfy(\.isComplete) }

    func segmentIndex(containingFrame frame: Int) -> Int? {
        segments.firstIndex { frame >= $0.frameStart && frame < $0.frameStart + $0.frameCount }
    }
}

/// Owns the job directory: Application Support/Footprint/PlaybackExport/
/// <fingerprint>/ holding manifest.json and seg-NNNN.mp4 files. Excluded
/// from backup (the segments are regenerable render state, and a full
/// export is hundreds of MB the user does not need in iCloud).
final class PlaybackExportJobStore {
    let fingerprint: String
    let directory: URL

    private static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Footprint/PlaybackExport", isDirectory: true)
    }

    init(fingerprint: String) {
        self.fingerprint = fingerprint
        directory = Self.rootDirectory.appendingPathComponent(fingerprint, isDirectory: true)
    }

    // MARK: - Manifest

    var manifestURL: URL { directory.appendingPathComponent("manifest.json") }

    func loadManifest() -> PlaybackExportManifest? {
        guard let data = try? Data(contentsOf: manifestURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var manifest = try? decoder.decode(PlaybackExportManifest.self, from: data),
              manifest.fingerprint == fingerprint else { return nil }
        // A segment the manifest calls complete only counts when its file
        // is really there (a kill between the file write and the manifest
        // write, or a partial cleanup, must not strand the concat).
        var changed = false
        for index in manifest.segments.indices where manifest.segments[index].isComplete {
            if !FileManager.default.fileExists(atPath: segmentURL(index).path) {
                manifest.segments[index].isComplete = false
                changed = true
            }
        }
        if changed { saveManifest(manifest) }
        return manifest
    }

    func saveManifest(_ manifest: PlaybackExportManifest) {
        createDirectoryIfNeeded()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(manifest) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    /// A fresh manifest for a plan, all segments incomplete. When a
    /// manifest already exists for this fingerprint with the same shape,
    /// it is returned as-is (that is the resume case).
    func manifest(forPlan plan: PlaybackExportPlan, segmentSize: Int) -> PlaybackExportManifest {
        if let existing = loadManifest(),
           existing.totalFrames == plan.frameCount,
           existing.segmentSize == segmentSize {
            return existing
        }
        discard()
        let count = PlaybackExportSegments.count(totalFrames: plan.frameCount, segmentSize: segmentSize)
        let segments = (0..<count).map { index in
            let range = PlaybackExportSegments.range(index: index, totalFrames: plan.frameCount,
                                                     segmentSize: segmentSize)
            return PlaybackExportManifest.Segment(frameStart: range.lowerBound,
                                                  frameCount: range.count,
                                                  isComplete: false)
        }
        let manifest = PlaybackExportManifest(
            fingerprint: fingerprint, totalFrames: plan.frameCount, segmentSize: segmentSize,
            segments: segments, createdAt: Date(), updatedAt: Date())
        saveManifest(manifest)
        return manifest
    }

    // MARK: - Segment files

    func segmentURL(_ index: Int) -> URL {
        directory.appendingPathComponent(String(format: "seg-%04d.mp4", index))
    }

    func removeSegment(_ index: Int) {
        try? FileManager.default.removeItem(at: segmentURL(index))
    }

    // MARK: - Lifecycle

    func createDirectoryIfNeeded() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = directory
        try? dir.setResourceValues(values)
    }

    /// Delete this job entirely (finished and delivered, or discarded by
    /// the user via Start over).
    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The store keeps one job at a time: a different export's segments
    /// are dead weight (hundreds of MB), so starting this job removes any
    /// other job directory.
    func discardOtherJobs() {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: Self.rootDirectory, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent != fingerprint {
            try? FileManager.default.removeItem(at: entry)
        }
    }

    /// The saved progress (0...1) of the job for `fingerprint`, or nil
    /// when there is nothing resumable. Used by the export sheet to say
    /// "a previous export reached X%" before anything starts.
    static func savedProgress(fingerprint: String) -> Double? {
        let store = PlaybackExportJobStore(fingerprint: fingerprint)
        guard let manifest = store.loadManifest(),
              manifest.totalFrames > 0,
              manifest.completedFrames > 0,
              !manifest.isFullyRendered else { return nil }
        return Double(manifest.completedFrames) / Double(manifest.totalFrames)
    }

    /// Any incomplete job on disk, regardless of fingerprint (the
    /// background-task handler after a cold kill knows no fingerprint; it
    /// can still report how far the lost export got).
    static func anyIncompleteManifest() -> PlaybackExportManifest? {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory, includingPropertiesForKeys: nil) else { return nil }
        for entry in entries {
            let store = PlaybackExportJobStore(fingerprint: entry.lastPathComponent)
            if let manifest = store.loadManifest(), !manifest.isFullyRendered {
                return manifest
            }
        }
        return nil
    }
}
