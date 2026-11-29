import AVFoundation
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
            journeyTrailMode: model.trailMode
        )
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
/// rendered at 2x scale. All rendering work (and every `@Published`
/// mutation) happens in the main-actor `export`/`cancel` methods.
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
final class PlaybackVideoExporter: ObservableObject {
    enum Phase: Equatable {
        case idle
        case rendering
        case finished(URL)
        case failed(String)
        case cancelled
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progress: Double = 0

    /// Frames per second of the exported movie (30 in the app; tests lower it).
    var framesPerSecond = 30
    /// Milliseconds to let the map paint after each step before its
    /// snapshot. MapKit paints tiles asynchronously; live playback has the
    /// same property (stale tiles are scaled while fresh ones load).
    var settleMilliseconds = 33

    private var cancelRequested = false
    private var exportWindow: UIWindow?
    private var hostingController: UIHostingController<PlaybackExportMapView>?

    /// Safe to call from anywhere (a sheet button, the playback view going
    /// away): it only raises a flag the render loop checks once per frame.
    func cancel() { cancelRequested = true }

    /// Renders a copy of `playback` from the start at `speed`. `size` is the
    /// map view's size in points; frames are rendered at `scale` (2 in the app).
    /// `frameCache`, when it holds frames at this render's pixel size, is
    /// consulted per frame before anything is re-rendered (see the type doc).
    @MainActor
    func export(playback source: TimelinePlayback, speed: PlaybackSpeed,
                size: CGSize, scale: CGFloat,
                trailMode: AppSettings.PlaybackTrailMode,
                frameCache: PlaybackFrameCache? = nil) async {
        guard phase != .rendering else { return }
        cancelRequested = false
        progress = 0
        phase = .rendering

        let plan = PlaybackExportPlan(duration: source.duration, speed: speed,
                                      framesPerSecond: framesPerSecond)
        let tx = PerfTrace.start(name: "footprint.playback.export", operation: "playback.export")
        tx?.set("speed", speed.rawValue)
        tx?.set("framesPlanned", plan.frameCount)
        let started = Date()
        var framesWritten = 0
        var cacheHits = 0
        var cacheMisses = 0
        var dedupSkips = 0

        func finish(_ outcome: Phase, _ label: String) {
            tx?.set("framesWritten", framesWritten)
            tx?.set("cacheHits", cacheHits)
            tx?.set("cacheMisses", cacheMisses)
            tx?.set("dedupSkips", dedupSkips)
            tx?.set("videoDuration", plan.videoDuration)
            tx?.set("elapsedSeconds", Date().timeIntervalSince(started))
            tx?.set("outcome", label)
            tx?.finish()
            self.teardownMap()
            self.phase = outcome
        }

        let pixelSize = CGSize(width: (size.width * scale).rounded(),
                               height: (size.height * scale).rounded())
        // The cache is only usable when its frames are this render's size.
        let cache = frameCache.flatMap { $0.pixelSize == pixelSize ? $0 : nil }

        var playback = source
        playback.rewind()
        let model = PlaybackExportMapModel(playback: playback, trailMode: trailMode)
        guard let mapView = await setUpMap(model: model, size: size) else {
            finish(.failed("Could not set up the export map."), "setupFailed")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("footprint-playback-\(UUID().uuidString).mp4")

        do {
            let (writer, input, adaptor) = try makeWriter(url: url, pixelSize: pixelSize)
            guard writer.startWriting() else {
                throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 1,
                                              userInfo: [NSLocalizedDescriptionKey: "The video writer would not start."])
            }
            writer.startSession(atSourceTime: .zero)
            guard let pool = adaptor.pixelBufferPool else {
                throw NSError(domain: "PlaybackVideoExporter", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "The video writer has no pixel buffer pool."])
            }

            var cancelled = false
            // The playback time the hidden map's model currently shows;
            // cache hits in between cost the model nothing, so a miss
            // advances by the whole delta since the last rendered frame.
            var modelTime = 0.0
            var lastSignature: FrameSignature?
            var lastRawImage: UIImage?
            for frame in 0..<plan.frameCount {
                if cancelRequested || Task.isCancelled { cancelled = true; break }
                let targetTime = plan.playbackTime(atFrame: frame)
                let isFinalFrame = frame == plan.frameCount - 1
                let image: UIImage
                if let cache,
                   let cached = cache.frame(nearPlaybackTime: targetTime,
                                            tolerance: plan.stepSeconds * 0.75) {
                    // The frame the user already watched, reused as-is
                    // (branding is burned in per export frame, as before).
                    cacheHits += 1
                    image = branded(cached, size: size, scale: scale, isFinalFrame: isFinalFrame)
                } else {
                    cacheMisses += 1
                    let delta = targetTime - modelTime
                    if delta > 0 {
                        model.playback.advance(by: delta)
                        modelTime = targetTime
                        await settle()
                    }
                    let signature = FrameSignature(of: model.playback, region: mapView.region)
                    if signature == lastSignature, let lastRawImage {
                        // Nothing the map draws has changed since the
                        // previous frame (a dwell, with the camera
                        // converged): reuse its pixels instead of paying
                        // the settle and the snapshot again.
                        dedupSkips += 1
                        image = branded(lastRawImage, size: size, scale: scale, isFinalFrame: isFinalFrame)
                    } else {
                        let raw = snapshotRaw(mapView: mapView, size: size, scale: scale)
                        lastSignature = signature
                        lastRawImage = raw
                        image = branded(raw, size: size, scale: scale, isFinalFrame: isFinalFrame)
                    }
                }
                while !input.isReadyForMoreMediaData {
                    if cancelRequested || Task.isCancelled { cancelled = true; break }
                    try? await Task.sleep(for: .milliseconds(10))
                }
                if cancelled { break }
                guard let buffer = pixelBuffer(from: image, pool: pool) else {
                    throw NSError(domain: "PlaybackVideoExporter", code: 3,
                                  userInfo: [NSLocalizedDescriptionKey: "A frame could not be encoded."])
                }
                let time = CMTime(value: Int64(frame), timescale: Int32(framesPerSecond))
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 4,
                                                  userInfo: [NSLocalizedDescriptionKey: "A frame could not be written."])
                }
                framesWritten += 1
                progress = Double(framesWritten) / Double(plan.frameCount)
            }

            if cancelled {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: url)
                finish(.cancelled, "cancelled")
                return
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else {
                throw writer.error ?? NSError(domain: "PlaybackVideoExporter", code: 5,
                                              userInfo: [NSLocalizedDescriptionKey: "The video did not finish writing."])
            }
            finish(.finished(url), "finished")
        } catch {
            finish(.failed(error.localizedDescription), "failed")
        }
    }

    // MARK: - Map hosting

    @MainActor
    private func setUpMap(model: PlaybackExportMapModel, size: CGSize) async -> MKMapView? {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return nil }

        let host = UIHostingController(rootView: PlaybackExportMapView(model: model))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.isUserInteractionEnabled = false

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = .normal - 1
        window.rootViewController = host
        window.isHidden = false
        exportWindow = window
        hostingController = host

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // Let the first region apply and the first tiles start painting.
        try? await Task.sleep(for: .milliseconds(600))
        return findMapView(in: host.view)
    }

    @MainActor
    private func teardownMap() {
        exportWindow?.isHidden = true
        exportWindow?.rootViewController = nil
        exportWindow = nil
        hostingController = nil
    }

    @MainActor
    private func findMapView(in view: UIView) -> MKMapView? {
        if let mapView = view as? MKMapView { return mapView }
        for subview in view.subviews {
            if let mapView = findMapView(in: subview) { return mapView }
        }
        return nil
    }

    /// Two main-runloop turns so SwiftUI applies the stepped state to the
    /// map, then a beat for MapKit to paint it.
    @MainActor
    private func settle() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { DispatchQueue.main.async { continuation.resume() } }
        }
        if settleMilliseconds > 0 {
            try? await Task.sleep(for: .milliseconds(settleMilliseconds))
        }
    }

    // MARK: - Frames

    /// The map's current pixels, unbranded. Branding is burned in per
    /// export frame by `branded(_:...)`, so cached frames and re-rendered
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

    /// A frame (re-rendered or reused from the cache) with the export
    /// branding burned in.
    private func branded(_ base: UIImage, size: CGSize, scale: CGFloat, isFinalFrame: Bool) -> UIImage {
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
    private func drawBranding(in cg: CGContext, size: CGSize, isFinalFrame: Bool) {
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

    private func pixelBuffer(from image: UIImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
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
        // The buffer is top-left origin; CGContext is bottom-left.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private func makeWriter(url: URL, pixelSize: CGSize)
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
