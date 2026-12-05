import SwiftUI
import SwiftData
import Photos
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FirebaseCore)
import FirebaseCore
#endif

@main
struct FootprintApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #endif

    // Check for UI testing and sample data mode
    private let isUITesting = CommandLine.arguments.contains("-UITestingMode")
    private let isSampleDataMode = CommandLine.arguments.contains("-SampleDataMode")

    // Store initialization error for display
    private let modelContainerError: Error?
    private let sharedModelContainer: ModelContainer?

    init() {
        CrashTracking.start()   // 2026-11-28: self-hosted GlitchTip telemetry (no-op without a DSN)
        // Warm the GeoJSON boundary cache on a background thread: the cold parse
        // takes seconds and must never land on the main thread at first use.
        Task.detached(priority: .utility) { GeoLocationMatcher.preloadBoundaries() }
        // Register background task for photo import (skip in testing)
        let isUITesting = CommandLine.arguments.contains("-UITestingMode")
        if !isUITesting {
            PhotoImportManager.registerBackgroundTask()
            // Resumes an interrupted playback video export (Track C).
            PlaybackExportCenter.registerBackgroundTasks()
        }

        // Disable animations in testing
        if CommandLine.arguments.contains("-DisableAnimations") {
            #if canImport(UIKit)
            UIView.setAnimationsEnabled(false)
            // Find window through connected scenes (keyWindow is deprecated)
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let window = windowScene.windows.first {
                window.layer.speed = 100
            }
            #endif
        }

        // Initialize ModelContainer with error handling
        let schema = Schema([
            VisitedPlace.self,
            LocationSample.self,
            Visit.self,
            EarnedMedal.self,
        ])

        // CloudMirror mirrors a keys-only projection; SwiftData's own CloudKit sync (which the
        // iCloud entitlement would otherwise turn on) would upload samples and centroids.
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: isUITesting,
            cloudKitDatabase: .none
        )

        do {
            let container = try ModelContainer(for: schema, configurations: [modelConfiguration])
            LegacyPlaceMigration.run(in: container.mainContext)
            VisitLogBackfill.run(in: container.mainContext)

            // Add sample data if in sample data mode (DEBUG only)
            #if DEBUG
            if CommandLine.arguments.contains("-SampleDataMode") {
                SampleDataHelper.addSampleData(to: container)
            }
            #endif

            SubdivisionCodeMigration.run(in: container.mainContext)
            CountryCodeMigration.run(in: container.mainContext)
            // The city layer's enable switch was never wired before build
            // 2026120114, so no city visits were ever recorded: derive them from
            // the visit log. Idempotent; later launches just merge new stays.
            if CityLayer.isEnabled(.standard) {
                CityVisitBackfill.run(in: container.mainContext)
            }
            VisitPipeline.shared.configure(container: container)
            // Counties arrived after samples were recorded: derive county visits from them once.
            if AppSettings.isCountiesEnabled, let countyData = CountyIndex.shared?.source {
                Task { @MainActor in
                    VisitPipeline.shared.reresolveIfNeeded(dataVersion: countyData)
                }
            }
            self.sharedModelContainer = container
            self.modelContainerError = nil
        } catch {
            self.sharedModelContainer = nil
            self.modelContainerError = error
            Log.app.fault("Failed to create ModelContainer: \(error)")
            if let nsError = error as NSError? {
                Log.app.error("Domain: \(nsError.domain), Code: \(nsError.code)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container = sharedModelContainer {
                AppLaunchView()
                    .modelContainer(container)
            } else {
                DatabaseErrorView(error: modelContainerError)
            }
        }
    }
}

/// Wraps the splash screen and main app content, showing the splash on launch
/// then transitioning smoothly to RootView.
struct AppLaunchView: View {
    @State private var splashFinished = false

    // Skip splash in UI testing mode
    private let isUITesting = CommandLine.arguments.contains("-UITestingMode")

    var body: some View {
        ZStack {
            // Main content underneath
            RootView()
                .opacity(splashFinished ? 1 : 0)

            // Splash screen overlay
            if !splashFinished && !isUITesting {
                SplashScreenView(isFinished: $splashFinished)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .onAppear {
            if isUITesting {
                splashFinished = true
            }
        }
    }
}

/// View shown when the database fails to initialize
struct DatabaseErrorView: View {
    let error: Error?
    @State private var showingResetConfirmation = false
    @State private var detailedError: String = ""

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 60))
                .foregroundStyle(.orange)

            Text("Unable to Load Data")
                .font(.title2)
                .fontWeight(.semibold)

            Text("The app's database could not be initialized. This may be due to a data format change or corrupted database.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            if let error = error {
                VStack(spacing: 8) {
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Text(String(describing: error))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 40)
            }

            VStack(spacing: 12) {
                Button("Reset Database") {
                    showingResetConfirmation = true
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Text("This will delete all local data and restart fresh.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 20)
        }
        .padding()
        .alert("Reset Database?", isPresented: $showingResetConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                resetDatabase()
            }
        } message: {
            Text("This will delete all your local travel data. If you have an account, your data will sync back from the server after you sign in again.")
        }
    }

    private func resetDatabase() {
        // Delete SwiftData store files
        let fileManager = FileManager.default
        if let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let storeURL = appSupport.appendingPathComponent("default.store")
            let storeShmURL = appSupport.appendingPathComponent("default.store-shm")
            let storeWalURL = appSupport.appendingPathComponent("default.store-wal")

            try? fileManager.removeItem(at: storeURL)
            try? fileManager.removeItem(at: storeShmURL)
            try? fileManager.removeItem(at: storeWalURL)
            // The mirror's manifest describes the deleted store: forget it, so the next sync
            // restores from iCloud instead of uploading the deletions.
            CloudMirror.forgetMirroredRecords()

            Log.app.info("Database files deleted, restarting app...")
        }

        // Restart the app
        #if canImport(UIKit)
        exit(0)
        #endif
    }
}

#if canImport(UIKit)
/// AppDelegate to handle push notification callbacks
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Initialize Firebase Analytics & Crashlytics
        AnalyticsService.shared.configure()

        // Set up notification delegate
        UNUserNotificationCenter.current().delegate = PushNotificationManager.shared

        // Set up notification categories
        PushNotificationManager.shared.setupNotificationCategories()

        // Resume background location tracking if it was enabled
        Task { @MainActor in
            LocationManager.shared.resumeBackgroundTrackingIfEnabled()

            // Start observing photo library if we have permission
            let photoStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if photoStatus == .authorized || photoStatus == .limited {
                PhotoImportManager.shared.startObservingPhotoLibrary()
            }
        }

        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotificationManager.shared.didRegisterForRemoteNotifications(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        PushNotificationManager.shared.didFailToRegisterForRemoteNotifications(error: error)
    }
}
#endif

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var authManager = AuthManager.shared
    @State private var hasRequestedNotifications = false
    @State private var hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")

    // Check if we're in UI testing mode
    private let isUITesting = CommandLine.arguments.contains("-UITestingMode")

    var body: some View {
        Group {
            if !hasCompletedOnboarding && !isUITesting {
                // Show onboarding first for new users
                OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
            } else if authManager.isAuthenticated || isUITesting {
                ContentView()
                    .medalAwards()
                    .task {
                        // Skip network operations in UI testing
                        if !isUITesting {
                            // Configure sync manager and start sync
                            SyncManager.shared.configure(modelContext: modelContext)
                            await SyncManager.shared.sync()
                            // iCloud mirror of the same records, independent of backend sign-in
                            CloudMirror.shared.configure(modelContext: modelContext)
                            await CloudMirror.shared.sync()

                            // Request push notification permission once
                            if !hasRequestedNotifications {
                                hasRequestedNotifications = true
                                _ = await PushNotificationManager.shared.requestPermission()
                            }

                            // Check if we need to rematch photo locations (new app version with new regions)
                            await checkAndPerformRematch()
                        }
                    }
            } else {
                LoginView()
            }
        }
        .environment(authManager)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, !isUITesting {
                Task { await authManager.refreshSessionIfNeeded() }
                Task { await CloudMirror.shared.sync() }
            }
        }
    }

    /// Check if photo locations need to be rematched against updated geographic data
    private func checkAndPerformRematch() async {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let store = PhotoLocationStore.shared

        guard store.needsRematch(currentVersion: currentVersion) else {
            Log.app.debug("Photo locations already rematched for version \(currentVersion)")
            return
        }

        Log.app.info("New app version detected, rematching \(store.locationCount) photo locations...")
        let result = await store.rematchAllCoordinates()

        if result.newMatches > 0 || result.statesFound > 0 {
            Log.app.info("Rematch found \(result.newMatches) new country matches, \(result.statesFound) new states")
            // Could show a notification or banner here if desired
        }
    }
}

struct LoginView: View {
    @Environment(AuthManager.self) private var authManager

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "globe.americas.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.tint)

                Text("Footprint")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("Track your travels around the world")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            VStack(spacing: 16) {
                if authManager.isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                } else {
                    SignInWithAppleButton()
                        .frame(height: 50)
                        .padding(.horizontal, 40)

                    SignInWithGoogleButton()
                        .frame(height: 50)
                        .padding(.horizontal, 40)
                }

                if let error = authManager.error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            }

            Spacer()

            // Skip for offline use
            Button("Continue without account") {
                authManager.continueWithoutAccount()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            Text("Your data will be stored locally and won't sync across devices")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .padding(.bottom, 20)
        }
    }
}

struct SignInWithAppleButton: View {
    @Environment(AuthManager.self) private var authManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: {
            authManager.signInWithApple()
        }) {
            HStack {
                Image(systemName: "apple.logo")
                Text("Sign in with Apple")
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(colorScheme == .dark ? Color.white : Color.black)
            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

struct SignInWithGoogleButton: View {
    @Environment(AuthManager.self) private var authManager

    var body: some View {
        Button(action: {
            authManager.signInWithGoogle()
        }) {
            HStack(spacing: 12) {
                // Official Google "G" logo
                Image("GoogleLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                Text("Sign in with Google")
                    .fontWeight(.medium)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(.white)
            .foregroundStyle(Color(red: 0.26, green: 0.26, blue: 0.26)) // Google's dark gray
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.4), lineWidth: 1)
            )
        }
    }
}
