import Foundation

/// Builds BGTaskScheduler launch and expiration handlers that are safe to
/// call from any thread.
///
/// Dec 5 2026 background crash (GlitchTip issue 23, TestFlight builds
/// 2026120113 and 2026120114): the photo import launch handler was a
/// closure written inside the `@MainActor` `PhotoImportManager`, so Swift 6
/// inferred it as main-actor isolated and compiled in a main-queue check.
/// BGTaskScheduler, registered with `using: nil`, calls launch handlers on a
/// background queue, so the check trapped (EXC_BREAKPOINT, "Block was
/// expected to execute on queue [com.apple.main-thread]") whenever iOS ran
/// the task with the app in the background. Expiration handlers have the
/// same exposure.
///
/// The handlers built here are formed outside any actor, so they carry no
/// isolation check; they hop to the main actor themselves (synchronously
/// when already on the main thread).
enum BackgroundTaskLaunch {
    /// Registration queue for every BGTaskScheduler task. Main, so a launch
    /// starts its main-actor work without a hop; the handlers stay safe if
    /// the system calls them elsewhere anyway.
    static let launchQueue: DispatchQueue = .main

    nonisolated static func onMainActor<Value>(
        _ body: @escaping @MainActor @Sendable (Value) -> Void
    ) -> @Sendable (Value) -> Void {
        { value in
            let boxed = UncheckedSendableBox(value: value)
            if Thread.isMainThread {
                MainActor.assumeIsolated { body(boxed.value) }
            } else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { body(boxed.value) }
                }
            }
        }
    }

    nonisolated static func onMainActor(
        _ body: @escaping @MainActor @Sendable () -> Void
    ) -> @Sendable () -> Void {
        let handler: @Sendable (Void) -> Void = onMainActor { (_: Void) in body() }
        return { handler(()) }
    }
}

/// Carries a system object (a `BGTask`) across the hop to the main queue.
/// The system hands each task to exactly one handler call, so it is never
/// shared.
struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}
