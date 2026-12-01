import ActivityKit
import Foundation

/// Live Activity for a running playback video export (Track C, Dec 1
/// 2026): the owner asked for WhatsApp-style progress he can see without
/// babysitting the export sheet. The Dynamic Island and the lock screen
/// show the percent rendered; the activity starts when an export starts
/// and ends when it finishes, fails or is cancelled.
///
/// This file is compiled into BOTH the app target (which starts and
/// updates the activity) and the widget target (which renders it), so it
/// must stay free of app-only dependencies.
struct PlaybackExportAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Whole percent rendered, 0...100.
        var percent: Int
        /// True when the render stopped early (background budget spent)
        /// with progress saved for a resume, rather than running now.
        var isPaused: Bool
    }

    /// The finished movie's length in seconds, for the island's label.
    var videoSeconds: Double
}
