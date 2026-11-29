import Foundation
import Sentry

/// 2026-11-28 (owner order): crash + performance telemetry to the owner's SELF-HOSTED GlitchTip
/// (open source, Sentry-protocol). Ingest is public at crash.thelittleone.rocks (only ingest paths
/// pass the proxy filter); the dashboard stays on the home LAN/tailnet. No hosted Sentry.
/// DSN comes from Info.plist `FootprintGlitchTipDSN` <- build setting FOOTPRINT_GLITCHTIP_DSN
/// (empty default in the project; the ship pipeline passes the real DSN as a build-setting
/// override, the xcconfig // comment trap makes a file-based value risky). Empty = telemetry off.
/// Note: Firebase Crashlytics is still in the app; GlitchTip is the owner's own-box system of
/// record from this build on. Removing Crashlytics is a separate decision.
enum CrashTracking {
    // Mutated once at launch from the app entry point, then read from
    // wherever tracing happens; the codebase pattern for such flags.
    nonisolated(unsafe) private static var started = false
    /// True once the Sentry SDK is live (DSN configured); perf tracing no-ops otherwise.
    nonisolated(unsafe) private(set) static var isActive = false

    static func start() {
        guard !started else { return }
        started = true
        guard let dsn = Bundle.main.object(forInfoDictionaryKey: "FootprintGlitchTipDSN") as? String,
              dsn.hasPrefix("http"), dsn.contains("@") else {
            print("[Footprint] telemetry: no GlitchTip DSN configured, disabled")
            return
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        SentrySDK.start { o in
            o.dsn = dsn
            o.releaseName = "footprint@\(build)"
            o.environment = Self.environmentName
            o.sendDefaultPii = false
            o.tracesSampleRate = 1.0
            o.enableAutoPerformanceTracing = true
            o.enableAppHangTracking = true
            o.enableAutoBreadcrumbTracking = true
            // Screenshots / view hierarchy: opt-in, default off, not enabled (privacy).
        }
        isActive = true
        breadcrumb(category: "app", message: "telemetry started", data: ["release": "footprint@\(build)"])
        maybeFireTestSignals()
    }

    private static var environmentName: String {
        #if DEBUG
        return "development"
        #else
        if Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" { return "testflight" }
        return "production"
        #endif
    }

    static func breadcrumb(category: String, message: String, data: [String: Any] = [:]) {
        guard started else { return }
        let crumb = Breadcrumb(level: .info, category: category)
        crumb.message = message
        crumb.data = data
        SentrySDK.addBreadcrumb(crumb)
    }

    /// Debug-only proof: -FootprintTestSignals (breadcrumbs + transaction + message),
    /// -FootprintTestCrash (same, then a deliberate fatalError; uploaded on next launch).
    private static func maybeFireTestSignals() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-FootprintTestSignals") || args.contains("-FootprintTestCrash") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            breadcrumb(category: "app", message: "test signals firing (launch argument)")
            let tx = SentrySDK.startTransaction(name: "footprint.test.transaction", operation: "test")
            let span = tx.startChild(operation: "test.work", description: "simulated import")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                span.finish()
                tx.finish()
                SentrySDK.capture(message: "Footprint telemetry test message (deliberate)")
                if args.contains("-FootprintTestCrash") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        fatalError("Footprint test crash (deliberate, -FootprintTestCrash)")
                    }
                }
            }
        }
    }
}

/// Performance tracing on the same GlitchTip pipeline (feedback round,
/// Nov 28 2026, owner: "Perf is bad too moving around" + the standing order
/// to add perf traces in all apps). Transactions are how the next phone run
/// tells us where the time goes: playback preparation, landmark selection
/// recomputes, and playback tick costs. Everything no-ops when telemetry is
/// off (no DSN), so call sites never branch on it.
enum PerfTrace {
    /// Runs `body` inside a transaction and returns its result.
    static func measure<T>(name: String, operation: String, _ body: () -> T) -> T {
        guard CrashTracking.isActive else { return body() }
        let tx = SentrySDK.startTransaction(name: name, operation: operation)
        defer { tx.finish() }
        return body()
    }

    /// Starts a transaction the caller finishes itself (for work measured
    /// across many calls, like playback ticks). Nil when telemetry is off.
    static func start(name: String, operation: String) -> PerfTransaction? {
        guard CrashTracking.isActive else { return nil }
        return PerfTransaction(SentrySDK.startTransaction(name: name, operation: operation))
    }
}

final class PerfTransaction {
    private let span: Span

    fileprivate init(_ span: Span) { self.span = span }

    func set(_ key: String, _ value: Any) {
        span.setData(value: value, key: key)
    }

    func finish() {
        span.finish()
    }
}
