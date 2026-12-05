import SwiftUI

/// The export sheet on the playback screen (owner ask, Nov 28 2026: export
/// the playback to socials, speed-up option included). The speed starts at
/// whatever the playback itself is set to; rendering shows progress with a
/// cancel; the finished video can be shared or saved to Photos.
struct PlaybackExportSheet: View {
    let playback: TimelinePlayback
    let trailMode: AppSettings.PlaybackTrailMode
    /// The playback map's size in points (the full screen; it ignores the
    /// safe area). Frames render at 2x this size.
    let mapSize: CGSize
    @ObservedObject var exporter: PlaybackVideoExporter
    /// The frames the live playback already rendered while the user
    /// watched (fix round 2); the exporter reuses them and renders only
    /// the gaps. Nil when there is nothing to reuse.
    var frameCache: PlaybackFrameCache? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var speed: PlaybackSpeed
    @State private var showShare = false
    @State private var saveState: SaveState = .idle
    /// Bumped when the saved job is discarded, so the saved-progress
    /// note below recomputes (Track C).
    @State private var savedJobTick = 0

    private enum SaveState { case idle, saving, saved, failed }

    init(playback: TimelinePlayback, initialSpeed: PlaybackSpeed,
         trailMode: AppSettings.PlaybackTrailMode, mapSize: CGSize,
         exporter: PlaybackVideoExporter, frameCache: PlaybackFrameCache? = nil) {
        self.playback = playback
        self.trailMode = trailMode
        self.mapSize = mapSize
        self.exporter = exporter
        self.frameCache = frameCache
        _speed = State(initialValue: initialSpeed)
    }

    private var plan: PlaybackExportPlan {
        PlaybackExportPlan(duration: playback.duration, speed: speed,
                           framesPerSecond: exporter.framesPerSecond)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                switch exporter.phase {
                case .rendering:
                    renderingState
                case .paused:
                    pausedState
                case .finished(let url):
                    finishedState(url: url)
                case .failed(let message):
                    failedState(message: message)
                case .idle, .cancelled:
                    setupState
                }
                Spacer()
            }
            .padding(24)
            .navigationTitle("Export video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(exporter.phase == .rendering ? "Cancel" : "Close") {
                        if exporter.phase == .rendering { exporter.cancel() }
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(exporter.phase == .rendering)
    }

    // MARK: - States

    private var setupState: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Speed")
                    .font(.headline)
                Picker("Speed", selection: $speed) {
                    ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
                        Text(speed.label).tag(speed)
                    }
                }
                .pickerStyle(.segmented)
                Text("The movie runs about \(Self.lengthLabel(plan.videoDuration)) at \(speed.label).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if exporter.phase == .cancelled {
                Text("The last export was cancelled.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let saved = savedProgress {
                Text("An earlier export of this journey reached \(Int((saved * 100).rounded()))%. Exporting picks up from there.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Start over from the beginning", role: .destructive) {
                    discardSavedJob()
                }
                .font(.subheadline)
            }

            Button {
                startExport()
            } label: {
                Label("Export video", systemImage: "film")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private var renderingState: some View {
        VStack(spacing: 16) {
            ProgressView(value: exporter.progress) {
                Text("Rendering your journey…")
                    .font(.headline)
            } currentValueLabel: {
                Text("\(Int((exporter.progress * 100).rounded()))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .progressViewStyle(.linear)
            Text("You can close this sheet and keep using Footprint. Progress shows in the Dynamic Island, and if the export is interrupted it resumes where it stopped.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Cancel", role: .destructive) { exporter.cancel() }
        }
    }

    private var pausedState: some View {
        VStack(spacing: 16) {
            Label("Export paused", systemImage: "pause.circle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("Your progress is saved at \(Int((exporter.progress * 100).rounded()))%. Resume any time; nothing is lost.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                startExport()
            } label: {
                Label("Resume export", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                discardSavedJob()
                startExport()
            } label: {
                Label("Start over", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func finishedState(url: URL) -> some View {
        VStack(spacing: 16) {
            Label("Your video is ready", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)
            Text("About \(Self.lengthLabel(plan.videoDuration)) at \(speed.label).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                showShare = true
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .sheet(isPresented: $showShare) {
                // The app's existing share-sheet wrapper (ShareCardView.swift).
                ActivityViewController(activityItems: [url])
            }

            Button {
                saveToPhotos(url: url)
            } label: {
                switch saveState {
                case .saved:
                    Label("Saved to Photos", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                case .saving:
                    Label("Saving…", systemImage: "hourglass")
                        .frame(maxWidth: .infinity)
                case .failed:
                    Label("Save failed, try again", systemImage: "exclamationmark.triangle")
                        .frame(maxWidth: .infinity)
                case .idle:
                    Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(saveState == .saving || saveState == .saved)
        }
    }

    private func failedState(message: String) -> some View {
        VStack(spacing: 16) {
            Label("Export failed", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let saved = savedProgress {
                Text("Your progress is saved at \(Int((saved * 100).rounded()))%. Trying again picks up from there.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                startExport()
            } label: {
                Label("Try again", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if savedProgress != nil {
                Button {
                    discardSavedJob()
                    startExport()
                } label: {
                    Label("Start over", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Actions

    /// The saved progress of an interrupted export with the sheet's
    /// current settings, if any (Track C: exports render in resumable
    /// segments now, so an interruption is a pause, not a restart).
    private var savedProgress: Double? {
        _ = savedJobTick
        return exporter.savedProgress(playback: playback, speed: speed,
                                      trailMode: trailMode, size: mapSize, scale: 2)
    }

    private func discardSavedJob() {
        exporter.discardSavedExport(playback: playback, speed: speed,
                                    trailMode: trailMode, size: mapSize, scale: 2)
        savedJobTick += 1
    }

    private func startExport() {
        saveState = .idle
        Task {
            await exporter.export(playback: playback, speed: speed,
                                  size: mapSize, scale: 2, trailMode: trailMode,
                                  frameCache: frameCache)
        }
    }

    private func saveToPhotos(url: URL) {
        saveState = .saving
        Task {
            saveState = await PlaybackPhotoSaver.saveVideo(at: url) ? .saved : .failed
        }
    }

    static func lengthLabel(_ seconds: Double) -> String {
        if seconds < 90 { return "\(Int(seconds.rounded())) seconds" }
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes) minutes"
    }
}
