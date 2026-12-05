import ActivityKit
import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

/// The app-wide owner of playback video exports (Track C, Dec 1 2026).
///
/// Before this, the exporter belonged to the playback screen and leaving
/// the screen cancelled the export, which is exactly how the owner's
/// export died ("Operation Interrupted", restart from zero). The center
/// owns one shared exporter for the app's life, so an export survives
/// the sheet and the screen going away; it also owns the export's
/// outside-the-app presence: the Live Activity (Dynamic Island and lock
/// screen progress), the completion notification, and the background
/// processing task that resumes a saved job after the system takes the
/// run's budget away.
@MainActor
final class PlaybackExportCenter {
    static let shared = PlaybackExportCenter()

    /// The one exporter the sheet and the playback screen use.
    let exporter = PlaybackVideoExporter()
    let activity = PlaybackExportActivityController()
    let notifier = PlaybackExportNotifier()

    /// The background processing task that resumes an interrupted
    /// export. Registered from `FootprintApp.init`, next to the photo
    /// import task's registration.
    static let backgroundTaskIdentifier = "com.wouterdevriendt.footprint.playback-export"

    private init() {}

    static func registerBackgroundTasks() {
        // Same shape as the photo import task: a closure written here would
        // be main-actor isolated and trap off the main queue.
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundTaskIdentifier,
            using: BackgroundTaskLaunch.launchQueue,
            launchHandler: BackgroundTaskLaunch.onMainActor { task in
                guard let processingTask = task as? BGProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                shared.handleBackgroundResume(processingTask)
            }
        )
    }

    /// Queue the resume task. iOS decides when it runs (typically when
    /// the device is idle and charging); submitting more than once
    /// replaces the pending request, so callers can ask freely.
    func scheduleBackgroundResume() {
        let request = BGProcessingTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    private func handleBackgroundResume(_ task: BGProcessingTask) {
        // If the export is still running in this process, the run's own
        // background-task assertion governs it; nothing to resume.
        if exporter.phase == .rendering {
            task.setTaskCompleted(success: true)
            return
        }
        task.expirationHandler = BackgroundTaskLaunch.onMainActor { [weak self] in
            self?.exporter.cancel()
        }
        if exporter.resumeLastRequestIfPossible() {
            task.setTaskCompleted(success: true)
            return
        }
        // Cold start (or the in-process stash is gone): MapKit cannot
        // paint without a scene, so the job waits for the next launch.
        // Tell the owner it is safe to reopen, with the saved percent.
        if let manifest = PlaybackExportJobStore.anyIncompleteManifest(),
           manifest.completedFrames > 0 {
            notifier.postExportResumeReminder(percent: Int(
                (Double(manifest.completedFrames) / Double(max(1, manifest.totalFrames)) * 100)
                    .rounded()))
        }
        task.setTaskCompleted(success: true)
    }
}

/// Drives the export's Live Activity: one activity per export job,
/// started when a run starts, updated with the percent (throttled by
/// the exporter), left standing in its paused state when a run pauses,
/// and ended when the job finishes, fails or is cancelled. Every call
/// is best-effort: ActivityKit is a display surface, never a reason for
/// an export to fail.
final class PlaybackExportActivityController {
    /// The running activity's id. Only the id is kept between calls;
    /// the `Activity` value itself is re-read from `Activity.activities`
    /// at each use.
    ///
    /// Why the @MainActor Task closures: `Activity` is not Sendable,
    /// and under Swift 6 region isolation every attempt to carry one
    /// across an await (direct call, optional chain, MainActor.run)
    /// is a hard error, because `update`/`end` are async methods on a
    /// non-Sendable class. The one shape the checker accepts is the
    /// standard ActivityKit one: bind the activity and hand it to a
    /// task closure created in the same region, which is also how
    /// Apple's own samples are written. The class is deliberately NOT
    /// actor-isolated, so those closures are nonisolated and the
    /// activity never crosses an isolation boundary. All entry points
    /// are called from the main actor (the exporter), so `currentID`
    /// is only ever touched there. Updates are throttled by the
    /// exporter to one per percent change per second.
    private var currentID: String?

    private func hasActivity() -> Bool {
        let all = Activity<PlaybackExportAttributes>.activities
        if let currentID { return all.contains { $0.id == currentID } }
        return !all.isEmpty
    }

    func started(videoSeconds: Double, percent: Int) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if hasActivity() {
            updated(percent: percent)
            return
        }
        do {
            currentID = try Activity.request(
                attributes: PlaybackExportAttributes(videoSeconds: videoSeconds),
                content: ActivityContent(
                    state: PlaybackExportAttributes.ContentState(percent: percent, isPaused: false),
                    staleDate: nil)).id
        } catch {
            // No activity (disabled, simulator quirks): the export
            // itself is unaffected.
        }
    }

    func updated(percent: Int) {
        let id = currentID
        guard let activity = Activity<PlaybackExportAttributes>.activities
            .first(where: { $0.id == id }) else { return }
        let content = ActivityContent(
            state: PlaybackExportAttributes.ContentState(percent: percent, isPaused: false),
            staleDate: nil)
        Task { await activity.update(content) }
    }

    func paused(percent: Int) {
        let id = currentID
        guard let activity = Activity<PlaybackExportAttributes>.activities
            .first(where: { $0.id == id }) else { return }
        let content = ActivityContent(
            state: PlaybackExportAttributes.ContentState(percent: percent, isPaused: true),
            staleDate: nil)
        Task { await activity.update(content) }
    }

    func finished() {
        let id = currentID
        currentID = nil
        guard let activity = Activity<PlaybackExportAttributes>.activities
            .first(where: { $0.id == id }) else { return }
        let content = ActivityContent(
            state: PlaybackExportAttributes.ContentState(percent: 100, isPaused: false),
            staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .default) }
    }

    func ended() {
        let id = currentID
        currentID = nil
        guard let activity = Activity<PlaybackExportAttributes>.activities
            .first(where: { $0.id == id }) else { return }
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

/// Local notifications for the moments the owner is not looking at the
/// app: the movie is done, or an interrupted export is waiting to be
/// resumed. Authorization is asked once, when an export starts (the
/// moment the value is obvious); under tests it is never asked.
final class PlaybackExportNotifier: NSObject, UNUserNotificationCenterDelegate {
    private var installed = false

    func requestAuthorizationIfNeeded() {
        installIfNeeded()
        // Never prompt from a test run.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func postExportFinished() {
        installIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Your journey video is ready"
        content.body = "Open Footprint to watch or share it."
        content.sound = .default
        post(content, identifier: "playback-export-finished")
    }

    func postExportResumeReminder(percent: Int) {
        installIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Your video export is paused at \(percent)%"
        content.body = "Open Footprint and the export picks up where it stopped."
        content.sound = .default
        post(content, identifier: "playback-export-resume")
    }

    private func post(_ content: UNMutableNotificationContent, identifier: String) {
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        UNUserNotificationCenter.current().delegate = self
    }

    /// Show the banner even if the app happens to be in the foreground
    /// when the notification fires (the exporter only posts when the
    /// app is not active, but a resume reminder can race a reopen).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
