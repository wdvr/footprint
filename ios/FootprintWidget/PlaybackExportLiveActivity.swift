import ActivityKit
import SwiftUI
import WidgetKit

/// The playback-export Live Activity's views: a lock-screen banner and
/// the Dynamic Island (Track C, Dec 1 2026). Kept deliberately plain: a
/// film icon, what is happening, and the percent, so the progress reads
/// at a glance the way WhatsApp's does.
struct PlaybackExportLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackExportAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "film")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.state.isPaused ? "Export paused" : "Exporting your journey")
                        .font(.subheadline.weight(.semibold))
                    ProgressView(value: Double(context.state.percent), total: 100)
                }
                Text("\(context.state.percent)%")
                    .font(.headline)
                    .monospacedDigit()
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.55))
            .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.isPaused ? "pause.circle.fill" : "film")
                        .font(.title3)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.percent)%")
                        .font(.headline)
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: Double(context.state.percent), total: 100)
                        Text(context.state.isPaused
                             ? "Progress saved. Open Footprint to resume the export."
                             : "Rendering your journey video. You can leave the app; this keeps you posted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "film")
            } compactTrailing: {
                Text("\(context.state.percent)%")
                    .monospacedDigit()
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "film")
            }
        }
    }
}
