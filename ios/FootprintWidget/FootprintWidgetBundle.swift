import SwiftUI
import WidgetKit

@main
struct FootprintWidgetBundle: WidgetBundle {
    var body: some Widget {
        FootprintWidget()
        FootprintStreakWidget()
        FootprintRecentPlaceWidget()
        FootprintBucketListWidget()
        // Playback video export progress (Track C, Dec 1 2026):
        // Dynamic Island + lock screen while an export runs.
        PlaybackExportLiveActivity()
    }
}
