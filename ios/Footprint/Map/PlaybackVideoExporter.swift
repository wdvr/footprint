import AVFoundation
import BackgroundTasks
import MapKit
import Photos
import SwiftUI
import UIKit

/// The state an off-screen export map renders: a `TimelinePlayback` the
/// exporter steps frame by frame, with the same derived inputs the live
/// playback view feeds `CountryMapView`. Mutated only from the exporter's
/// main-actor render loop.
final class PlaybackExportMapModel: ObservableObject {
    @Published var playback: TimelinePlayback
    @Published var selectedCountry: String? = nil
    @Published var centerOnUserLocation = false
    let trailMode: AppSettings.PlaybackTrailMode

    init(playback: TimelinePlayback, trailMode: AppSettings.PlaybackTrailMode) {
        self.playback = playback
        self.trailMode = trailMode
    }

    /// The same computation as `TimelinePlaybackView.visibleStateCodes`.
    /// Main-actor because `AppSettings` is; read from the export view's body.
    @MainActor
    var visibleStateCodes: Set<String> {
        playback.visibleStateCodes(
            tracksStates: { AppSettings.shared.shouldTrackStates(for: $0) },
            subdivisions: { GeographicData.states(for: $0).map(\.id) }
        )
    }
}

/// The export map: exactly the playback screen's map, driven by the export
/// model instead of the live view's state.
struct PlaybackExportMapView: View {
    @ObservedObject var model: PlaybackExportMapModel

    var body: some View {
        CountryMapView(
            visitedCountryCodes: model.playback.visibleCountryCodes,
            bucketListCountryCodes: [],
            visitedStateCodes: model.visibleStateCodes,
            bucketListStateCodes: [],
            selectedCountry: $model.selectedCountry,
            centerOnUserLocation: $model.centerOnUserLocation,
            journeyTrail: model.playback.journeyTrail,
            journeyTip: model.playback.journeyTip,
            landmarks: model.playback.visibleLandmarks(),
            entryFlags: model.playback.visibleEntryFlags,
            journeyTrailMode: model.trailMode,
            initialRegion: PlaybackRoutePlan.openingRegion(for: model.playback)
        )
    }
}

/// Cancellation for one export, shared between the main-actor render
/// loop (which the export sheet's Cancel button reaches through
/// `PlaybackVideoExporter.cancel()`) and the encoder actor (which reads
/// it inside its backpressure wait). Lock-guarded, so neither side needs
/// the other's executor.
final class ExportCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// A lock-guarded "stop after the current segment" flag, set from the
/// background-task expiration handler (an arbitrary thread) and read by
/// the render lanes when they pick their next segment (Track C, Dec 1
/// 2026: the background budget running out must pause the export at a
/// segment boundary, not kill a writer mid-file).
final class ExportSegmentStopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    func requestStop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    var isStopRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }
}

/// A counting semaphore for Swift concurrency: the frame pump's producer
/// parks on it when the encode queue is full, the consumer releases a
/// permit per finished frame. `close()` wakes every parked producer with
/// `false` so a torn-down pump never leaves a lane suspended.
final class AsyncSemaphore: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int
    private var closed = false
    private var waiters: [CheckedContinuation<Bool, Never>] = []

    init(value: Int) { self.value = value }

    /// Take a permit, waiting while none is free. False when the
    /// semaphore was closed while waiting (the caller must stop).
    /// (NSLock's lock/unlock are marked unavailable from async contexts;
    /// the critical sections here never span a suspension point, which
    /// is exactly what the scoped `withLock` expresses.)
    func acquire() async -> Bool {
        enum Immediate { case taken, closed, wait }
        let immediate: Immediate = lock.withLock {
            if closed { return .closed }
            if value > 0 { value -= 1; return .taken }
            return .wait
        }
        switch immediate {
        case .taken: return true
        case .closed: return false
        case .wait: break
        }
        return await withCheckedContinuation { continuation in
            let decision: Bool? = lock.withLock {
                if closed { return false }
                if value > 0 { value -= 1; return true }
                waiters.append(continuation)
                return nil
            }
            if let decision { continuation.resume(returning: decision) }
        }
    }

    func release() {
        let waiter: CheckedContinuation<Bool, Never>? = lock.withLock {
            if waiters.isEmpty {
                value += 1
                return nil
            }
            return waiters.removeFirst()
        }
        waiter?.resume(returning: true)
    }

    func close() {
        let parked: [CheckedContinuation<Bool, Never>] = lock.withLock {
            closed = true
            let parked = waiters
            waiters.removeAll()
            return parked
        }
        for waiter in parked { waiter.resume(returning: false) }
    }
}

/// The branding as two small pre-rendered stamp images (Track C, Dec 1
/// 2026). The old path rendered the branding into a full-frame bitmap
/// (`branded`) and then drew that bitmap into the pixel buffer: two
/// full-frame passes per frame. The stamps render the same text once per
/// export, at its natural size, and the encoder draws base image + stamp
/// images in the single pixel-buffer pass. The stamp rects are in the
/// frame's point space, exactly where `drawBranding` puts the text.
struct BrandingStamps {
    struct Stamp {
        let image: UIImage
        /// Where the stamp's canvas sits in the frame, in points.
        let pointRect: CGRect
    }

    let wordmark: Stamp
    let finalLine: Stamp?

    /// Render the stamps for a frame of `size` points at `scale`. The
    /// text attributes and shadow match `drawBranding` exactly; each
    /// canvas pads the text by `pad` points so the shadow is not clipped.
    static func make(size: CGSize, scale: CGFloat) -> BrandingStamps {
        let padding: CGFloat = 16
        let pad: CGFloat = 6
        func stamp(text: String, font: UIFont, alpha: CGFloat,
                   originX: (CGFloat) -> CGFloat) -> Stamp {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.white.withAlphaComponent(alpha),
            ]
            let string = NSAttributedString(string: text, attributes: attributes)
            let textSize = string.size()
            let canvas = CGSize(width: textSize.width + pad * 2, height: textSize.height + pad * 2)
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = false
            let image = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
                context.cgContext.setShadow(
                    offset: CGSize(width: 0, height: 1), blur: 3,
                    color: UIColor.black.withAlphaComponent(0.35).cgColor)
                string.draw(at: CGPoint(x: pad, y: pad))
            }
            let rect = CGRect(x: originX(textSize.width) - pad,
                              y: size.height - padding - textSize.height - pad,
                              width: canvas.width, height: canvas.height)
            return Stamp(image: image, pointRect: rect)
        }
        let wordmark = stamp(text: PlaybackExportBranding.wordmark,
                             font: .systemFont(ofSize: 14, weight: .semibold), alpha: 0.55) { _ in padding }
        let finalLine = stamp(text: PlaybackExportBranding.finalFrameLine,
                              font: .systemFont(ofSize: 12, weight: .medium), alpha: 0.5) { textWidth in
            size.width - padding - textWidth
        }
        return BrandingStamps(wordmark: wordmark, finalLine: finalLine)
    }
}

/// Owns the `AVAssetWriter` and everything downstream of a frame image:
/// JPEG decode of cached frames, the branding burn-in, pixel-buffer
/// conversion and the append itself (playback round 3, Nov 29 2026). An
/// actor, so the writer's state is serialized without the main thread,
/// and every frame the export loop hands over crosses an actor boundary:
/// the loop suspends, the runloop turns, and the export screen stays
/// alive no matter how cheap the frames are. On 2825 all of this ran on
/// the main actor and a run of cache hits never yielded at all, which is
/// the freeze the owner hit as an "export crash" (an app hang).
///
/// Track C (Dec 1 2026): the encoder takes pre-rendered branding stamps
/// and draws them in the same pass that converts the frame to a pixel
/// buffer, so a frame costs one full-frame draw instead of two. It also
/// remembers the last appended image: if a cached frame's file cannot be
/// decoded (a torn cache write), the previous frame is appended again in
/// its place rather than failing a minutes-long export over one frame.
actor PlaybackFrameEncoder {
    /// Thrown when the cancel token fires mid-append.
    struct Cancelled: Error {}

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let pool: CVPixelBufferPool
    private let size: CGSize
    private let scale: CGFloat
    private let stamps: BrandingStamps?
    private let cancelToken: ExportCancelToken
    private var inFlight = false
    /// The most recent frame handed to `append(image:...)` (or decoded
    /// from the cache), kept as the duplicate-frame fallback.
    private var lastImage: UIImage?

    init(outputURL: URL, size: CGSize, scale: CGFloat, pixelSize: CGSize,
         framesPerSecond: Int, cancelToken: ExportCancelToken,
         stamps: BrandingStamps? = nil) throws {
        self.size = size
        self.scale = scale
        self.stamps = stamps
        self.cancelToken = cancelToken
        let (writer, input, adaptor) = try Self.makeWriter(url: outputURL, pixelSize: pixelSize)
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 1,
                                          userInfo: [NSLocalizedDescriptionKey: "The video writer would not start."])
        }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else {
            throw NSError(domain: "PlaybackVideoExporter", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "The video writer has no pixel buffer pool."])
        }
        self.pool = pool
    }

    /// Append the cached frame stored at `url`, branded for this export
    /// frame. Returns false only when the file cannot be decoded AND no
    /// earlier frame exists to duplicate (the caller then renders the
    /// frame itself); a decode failure with a fallback available appends
    /// the previous frame and returns true, so one torn cache file never
    /// fails the export.
    func append(cachedFrameAt url: URL, presentationTime: CMTime, isFinalFrame: Bool) async throws -> Bool {
        if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            try await append(image: image, presentationTime: presentationTime, isFinalFrame: isFinalFrame)
            return true
        }
        guard let lastImage else { return false }
        try await append(image: lastImage, presentationTime: presentationTime, isFinalFrame: isFinalFrame)
        return true
    }

    /// Brand and append one frame image.
    func append(image: UIImage, presentationTime: CMTime, isFinalFrame: Bool) async throws {
        precondition(!inFlight, "PlaybackFrameEncoder frames are strictly sequential")
        inFlight = true
        defer { inFlight = false }
        while !input.isReadyForMoreMediaData {
            if cancelToken.isCancelled || Task.isCancelled { throw Cancelled() }
            if writer.status == .failed {
                throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 4,
                                              userInfo: [NSLocalizedDescriptionKey: "A frame could not be written."])
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        let buffer: CVPixelBuffer?
        if let stamps {
            buffer = Self.pixelBuffer(from: image, pool: pool, stamps: stamps,
                                      isFinalFrame: isFinalFrame, scale: scale)
        } else {
            buffer = Self.pixelBuffer(from: Self.branded(image, size: size, scale: scale,
                                                        isFinalFrame: isFinalFrame), pool: pool)
        }
        guard let buffer else {
            throw NSError(domain: "PlaybackVideoExporter", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "A frame could not be encoded."])
        }
        guard adaptor.append(buffer, withPresentationTime: presentationTime) else {
            throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 4,
                                          userInfo: [NSLocalizedDescriptionKey: "A frame could not be written."])
        }
        lastImage = image
    }

    /// Close the writer out; the file is complete at `outputURL`.
    func finish() async throws {
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 5,
                                          userInfo: [NSLocalizedDescriptionKey: "The video did not finish writing."])
        }
    }

    /// Tear the writer down after a cancellation.
    func abort() {
        if writer.status == .writing {
            writer.cancelWriting()
        }
    }

/// A frame (re-rendered or reused from the cache) with the export
/// branding burned in.
static func branded(_ base: UIImage, size: CGSize, scale: CGFloat, isFinalFrame: Bool) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    return renderer.image { context in
        base.draw(in: CGRect(origin: .zero, size: size))
        drawBranding(in: context.cgContext, size: size, isFinalFrame: isFinalFrame)
    }
}


/// The subtle branding: the wordmark at low opacity in the bottom-left
/// corner of every frame; the app name joins it (bottom-right) on the
/// final frame only.
private static func drawBranding(in cg: CGContext, size: CGSize, isFinalFrame: Bool) {
    let padding: CGFloat = 16
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                 color: UIColor.black.withAlphaComponent(0.35).cgColor)
    let wordmark = NSAttributedString(string: PlaybackExportBranding.wordmark, attributes: [
        .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
        .foregroundColor: UIColor.white.withAlphaComponent(0.55),
    ])
    let wordmarkSize = wordmark.size()
    wordmark.draw(at: CGPoint(x: padding, y: size.height - padding - wordmarkSize.height))
    if isFinalFrame {
        let line = NSAttributedString(string: PlaybackExportBranding.finalFrameLine, attributes: [
            .font: UIFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: UIColor.white.withAlphaComponent(0.5),
        ])
        let lineSize = line.size()
        line.draw(at: CGPoint(x: size.width - padding - lineSize.width,
                              y: size.height - padding - lineSize.height))
    }
    cg.restoreGState()
}


static func pixelBuffer(from image: UIImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
          let buffer, let cgImage = image.cgImage else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    guard let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return nil }
    // No flip: the CGImage's first row is its top, and drawing it into
    // this context as-is lands that row at the start of the buffer,
    // which is where players and the encoder read the top of the frame.
    // This function used to pre-flip (translateBy + scaleBy(1, -1)) on
    // the theory that the context is bottom-left origin; that inverted
    // every exported frame (owner, Nov 29 2026: the video played back
    // upside down, text reversed). The orientation regression tests in
    // PlaybackExportTests pin the correct behaviour.
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
}

/// The Track C fast path: the base image and the branding stamps drawn
/// in the one pixel-buffer pass, skipping the intermediate full-frame
/// bitmap `branded` used to produce. The base draw is byte-for-byte the
/// `pixelBuffer(from:pool:)` draw above; each stamp is drawn into its
/// point rect scaled to pixels. The stamp placement is pinned by
/// PlaybackExportResumeTests (a stamp must land in the same corner a
/// player sees it, not the mirrored one).
static func pixelBuffer(from image: UIImage, pool: CVPixelBufferPool,
                        stamps: BrandingStamps, isFinalFrame: Bool,
                        scale: CGFloat) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
          let buffer, let cgImage = image.cgImage else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    guard let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return nil }
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    func drawStamp(_ stamp: BrandingStamps.Stamp) {
        guard let stampImage = stamp.image.cgImage else { return }
        // This context's user space is y-up with the buffer's LAST row
        // at y = 0 (measured, Dec 1 2026: the full-frame draw's top row
        // lands at the buffer end, and players read the buffer back in
        // reverse). A point rect measured from the frame's top
        // therefore maps to y = height - maxY in user space, and the
        // stamp canvas (a top-row-first bitmap) draws upright there
        // with no extra flip. PlaybackExportResumeTests pins the exact
        // placement and orientation with an asymmetric stamp.
        let rect = CGRect(x: stamp.pointRect.minX * scale,
                          y: CGFloat(height) - stamp.pointRect.maxY * scale,
                          width: stamp.pointRect.width * scale,
                          height: stamp.pointRect.height * scale)
        context.draw(stampImage, in: rect)
    }
    drawStamp(stamps.wordmark)
    if isFinalFrame, let finalLine = stamps.finalLine {
        drawStamp(finalLine)
    }
    return buffer
}


private static func makeWriter(url: URL, pixelSize: CGSize)
    throws -> (AVAssetWriter, AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor) {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let bitRate = max(2_000_000, Int(pixelSize.width * pixelSize.height * 4))
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(pixelSize.width),
        AVVideoHeightKey: Int(pixelSize.height),
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(pixelSize.width),
        kCVPixelBufferHeightKey as String: Int(pixelSize.height),
    ])
    guard writer.canAdd(input) else {
        throw NSError(domain: "PlaybackVideoExporter", code: 6,
                      userInfo: [NSLocalizedDescriptionKey: "The video writer refused the video input."])
    }
    writer.add(input)
    return (writer, input, adaptor)
}

}

/// Hands frames to a `PlaybackFrameEncoder` without serializing the
/// render loop behind the encode (Track C, Dec 1 2026). The old loop
/// awaited every append before stepping the next frame, so the map sat
/// idle while the encoder branded and converted, and the encoder sat
/// idle while the map settled and snapshotted. The pump chains appends
/// in submission order behind a bounded semaphore: the producer (a
/// render lane) runs ahead by up to `capacity` frames, the chain drains
/// in order, and the first encode error is remembered and rethrown by
/// `drain()`. Segment frame 0 is always an image job, so the encoder's
/// duplicate-frame fallback for a torn cache file is armed before any
/// cached job runs.
final class FrameJobPump: @unchecked Sendable {
    private enum Job {
        case image(UIImage, CMTime, Bool)
        case cached(URL, CMTime, Bool)
    }

    private final class FailureBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Error?
        var error: Error? {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        func set(_ error: Error) {
            lock.lock()
            if stored == nil { stored = error }
            lock.unlock()
        }
    }

    private let encoder: PlaybackFrameEncoder
    private let semaphore: AsyncSemaphore
    private let failure = FailureBox()
    private var chain: Task<Void, Never>?

    init(encoder: PlaybackFrameEncoder, capacity: Int = 4) {
        self.encoder = encoder
        self.semaphore = AsyncSemaphore(value: capacity)
    }

    /// Queue one rendered frame. Suspends while the queue is full.
    /// Returns false when the pump is closed or an earlier frame failed
    /// (the producer must stop and let `drain()` surface the error).
    /// Deliberately NOT async: the queueing itself (permit + chain
    /// link) is synchronous bookkeeping, so a producer handing frames
    /// over from a task the caller is about to cancel is never itself
    /// suspended mid-handoff. Waiting for queue room happens in
    /// `awaitRoom()`, which the producer awaits BETWEEN frames.
    func submit(image: UIImage, presentationTime: CMTime, isFinalFrame: Bool) -> Bool {
        submit(.image(image, presentationTime, isFinalFrame))
    }

    /// Queue one cache-reused frame (decoded on the encoder actor).
    func submit(cachedFrameAt url: URL, presentationTime: CMTime, isFinalFrame: Bool) -> Bool {
        submit(.cached(url, presentationTime, isFinalFrame))
    }

    /// Suspend until the queue has room for one more frame (or the pump
    /// closes). Producers call this once per frame, before producing it,
    /// so the cancellation of their own task can land here, between
    /// frames, instead of inside a frame handoff.
    func awaitRoom() async -> Bool {
        await semaphore.acquire()
    }

    private func submit(_ job: Job) -> Bool {
        guard failure.error == nil else { return false }
        let previous = chain
        let encoder = self.encoder
        let failure = self.failure
        let semaphore = self.semaphore
        chain = Task {
            await previous?.value
            if failure.error == nil {
                do {
                    switch job {
                    case .image(let image, let time, let isFinal):
                        try await encoder.append(image: image, presentationTime: time, isFinalFrame: isFinal)
                    case .cached(let url, let time, let isFinal):
                        let appended = try await encoder.append(cachedFrameAt: url, presentationTime: time, isFinalFrame: isFinal)
                        if !appended {
                            throw NSError(domain: "PlaybackVideoExporter", code: 7,
                                          userInfo: [NSLocalizedDescriptionKey: "A frame could not be read or rendered."])
                        }
                    }
                } catch {
                    failure.set(error)
                }
            }
            semaphore.release()
        }
        return true
    }

    /// Wait for every queued frame to reach the writer, then close the
    /// writer out. Rethrows the first encode error, if any.
    func drain() async throws {
        await chain?.value
        semaphore.close()
        if let error = failure.error { throw error }
        try await encoder.finish()
    }

    /// Stop the pump without finishing the writer (cancel / failure):
    /// queued appends run out against the aborted writer harmlessly, or
    /// are skipped once the failure is recorded.
    func abort() async {
        semaphore.close()
        await encoder.abort()
    }
}

/// Renders a `TimelinePlayback` to an MP4 (owner ask, Nov 28 2026: export
/// the playback to socials, with a speed-up option and a subtle hashtag).
///
/// How: a copy of the playback is rewound and stepped at fixed frame
/// intervals (see `PlaybackExportPlan`); after each step the off-screen
/// `CountryMapView` that renders it is snapshotted and the frame is fed to
/// an `AVAssetWriter`. The export map lives in its own window one level
/// below the app's windows: MapKit only paints tiles for a map in a real
/// window, and the full-screen playback UI above it means the export map
/// itself is never seen. Resolution is the map view's size in points,
/// rendered at 2x scale. The map work (and every `@Published` mutation)
/// happens on the main actor; the encode work does not (see
/// `PlaybackFrameEncoder`).
///
/// Frame reuse (fix round 2, Nov 29 2026; the owner's design: "why can't
/// it reuse the render I just watched?"): when the caller passes the
/// `PlaybackFrameCache` the live playback filled while the user watched,
/// each planned frame first asks the cache for the frame the live map
/// rendered at (nearly) that playback time, and only a miss steps the
/// hidden map. Exporting right after a watch at the same speed is then
/// almost all hits and finishes in seconds instead of minutes; a
/// different speed, a scrubbed segment or a never-watched range simply
/// renders its gaps on the same deterministic path as before. On that
/// path, frames whose rendered state is unchanged (dwells: the head sits
/// still and the camera has converged) also skip the settle and the
/// snapshot and reuse the previous frame.
///
/// Round 3 (Nov 29 2026): on 2825 the whole loop ran on the main actor
/// and, on cache hits, never awaited anything, so JPEG decode, the
/// branding pass, the pixel-buffer conversion and the writer append ran
/// back to back on the main thread for thousands of frames: the progress
/// UI froze and the system reported an app hang seconds into the owner's
/// export (GlitchTip, Nov 29 07:16 PT, main thread inside the cache-hit
/// branding call). The writer and everything downstream of a frame image
/// now live in `PlaybackFrameEncoder`, an actor, so every frame crosses
/// an actor boundary (a real suspension that lets the runloop turn), and
/// the loop additionally yields on a wall-clock cadence.
///
/// Track C (Dec 1 2026): the owner sat through a full watch, then an
/// export that crawled at ~10 s per percent, gave up at 5%, and later
/// found "Export failed: Operation Interrupted" with a Try again that
/// restarted from zero. Three changes answer that:
///  - Segments + resume: the plan renders in 5-second segments, each
///    its own MP4 beside a manifest (see PlaybackExportJob.swift). Any
///    stop (cancel, failure, kill, background expiry) keeps the finished
///    segments; the next run renders only the missing ones and
///    concatenates. Try again is now a resume.
///  - Speed: frames flow through a bounded pump so rendering overlaps
///    encoding; the settle adapts to how far the camera actually moved
///    (and its default dropped 33 -> 16 ms); branding is two small
///    stamps drawn in the pixel-buffer pass instead of a full-frame
///    intermediate bitmap; and two render lanes work alternate segments
///    concurrently, so one lane's settle is the other lane's snapshot.
///  - Background + visibility: the exporter is owned app-wide (see
///    PlaybackExportCenter), holds a background-task assertion while it
///    runs, pauses at a segment boundary when the budget expires, and
///    reports progress to a Live Activity; a completion notification
///    lands if the app is not in front when the movie finishes.
final class PlaybackVideoExporter: ObservableObject {
    enum Phase: Equatable {
        case idle
        case rendering
        /// Stopped early (background budget, or a test budget) with
        /// progress saved; exporting again resumes.
        case paused
        case finished(URL)
        case failed(String)
        case cancelled
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progress: Double = 0

    /// Frames per second of the exported movie (30 in the app; tests lower it).
    var framesPerSecond = 30
    /// Milliseconds to let the map paint after a step that moved the
    /// camera a long way, before its snapshot. Small moves settle for a
    /// third of this, converged frames not at all (see `settle`).
    var settleMilliseconds = 16
    /// Frames per resumable segment (5 s of video at 30 fps; tests
    /// shrink it to exercise the segment machinery on a tiny fixture).
    var segmentFrameCount = PlaybackExportSegments.frameCount
    /// Concurrent render lanes, each with its own map, dividing the
    /// pending segments between them.
    var laneCount = 2
    /// Cap on segments rendered per run (tests use it to stop mid-job;
    /// the app leaves it unbounded and stops via the segment stop flag).
    var maxSegmentsPerRun = Int.max

    /// How often the export loop yields the main thread for a real pause,
    /// in wall time. Every frame already suspends on the pump or the
    /// encoder actor; this cadence additionally guarantees the progress
    /// UI paints and input is serviced even if a frame path ever stops
    /// suspending.
    static let yieldInterval: TimeInterval = 0.1

    private var cancelToken = ExportCancelToken()
    private var stopFlag = ExportSegmentStopFlag()
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var backgroundObserver: NSObjectProtocol?
    private var lastActivityUpdate = Date.distantPast
    private var lastActivityPercent = -1

    /// One export request, stashed so a background processing task can
    /// resume the job in-process (the frame cache is not stashed: it
    /// belongs to the playback view, and a resume renders its gaps).
    struct ExportRequest {
        let playback: TimelinePlayback
        let speed: PlaybackSpeed
        let size: CGSize
        let scale: CGFloat
        let trailMode: AppSettings.PlaybackTrailMode
    }
    private(set) var lastRequest: ExportRequest?

    /// Safe to call from anywhere (a sheet button, the app going away):
    /// it only cancels a thread-safe token the render loop and the
    /// encoder check once per frame. Finished segments stay on disk, so
    /// a later export resumes where this one stopped.
    func cancel() { cancelToken.cancel() }

    /// The saved progress (0...1) of an earlier interrupted export with
    /// exactly these settings, or nil when there is nothing to resume.
    /// The sheet calls this to say "a previous export reached X%".
    func savedProgress(playback: TimelinePlayback, speed: PlaybackSpeed,
                       trailMode: AppSettings.PlaybackTrailMode,
                       size: CGSize, scale: CGFloat) -> Double? {
        let fingerprint = PlaybackExportFingerprint.make(
            playback: playback, speed: speed, trailMode: trailMode,
            size: size, scale: scale, framesPerSecond: framesPerSecond)
        return PlaybackExportJobStore.savedProgress(fingerprint: fingerprint)
    }

    /// Throw away the saved segments for these settings (the sheet's
    /// Start over), so the next export renders from frame zero.
    func discardSavedExport(playback: TimelinePlayback, speed: PlaybackSpeed,
                            trailMode: AppSettings.PlaybackTrailMode,
                            size: CGSize, scale: CGFloat) {
        let fingerprint = PlaybackExportFingerprint.make(
            playback: playback, speed: speed, trailMode: trailMode,
            size: size, scale: scale, framesPerSecond: framesPerSecond)
        PlaybackExportJobStore(fingerprint: fingerprint).discard()
    }

    /// Renders `playback` from the start at `speed`, resuming any saved
    /// job with the same fingerprint. `size` is the map view's size in
    /// points; frames are rendered at `scale` (2 in the app).
    /// `frameCache`, when it holds frames at this render's pixel size, is
    /// consulted per frame before anything is re-rendered.
    @MainActor
    func export(playback source: TimelinePlayback, speed: PlaybackSpeed,
                size: CGSize, scale: CGFloat,
                trailMode: AppSettings.PlaybackTrailMode,
                frameCache: PlaybackFrameCache? = nil) async {
        guard phase != .rendering else { return }
        let token = ExportCancelToken()
        cancelToken = token
        let stop = ExportSegmentStopFlag()
        stopFlag = stop
        lastRequest = ExportRequest(playback: source, speed: speed, size: size,
                                    scale: scale, trailMode: trailMode)
        phase = .rendering

        let plan = PlaybackExportPlan(duration: source.duration, speed: speed,
                                      framesPerSecond: framesPerSecond)
        let tx = PerfTrace.start(name: "footprint.playback.export", operation: "playback.export")
        tx?.set("speed", speed.rawValue)
        tx?.set("framesPlanned", plan.frameCount)
        let started = Date()

        let pixelSize = CGSize(width: (size.width * scale).rounded(),
                               height: (size.height * scale).rounded())
        // The cache is only usable when its frames are this render's size.
        let cache = frameCache.flatMap { $0.pixelSize == pixelSize ? $0 : nil }

        let fingerprint = PlaybackExportFingerprint.make(
            playback: source, speed: speed, trailMode: trailMode,
            size: size, scale: scale, framesPerSecond: framesPerSecond)
        let store = PlaybackExportJobStore(fingerprint: fingerprint)
        store.discardOtherJobs()
        let manifest = store.manifest(forPlan: plan, segmentSize: segmentFrameCount)
        let context = ExportRunContext(
            plan: plan, store: store, manifest: manifest, token: token, stopFlag: stop,
            source: source, cache: cache, size: size, scale: scale, pixelSize: pixelSize,
            stamps: BrandingStamps.make(size: size, scale: scale), trailMode: trailMode)
        progress = Double(context.framesWritten) / Double(max(1, plan.frameCount))

        beginBackgroundRun()
        PlaybackExportCenter.shared.activity.started(
            videoSeconds: plan.videoDuration, percent: Int((progress * 100).rounded()))
        PlaybackExportCenter.shared.notifier.requestAuthorizationIfNeeded()
        defer { endBackgroundRun() }

        var outcome: Phase
        if manifest.isFullyRendered {
            // A previous run rendered everything and died before the
            // concat: the whole job is the concat.
            outcome = await finalize(context: context)
        } else {
            let pendingCount = manifest.segments.filter { !$0.isComplete }.count
            let lanes = (0..<max(1, min(laneCount, pendingCount))).map { _ in
                ExportLane(source: source, trailMode: trailMode)
            }
            var anyMap = false
            for lane in lanes {
                if await setUpLane(lane, size: size) != nil { anyMap = true }
            }
            if !anyMap {
                outcome = .failed("Could not set up the export map.")
            } else {
                let usable = lanes.filter { $0.mapView != nil }
                // Main-actor task group: the lanes interleave at their
                // awaits on the main actor (their map work is main-actor
                // anyway); a concurrent task group would have to send
                // the lanes and the context across isolation domains,
                // which Swift 6 rightly refuses for this state.
                await withMainActorTaskGroup { group in
                    for lane in usable {
                        group.addTask { await self.runLane(lane, context: context) }
                    }
                }
                if token.isCancelled {
                    outcome = .cancelled
                } else if let error = context.firstError {
                    outcome = .failed(error.localizedDescription)
                } else if context.manifest.isFullyRendered {
                    outcome = await finalize(context: context)
                } else {
                    outcome = .paused
                }
            }
            for lane in lanes { teardownLane(lane) }
        }

        tx?.set("framesWritten", context.framesWritten)
        tx?.set("cacheHits", context.cacheHits)
        tx?.set("cacheMisses", context.cacheMisses)
        tx?.set("dedupSkips", context.dedupSkips)
        tx?.set("videoDuration", plan.videoDuration)
        tx?.set("elapsedSeconds", Date().timeIntervalSince(started))
        switch outcome {
        case .finished:
            tx?.set("outcome", "finished")
            PlaybackExportCenter.shared.activity.finished()
            if UIApplication.shared.applicationState != .active {
                PlaybackExportCenter.shared.notifier.postExportFinished()
            }
        case .paused:
            tx?.set("outcome", "paused")
            PlaybackExportCenter.shared.activity.paused(percent: Int((progress * 100).rounded()))
            PlaybackExportCenter.shared.scheduleBackgroundResume()
        case .cancelled:
            tx?.set("outcome", "cancelled")
            PlaybackExportCenter.shared.activity.ended()
        case .failed(let message):
            tx?.set("outcome", "failed")
            tx?.set("error", message)
            PlaybackExportCenter.shared.activity.ended()
        case .idle, .rendering:
            break
        }
        tx?.finish()
        phase = outcome
    }

    /// Resume the stashed request after the app was backgrounded (called
    /// by the background processing task handler). False when there is
    /// nothing resumable in-process: no stashed request (a cold kill
    /// loses it), no window scene to paint a map in, or no saved job.
    @MainActor
    func resumeLastRequestIfPossible() -> Bool {
        guard phase != .rendering, let request = lastRequest else { return false }
        guard UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first != nil else { return false }
        let fingerprint = PlaybackExportFingerprint.make(
            playback: request.playback, speed: request.speed, trailMode: request.trailMode,
            size: request.size, scale: request.scale, framesPerSecond: framesPerSecond)
        let store = PlaybackExportJobStore(fingerprint: fingerprint)
        guard store.loadManifest() != nil else { return false }
        Task {
            await export(playback: request.playback, speed: request.speed,
                         size: request.size, scale: request.scale,
                         trailMode: request.trailMode, frameCache: nil)
        }
        return true
    }

    // MARK: - Lanes and segments

    /// One render lane: its own export map (window, host, map view) and
    /// its own stepping state, so two lanes can render different
    /// segments at the same time. The map work serializes on the main
    /// actor; the win is that one lane's settle and the shared encoder
    /// time overlap the other lane's snapshot.
    private final class ExportLane {
        let model: PlaybackExportMapModel
        var window: UIWindow?
        var host: UIHostingController<PlaybackExportMapView>?
        var mapView: MKMapView?
        /// The playback time the lane's model currently shows.
        var modelTime = 0.0
        var lastSignature: FrameSignature?
        var lastRawImage: UIImage?

        init(source: TimelinePlayback, trailMode: AppSettings.PlaybackTrailMode) {
            var rewound = source
            rewound.rewind()
            model = PlaybackExportMapModel(playback: rewound, trailMode: trailMode)
        }
    }

    /// State shared by the lanes of one run. Main-actor only.
    @MainActor
    private final class ExportRunContext {
        let plan: PlaybackExportPlan
        let store: PlaybackExportJobStore
        var manifest: PlaybackExportManifest
        let token: ExportCancelToken
        let stopFlag: ExportSegmentStopFlag
        let source: TimelinePlayback
        let cache: PlaybackFrameCache?
        let size: CGSize
        let scale: CGFloat
        let pixelSize: CGSize
        let stamps: BrandingStamps
        let trailMode: AppSettings.PlaybackTrailMode

        private var claimed: Set<Int> = []
        private(set) var framesWritten: Int
        private(set) var segmentsCompletedThisRun = 0
        private(set) var firstError: Error?
        var cacheHits = 0
        var cacheMisses = 0
        var dedupSkips = 0
        var lastYield = ContinuousClock.now

        init(plan: PlaybackExportPlan, store: PlaybackExportJobStore,
             manifest: PlaybackExportManifest, token: ExportCancelToken,
             stopFlag: ExportSegmentStopFlag, source: TimelinePlayback,
             cache: PlaybackFrameCache?, size: CGSize, scale: CGFloat,
             pixelSize: CGSize, stamps: BrandingStamps,
             trailMode: AppSettings.PlaybackTrailMode) {
            self.plan = plan
            self.store = store
            self.manifest = manifest
            self.token = token
            self.stopFlag = stopFlag
            self.source = source
            self.cache = cache
            self.size = size
            self.scale = scale
            self.pixelSize = pixelSize
            self.stamps = stamps
            self.trailMode = trailMode
            self.framesWritten = manifest.completedFrames
        }

        /// The next segment no lane has claimed and no earlier run
        /// finished, or nil when the job is fully rendered.
        func claimNextSegment() -> Int? {
            for index in manifest.segments.indices
            where !manifest.segments[index].isComplete && !claimed.contains(index) {
                claimed.insert(index)
                return index
            }
            return nil
        }

        func noteFrameWritten() { framesWritten += 1 }

        /// Mark a segment rendered: persist the manifest first (the file
        /// is already on disk; the manifest is the resume record).
        func completeSegment(_ index: Int) {
            manifest.segments[index].isComplete = true
            manifest.updatedAt = Date()
            store.saveManifest(manifest)
            segmentsCompletedThisRun += 1
        }

        func recordError(_ error: Error) {
            if firstError == nil { firstError = error }
        }
    }

    @MainActor
    private func runLane(_ lane: ExportLane, context: ExportRunContext) async {
        while !context.token.isCancelled {
            if context.stopFlag.isStopRequested { return }
            if context.segmentsCompletedThisRun >= maxSegmentsPerRun { return }
            guard let index = context.claimNextSegment() else { return }
            do {
                try await renderSegment(index, lane: lane, context: context)
                context.completeSegment(index)
            } catch is PlaybackFrameEncoder.Cancelled {
                return
            } catch {
                context.recordError(error)
                return
            }
        }
    }

    /// Render one segment to its own MP4. On any failure the partial
    /// file is removed, so the manifest's word (incomplete) and the disk
    /// agree, and a resume re-renders exactly this segment.
    @MainActor
    private func renderSegment(_ index: Int, lane: ExportLane,
                                 context: ExportRunContext) async throws {
        let segment = context.manifest.segments[index]
        context.store.removeSegment(index)
        let encoder = try PlaybackFrameEncoder(
            outputURL: context.store.segmentURL(index), size: context.size,
            scale: context.scale, pixelSize: context.pixelSize,
            framesPerSecond: framesPerSecond, cancelToken: context.token,
            stamps: context.stamps)
        let pump = FrameJobPump(encoder: encoder)
        do {
            try await produceFrames(segment: segment, lane: lane, context: context, pump: pump)
            try await pump.drain()
        } catch {
            await pump.abort()
            context.store.removeSegment(index)
            throw error
        }
    }

    /// Step the lane's playback across one segment, submitting each
    /// frame to the pump. The segment's first frame is always rendered
    /// by the lane (never a cache hit), which arms the encoder's
    /// duplicate-frame fallback before any cached frame runs.
    @MainActor
    private func produceFrames(segment: PlaybackExportManifest.Segment,
                               lane: ExportLane, context: ExportRunContext,
                               pump: FrameJobPump) async throws {
        guard let mapView = lane.mapView else {
            throw NSError(domain: "PlaybackVideoExporter", code: 8,
                          userInfo: [NSLocalizedDescriptionKey: "The export map went away."])
        }
        var playback = context.source
        playback.rewind()
        let startTime = context.plan.playbackTime(atFrame: segment.frameStart)
        if startTime > 0 { playback.advance(by: startTime) }
        lane.model.playback = playback
        lane.modelTime = startTime
        lane.lastSignature = nil
        lane.lastRawImage = nil

        let yieldDuration = Duration.milliseconds(Int64(Self.yieldInterval * 1000))
        for local in 0..<segment.frameCount {
            if context.token.isCancelled || Task.isCancelled {
                throw PlaybackFrameEncoder.Cancelled()
            }
            // Backpressure lives here, between frames: waiting for
            // queue room is the loop's regular suspension, and the one
            // a cancellation of this task lands in, never a frame
            // handoff (the pump's submit is synchronous).
            guard await pump.awaitRoom() else { throw PlaybackFrameEncoder.Cancelled() }
            let globalFrame = segment.frameStart + local
            let targetTime = context.plan.playbackTime(atFrame: globalFrame)
            let isFinalFrame = globalFrame == context.plan.frameCount - 1
            let presentationTime = CMTime(value: Int64(local), timescale: Int32(framesPerSecond))
            var submitted = false
            if local > 0, let cache = context.cache,
               let cachedURL = cache.entryURL(nearPlaybackTime: targetTime,
                                              tolerance: context.plan.stepSeconds * 0.75) {
                // The frame the user already watched, reused as-is.
                // Decode, branding and the append all happen on the
                // encoder actor, not here.
                submitted = pump.submit(cachedFrameAt: cachedURL,
                                        presentationTime: presentationTime,
                                        isFinalFrame: isFinalFrame)
                if submitted { context.cacheHits += 1 }
            }
            if !submitted {
                context.cacheMisses += 1
                let delta = targetTime - lane.modelTime
                if delta > 0 {
                    lane.model.playback.advance(by: delta)
                    lane.modelTime = targetTime
                }
                // The signature is taken BEFORE the settle (export
                // perf, Nov 29 2026): it reads the playback state just
                // advanced to and the region the map currently shows.
                // When both match the last rendered frame, the pixels
                // are that frame's, and the export skips the settle
                // and the snapshot entirely.
                let signature = FrameSignature(of: lane.model.playback, region: mapView.region)
                let raw: UIImage
                if signature == lane.lastSignature, let lastRawImage = lane.lastRawImage {
                    context.dedupSkips += 1
                    raw = lastRawImage
                } else {
                    if delta > 0 || local == 0 {
                        await settle(movement: Self.movement(from: lane.lastSignature, to: signature),
                                     boost: local == 0)
                    }
                    raw = snapshotRaw(mapView: mapView, size: context.size, scale: context.scale)
                    lane.lastSignature = signature
                    lane.lastRawImage = raw
                }
                let accepted = pump.submit(image: raw, presentationTime: presentationTime,
                                           isFinalFrame: isFinalFrame)
                if !accepted { throw PlaybackFrameEncoder.Cancelled() }
            }
            context.noteFrameWritten()
            noteProgress(context)
            // A real pause on a wall-clock cadence, so the runloop
            // turns and the progress UI paints even through a long run
            // of cheap frames.
            if ContinuousClock.now - context.lastYield >= yieldDuration {
                try? await Task.sleep(for: .milliseconds(1))
                context.lastYield = ContinuousClock.now
            }
        }
    }

    /// How far the camera moved between two frame signatures, in units
    /// of the visible span (plus the span's own change): the settle the
    /// frame needs scales with it, because a converged or barely-moved
    /// camera is already painted while a jump cut is not.
    private static func movement(from previous: FrameSignature?, to next: FrameSignature) -> Double {
        guard let previous else { return 1 }
        let span = max(1, next.regionSpanLatitude)
        let shift = max(abs(previous.regionCenterLatitude - next.regionCenterLatitude),
                        abs(previous.regionCenterLongitude - next.regionCenterLongitude))
        let spanChange = abs(previous.regionSpanLatitude - next.regionSpanLatitude)
        return Double(shift + spanChange) / Double(span)
    }

    /// Publish progress and, throttled, the Live Activity's percent.
    @MainActor
    private func noteProgress(_ context: ExportRunContext) {
        progress = Double(context.framesWritten) / Double(max(1, context.plan.frameCount))
        let percent = Int((progress * 100).rounded())
        if percent != lastActivityPercent, Date().timeIntervalSince(lastActivityUpdate) >= 1 {
            lastActivityPercent = percent
            lastActivityUpdate = Date()
            PlaybackExportCenter.shared.activity.updated(percent: percent)
        }
    }

    // MARK: - Finalize (concatenate segments)

    /// Join the job's segment MP4s into the finished movie in the
    /// temporary directory (the same deliverable as the old single-writer
    /// export), then delete the job: the movie is the record now.
    @MainActor
    private func finalize(context: ExportRunContext) async -> Phase {
        if context.token.isCancelled { return .cancelled }
        do {
            let url = try await Self.concatenate(
                segmentURLs: context.manifest.segments.indices.map { context.store.segmentURL($0) },
                framesPerSecond: framesPerSecond)
            context.store.discard()
            progress = 1
            return .finished(url)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Passthrough remux of the segment files into one MP4 (every
    /// segment shares the writer settings, so no re-encode); falls back
    /// to a full-quality export when passthrough refuses.
    private static func concatenate(segmentURLs: [URL], framesPerSecond: Int) async throws -> URL {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "PlaybackVideoExporter", code: 9,
                          userInfo: [NSLocalizedDescriptionKey: "The video segments could not be joined."])
        }
        var cursor = CMTime.zero
        for segmentURL in segmentURLs {
            let asset = AVURLAsset(url: segmentURL)
            guard let source = try await asset.loadTracks(withMediaType: .video).first else {
                throw NSError(domain: "PlaybackVideoExporter", code: 9,
                              userInfo: [NSLocalizedDescriptionKey: "A video segment could not be read."])
            }
            let duration = try await asset.load(.duration)
            if cursor == .zero {
                track.preferredTransform = try await source.load(.preferredTransform)
            }
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                      of: source, at: cursor)
            cursor = CMTimeAdd(cursor, duration)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("footprint-playback-\(UUID().uuidString).mp4")
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
                continue
            }
            session.outputURL = url
            session.outputFileType = .mp4
            await session.export()
            if session.status == .completed { return url }
            try? FileManager.default.removeItem(at: url)
            if preset == AVAssetExportPresetHighestQuality {
                throw session.error ?? NSError(
                    domain: "PlaybackVideoExporter", code: 10,
                    userInfo: [NSLocalizedDescriptionKey: "The video segments could not be joined."])
            }
        }
        throw NSError(domain: "PlaybackVideoExporter", code: 10,
                      userInfo: [NSLocalizedDescriptionKey: "The video segments could not be joined."])
    }

    // MARK: - Background run management

    /// Hold a background-task assertion for the run, and queue the
    /// processing task whenever the app leaves the foreground mid-run,
    /// so an export the system later kills can be resumed (in-process
    /// when the app is still resident; by reopening otherwise).
    @MainActor
    private func beginBackgroundRun() {
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "PlaybackExport") { [weak self] in
            // The budget is spent: pause at the next segment boundary
            // (the flag is lock-guarded; this handler may fire off the
            // main thread) and queue the resume.
            self?.stopFlag.requestStop()
            PlaybackExportCenter.shared.scheduleBackgroundResume()
        }
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.phase == .rendering else { return }
            PlaybackExportCenter.shared.scheduleBackgroundResume()
        }
    }

    @MainActor
    private func endBackgroundRun() {
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
            self.backgroundObserver = nil
        }
    }

    // MARK: - Map hosting

    @MainActor
    private func setUpLane(_ lane: ExportLane, size: CGSize) async -> MKMapView? {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return nil }

        let host = UIHostingController(rootView: PlaybackExportMapView(model: lane.model))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.isUserInteractionEnabled = false

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = .normal - 1
        window.rootViewController = host
        window.isHidden = false
        lane.window = window
        lane.host = host

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // Let the first region apply and the first tiles start painting.
        // The wait is sliced so a cancellation lands inside it instead
        // of behind it: the lanes' segment starts carry their own
        // boosted settles for cold regions, and a cancel during setup
        // must not wait out the full beat per lane (the cancel-latency
        // regression test caught exactly that: two lanes, two 600 ms
        // setup sleeps, cancel at 300 ms landed at 1.05 s).
        var waited = 0
        while waited < 600 {
            if cancelToken.isCancelled || Task.isCancelled { break }
            let slice = min(50, 600 - waited)
            try? await Task.sleep(for: .milliseconds(slice))
            waited += slice
        }
        lane.mapView = findMapView(in: host.view)
        return lane.mapView
    }

    @MainActor
    private func teardownLane(_ lane: ExportLane) {
        lane.window?.isHidden = true
        lane.window?.rootViewController = nil
        lane.window = nil
        lane.host = nil
        lane.mapView = nil
    }

    @MainActor
    private func findMapView(in view: UIView) -> MKMapView? {
        if let mapView = view as? MKMapView { return mapView }
        for subview in view.subviews {
            if let mapView = findMapView(in: subview) { return mapView }
        }
        return nil
    }

    /// Two main-runloop turns so SwiftUI applies the stepped state to
    /// the map, then a beat for MapKit to paint it, scaled by how far
    /// the camera moved: a converged frame needs no beat at all, a jump
    /// cut gets the full settle (and a segment's first frame, landing on
    /// a cold region, gets four times it).
    @MainActor
    private func settle(movement: Double, boost: Bool) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { DispatchQueue.main.async { continuation.resume() } }
        }
        var milliseconds = settleMilliseconds
        if boost {
            milliseconds = max(milliseconds, settleMilliseconds * 4)
        } else if movement < 0.05 {
            milliseconds = 0
        } else if movement < 0.25 {
            milliseconds = settleMilliseconds / 3
        }
        if milliseconds > 0 {
            try? await Task.sleep(for: .milliseconds(milliseconds))
        }
    }

    /// The map's current pixels, unbranded. Branding is burned in per
    /// export frame by the encoder, so cached frames and re-rendered
    /// frames go through the exact same final step.
    @MainActor
    private func snapshotRaw(mapView: MKMapView, size: CGSize, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            mapView.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
    }

}

/// A task group whose child tasks all inherit the main actor, so the
/// export lanes can run concurrently (interleaving at awaits) without
/// any of their main-actor state crossing an isolation boundary.
/// Structured: returns when every child has finished.
@MainActor
private func withMainActorTaskGroup(
    _ body: @MainActor @Sendable (MainActorTaskGroup) async -> Void
) async {
    let group = MainActorTaskGroup()
    await body(group)
    await group.waitForAll()
}

@MainActor
private final class MainActorTaskGroup {
    private var tasks: [Task<Void, Never>] = []

    func addTask(_ operation: @escaping @MainActor () async -> Void) {
        tasks.append(Task { @MainActor in await operation() })
    }

    func waitForAll() async {
        for task in tasks { await task.value }
    }
}

/// What the export map draws for a frame, reduced to a comparable
/// signature: when two consecutive planned frames share it, the second
/// frame's pixels are the first's, and the exporter reuses them. The
/// region is the map's ACTUAL camera, quantized to 0.01 degrees, so the
/// follow camera's glide is part of the signature: reuse only engages
/// once the camera has converged (dwells), never mid-glide.
private struct FrameSignature: Equatable {
    let revealedCount: Int
    let tipLatitude: Int
    let tipLongitude: Int
    let trailCount: Int
    let landmarkIDs: [String]
    let flagStops: [Int]
    let regionCenterLatitude: Int
    let regionCenterLongitude: Int
    let regionSpanLatitude: Int
    let regionSpanLongitude: Int

    init(of playback: TimelinePlayback, region: MKCoordinateRegion) {
        revealedCount = playback.revealedCount
        let tip = playback.journeyTip
        tipLatitude = tip.map { Int(($0.latitude * 1000).rounded()) } ?? .min
        tipLongitude = tip.map { Int(($0.longitude * 1000).rounded()) } ?? .min
        trailCount = playback.journeyTrail.count
        landmarkIDs = playback.visibleLandmarks().map(\.id)
        flagStops = playback.visibleEntryFlags.map(\.stopIndex)
        regionCenterLatitude = Int((region.center.latitude * 100).rounded())
        regionCenterLongitude = Int((region.center.longitude * 100).rounded())
        regionSpanLatitude = Int((region.span.latitudeDelta * 100).rounded())
        regionSpanLongitude = Int((region.span.longitudeDelta * 100).rounded())
    }
}

/// Saving an exported playback to the photo library (the share sheet's
/// "Save Video" covers it too; this is the explicit button in the sheet).
enum PlaybackPhotoSaver {
    static func saveVideo(at url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}
