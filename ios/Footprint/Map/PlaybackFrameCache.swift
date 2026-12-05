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
///
/// Round 3 (Nov 29 2026): entries are kept sorted by playback time and the
/// nearest-frame lookup is a binary search. It used to be a linear scan
/// over up to 3,600 entries, under the lock, once per export frame, on the
/// exporter's main-actor loop: one of the costs inside the export freeze
/// the owner hit on 2825. A generation counter also closes the
/// clear/store race: a store queued before `clear()` used to land after
/// it, so frames rendered under an old trail mode (or an old timeline)
/// could slip into an export that believed the cache was empty.
final class PlaybackFrameCache: @unchecked Sendable {
    /// The pixel size every cached frame was rendered at. The exporter
    /// only consults a cache whose size matches its own render size.
    let pixelSize: CGSize

    private struct Entry {
        let time: Double
        let url: URL
        let sequence: Int
    }

    /// Sorted by `time`, always (stores insert at the binary-searched
    /// position), so lookups are O(log n).
    private var entries: [Entry] = []
    private var nextSequence = 0
    /// Bumped by `clear()`; a queued store that finds its captured
    /// generation stale drops its frame instead of inserting it.
    private var generation = 0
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
        lock.lock()
        let capturedGeneration = generation
        lock.unlock()
        encodeQueue.async { [weak self] in
            guard let self, let data = image.jpegData(compressionQuality: 0.85) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                return
            }
            self.lock.lock()
            // A clear() landed while this frame was encoding: the frame
            // belongs to the state the clear threw away. Drop it (and its
            // file) rather than resurrecting it in the cache.
            guard self.generation == capturedGeneration else {
                self.lock.unlock()
                try? FileManager.default.removeItem(at: url)
                return
            }
            self.entries.removeAll { $0.url == url }
            let entry = Entry(time: time, url: url, sequence: self.nextSequence)
            self.nextSequence += 1
            self.entries.insert(entry, at: self.insertionIndex(for: time))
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

    /// The file of the stored frame closest to a playback time, or nil
    /// when the closest frame is further away than `tolerance` (or the
    /// cache holds nothing usable). O(log n). The exporter decodes the
    /// file itself, off the main thread (round 3); `frame(nearPlaybackTime:)`
    /// below decodes on the caller's thread for the callers that want the
    /// image directly.
    func entryURL(nearPlaybackTime time: Double, tolerance: Double) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard !entries.isEmpty else { return nil }
        let index = insertionIndex(for: time)
        var best: Entry?
        for candidate in [index - 1, index] where entries.indices.contains(candidate) {
            let entry = entries[candidate]
            if best == nil || abs(entry.time - time) < abs(best!.time - time) {
                best = entry
            }
        }
        guard let best, abs(best.time - time) <= tolerance else { return nil }
        return best.url
    }

    /// The stored frame closest to a playback time, or nil when the
    /// closest frame is further away than `tolerance` (or the cache holds
    /// nothing usable). Decoding happens on the caller's thread; a JPEG of
    /// a map frame decodes in a few milliseconds, far cheaper than the
    /// re-render it replaces.
    func frame(nearPlaybackTime time: Double, tolerance: Double) -> UIImage? {
        guard let url = entryURL(nearPlaybackTime: time, tolerance: tolerance) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Drop every stored frame (a new playback session starts, or the
    /// underlying timeline data changed, so old times name other frames).
    /// Stores already queued on the encode queue are dropped by the
    /// generation check in `store`.
    func clear() {
        lock.lock()
        generation += 1
        let urls = entries.map(\.url)
        entries.removeAll()
        lock.unlock()
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// First index whose entry time is >= `time` (entries are sorted).
    /// Call with `lock` held.
    private func insertionIndex(for time: Double) -> Int {
        var low = 0
        var high = entries.count
        while low < high {
            let mid = (low + high) / 2
            if entries[mid].time < time { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
