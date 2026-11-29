import UIKit

/// Frames the live playback has already rendered, kept so a video export
/// can reuse them instead of re-rendering the whole timeline (fix round 2,
/// Nov 29 2026; the owner's design: "why can't it reuse the render I just
/// watched?"). While a playback plays, the playback view snapshots its map
/// once per tick and stores the frame here, keyed by the playback time it
/// shows (the playback is deterministic, so a playback time names a frame).
/// The exporter asks for the frame nearest each planned export time: hits
/// are reused as-is, misses fall back to its deterministic re-render, so a
/// different export speed, a scrubbed segment or a never-watched range
/// simply renders more and reuses less.
///
/// Frames are JPEG files in a private temporary directory, not bitmaps in
/// memory: a full watch is thousands of frames. The cache is bounded by
/// count (oldest-stored frames go first) and tied to one pixel size: a
/// frame rendered for a different size is useless to the writer.
final class PlaybackFrameCache {
    /// The pixel size every cached frame was rendered at. The exporter
    /// only consults a cache whose size matches its own render size.
    let pixelSize: CGSize

    private struct Entry {
        let time: Double
        let url: URL
        let sequence: Int
    }

    private var entries: [Entry] = []
    private var nextSequence = 0
    private let directory: URL
    private let lock = NSLock()
    private let encodeQueue = DispatchQueue(label: "footprint.framecache.encode", qos: .utility)

    /// Upper bound on stored frames (two minutes of 30 fps playback).
    static let maxFrames = 3600

    init(pixelSize: CGSize) {
        self.pixelSize = pixelSize
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("footprint-frame-cache-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// Store a frame for a playback time. The JPEG encode and the write
    /// happen off the caller's thread; storing the same time twice replaces
    /// the earlier frame.
    func store(_ image: UIImage, atPlaybackTime time: Double) {
        guard time.isFinite, time >= 0 else { return }
        let url = directory.appendingPathComponent("f-\(Int((time * 1000).rounded())).jpg")
        encodeQueue.async { [weak self] in
            guard let self, let data = image.jpegData(compressionQuality: 0.85) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                return
            }
            self.lock.lock()
            self.entries.removeAll { $0.url == url }
            self.entries.append(Entry(time: time, url: url, sequence: self.nextSequence))
            self.nextSequence += 1
            // Bound the cache: the oldest-stored frames go first.
            while self.entries.count > Self.maxFrames {
                var oldest = 0
                for (index, entry) in self.entries.enumerated()
                where entry.sequence < self.entries[oldest].sequence {
                    oldest = index
                }
                let evicted = self.entries.remove(at: oldest)
                try? FileManager.default.removeItem(at: evicted.url)
            }
            self.lock.unlock()
        }
    }

    /// The stored frame closest to a playback time, or nil when the
    /// closest frame is further away than `tolerance` (or the cache holds
    /// nothing usable). Decoding happens on the caller's thread; a JPEG of
    /// a map frame decodes in a few milliseconds, far cheaper than the
    /// re-render it replaces.
    func frame(nearPlaybackTime time: Double, tolerance: Double) -> UIImage? {
        lock.lock()
        var best: Entry?
        for entry in entries {
            if best == nil || abs(entry.time - time) < abs(best!.time - time) {
                best = entry
            }
        }
        lock.unlock()
        guard let best, abs(best.time - time) <= tolerance else { return nil }
        return UIImage(contentsOfFile: best.url.path)
    }

    /// Drop every stored frame (a new playback session starts, or the
    /// underlying timeline data changed, so old times name other frames).
    func clear() {
        lock.lock()
        let urls = entries.map(\.url)
        entries.removeAll()
        lock.unlock()
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
