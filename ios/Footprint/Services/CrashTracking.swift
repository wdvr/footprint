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
    nonisolated(unsafe) private static var started = false // startup-once guard, set only in start()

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
