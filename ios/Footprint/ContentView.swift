import MapKit
import SwiftData
import SwiftUI
import WidgetKit

// MARK: - Visit Date Picker Sheet

/// A lightweight bottom sheet that asks "When did you visit?" with quick options.
/// Shown when marking a place as visited so the user can optionally set a visit date.
struct VisitDatePickerSheet: View {
    let placeName: String
    let onDateSelected: (Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showYearPicker = false
    @State private var showDatePicker = false
    @State private var selectedYear = Calendar.current.component(.year, from: Date())
    @State private var selectedDate = Date()

    private var yearRange: ClosedRange<Int> {
        1950...Calendar.current.component(.year, from: Date())
    }

    var body: some View {
        VStack(spacing: 16) {
            // Header
            VStack(spacing: 4) {
                Text("When did you visit?")
                    .font(.headline)
                Text(placeName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)

            if showYearPicker {
                // Year picker mode
                VStack(spacing: 12) {
                    Picker("Year", selection: $selectedYear) {
                        ForEach(Array(yearRange.reversed()), id: \.self) { year in
                            Text(String(year)).tag(year)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 150)

                    Button {
                        var components = DateComponents()
                        components.year = selectedYear
                        components.month = 1
                        components.day = 1
                        let date = Calendar.current.date(from: components) ?? Date()
                        onDateSelected(date)
                        dismiss()
                    } label: {
                        Text("Confirm")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal)
            } else if showDatePicker {
                // Full date picker mode
                VStack(spacing: 12) {
                    DatePicker(
                        "Visit date",
                        selection: $selectedDate,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()

                    Button {
                        onDateSelected(selectedDate)
                        dismiss()
                    } label: {
                        Text("Confirm")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal)
            } else {
                // Quick options
                VStack(spacing: 8) {
                    Button {
                        // Set to Jan 1 of current year
                        var components = DateComponents()
                        components.year = Calendar.current.component(.year, from: Date())
                        components.month = 1
                        components.day = 1
                        let date = Calendar.current.date(from: components) ?? Date()
                        onDateSelected(date)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "calendar")
                                .font(.title3)
                            Text("This year")
                                .font(.headline)
                            Spacer()
                            Text(String(Calendar.current.component(.year, from: Date())))
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.blue.opacity(0.1))
                        .foregroundStyle(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        showYearPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "calendar.badge.clock")
                                .font(.title3)
                            Text("Pick a year")
                                .font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.purple.opacity(0.1))
                        .foregroundStyle(.purple)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        showDatePicker = true
                    } label: {
                        HStack {
                            Image(systemName: "calendar.day.timeline.leading")
                                .font(.title3)
                            Text("Pick a date")
                                .font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.green.opacity(0.1))
                        .foregroundStyle(.green)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        onDateSelected(nil)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                            Text("Skip")
                                .font(.headline)
                            Spacer()
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.1))
                        .foregroundStyle(.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal)
            }

            Spacer()
        }
        .padding(.top, 8)
    }
}

/// Represents a pending visit action that needs a date before completing.
struct PendingVisitAction: Identifiable {
    let id = UUID()
    let regionType: VisitedPlace.RegionType
    let regionCode: String
    let regionName: String
    var status: VisitedPlace.PlaceStatus = .visited
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<VisitedPlace> { !$0.isDeleted })
    private var visitedPlaces: [VisitedPlace]

    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            WorldMapView(visitedPlaces: visitedPlaces)
                .tabItem {
                    Label("Map", systemImage: "map")
                }
                .tag(0)

            CountryListView(visitedPlaces: visitedPlaces)
                .tabItem {
                    Label("Countries", systemImage: "checklist")
                }
                .tag(1)

            StatsView(visitedPlaces: visitedPlaces)
                .tabItem {
                    Label("Stats", systemImage: "chart.bar")
                }
                .tag(2)

            MemoriesView(visitedPlaces: visitedPlaces)
                .tabItem {
                    Label("Memories", systemImage: "photo.on.rectangle.angled")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
                .tag(4)
        }
        .onChange(of: visitedPlaces.count) {
            updateWidgetData()
        }
        .onAppear {
            updateWidgetData()
        }
    }

    /// Update shared UserDefaults for widget
    private func updateWidgetData() {
        let countriesVisited = visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.country.rawValue
        }.count

        let statesVisited = visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.usState.rawValue ||
            $0.regionType == VisitedPlace.RegionType.canadianProvince.rawValue
        }.count

        // Save to shared UserDefaults for widget
        if let defaults = UserDefaults(suiteName: "group.com.wouterdevriendt.footprint") {
            defaults.set(countriesVisited, forKey: "countriesVisited")
            defaults.set(statesVisited, forKey: "statesVisited")
        }

        // Tell widget to reload
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @State private var pipelineStatus = VisitPipeline.Status()

    private var homeCountryRowLabel: String {
        guard let code = appSettings.homeCountryCode else { return "From photos" }
        return GeographicData.countries.first { $0.id == code }?.name ?? code
    }

    private var pipelineStatusText: String {
        let lastRun = pipelineStatus.lastRunAt.map { $0.formatted(.relative(presentation: .named)) } ?? "never"
        return "\(pipelineStatus.visits) visits · \(pipelineStatus.pendingSamples) pending · \(Int(pipelineStatus.distanceKm)) km · ran \(lastRun)"
    }

    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<VisitedPlace> { !$0.isDeleted })
    private var visitedPlaces: [VisitedPlace]

    @State private var appSettings = AppSettings.shared
    @State private var showingSignOutAlert = false
    @State private var showingDeleteAccountAlert = false
    @State private var showingClearAllAlert = false
    @State private var isReprocessingBoundaries = false
    @State private var isSendingRouteDiagnostics = false
    @State private var routeDiagnosticsSendResult: String?
    @State private var rematchResult: RematchResult?
    @State private var showingRematchResult = false
    #if DEBUG
    @State private var showingBackupSuccess = false
    @State private var showingRestoreAlert = false
    @State private var showingRestoreSuccess = false
    @State private var backupError: String?
    #endif

    var body: some View {
        NavigationStack {
            List {
                // Account Section
                Section("Account") {
                    if let user = AuthManager.shared.user {
                        HStack {
                            Image(systemName: user.authProvider == "google" ? "g.circle.fill" : "apple.logo")
                                .font(.title)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(user.displayName ?? "Signed In")
                                    .font(.headline)
                                if let email = user.email {
                                    Text(email)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text("Signed in with \(user.authProvider == "google" ? "Google" : "Apple")")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    } else if AuthManager.shared.isOfflineMode {
                        HStack {
                            Image(systemName: "person.circle")
                                .font(.title)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text("Offline Mode")
                                    .font(.headline)
                                Text("Data stored locally only")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }

                    // Show Login button when in offline mode, Sign Out when logged in with account
                    if AuthManager.shared.isOfflineMode && AuthManager.shared.user == nil {
                        Button {
                            // Sign out from offline mode to go back to login screen
                            Task {
                                await AuthManager.shared.signOut()
                            }
                        } label: {
                            Label("Sign In", systemImage: "person.crop.circle.badge.plus")
                        }
                    } else {
                        Button(role: .destructive) {
                            showingSignOutAlert = true
                        } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                }

                // Sync Section
                Section("Sync") {
                    SyncStatusRow()
                    CloudMirrorStatusRow()

                    Button {
                        Task {
                            await SyncManager.shared.forceFullSync()
                            await CloudMirror.shared.sync()
                        }
                    } label: {
                        Label("Force Full Sync", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                // Diagnostics Section (Track B, Dec 2026): the playback
                // route trace. Always recorded on device; the upload is
                // opt-in and off by default. See RouteDiagnostics for the
                // exact payload.
                Section {
                    Toggle(isOn: Binding(
                        get: { AppSettings.shared.routeDiagnosticsUploadEnabled },
                        set: { AppSettings.shared.routeDiagnosticsUploadEnabled = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Share Route Diagnostics")
                            Text("Helps trace wrong jumps in playback")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        isSendingRouteDiagnostics = true
                        routeDiagnosticsSendResult = nil
                        Task {
                            let sent = await RouteDiagnostics.sendStoredTraceNow()
                            routeDiagnosticsSendResult = sent ? "Sent" : "Nothing to send yet, play the timeline once first"
                            isSendingRouteDiagnostics = false
                        }
                    } label: {
                        Label(isSendingRouteDiagnostics ? "Sending..." : "Send Route Diagnostics Now",
                              systemImage: "waveform.path.ecg")
                    }
                    .disabled(isSendingRouteDiagnostics)

                    if let routeDiagnosticsSendResult {
                        Text(routeDiagnosticsSendResult)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if FileManager.default.fileExists(atPath: RouteTraceStore.fileURL.path) {
                        ShareLink(item: RouteTraceStore.fileURL) {
                            Label("Export Route Trace (this device)", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("Playing the timeline saves a trace of the route on this device: every stop, the date it plays at and where that date came from, and the photo cluster or city that placed it. With sharing on, an anonymized copy (coordinates rounded to about 110 m, photo identifiers hashed, no names or photo content) is sent to Footprint support after playback. Off by default.")
                        .font(.caption)
                }

                // Import Section
                Section("Import") {
                    NavigationLink {
                        ImportSourcesView()
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.down")
                                .font(.title2)
                                .foregroundStyle(.tint)
                                .frame(width: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Sources")
                                    .font(.body)
                                Text("Photos")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Location Tracking Section
                Section {
                    Toggle(isOn: Binding(
                        get: { LocationManager.shared.isBackgroundTrackingEnabled },
                        set: { enabled in
                            if enabled {
                                LocationManager.shared.enableBackgroundTracking()
                            } else {
                                LocationManager.shared.disableBackgroundTracking()
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Background Location Tracking")
                            Text("Get notified when you visit new places")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { OnThisDayService.shared.notificationsEnabled },
                        set: { OnThisDayService.shared.notificationsEnabled = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("On This Day Memories")
                            Text("Get notified about travel anniversaries")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                } header: {
                    Text("Location")
                } footer: {
                    if LocationManager.shared.authorizationStatus != .authorizedAlways {
                        Text("Requires 'Always' location permission. Go to Settings > Privacy > Location Services to enable.")
                    } else {
                        Text("Records a visit after you stay or pass through a place. Raw location history stays on this iPhone.")
                    }
                }

                Section {
                    LabeledContent("Visit pipeline", value: pipelineStatusText)
                        .accessibilityIdentifier("visitPipelineStatus")
                } header: {
                    Text("Advanced")
                }
                .onAppear {
                    pipelineStatus = VisitPipeline.shared.status()
                }

                // State/Province Tracking Section
                Section {
                    Picker(selection: $appSettings.countryTrackingMode) {
                        ForEach(AppSettings.CountryTrackingMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("State/Province Tracking")
                            Text(appSettings.countryTrackingMode.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if appSettings.countryTrackingMode == .custom {
                        NavigationLink {
                            StateTrackingCountryPicker()
                        } label: {
                            HStack {
                                Text("Countries")
                                Spacer()
                                let count = appSettings.stateTrackingCountries.count
                                let total = AppSettings.supportedStateCountries.count
                                Text("\(count)/\(total)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Tracking Detail")
                } footer: {
                    Text("Controls which countries show individual state/province tracking. Countries not tracked at state level will show as fully visited when marked.")
                }

                // Home Country Section
                Section {
                    NavigationLink {
                        HomeCountryPickerView(selection: Binding(
                            get: { appSettings.homeCountryCode },
                            set: { appSettings.homeCountryCode = $0 }
                        ))
                        .navigationTitle("Home Country")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            Text("Home Country")
                            Spacer()
                            Text(homeCountryRowLabel)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Home")
                } footer: {
                    Text("Your home country gets no flag when your journey plays back: home is not a discovery. Leave it unset and Footprint guesses from your photos.")
                }

                Section {
                    Toggle("Cities", isOn: $appSettings.citiesEnabled)
                        .accessibilityIdentifier("citiesToggle")
                        .onChange(of: appSettings.citiesEnabled) { _, enabled in
                            // Fill in cities from the visit log already on this iPhone.
                            if enabled {
                                CityVisitBackfill.run(in: modelContext)
                            }
                        }
                } header: {
                    Text("Cities")
                } footer: {
                    Text("Track the cities you visit or pass through. Fills the map's Cities layer, the Cities collection and city medals, including trips already recorded on this iPhone.")
                }

                Section {
                    Toggle("US Counties", isOn: $appSettings.countiesEnabled)
                        .accessibilityIdentifier("countiesToggle")
                        .onChange(of: appSettings.countiesEnabled) { _, enabled in
                            // Fill in counties from the location history already on this iPhone.
                            if enabled, let countyData = CountyIndex.shared?.source {
                                VisitPipeline.shared.reresolveIfNeeded(dataVersion: countyData, force: true)
                            }
                        }
                } header: {
                    Text("Completionist")
                } footer: {
                    Text("Track all 3,222 US counties and Puerto Rico municipios. Adds a Counties screen to the US map. Re-scan your photos to fill in counties from past trips.")
                }

                // App Info Section
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Build")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")
                            .foregroundStyle(.secondary)
                    }
                }

                // Data Management
                Section("Data") {
                    // Reprocess photo boundaries (for when new regions are added)
                    let storedLocations = PhotoLocationStore.shared.locationCount
                    if storedLocations > 0 {
                        Button {
                            Task {
                                isReprocessingBoundaries = true
                                rematchResult = await PhotoLocationStore.shared.rematchAllCoordinates()
                                isReprocessingBoundaries = false
                                showingRematchResult = true
                            }
                        } label: {
                            HStack {
                                Label("Reprocess Photo Boundaries", systemImage: "arrow.triangle.2.circlepath")
                                Spacer()
                                if isReprocessingBoundaries {
                                    ProgressView()
                                } else {
                                    Text("\(storedLocations) locations")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(isReprocessingBoundaries)
                    }

                    Button(role: .destructive) {
                        showingClearAllAlert = true
                    } label: {
                        Label("Clear All Visited Places", systemImage: "trash")
                    }
                }

                // Developer Section - hidden for now (set to true to show)
                #if false
                Section("Developer") {
                    HStack {
                        Text("Photo limit")
                        Spacer()
                        Text(PhotoImportManager.devPhotoLimit > 0 ? "\(PhotoImportManager.devPhotoLimit)" : "None")
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        PhotoImportManager.devPhotoLimit = PhotoImportManager.devPhotoLimit > 0 ? 0 : 1000
                    } label: {
                        Label(
                            PhotoImportManager.devPhotoLimit > 0 ? "Remove Photo Limit" : "Limit to 1000 Photos",
                            systemImage: "photo.stack"
                        )
                    }

                    Button {
                        backupData()
                    } label: {
                        Label("Backup Data", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showingRestoreAlert = true
                    } label: {
                        Label("Restore Backup", systemImage: "square.and.arrow.down")
                    }
                }
                #endif

                // Danger Zone
                Section {
                    Button(role: .destructive) {
                        showingDeleteAccountAlert = true
                    } label: {
                        Label("Delete Account", systemImage: "trash")
                    }

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Open Settings", systemImage: "gear")
                    }
                } footer: {
                    Text("This will permanently delete your account and all data. This action cannot be undone.")
                }
            }
            .navigationTitle("Settings")
            .alert("Sign Out", isPresented: $showingSignOutAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Sign Out", role: .destructive) {
                    signOut()
                }
            } message: {
                Text("Are you sure you want to sign out? Your local data will be preserved.")
            }
            .alert("Delete Account", isPresented: $showingDeleteAccountAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    deleteAccount()
                }
            } message: {
                Text("This will permanently delete your account and all associated data. This action cannot be undone.")
            }
            .alert("Clear All Data", isPresented: $showingClearAllAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Clear All", role: .destructive) {
                    clearAllData()
                }
            } message: {
                Text("This will remove all \(visitedPlaces.count) visited places. This action cannot be undone.")
            }
            .alert("Boundary Reprocessing Complete", isPresented: $showingRematchResult) {
                Button("OK", role: .cancel) {}
            } message: {
                if let result = rematchResult {
                    Text("Processed \(result.locationsProcessed) locations.\n\(result.newMatches) new country matches.\n\(result.statesFound) new state/province matches.\n\nCountries: \(result.countriesFound.count)\nStates: \(result.statesByCountry.values.reduce(0) { $0 + $1.count })")
                } else {
                    Text("Processing complete.")
                }
            }
            #if DEBUG
            .alert("Backup Saved", isPresented: $showingBackupSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your data has been backed up to Documents/footprint_backup.json")
            }
            .alert("Restore Backup", isPresented: $showingRestoreAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Restore", role: .destructive) {
                    restoreBackup()
                }
            } message: {
                Text("This will replace all current data with the backup. Continue?")
            }
            .alert("Restore Complete", isPresented: $showingRestoreSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your data has been restored from backup.")
            }
            .alert("Error", isPresented: .init(get: { backupError != nil }, set: { if !$0 { backupError = nil } })) {
                Button("OK", role: .cancel) { backupError = nil }
            } message: {
                Text(backupError ?? "Unknown error")
            }
            #endif
        }
    }

    private func signOut() {
        Task {
            await AuthManager.shared.signOut()
        }
    }

    private func deleteAccount() {
        Task {
            // Try to delete from server first
            do {
                try await APIClient.shared.deleteAccount()
            } catch {
                // Continue with local deletion even if server fails
                // (user might be offline or in offline mode)
            }
            // Clear all local data
            await MainActor.run {
                clearAllData()
            }
            // Sign out
            await AuthManager.shared.signOut()
        }
    }

    private func clearAllData() {
        // Delete all places from server first (fire and forget)
        Task {
            try? await APIClient.shared.deleteAllPlaces()
        }

        // Soft-delete all visited places
        for place in visitedPlaces {
            place.isDeleted = true
            place.lastModifiedAt = Date()
        }

        // Clear all photo import state (processed IDs, scan progress, photo locations)
        PhotoImportManager.shared.clearAllPersistentState()

        // Earned medals carry visit dates and places; the next account must not see them
        MedalService.shared.reset(in: modelContext)
        // Recorded stays and distance feed medals too
        VisitPipeline.shared.eraseAll()

        // Clear sync state so next login does a full sync
        SyncManager.shared.forceResetSyncState()

        // Hard-delete the iCloud mirror (§6.2); retried on the next sync if offline
        Task {
            await CloudMirror.shared.eraseMirror()
        }

        // Clear widget data
        if let defaults = UserDefaults(suiteName: "group.com.wouterdevriendt.footprint") {
            defaults.set(0, forKey: "countriesVisited")
            defaults.set(0, forKey: "statesVisited")
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    #if DEBUG
    private func backupData() {
        struct BackupPlace: Codable {
            let regionType: String
            let regionCode: String
            let regionName: String
            let markedAt: Date
            let visitedDate: Date?
        }

        let backupPlaces = visitedPlaces.map { place in
            BackupPlace(
                regionType: place.regionType,
                regionCode: place.regionCode,
                regionName: place.regionName,
                markedAt: place.markedAt,
                visitedDate: place.visitedDate
            )
        }

        do {
            let data = try JSONEncoder().encode(backupPlaces)
            let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let backupURL = documentsURL.appendingPathComponent("footprint_backup.json")
            try data.write(to: backupURL)
            showingBackupSuccess = true
        } catch {
            backupError = error.localizedDescription
        }
    }

    private func restoreBackup() {
        struct BackupPlace: Codable {
            let regionType: String
            let regionCode: String
            let regionName: String
            let markedAt: Date
            let visitedDate: Date?
        }

        do {
            let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let backupURL = documentsURL.appendingPathComponent("footprint_backup.json")

            guard FileManager.default.fileExists(atPath: backupURL.path) else {
                backupError = "No backup file found"
                return
            }

            let data = try Data(contentsOf: backupURL)
            let backupPlaces = try JSONDecoder().decode([BackupPlace].self, from: data)

            // Clear existing data
            for place in visitedPlaces {
                modelContext.delete(place)
            }

            // Restore from backup
            for backup in backupPlaces {
                let regionType: VisitedPlace.RegionType
                switch backup.regionType {
                case "country": regionType = .country
                case "us_state": regionType = .usState
                case "canadian_province": regionType = .canadianProvince
                default: continue
                }

                let place = VisitedPlace(
                    regionType: regionType,
                    regionCode: backup.regionCode,
                    regionName: backup.regionName,
                    visitedDate: backup.visitedDate,
                    markedAt: backup.markedAt
                )
                modelContext.insert(place)
            }

            showingRestoreSuccess = true
        } catch {
            backupError = error.localizedDescription
        }
    }
    #endif
}

// MARK: - State Tracking Country Picker

struct StateTrackingCountryPicker: View {
    @State private var selectedCountries: Set<String> = AppSettings.shared.stateTrackingCountries

    var body: some View {
        List {
            Section {
                Button("Select All") {
                    selectedCountries = Set(AppSettings.supportedStateCountries.map { $0.code })
                    AppSettings.shared.stateTrackingCountries = selectedCountries
                }
                Button("Deselect All") {
                    selectedCountries = []
                    AppSettings.shared.stateTrackingCountries = selectedCountries
                }
            }

            Section {
                ForEach(AppSettings.supportedStateCountries, id: \.code) { country in
                    let isSelected = selectedCountries.contains(country.code)
                    Button {
                        if isSelected {
                            selectedCountries.remove(country.code)
                        } else {
                            selectedCountries.insert(country.code)
                        }
                        AppSettings.shared.stateTrackingCountries = selectedCountries
                    } label: {
                        HStack {
                            Text(YearInReviewData.flagEmoji(for: country.code))
                            Text(country.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                }
            } header: {
                Text("Track states/provinces for")
            } footer: {
                Text("Selected countries will show individual state/province tracking. Unselected countries will be tracked at the country level only.")
            }
        }
        .navigationTitle("State Tracking")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sync Status Row

struct SyncStatusRow: View {
    @State private var syncManager = SyncManager.shared

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if syncManager.isSyncing {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Syncing...")
                    } else if let error = syncManager.error {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Sync Error")
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Synced")
                    }
                }
                .font(.subheadline)

                if let lastSync = syncManager.lastSyncAt {
                    Text("Last: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Never synced")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = syncManager.error {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }

            Spacer()

            if !syncManager.isSyncing {
                Button {
                    Task {
                        await syncManager.sync()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Sync now")
                .accessibilityHint("Double tap to synchronize your travel data")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - iCloud Mirror

struct CloudMirrorStatusRow: View {
    @State private var mirror = CloudMirror.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $mirror.isEnabled) {
                Label("iCloud Mirror", systemImage: "icloud")
            }
            .onChange(of: mirror.isEnabled) { _, enabled in
                if enabled { Task { await mirror.sync() } }
            }

            Group {
                if !mirror.isEnabled {
                    Text("Off: keep places, visits and medals on this device. On: mirror them to your private iCloud so your devices stay in sync; location samples never leave the device.")
                } else if mirror.isAccountAvailable == false {
                    Text("Sign in to iCloud to mirror your places across devices")
                } else if mirror.isSyncing {
                    Text("Mirroring...")
                } else if let last = mirror.lastMirrorAt {
                    Text("Last: \(last.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("Never mirrored")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let error = mirror.error {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sync Indicator (compact for toolbar)

struct SyncIndicator: View {
    @State private var syncManager = SyncManager.shared

    private var statusLabel: String {
        if syncManager.isSyncing {
            return "Syncing"
        } else if syncManager.error != nil {
            return "Sync error"
        } else if syncManager.lastSyncAt != nil {
            return "Synced"
        } else {
            return "Not synced"
        }
    }

    var body: some View {
        Group {
            if syncManager.isSyncing {
                ProgressView()
                    .scaleEffect(0.7)
            } else if syncManager.error != nil {
                Image(systemName: "exclamationmark.icloud.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
            } else if syncManager.lastSyncAt != nil {
                Image(systemName: "checkmark.icloud.fill")
                    .foregroundStyle(.green)
                    .font(.caption)
            } else {
                Image(systemName: "icloud.slash")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
        }
        .accessibilityLabel(statusLabel)
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let userDidSignOut = Notification.Name("userDidSignOut")
}

// MARK: - World Map View with Country Boundaries

struct WorldMapView: View {
    let visitedPlaces: [VisitedPlace]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedCountry: String?
    @State private var showingCountryPopup = false
    @State private var showingStateMap = false
    @State private var stateMapCountry: String?
    @State private var showListView = false
    @State private var centerOnUserLocation = false
    @State private var showPhotoPins = false
    @AppStorage("showCityLayer") private var showCityLayer = true
    @State private var showingPhotoGallery = false
    @State private var selectedPhotoAssetIDs: [String] = []
    @State private var showingCountryMemories = false
    @State private var memoriesCountryCode: String?
    @State private var pendingVisitAction: PendingVisitAction?
    /// Drives the date picker sheet. Item-based so the sheet always has its content:
    /// `isPresented` + `if let` could present an empty full-height sheet.
    @State private var presentedVisitAction: PendingVisitAction?
    @State private var onThisDayService = OnThisDayService.shared
    @State private var showingTimelinePlayback = false
    @State private var showingWorldMapExport = false

    private var visitedCountryCodes: Set<String> {
        Set(
            visitedPlaces
                .filter {
                    $0.regionType == VisitedPlace.RegionType.country.rawValue
                        && !$0.isDeleted
                        && $0.isVisited
                }
                .map { $0.regionCode }
        )
    }

    /// Visited and passed-through gazetteer cities for the map's city layer.
    private var cityMapPins: [CityMapPin] {
        let records = visitedPlaces.map(\.cityVisitRecord)
        let visited = CityCounting.visitedCityIDs(from: records)
        let transit = CityCounting.transitCityIDs(from: records)
        let gazetteer = CityGazetteer.bundledOrEmpty
        return visited.compactMap { gazetteer.city(id: $0) }.map { CityMapPin(city: $0, isTransit: false) }
            + transit.compactMap { gazetteer.city(id: $0) }.map { CityMapPin(city: $0, isTransit: true) }
    }

    private var bucketListCountryCodes: Set<String> {
        Set(
            visitedPlaces
                .filter {
                    $0.regionType == VisitedPlace.RegionType.country.rawValue
                        && !$0.isDeleted
                        && $0.isBucketList
                }
                .map { $0.regionCode }
        )
    }

    private var visitedStateCodes: Set<String> {
        var codes: Set<String> = []
        let settings = AppSettings.shared
        for place in visitedPlaces where !place.isDeleted && place.isVisited {
            if place.regionType == VisitedPlace.RegionType.usState.rawValue {
                codes.insert("US-\(place.regionCode)")
            } else if place.regionType == VisitedPlace.RegionType.canadianProvince.rawValue {
                codes.insert("CA-\(place.regionCode)")
            }
        }
        // For countries tracked at country level, fill all states when country is visited
        for countryCode in visitedCountryCodes {
            if !settings.shouldTrackStates(for: countryCode) {
                for state in GeographicData.states(for: countryCode) {
                    codes.insert("\(countryCode)-\(state.id)")
                }
            }
        }
        return codes
    }

    private var bucketListStateCodes: Set<String> {
        var codes: Set<String> = []
        let settings = AppSettings.shared
        for place in visitedPlaces where !place.isDeleted && place.isBucketList {
            if place.regionType == VisitedPlace.RegionType.usState.rawValue {
                codes.insert("US-\(place.regionCode)")
            } else if place.regionType == VisitedPlace.RegionType.canadianProvince.rawValue {
                codes.insert("CA-\(place.regionCode)")
            }
        }
        // For countries tracked at country level, fill all states when country is bucket list
        for countryCode in bucketListCountryCodes {
            if !settings.shouldTrackStates(for: countryCode) {
                for state in GeographicData.states(for: countryCode) {
                    codes.insert("\(countryCode)-\(state.id)")
                }
            }
        }
        return codes
    }

    private var selectedCountryInfo: Country? {
        guard let code = selectedCountry else { return nil }
        return GeographicData.countries.first { $0.id == code }
    }

    private var isSelectedCountryVisited: Bool {
        guard let code = selectedCountry else { return false }
        return visitedCountryCodes.contains(code)
    }

    private var isSelectedCountryBucketList: Bool {
        guard let code = selectedCountry else { return false }
        return bucketListCountryCodes.contains(code)
    }

    private var selectedCountryPlace: VisitedPlace? {
        guard let code = selectedCountry else { return nil }
        return visitedPlaces.first {
            $0.regionType == VisitedPlace.RegionType.country.rawValue
                && $0.regionCode == code
                && !$0.isDeleted
        }
    }

    /// Coverage percentages (0.0-1.0) for countries with subdivision tracking
    private var countryCoveragePercentages: [String: Double] {
        var result: [String: Double] = [:]
        let settings = AppSettings.shared
        let placesArray = Array(visitedPlaces)
        for country in GeographicData.countries where country.hasStates && settings.shouldTrackStates(for: country.id) {
            if let coverage = CountryCoverage.coverage(for: country.id, visitedPlaces: placesArray) {
                result[country.id] = coverage.percentage / 100.0
            }
        }
        return result
    }

    private func visitedStateCodes(for countryCode: String) -> Set<String> {
        // When country-level tracking, return all states if country is visited
        if !AppSettings.shared.shouldTrackStates(for: countryCode) {
            if visitedCountryCodes.contains(countryCode) {
                return Set(GeographicData.states(for: countryCode).map { $0.id })
            }
            return []
        }
        guard let regionType = GeographicData.regionType(for: countryCode) else { return [] }
        return Set(
            visitedPlaces
                .filter { $0.regionType == regionType.rawValue && !$0.isDeleted && $0.isVisited }
                .map { $0.regionCode }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Show list view for VoiceOver users or when toggled
                if showListView || voiceOverEnabled {
                    AccessibleMapSummary(visitedPlaces: visitedPlaces)
                } else {
                    // Use the new CountryMapView with boundary overlays
                    CountryMapView(
                        visitedCountryCodes: visitedCountryCodes,
                        bucketListCountryCodes: bucketListCountryCodes,
                        visitedStateCodes: visitedStateCodes,
                        bucketListStateCodes: bucketListStateCodes,
                        countryCoveragePercentages: countryCoveragePercentages,
                        selectedCountry: $selectedCountry,
                        centerOnUserLocation: $centerOnUserLocation,
                        onCountryTapped: { countryCode in
                            selectedCountry = countryCode
                        },
                        onPhotoPinTapped: { assetIDs in
                            selectedPhotoAssetIDs = assetIDs
                            showingPhotoGallery = true
                        },
                        showUserLocation: LocationManager.shared.isTracking,
                        showPhotoPins: showPhotoPins,
                        cityPins: showCityLayer ? cityMapPins : []
                    )
                    .ignoresSafeArea(edges: .bottom)
                    .onChange(of: selectedCountry) { _, newValue in
                        if newValue != nil {
                            showingCountryPopup = true
                        }
                    }

                    // On This Day memory card overlay
                    if !onThisDayService.todayMemories.isEmpty && !onThisDayService.isDismissedForToday {
                        VStack {
                            OnThisDayCardView(
                                memories: onThisDayService.todayMemories,
                                onDismiss: {
                                    withAnimation {
                                        onThisDayService.dismissForToday()
                                    }
                                }
                            )
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))

                            Spacer()
                        }
                    }

                    // Overlay showing visited count. Trailing, so it never covers the
                    // Apple Maps logo and Legal link MapKit draws at the bottom-leading corner.
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 12) {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(.green)
                                            .frame(width: 8, height: 8)
                                            .accessibilityHidden(true)
                                        Text("\(visitedCountryCodes.count)")
                                            .font(.headline)
                                    }
                                    if !bucketListCountryCodes.isEmpty {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(.orange)
                                                .frame(width: 8, height: 8)
                                                .accessibilityHidden(true)
                                            Text("\(bucketListCountryCodes.count)")
                                                .font(.headline)
                                        }
                                    }
                                    Text("countries")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding()
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(visitedCountryCodes.count) countries visited\(bucketListCountryCodes.isEmpty ? "" : ", \(bucketListCountryCodes.count) on bucket list")")
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Footprint")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if LocationManager.shared.authorizationStatus == .notDetermined {
                            LocationManager.shared.requestWhenInUsePermission()
                        } else if LocationManager.shared.isTracking {
                            // When already tracking, center on user location
                            centerOnUserLocation = true
                        } else {
                            // Start tracking
                            LocationManager.shared.startTracking()
                        }
                    } label: {
                        Image(systemName: LocationManager.shared.isTracking ? "location.fill" : "location")
                            .foregroundStyle(LocationManager.shared.isTracking ? .blue : .primary)
                    }
                    .accessibilityLabel(LocationManager.shared.isTracking ? "Center on current location" : "Start tracking location")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: horizontalSizeClass == .regular ? 10 : 16) {
                        // Photo pins toggle - always visible when on map view
                        if !showListView {
                            // Poster view
                            Button {
                                showingWorldMapExport = true
                            } label: {
                                if horizontalSizeClass == .regular {
                                    Label("Poster", systemImage: "globe.desk")
                                        .labelStyle(.iconOnly)
                                        .font(.subheadline)
                                } else {
                                    Label("Poster", systemImage: "globe.desk")
                                        .labelStyle(.titleAndIcon)
                                        .font(.subheadline)
                                }
                            }
                            .accessibilityLabel("Create travel poster")

                            // Timeline playback button
                            Button {
                                // Playback stops are dated by first visit; date any undated
                                // places from on-device evidence before the stops are built.
                                VisitedDateBackfill.run(in: modelContext)
                                showingTimelinePlayback = true
                            } label: {
                                Image(systemName: "play.circle")
                            }
                            .accessibilityLabel("Play travel timeline")

                            Button {
                                conditionalWithAnimation(.easeInOut, reduceMotion: reduceMotion) {
                                    showPhotoPins.toggle()
                                }
                            } label: {
                                Image(systemName: showPhotoPins ? "photo.fill" : "photo")
                                    .foregroundStyle(showPhotoPins ? .blue : .primary)
                            }
                            .accessibilityLabel(showPhotoPins ? "Hide photo pins" : "Show photo pins")

                            // City layer toggle: labelled like the Poster button so its
                            // purpose is clear without guessing the buildings glyph.
                            Button {
                                showCityLayer.toggle()
                            } label: {
                                if horizontalSizeClass == .regular {
                                    Label("Cities", systemImage: showCityLayer ? "building.2.fill" : "building.2")
                                        .labelStyle(.iconOnly)
                                        .font(.subheadline)
                                        .foregroundStyle(showCityLayer ? .indigo : .primary)
                                } else {
                                    Label("Cities", systemImage: showCityLayer ? "building.2.fill" : "building.2")
                                        .labelStyle(.titleAndIcon)
                                        .font(.subheadline)
                                        .foregroundStyle(showCityLayer ? .indigo : .primary)
                                }
                            }
                            .accessibilityLabel(showCityLayer ? "Hide visited cities" : "Show visited cities")
                            .accessibilityIdentifier("cityLayerToggle")
                        }

                        // List/Map toggle
                        Button {
                            conditionalWithAnimation(.easeInOut, reduceMotion: reduceMotion) {
                                showListView.toggle()
                            }
                        } label: {
                            Image(systemName: showListView ? "map" : "list.bullet")
                        }
                        .accessibilityLabel(showListView ? "Show map" : "Show list")
                        .accessibilityHint("Double tap to switch to \(showListView ? "map" : "list") view")
                    }
                }
            }
            .onAppear {
                setupLocationCallbacks()
                onThisDayService.checkForMemories(visitedPlaces: visitedPlaces)
            }
            .sheet(isPresented: $showingCountryPopup) {
                if let country = selectedCountryInfo {
                    CountryInfoPopup(
                        country: country,
                        isVisited: isSelectedCountryVisited,
                        isBucketList: isSelectedCountryBucketList,
                        onMarkVisited: {
                            if !isSelectedCountryVisited {
                                // Store pending action; date picker shows after popup dismisses
                                pendingVisitAction = PendingVisitAction(
                                    regionType: .country,
                                    regionCode: country.id,
                                    regionName: country.name
                                )
                            } else {
                                setCountryStatus(country, status: .visited)
                            }
                        },
                        onMarkBucketList: {
                            setCountryStatus(country, status: .bucketList)
                        },
                        onRemove: {
                            removeCountry(country)
                        },
                        onDismiss: {
                            showingCountryPopup = false
                            selectedCountry = nil
                        },
                        onViewStates: country.hasStates ? {
                            stateMapCountry = country.id
                            showingStateMap = true
                        } : nil,
                        onViewMemories: {
                            memoriesCountryCode = country.id
                            showingCountryMemories = true
                        },
                        coverage: AppSettings.shared.shouldTrackStates(for: country.id)
                            ? CountryCoverage.coverage(for: country.id, visitedPlaces: Array(visitedPlaces))
                            : nil
                    )
                    .presentationDetents([.height(country.hasStates && AppSettings.shared.shouldTrackStates(for: country.id) ? 460 : country.hasStates ? 400 : 330)])
                    .presentationDragIndicator(.visible)
                } else if let code = selectedCountry {
                    // Territory or region not in our country list (e.g., French Guiana, Greenland)
                    let territoryName = TerritoryMapping.territoryName(for: code)
                    let isTerritoryVisited = visitedPlaces.contains {
                        $0.regionType == VisitedPlace.RegionType.country.rawValue
                            && $0.regionCode == code
                            && !$0.isDeleted
                    }

                    TerritoryInfoPopup(
                        regionCode: code,
                        territoryName: territoryName,
                        isVisited: isTerritoryVisited,
                        onToggle: {
                            if !isTerritoryVisited {
                                // Store pending action; date picker shows after popup dismisses
                                pendingVisitAction = PendingVisitAction(
                                    regionType: .country,
                                    regionCode: code,
                                    regionName: territoryName
                                )
                            } else {
                                toggleTerritoryVisited(code: code, name: territoryName)
                            }
                        },
                        onDismiss: {
                            showingCountryPopup = false
                            selectedCountry = nil
                        }
                    )
                    .presentationDetents([.height(200)])
                    .presentationDragIndicator(.visible)
                }
            }
            .fullScreenCover(isPresented: $showingStateMap) {
                if let countryCode = stateMapCountry {
                    StateMapSheet(
                        countryCode: countryCode,
                        visitedPlaces: visitedPlaces,
                        onDismiss: {
                            showingStateMap = false
                            stateMapCountry = nil
                        }
                    )
                }
            }
            .fullScreenCover(isPresented: $showingTimelinePlayback) {
                TimelinePlaybackView(visitedPlaces: visitedPlaces)
            }
            .sheet(isPresented: $showingWorldMapExport) {
                ScratchPosterView(visitedPlaces: visitedPlaces)
            }
            .sheet(isPresented: $showingPhotoGallery) {
                PhotoGalleryView(photoAssetIDs: selectedPhotoAssetIDs)
            }
            .sheet(isPresented: $showingCountryMemories) {
                if let code = memoriesCountryCode {
                    NavigationStack {
                        CountryMemoriesView(countryCode: code)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") {
                                        showingCountryMemories = false
                                        memoriesCountryCode = nil
                                    }
                                }
                            }
                    }
                }
            }
            .sheet(item: $presentedVisitAction) { action in
                VisitDatePickerSheet(placeName: action.regionName) { date in
                    completePendingVisit(visitedDate: date)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .onChange(of: showingCountryPopup) { _, isShowing in
                // When the country popup dismisses and there's a pending visit action,
                // show the date picker after a brief delay to avoid sheet conflicts
                if !isShowing && pendingVisitAction != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        presentedVisitAction = pendingVisitAction
                    }
                }
            }
        }
    }

    /// Complete a pending visit action with an optional date
    private func completePendingVisit(visitedDate: Date?) {
        guard let action = pendingVisitAction else { return }
        // Look for ANY existing place (including deleted ones) to avoid duplicates
        if let existingPlace = visitedPlaces.first(where: {
            $0.regionType == action.regionType.rawValue
                && $0.regionCode == action.regionCode
        }) {
            existingPlace.status = action.status.rawValue
            existingPlace.isDeleted = false
            existingPlace.lastModifiedAt = Date()
            existingPlace.isSynced = false
            existingPlace.visitedDate = visitedDate
        } else {
            let place = VisitedPlace(
                regionType: action.regionType,
                regionCode: action.regionCode,
                regionName: action.regionName,
                status: action.status,
                visitedDate: visitedDate
            )
            modelContext.insert(place)
        }
        try? modelContext.save()
        pendingVisitAction = nil
    }

    private func setCountryStatus(_ country: Country, status: VisitedPlace.PlaceStatus) {
        // Look for ANY existing place (including deleted ones) to avoid duplicates
        if let existingPlace = visitedPlaces.first(where: {
            $0.regionType == VisitedPlace.RegionType.country.rawValue
                && $0.regionCode == country.id
        }) {
            // Reuse existing place - update status and undelete if needed
            existingPlace.status = status.rawValue
            existingPlace.isDeleted = false
            existingPlace.lastModifiedAt = Date()
            existingPlace.isSynced = false
        } else {
            // Create new place with the status
            let place = VisitedPlace(
                regionType: .country,
                regionCode: country.id,
                regionName: country.name,
                status: status
            )
            modelContext.insert(place)
        }
    }

    private func removeCountry(_ country: Country) {
        if let place = visitedPlaces.first(where: {
            $0.regionType == VisitedPlace.RegionType.country.rawValue
                && $0.regionCode == country.id
                && !$0.isDeleted
        }) {
            place.isDeleted = true
            place.lastModifiedAt = Date()
            place.isSynced = false
            // Explicit save to ensure persistence
            try? modelContext.save()
        }
    }

    private func toggleCountryVisited(_ country: Country) {
        if isSelectedCountryVisited {
            // Remove from visited
            if let place = visitedPlaces.first(where: {
                $0.regionType == VisitedPlace.RegionType.country.rawValue
                    && $0.regionCode == country.id
                    && !$0.isDeleted
            }) {
                place.isDeleted = true
                place.lastModifiedAt = Date()
                place.isSynced = false
                try? modelContext.save()
            }
        } else {
            // Add to visited - reuse existing deleted record if available
            if let existingPlace = visitedPlaces.first(where: {
                $0.regionType == VisitedPlace.RegionType.country.rawValue
                    && $0.regionCode == country.id
            }) {
                existingPlace.status = VisitedPlace.PlaceStatus.visited.rawValue
                existingPlace.isDeleted = false
                existingPlace.lastModifiedAt = Date()
                existingPlace.isSynced = false
            } else {
                let place = VisitedPlace(
                    regionType: .country,
                    regionCode: country.id,
                    regionName: country.name
                )
                modelContext.insert(place)
            }
            try? modelContext.save()
        }
    }

    private func toggleTerritoryVisited(code: String, name: String) {
        let activePlace = visitedPlaces.first {
            $0.regionType == VisitedPlace.RegionType.country.rawValue
                && $0.regionCode == code
                && !$0.isDeleted
        }

        if let place = activePlace {
            // Remove from visited
            place.isDeleted = true
            place.lastModifiedAt = Date()
            place.isSynced = false
        } else {
            // Add to visited - reuse existing deleted record if available
            if let existingPlace = visitedPlaces.first(where: {
                $0.regionType == VisitedPlace.RegionType.country.rawValue
                    && $0.regionCode == code
            }) {
                existingPlace.status = VisitedPlace.PlaceStatus.visited.rawValue
                existingPlace.isDeleted = false
                existingPlace.lastModifiedAt = Date()
                existingPlace.isSynced = false
            } else {
                let place = VisitedPlace(
                    regionType: .country,
                    regionCode: code,
                    regionName: name
                )
                modelContext.insert(place)
            }
        }
        try? modelContext.save()
    }

    /// The visit pipeline records places; these callbacks only announce newly recorded ones.
    private func setupLocationCallbacks() {
        LocationManager.shared.onCountryDetected = { countryCode in
            guard let country = GeographicData.countries.first(where: { $0.id == countryCode }) else { return }
            PushNotificationManager.shared.notifyNewLocationDetected(
                regionName: country.name,
                regionType: "country"
            )
        }

        LocationManager.shared.onStateDetected = { countryCode, stateCode in
            let stateName = GeographicData.states(for: countryCode).first { $0.id == stateCode }?.name ?? stateCode
            PushNotificationManager.shared.notifyNewLocationDetected(
                regionName: stateName,
                regionType: countryCode == "US" ? "US state" : "Canadian province"
            )
        }
    }
}

// MARK: - Country Info Popup

struct CountryInfoPopup: View {
    let country: Country
    let isVisited: Bool
    let isBucketList: Bool
    let onMarkVisited: () -> Void
    let onMarkBucketList: () -> Void
    let onRemove: () -> Void
    let onDismiss: () -> Void
    var onViewStates: (() -> Void)?
    var onViewMemories: (() -> Void)?
    var coverage: CountryCoverage?

    private var hasStatus: Bool {
        isVisited || isBucketList
    }

    @State private var countryPhotoCount: Int = 0

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(country.name)
                        .font(.title2)
                        .fontWeight(.semibold)
                    HStack(spacing: 8) {
                        Text("\(country.continent) • \(country.id)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if countryPhotoCount > 0 {
                            Label("\(countryPhotoCount) photos", systemImage: "photo")
                                .font(.caption)
                                .foregroundStyle(.blue)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
            }
            .onAppear {
                let locations = PhotoLocationStore.shared.locations(forCountry: country.id)
                countryPhotoCount = locations.reduce(0) { $0 + $1.photoCount }
            }

            // Coverage indicator for countries with subdivision tracking
            if let coverage = coverage, coverage.totalCount > 0 {
                HStack(spacing: 12) {
                    // Progress ring
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: CGFloat(coverage.percentage / 100))
                            .stroke(Color.green, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(coverage.visitedCount) of \(coverage.totalCount) \(coverage.subdivisionLabel) visited")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(String(format: "%.0f%% explored", coverage.percentage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(coverage.visitedCount) of \(coverage.totalCount) \(coverage.subdivisionLabel) visited, \(String(format: "%.0f", coverage.percentage)) percent explored")
            }

            // Status Buttons
            VStack(spacing: 8) {
                // Mark as Visited Button
                Button(action: {
                    onMarkVisited()
                    onDismiss()
                }) {
                    HStack {
                        Image(systemName: isVisited ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.title2)
                        Text("Visited")
                            .font(.headline)
                        Spacer()
                        if isVisited {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.green)
                        }
                    }
                    .padding()
                    .background(isVisited ? Color.green.opacity(0.2) : Color.secondary.opacity(0.1))
                    .foregroundStyle(isVisited ? .green : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mark \(country.name) as visited")
                .accessibilityValue(isVisited ? "Currently visited" : "Not visited")

                // Mark as Bucket List Button
                Button(action: {
                    onMarkBucketList()
                    onDismiss()
                }) {
                    HStack {
                        Image(systemName: isBucketList ? "star.circle.fill" : "star.circle")
                            .font(.title2)
                        Text("Bucket List")
                            .font(.headline)
                        Spacer()
                        if isBucketList {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding()
                    .background(isBucketList ? Color.orange.opacity(0.2) : Color.secondary.opacity(0.1))
                    .foregroundStyle(isBucketList ? .orange : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(country.name) to bucket list")
                .accessibilityValue(isBucketList ? "On bucket list" : "Not on bucket list")

                // Remove Button (only show if has status)
                if hasStatus {
                    Button(action: {
                        onRemove()
                        onDismiss()
                    }) {
                        HStack {
                            Image(systemName: "xmark.circle")
                                .font(.title2)
                            Text("Remove")
                                .font(.headline)
                            Spacer()
                        }
                        .padding()
                        .background(Color.red.opacity(0.1))
                        .foregroundStyle(.red)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(country.name) from \(isVisited ? "visited" : "bucket list")")
                }
            }

            // View States/Provinces button (only when tracking at state level)
            if country.hasStates && AppSettings.shared.shouldTrackStates(for: country.id), let onViewStates = onViewStates {
                Button(action: {
                    onDismiss()
                    onViewStates()
                }) {
                    HStack {
                        Image(systemName: "map")
                            .font(.title2)
                        Text(country.id == "US" ? "View States" : "View Provinces")
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                    }
                    .padding()
                    .background(Color.blue.opacity(0.1))
                    .foregroundStyle(.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the \(country.id == "US" ? "states" : "provinces") map for \(country.name)")
            }

            // View Memories button (when photos exist for this country)
            if countryPhotoCount > 0, let onViewMemories = onViewMemories {
                Button(action: {
                    onDismiss()
                    onViewMemories()
                }) {
                    HStack {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title2)
                        Text("View Memories")
                            .font(.headline)
                        Spacer()
                        Text("\(countryPhotoCount)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                    }
                    .padding()
                    .background(Color.purple.opacity(0.1))
                    .foregroundStyle(.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding()
    }
}

// MARK: - Territory Info Popup (for regions not in our country list)

/// Mapping of territory codes to their parent country codes
enum TerritoryMapping {
    static let territories: [String: (name: String, parentCode: String)] = [
        // Denmark
        "GL": ("Greenland", "DK"),
        "FO": ("Faroe Islands", "DK"),

        // France
        "NC": ("New Caledonia", "FR"),
        "PF": ("French Polynesia", "FR"),
        "TF": ("French Southern Lands", "FR"),
        "WF": ("Wallis and Futuna", "FR"),
        "PM": ("Saint Pierre and Miquelon", "FR"),
        "BL": ("Saint Barthélemy", "FR"),
        "MF": ("Saint Martin", "FR"),
        "GF": ("French Guiana", "FR"),
        "GP": ("Guadeloupe", "FR"),
        "MQ": ("Martinique", "FR"),
        "RE": ("Réunion", "FR"),
        "YT": ("Mayotte", "FR"),

        // United Kingdom
        "FK": ("Falkland Islands", "GB"),
        "GI": ("Gibraltar", "GB"),
        "BM": ("Bermuda", "GB"),
        "KY": ("Cayman Islands", "GB"),
        "VG": ("British Virgin Islands", "GB"),
        "TC": ("Turks and Caicos Islands", "GB"),
        "MS": ("Montserrat", "GB"),
        "AI": ("Anguilla", "GB"),
        "SH": ("Saint Helena", "GB"),
        "PN": ("Pitcairn Islands", "GB"),
        "IO": ("British Indian Ocean Territory", "GB"),
        "GS": ("South Georgia and South Sandwich Islands", "GB"),
        "GG": ("Guernsey", "GB"),
        "JE": ("Jersey", "GB"),
        "IM": ("Isle of Man", "GB"),

        // United States
        "PR": ("Puerto Rico", "US"),
        "GU": ("Guam", "US"),
        "VI": ("U.S. Virgin Islands", "US"),
        "AS": ("American Samoa", "US"),
        "MP": ("Northern Mariana Islands", "US"),
        "UM": ("U.S. Minor Outlying Islands", "US"),

        // Netherlands
        "AW": ("Aruba", "NL"),
        "CW": ("Curaçao", "NL"),
        "SX": ("Sint Maarten", "NL"),
        "BQ": ("Caribbean Netherlands", "NL"),

        // Australia
        "NF": ("Norfolk Island", "AU"),
        "HM": ("Heard Island and McDonald Islands", "AU"),
        "CC": ("Cocos (Keeling) Islands", "AU"),
        "CX": ("Christmas Island", "AU"),
        "CS": ("Coral Sea Islands", "AU"),

        // New Zealand
        "CK": ("Cook Islands", "NZ"),
        "NU": ("Niue", "NZ"),
        "TK": ("Tokelau", "NZ"),

        // Norway
        "SJ": ("Svalbard and Jan Mayen", "NO"),
        "BV": ("Bouvet Island", "NO"),

        // China
        "HK": ("Hong Kong", "CN"),
        "MO": ("Macao", "CN"),

        // Finland
        "AX": ("Åland Islands", "FI"),

        // Disputed or special status (no parent)
        "AQ": ("Antarctica", ""),
        "CN-TW": ("Taiwan", ""),
        "TW": ("Taiwan", ""),
        "KO": ("Kosovo", ""),
        "EH": ("Western Sahara", ""),
        "PS": ("Palestine", ""),

        // Special cases
        "KA": ("Baikonur Cosmodrome", "KZ"),  // Leased to Russia but in Kazakhstan
        "SP": ("Southern Patagonian Ice Field", ""),  // Disputed Argentina/Chile
    ]

    static func parentCountry(for code: String) -> Country? {
        guard let info = territories[code],
              !info.parentCode.isEmpty else { return nil }
        return GeographicData.countries.first { $0.id == info.parentCode }
    }

    static func territoryName(for code: String) -> String {
        territories[code]?.name ?? "Unknown Territory"
    }
}

struct TerritoryInfoPopup: View {
    let regionCode: String
    let territoryName: String
    let isVisited: Bool
    let onToggle: () -> Void
    let onDismiss: () -> Void

    private var parentCountry: Country? {
        TerritoryMapping.parentCountry(for: regionCode)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(territoryName)
                        .font(.title2)
                        .fontWeight(.semibold)
                    if let parent = parentCountry {
                        Text("Territory of \(parent.name) • \(regionCode)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Code: \(regionCode)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }

            // Allow marking this territory as visited
            Button(action: {
                onToggle()
                onDismiss()
            }) {
                HStack {
                    Image(systemName: isVisited ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                    Text(isVisited ? "Visited" : "Mark as Visited")
                        .font(.headline)
                    Spacer()
                }
                .padding()
                .background(isVisited ? Color.green.opacity(0.2) : Color.secondary.opacity(0.1))
                .foregroundStyle(isVisited ? .green : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(territoryName), \(isVisited ? "visited" : "not visited")")
            .accessibilityHint("Double tap to toggle visited status")

            Spacer()
        }
        .padding()
    }
}

// MARK: - State Map Sheet

struct StateMapSheet: View {
    let countryCode: String
    let visitedPlaces: [VisitedPlace]
    let onDismiss: () -> Void
    @Environment(\.modelContext) private var modelContext

    @State private var selectedState: String?
    @State private var showingStatePopup = false
    @State private var pendingStateVisitAction: PendingVisitAction?
    /// Drives the date picker sheet (item-based, see ContentView.presentedVisitAction)
    @State private var presentedStateVisitAction: PendingVisitAction?

    /// Screen height that works on both iOS and macOS (Mac Catalyst)
    private var screenHeight: CGFloat {
        #if targetEnvironment(macCatalyst)
        return 800 // Reasonable default for Mac windows
        #else
        return UIScreen.main.bounds.height
        #endif
    }

    private var regionType: VisitedPlace.RegionType {
        GeographicData.regionType(for: countryCode) ?? .usState
    }

    private var visitedStateCodes: Set<String> {
        // When country-level tracking, show all states as visited if country is visited
        if !AppSettings.shared.shouldTrackStates(for: countryCode) {
            let isCountryVisited = visitedPlaces.contains {
                $0.regionType == VisitedPlace.RegionType.country.rawValue
                    && $0.regionCode == countryCode
                    && !$0.isDeleted && $0.isVisited
            }
            if isCountryVisited {
                return Set(GeographicData.states(for: countryCode).map { $0.id })
            }
            return []
        }
        return Set(
            visitedPlaces
                .filter { $0.regionType == regionType.rawValue && !$0.isDeleted }
                .map { $0.regionCode }
        )
    }

    private var countryName: String {
        GeographicData.countries.first { $0.id == countryCode }?.name ?? countryCode
    }

    private var stateLabel: String {
        regionType.displayName + "s"
    }

    private var selectedStateInfo: StateProvince? {
        guard let code = selectedState else { return nil }
        // GeoJSON uses full ISO codes like "RU-AL", but GeographicData uses short codes like "AL"
        // Try both formats for compatibility
        let shortCode = code.contains("-") ? String(code.split(separator: "-").last ?? "") : code

        let states = GeographicData.states(for: countryCode)

        // First try exact match with the full code
        if let state = states.first(where: { $0.id == code }) {
            return state
        }

        // Then try with the short code (for countries like Russia that use full ISO in GeoJSON)
        if let state = states.first(where: { $0.id == shortCode }) {
            return state
        }

        // Finally, try case-insensitive match
        if let state = states.first(where: { $0.id.uppercased() == shortCode.uppercased() }) {
            return state
        }

        return nil
    }

    private var isSelectedStateVisited: Bool {
        guard let code = selectedState else { return false }
        // GeoJSON uses full ISO codes like "RU-AL", but visitedStateCodes uses short codes like "AL"
        let shortCode = code.contains("-") ? String(code.split(separator: "-").last ?? "") : code
        return visitedStateCodes.contains(code) || visitedStateCodes.contains(shortCode)
    }

    @State private var showStateList = false

    private var allStates: [StateProvince] {
        GeographicData.states(for: countryCode).sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Map view
                ZStack {
                    StateMapView(
                        countryCode: countryCode,
                        visitedStateCodes: visitedStateCodes,
                        selectedState: $selectedState,
                        onStateTapped: { stateCode in
                            selectedState = stateCode
                            showingStatePopup = true
                        }
                    )
                }
                .frame(maxHeight: showStateList ? screenHeight * 0.4 : .infinity)

                // Expandable state list
                VStack(spacing: 0) {
                    // Header bar - tap to expand/collapse
                    Button {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            showStateList.toggle()
                        }
                    } label: {
                        HStack {
                            Text("\(visitedStateCodes.count)/\(allStates.count) \(stateLabel)")
                                .font(.headline)
                            Spacer()
                            Image(systemName: showStateList ? "chevron.down" : "chevron.up")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(visitedStateCodes.count) of \(allStates.count) \(stateLabel) visited")
                    .accessibilityHint("Double tap to \(showStateList ? "collapse" : "expand") \(stateLabel.lowercased()) list")

                    // State list (shown when expanded)
                    if showStateList {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(allStates) { state in
                                    let isVisited = visitedStateCodes.contains(state.id)
                                    Button {
                                        if isVisited {
                                            toggleStateDirectly(state)
                                        } else {
                                            // Show date picker before adding
                                            pendingStateVisitAction = PendingVisitAction(
                                                regionType: regionType,
                                                regionCode: state.id,
                                                regionName: state.name
                                            )
                                            presentedStateVisitAction = pendingStateVisitAction
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: isVisited ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isVisited ? .green : .secondary)
                                            Text(state.name)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Text(state.id)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal)
                                        .padding(.vertical, 10)
                                    }
                                    .buttonStyle(.plain)
                                    Divider().padding(.leading)
                                }
                            }
                        }
                        .frame(maxHeight: screenHeight * 0.5)
                    }
                }
            }
            .navigationTitle(countryName)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        onDismiss()
                    }
                }
                if countryCode == "US" && AppSettings.shared.countiesEnabled {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        NavigationLink {
                            USCountiesView()
                        } label: {
                            Label("Counties", systemImage: "square.grid.3x3.square")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingStatePopup) {
                if let state = selectedStateInfo {
                    StateInfoPopup(
                        state: state,
                        isVisited: isSelectedStateVisited,
                        onToggle: {
                            if isSelectedStateVisited {
                                toggleStateVisited(state)
                            } else {
                                // Store pending action; date picker shows after popup dismisses
                                pendingStateVisitAction = PendingVisitAction(
                                    regionType: regionType,
                                    regionCode: state.id,
                                    regionName: state.name
                                )
                            }
                        },
                        onDismiss: {
                            showingStatePopup = false
                            selectedState = nil
                        }
                    )
                    .presentationDetents([.height(180)])
                    .presentationDragIndicator(.visible)
                } else if let code = selectedState {
                    // Fallback view for when state info isn't found in our data
                    // Extract short code and name from code
                    let shortCode = code.contains("-") ? String(code.split(separator: "-").last ?? "") : code
                    let fallbackState = StateProvince(shortCode, shortCode, country: countryCode)
                    let isFallbackVisited = visitedStateCodes.contains(shortCode)
                    StateInfoPopup(
                        state: fallbackState,
                        isVisited: isFallbackVisited,
                        onToggle: {
                            if isFallbackVisited {
                                toggleStateDirectly(fallbackState)
                            } else {
                                pendingStateVisitAction = PendingVisitAction(
                                    regionType: regionType,
                                    regionCode: fallbackState.id,
                                    regionName: fallbackState.name
                                )
                            }
                        },
                        onDismiss: {
                            showingStatePopup = false
                            selectedState = nil
                        }
                    )
                    .presentationDetents([.height(180)])
                    .presentationDragIndicator(.visible)
                }
            }
            .sheet(item: $presentedStateVisitAction) { action in
                VisitDatePickerSheet(placeName: action.regionName) { date in
                    completeStatePendingVisit(visitedDate: date)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .onChange(of: showingStatePopup) { _, isShowing in
                if !isShowing && pendingStateVisitAction != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        presentedStateVisitAction = pendingStateVisitAction
                    }
                }
            }
        }
    }

    /// Complete a pending state visit action with an optional date
    private func completeStatePendingVisit(visitedDate: Date?) {
        guard let action = pendingStateVisitAction else { return }
        let place = VisitedPlace(
            regionType: action.regionType,
            regionCode: action.regionCode,
            regionName: action.regionName,
            visitedDate: visitedDate
        )
        modelContext.insert(place)
        try? modelContext.save()
        pendingStateVisitAction = nil
    }

    private func toggleStateDirectly(_ state: StateProvince) {
        let isCurrentlyVisited = visitedStateCodes.contains(state.id)

        if isCurrentlyVisited {
            if let place = visitedPlaces.first(where: {
                $0.regionType == regionType.rawValue && $0.regionCode == state.id && !$0.isDeleted
            }) {
                place.isDeleted = true
                place.lastModifiedAt = Date()
                try? modelContext.save()
            }
        } else {
            let place = VisitedPlace(
                regionType: regionType,
                regionCode: state.id,
                regionName: state.name
            )
            modelContext.insert(place)
            try? modelContext.save()
        }
    }

    private func toggleStateVisited(_ state: StateProvince) {
        if isSelectedStateVisited {
            if let place = visitedPlaces.first(where: {
                $0.regionType == regionType.rawValue && $0.regionCode == state.id
            }) {
                place.isDeleted = true
                place.lastModifiedAt = Date()
                try? modelContext.save()
            }
        } else {
            let place = VisitedPlace(
                regionType: regionType,
                regionCode: state.id,
                regionName: state.name
            )
            modelContext.insert(place)
            try? modelContext.save()
        }
    }
}

// MARK: - State Info Popup

struct StateInfoPopup: View {
    let state: StateProvince
    let isVisited: Bool
    let onToggle: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.name)
                        .font(.title2)
                        .fontWeight(.semibold)
                    Text(state.id)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
            }

            // Toggle Button
            Button(action: {
                onToggle()
                onDismiss()
            }) {
                HStack {
                    Image(systemName: isVisited ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                    Text(isVisited ? "Visited" : "Mark as Visited")
                        .font(.headline)
                    Spacer()
                }
                .padding()
                .background(isVisited ? Color.blue.opacity(0.2) : Color.secondary.opacity(0.1))
                .foregroundStyle(isVisited ? .blue : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(state.name), \(isVisited ? "visited" : "not visited")")
            .accessibilityHint("Double tap to toggle visited status")

            Spacer()
        }
        .padding()
    }
}

// MARK: - Country List View with Checkboxes

struct CountryListView: View {
    let visitedPlaces: [VisitedPlace]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText = ""
    @State private var expandedCountries: Set<String> = []
    // Start with all continents collapsed
    @State private var collapsedContinents: Set<String> = Set(Continent.allCases.map { $0.id })
    @State private var isRefreshing = false
    /// Drives the date picker sheet. Item-based: `isPresented` + `if let` presented an
    /// empty full-height sheet, so a country could not be marked visited from the list.
    @State private var pendingListVisitAction: PendingVisitAction?

    private var visitedCodes: Set<String> {
        Set(visitedPlaces.filter { $0.isVisited && !$0.isDeleted }.map { "\($0.regionType):\($0.regionCode)" })
    }

    private var isSearching: Bool {
        !searchText.isEmpty
    }

    private var filteredCountries: [Country] {
        if searchText.isEmpty {
            return GeographicData.countries
        }
        return GeographicData.countries.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || $0.id.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func visitedCountInContinent(_ continent: Continent) -> Int {
        GeographicData.countries
            .filter { $0.continent == continent.rawValue }
            .filter { isVisited(country: $0.id) }
            .count
    }

    private func totalCountInContinent(_ continent: Continent) -> Int {
        GeographicData.countries
            .filter { $0.continent == continent.rawValue }
            .count
    }

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    // Flat list when searching
                    ForEach(filteredCountries.sorted { $0.name < $1.name }) { country in
                        CountryRow(
                            country: country,
                            isVisited: isVisited(country: country.id),
                            isExpanded: expandedCountries.contains(country.id),
                            visitedStates: visitedStatesFor(country: country.id),
                            onToggleCountry: { toggleCountry(country) },
                            onToggleExpand: { toggleExpand(country.id) },
                            onToggleState: { state in toggleState(state, country: country) }
                        )
                    }
                } else {
                    // Grouped by continent with collapsible sections
                    ForEach(GeographicData.countriesByContinent, id: \.continent.id) { group in
                        Section {
                            if !collapsedContinents.contains(group.continent.id) {
                                ForEach(group.countries) { country in
                                    CountryRow(
                                        country: country,
                                        isVisited: isVisited(country: country.id),
                                        isExpanded: expandedCountries.contains(country.id),
                                        visitedStates: visitedStatesFor(country: country.id),
                                        onToggleCountry: { toggleCountry(country) },
                                        onToggleExpand: { toggleExpand(country.id) },
                                        onToggleState: { state in toggleState(state, country: country) }
                                    )
                                }
                            }
                        } header: {
                            let isExpanded = !collapsedContinents.contains(group.continent.id)
                            let visitedCount = visitedCountInContinent(group.continent)
                            let totalCount = totalCountInContinent(group.continent)

                            Button {
                                conditionalWithAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
                                    if collapsedContinents.contains(group.continent.id) {
                                        collapsedContinents.remove(group.continent.id)
                                    } else {
                                        collapsedContinents.insert(group.continent.id)
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(group.continent.emoji)
                                        .accessibilityHidden(true)
                                    Text(group.continent.rawValue)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(visitedCount)/\(totalCount)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(group.continent.rawValue), \(visitedCount) of \(totalCount) countries visited")
                            .accessibilityHint("Double tap to \(isExpanded ? "collapse" : "expand")")
                            .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Search countries")
            .refreshable {
                await refreshData()
            }
            .navigationTitle("Countries")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink {
                        CitiesView()
                    } label: {
                        Label("Cities", systemImage: "building.2")
                    }
                    .accessibilityIdentifier("citiesButton")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 8) {
                        SyncIndicator()
                        Text("\(countVisitedCountries())/\(GeographicData.countries.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(item: $pendingListVisitAction) { action in
                VisitDatePickerSheet(placeName: action.regionName) { date in
                    completeListPendingVisit(action, visitedDate: date)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }

    /// Complete a pending visit action from the list view with an optional date
    private func completeListPendingVisit(_ action: PendingVisitAction, visitedDate: Date?) {
        let place = VisitedPlace(
            regionType: action.regionType,
            regionCode: action.regionCode,
            regionName: action.regionName,
            visitedDate: visitedDate
        )
        modelContext.insert(place)
        pendingListVisitAction = nil
    }

    private func refreshData() async {
        isRefreshing = true
        await SyncManager.shared.sync()
        await CloudMirror.shared.sync()
        isRefreshing = false
    }

    private func isVisited(country code: String) -> Bool {
        visitedCodes.contains("country:\(code)")
    }

    private func visitedStatesFor(country code: String) -> Set<String> {
        // When country-level tracking, return all states if country is visited
        if !AppSettings.shared.shouldTrackStates(for: code) {
            if isVisited(country: code) {
                return Set(GeographicData.states(for: code).map { $0.id })
            }
            return []
        }
        guard let regionType = GeographicData.regionType(for: code) else { return [] }
        return Set(
            visitedPlaces
                .filter { $0.regionType == regionType.rawValue && !$0.isDeleted && $0.isVisited }
                .map { $0.regionCode }
        )
    }

    private func countVisitedCountries() -> Int {
        visitedPlaces.filter { $0.regionType == VisitedPlace.RegionType.country.rawValue && $0.isVisited && !$0.isDeleted }.count
    }

    private func toggleCountry(_ country: Country) {
        let code = "country:\(country.id)"
        if visitedCodes.contains(code) {
            // Remove
            if let place = visitedPlaces.first(where: {
                $0.regionType == VisitedPlace.RegionType.country.rawValue
                    && $0.regionCode == country.id
            }) {
                place.isDeleted = true
                place.lastModifiedAt = Date()
            }
        } else {
            // Show date picker before adding
            pendingListVisitAction = PendingVisitAction(
                regionType: .country,
                regionCode: country.id,
                regionName: country.name
            )
        }
    }

    private func toggleExpand(_ countryCode: String) {
        if expandedCountries.contains(countryCode) {
            expandedCountries.remove(countryCode)
        } else {
            expandedCountries.insert(countryCode)
        }
    }

    private func toggleState(_ state: StateProvince, country: Country) {
        guard let type = GeographicData.regionType(for: country.id) else { return }
        let code = "\(type.rawValue):\(state.id)"

        if visitedCodes.contains(code) {
            // Remove
            if let place = visitedPlaces.first(where: {
                $0.regionType == type.rawValue && $0.regionCode == state.id
            }) {
                place.isDeleted = true
                place.lastModifiedAt = Date()
            }
        } else {
            // Show date picker before adding
            pendingListVisitAction = PendingVisitAction(
                regionType: type,
                regionCode: state.id,
                regionName: state.name
            )
        }
    }
}

struct CountryRow: View {
    let country: Country
    let isVisited: Bool
    let isExpanded: Bool
    let visitedStates: Set<String>
    let onToggleCountry: () -> Void
    let onToggleExpand: () -> Void
    let onToggleState: (StateProvince) -> Void

    private var states: [StateProvince] {
        GeographicData.states(for: country.id)
    }

    private var tracksStates: Bool {
        country.hasStates && AppSettings.shared.shouldTrackStates(for: country.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Country row - entire row is tappable
            HStack {
                Button(action: onToggleCountry) {
                    HStack {
                        Image(systemName: isVisited ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isVisited ? .green : .secondary)
                            .font(.title2)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading) {
                            Text(country.name)
                                .foregroundStyle(.primary)
                            Text(country.id)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if tracksStates {
                            // States coverage indicator
                            HStack(spacing: 4) {
                                // Mini progress bar
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.secondary.opacity(0.2))
                                        Capsule()
                                            .fill(Color.green)
                                            .frame(width: states.isEmpty ? 0 : geo.size.width * CGFloat(visitedStates.count) / CGFloat(states.count))
                                    }
                                }
                                .frame(width: 40, height: 4)
                                Text("\(visitedStates.count)/\(states.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(country.name), \(isVisited ? "visited" : "not visited")")
                .accessibilityHint("Double tap to toggle visited status")

                // Expand/collapse button for states (separate tap target)
                if tracksStates {
                    Button(action: onToggleExpand) {
                        Image(
                            systemName: isExpanded
                                ? "chevron.down" : "chevron.right"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Collapse states" : "Expand states")
                    .accessibilityHint("Double tap to \(isExpanded ? "hide" : "show") \(states.count) states")
                }
            }
            .padding(.vertical, 8)

            // States (if expanded) - only when tracking at state level
            if tracksStates && isExpanded {
                VStack(spacing: 0) {
                    ForEach(states) { state in
                        StateRow(
                            state: state,
                            isVisited: visitedStates.contains(state.id),
                            onToggle: { onToggleState(state) }
                        )
                    }
                }
                .padding(.leading, 32)
            }
        }
    }
}

struct StateRow: View {
    let state: StateProvince
    let isVisited: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack {
                Image(systemName: isVisited ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isVisited ? .blue : .secondary)
                    .accessibilityHidden(true)

                Text(state.name)
                    .foregroundStyle(.primary)

                Text(state.id)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(state.name), \(isVisited ? "visited" : "not visited")")
        .accessibilityHint("Double tap to toggle visited status")
    }
}

// MARK: - Stats View

struct StatsView: View {
    let visitedPlaces: [VisitedPlace]

    @ScaledMetric(relativeTo: .largeTitle) private var globeSize: CGFloat = 60
    @ScaledMetric(relativeTo: .title) private var totalCountSize: CGFloat = 48
    @State private var showShareSheet = false
    @State private var showingYearInReview = false
    @State private var showPosterGenerator = false

    // Visited counts (only status = visited)
    private var countriesVisitedCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.country.rawValue && $0.isVisited
        }.count
    }

    private var usStatesVisitedCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.usState.rawValue && $0.isVisited
        }.count
    }

    private var canadianProvincesVisitedCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.canadianProvince.rawValue && $0.isVisited
        }.count
    }

    // Bucket list counts
    private var countriesBucketListCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.country.rawValue && $0.isBucketList
        }.count
    }

    private var usStatesBucketListCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.usState.rawValue && $0.isBucketList
        }.count
    }

    private var canadianProvincesBucketListCount: Int {
        visitedPlaces.filter {
            $0.regionType == VisitedPlace.RegionType.canadianProvince.rawValue && $0.isBucketList
        }.count
    }

    private var totalVisited: Int {
        countriesVisitedCount + usStatesVisitedCount + canadianProvincesVisitedCount
    }

    private var cityCollectionProgress: [CityCollectionProgress] {
        CityCounting.progress(in: .bundledOrEmpty, records: visitedPlaces.map(\.cityVisitRecord))
    }

    private var totalBucketList: Int {
        countriesBucketListCount + usStatesBucketListCount + canadianProvincesBucketListCount
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "globe.americas.fill")
                            .font(.system(size: globeSize))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)

                        Text("Your Travel Stats")
                            .font(.title2)
                            .fontWeight(.semibold)
                    }
                    .padding(.top, 20)

                    // Visited Stats Cards
                    VStack(spacing: 16) {
                        StatCard(
                            title: "Countries Visited",
                            count: countriesVisitedCount,
                            total: GeographicData.countries.count,
                            icon: "flag.fill",
                            color: .green
                        )
                        if AppSettings.shared.shouldTrackStates(for: "US") {
                            StatCard(
                                title: "US States Visited",
                                count: usStatesVisitedCount,
                                total: GeographicData.usStates.count,
                                icon: "star.fill",
                                color: .blue
                            )
                        }
                        if AppSettings.shared.shouldTrackStates(for: "CA") {
                            StatCard(
                                title: "Canadian Provinces Visited",
                                count: canadianProvincesVisitedCount,
                                total: GeographicData.canadianProvinces.count,
                                icon: "leaf.fill",
                                color: .red
                            )
                        }
                        ForEach(cityCollectionProgress) { progress in
                            NavigationLink {
                                if progress.collection == .allCities {
                                    CitiesView()
                                } else {
                                    CityCollectionView(collection: progress.collection)
                                }
                            } label: {
                                StatCard(
                                    title: progress.collection.title,
                                    count: progress.visited,
                                    total: progress.total,
                                    icon: progress.collection.icon,
                                    color: .indigo
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("statCard_\(progress.collection.rawValue)")
                        }
                    }
                    .padding(.horizontal)

                    // Total Visited
                    VStack(spacing: 4) {
                        Text("\(totalVisited)")
                            .font(.system(size: totalCountSize, weight: .bold))
                            .foregroundStyle(.green)

                        Text("Total Regions Visited")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Total regions visited: \(totalVisited)")

                    // Medals: the cabinet (earned medals with their award dates, locked
                    // ones with progress) sits at the top of Stats, where a user looks
                    // for it, instead of inside the advanced section further down.
                    Divider()
                        .padding(.horizontal)

                    BadgesProgressView(visitedPlaces: visitedPlaces)
                        .padding(.horizontal)

                    // Bucket List Section
                    if totalBucketList > 0 {
                        Divider()
                            .padding(.horizontal)

                        VStack(spacing: 16) {
                            Text("Bucket List")
                                .font(.headline)
                                .foregroundStyle(.orange)

                            HStack(spacing: 24) {
                                BucketListStat(
                                    title: "Countries",
                                    count: countriesBucketListCount,
                                    icon: "flag"
                                )
                                if AppSettings.shared.shouldTrackStates(for: "US") {
                                    BucketListStat(
                                        title: "States",
                                        count: usStatesBucketListCount,
                                        icon: "star"
                                    )
                                }
                                if AppSettings.shared.shouldTrackStates(for: "CA") {
                                    BucketListStat(
                                        title: "Provinces",
                                        count: canadianProvincesBucketListCount,
                                        icon: "leaf"
                                    )
                                }
                            }

                            Text("\(totalBucketList) places on your bucket list")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }

                    // Advanced Stats Section
                    Divider()
                        .padding(.horizontal)

                    VStack(spacing: 16) {
                        // Visit Type Stats
                        VisitTypeStatsView(visitedPlaces: visitedPlaces)

                        // Continent Progress
                        ContinentProgressView(visitedPlaces: visitedPlaces)

                        // Time Zone Coverage
                        TimeZoneProgressView(visitedPlaces: visitedPlaces)
                    }
                    .padding(.horizontal)

                    // Named Regions
                    Divider()
                        .padding(.horizontal)

                    NavigationLink {
                        RegionsView(visitedPlaces: visitedPlaces)
                    } label: {
                        NamedRegionsStatRow(visitedPlaces: visitedPlaces)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                    .accessibilityIdentifier("namedRegionsLink")

                    // Year in Review
                    Divider()
                        .padding(.horizontal)

                    Button {
                        showingYearInReview = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .font(.title2)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [.purple, .blue],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Year in Review")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("See your annual travel summary")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(.quaternary)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)

                    Spacer()
                }
            }
            .navigationTitle("Statistics")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showShareSheet = true
                        } label: {
                            Label("Share Card", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            showPosterGenerator = true
                        } label: {
                            Label("Export Poster", systemImage: "printer.fill")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share your travel stats")
                }
            }
            .sheet(isPresented: $showShareSheet) {
                ShareSheetView(visitedPlaces: visitedPlaces)
            }
            .sheet(isPresented: $showPosterGenerator) {
                ScratchPosterView(visitedPlaces: visitedPlaces)
            }
            .sheet(isPresented: $showingYearInReview) {
                YearInReviewView(visitedPlaces: visitedPlaces)
            }
        }
    }
}

struct BucketListStat: View {
    let title: String
    let count: Int
    let icon: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.orange)
            Text("\(count)")
                .font(.title3)
                .fontWeight(.semibold)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(count) \(title) on bucket list")
    }
}

struct StatCard: View {
    let title: String
    let count: Int
    let total: Int
    let icon: String
    let color: Color

    private var percentage: Double {
        guard total > 0 else { return 0 }
        return Double(count) / Double(total) * 100
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                Spacer()
                Text("\(count)/\(total)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: Double(count), total: Double(total))
                .tint(color)
                .accessibilityHidden(true)

            HStack {
                Spacer()
                Text("\(percentage, specifier: "%.1f")%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(count) of \(total), \(String(format: "%.0f", percentage)) percent")
    }
}

#Preview {
    ContentView()
        .modelContainer(for: VisitedPlace.self, inMemory: true)
}
