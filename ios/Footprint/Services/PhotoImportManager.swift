#if canImport(BackgroundTasks)
import BackgroundTasks
#endif
import CoreLocation
import os
import Photos
import SwiftData
import SwiftUI
import UserNotifications

/// Sample coordinate for debugging unmatched locations
struct UnmatchedCoordinate: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    let photoCount: Int
    let photoAssetIDs: [String]  // Local identifiers of photos at this location

    init(latitude: Double, longitude: Double, photoCount: Int, photoAssetIDs: [String] = []) {
        self.id = UUID()
        self.latitude = latitude
        self.longitude = longitude
        self.photoCount = photoCount
        self.photoAssetIDs = photoAssetIDs
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Statistics from a photo import scan for debugging
struct ImportStatistics: Codable, Equatable {
    var totalPhotosScanned: Int = 0
    var photosWithLocation: Int = 0
    var photosWithoutLocation: Int = 0
    var photosSkipped: Int = 0  // Photos skipped because already processed (incremental scan)
    var totalPhotosInLibrary: Int = 0  // Total photos enumerated
    var clustersCreated: Int = 0
    var clustersMatched: Int = 0
    var clustersUnmatched: Int = 0
    var unmatchedCoordinates: [UnmatchedCoordinate] = [] // Sample of unmatched (max 50)
    var countriesFound: [String: Int] = [:] // Country code -> photo count
    var statesFound: [String: [String: Int]] = [:] // Country code -> (state code -> photo count)

    var photosInUnmatchedClusters: Int {
        unmatchedCoordinates.reduce(0) { $0 + $1.photoCount }
    }

    /// Whether this was an incremental scan that skipped photos
    var wasIncrementalScan: Bool {
        photosSkipped > 0
    }
}

/// Represents a discovered location from the photo library
struct DiscoveredLocation: Identifiable, Hashable, Codable {
    let id: UUID
    let regionType: String
    let regionCode: String
    let regionName: String
    let photoCount: Int
    let earliestDate: Date?

    init(
        id: UUID = UUID(),
        regionType: VisitedPlace.RegionType,
        regionCode: String,
        regionName: String,
        photoCount: Int,
        earliestDate: Date?
    ) {
        self.id = id
        self.regionType = regionType.rawValue
        self.regionCode = regionCode
        self.regionName = regionName
        self.photoCount = photoCount
        self.earliestDate = earliestDate
    }

    var visitedPlaceRegionType: VisitedPlace.RegionType {
        VisitedPlace.RegionType(rawValue: regionType) ?? .country
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(regionType)
        hasher.combine(regionCode)
    }

    static func == (lhs: DiscoveredLocation, rhs: DiscoveredLocation) -> Bool {
        lhs.regionType == rhs.regionType && lhs.regionCode == rhs.regionCode
    }
}

/// What one `importLocations` call actually changed, for the post-import summary screen.
struct PhotoImportSummary: Equatable {
    /// The places this import added, in the order they were passed in.
    let addedLocations: [DiscoveredLocation]
    /// Existing places that had no visit date and received one from photo metadata.
    let datesBackfilled: Int

    var addedCount: Int { addedLocations.count }
    var totalPhotos: Int { addedLocations.reduce(0) { $0 + $1.photoCount } }
}

/// Represents a cluster of photos in a geographic grid cell
private struct PhotoCluster: Sendable {
    let gridKey: String
    let representativeLocation: CLLocation
    var photoCount: Int
    var earliestDate: Date?
}

/// Result of geocoding a single cluster
private struct GeocodingResult: Sendable {
    let cluster: PhotoCluster
    let countryCode: String?
    let countryName: String?
    let adminArea: String?
    let stateCode: String?
    let matched: Bool  // True if geocoding or fallback found a match
}

/// Persisted cluster data for resume
private struct PersistedCluster: Codable {
    let gridKey: String
    let latitude: Double
    let longitude: Double
    var photoCount: Int
    var earliestDate: Date?

    func toPhotoCluster() -> PhotoCluster {
        PhotoCluster(
            gridKey: gridKey,
            representativeLocation: CLLocation(latitude: latitude, longitude: longitude),
            photoCount: photoCount,
            earliestDate: earliestDate
        )
    }

    init(from cluster: PhotoCluster) {
        self.gridKey = cluster.gridKey
        self.latitude = cluster.representativeLocation.coordinate.latitude
        self.longitude = cluster.representativeLocation.coordinate.longitude
        self.photoCount = cluster.photoCount
        self.earliestDate = cluster.earliestDate
    }
}

/// Persisted scan progress for resumption
private struct PhotoScanProgress: Codable {
    var processedGridKeys: Set<String>
    var discoveredLocations: [DiscoveredLocation]
    var totalClusters: Int
    var startedAt: Date
    var pendingClusters: [PersistedCluster]? // Clusters that still need geocoding
}

/// Manages importing location data from the Photos library
@MainActor
@Observable
final class PhotoImportManager: NSObject {

    static let backgroundTaskIdentifier = "com.wouterdevriendt.footprint.photo-import"
    private static let lastScannedPhotoDateKey = "lastScannedPhotoDate"

    /// Shared instance for background scanning support
    static let shared = PhotoImportManager()

    enum ImportState: Equatable {
        case idle
        case requestingPermission
        case collecting(photosProcessed: Int)
        case scanning(progress: Double, clustersProcessed: Int, totalClusters: Int, locationsFound: Int)
        case backgrounded(progress: Double, clustersProcessed: Int, totalClusters: Int, locationsFound: Int)
        case completed(locations: [DiscoveredLocation], totalFound: Int, alreadyVisited: Int, statistics: ImportStatistics)
        case error(String)
    }

    /// Dev mode: limit photos to process (0 = no limit)
    static var devPhotoLimit: Int = 0

    var state: ImportState = .idle
    var authorizationStatus: PHAuthorizationStatus = .notDetermined
    var isRunningInBackground = false
    var isMinimized = false  // User dismissed but scan continues
    var totalPhotosToProcess = 0  // For progress display when minimized
    var hasPendingScan: Bool {
        loadScanProgress() != nil
    }

    /// Number of new photos detected since last scan
    var newPhotosAvailable: Int = 0

    /// Earliest photo dates for already-existing places (to backfill visitedDate on import)
    var existingPlacePhotoDates: [String: Date] = [:]

    // Note: CLGeocoder instances can only process one request at a time.
    // We create a new instance per geocoding request to enable true parallelism.
    #if !targetEnvironment(macCatalyst)
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #endif
    private var currentScanTask: Task<Void, Never>?
    private var isObservingPhotoLibrary = false

    // Grid cell size in degrees (~1km at equator, preserves city-level granularity)
    private let gridCellSize: Double = 0.009

    // Concurrency limit for parallel geocoding (adjust based on foreground/background)
    private var geocodingConcurrencyLimit: Int {
        isRunningInBackground ? 3 : 10  // More aggressive when app is in foreground
    }

    private let progressKey = "PhotoImportScanProgress"
    private let processedPhotoIDsKey = "processedPhotoAssetIDs"

    // Cache for processed photo IDs (loaded lazily, saved periodically)
    private var _processedPhotoIDsCache: Set<String>?
    private var processedPhotoIDsDirty = false

    private override init() {
        super.init()
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// Last date when photos were fully scanned (legacy, kept for migration)
    var lastScannedPhotoDate: Date? {
        get { UserDefaults.standard.object(forKey: Self.lastScannedPhotoDateKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Self.lastScannedPhotoDateKey) }
    }

    // MARK: - Processed Photo ID Tracking

    /// Get the set of processed photo IDs (uses localIdentifier for instant lookup)
    private var processedPhotoIDs: Set<String> {
        get {
            if let cache = _processedPhotoIDsCache {
                return cache
            }
            // Load from UserDefaults
            if let data = UserDefaults.standard.data(forKey: processedPhotoIDsKey) {
                do {
                    let ids = try JSONDecoder().decode(Set<String>.self, from: data)
                    _processedPhotoIDsCache = ids
                    Log.photoImport.debug("Loaded \(ids.count) processed photo IDs from storage (\(data.count) bytes)")
                    return ids
                } catch {
                    Log.photoImport.error(" Failed to decode processed photo IDs: \(error)")
                    // Data is corrupted, clear it
                    UserDefaults.standard.removeObject(forKey: processedPhotoIDsKey)
                }
            } else {
                Log.photoImport.debug("No processed photo IDs found in storage (first run or cleared)")
            }
            _processedPhotoIDsCache = Set()
            return Set()
        }
        set {
            _processedPhotoIDsCache = newValue
            processedPhotoIDsDirty = true
        }
    }

    /// Save processed photo IDs to UserDefaults (call periodically during import)
    private func saveProcessedPhotoIDs() {
        guard processedPhotoIDsDirty, let cache = _processedPhotoIDsCache else { return }
        do {
            let data = try JSONEncoder().encode(cache)
            UserDefaults.standard.set(data, forKey: processedPhotoIDsKey)
            processedPhotoIDsDirty = false
            Log.photoImport.debug("Saved \(cache.count) processed photo IDs to storage (\(data.count) bytes)")
        } catch {
            Log.photoImport.error(" Failed to encode processed photo IDs: \(error)")
        }
    }

    /// Check if a photo has already been processed
    func hasProcessedPhoto(_ localIdentifier: String) -> Bool {
        processedPhotoIDs.contains(localIdentifier)
    }

    /// Mark photos as processed (batch operation for efficiency)
    private func markPhotosAsProcessed(_ localIdentifiers: [String]) {
        var ids = processedPhotoIDs
        for id in localIdentifiers {
            ids.insert(id)
        }
        processedPhotoIDs = ids
    }

    /// Clear all processed photo IDs (for full rescan)
    func clearProcessedPhotoIDs() {
        _processedPhotoIDsCache = Set()
        processedPhotoIDsDirty = true
        saveProcessedPhotoIDs()
        Log.photoImport.info("Cleared processed photo IDs")
    }

    /// Get count of processed photos
    var processedPhotoCount: Int {
        processedPhotoIDs.count
    }

    /// Start observing photo library for changes
    func startObservingPhotoLibrary() {
        guard !isObservingPhotoLibrary else { return }
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }

        PHPhotoLibrary.shared().register(self)
        isObservingPhotoLibrary = true
        Log.photoImport.debug("Started observing photo library for changes")

        // Check for new photos immediately
        Task {
            await checkForNewPhotos()
        }
    }

    /// Stop observing photo library
    func stopObservingPhotoLibrary() {
        guard isObservingPhotoLibrary else { return }
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        isObservingPhotoLibrary = false
    }

    /// Check how many new photos have been added since last scan.
    /// The fetch and the per-asset location scan run detached: done on
    /// this main-actor class's executor they blocked the first frames
    /// after launch for seconds on a large library (app hang reported
    /// on build 2825, Nov 29 2026, seconds after launch). Only the
    /// count comes back to the main actor.
    func checkForNewPhotos() async {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }

        let lastDate = lastScannedPhotoDate
        let count = await Task.detached(priority: .utility) { () -> Int in
            let fetchOptions = PHFetchOptions()

            // Only fetch photos newer than last scan
            if let lastDate {
                fetchOptions.predicate = NSPredicate(format: "creationDate > %@", lastDate as NSDate)
            }

            let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)

            // Count only photos with location data
            var count = 0
            assets.enumerateObjects { asset, _, _ in
                if asset.location != nil {
                    count += 1
                }
            }
            return count
        }.value

        newPhotosAvailable = count
        Log.photoImport.debug("Found \(count) new photos with location since last scan")
    }

    /// Minimize the import view while continuing scan
    func minimize() {
        isMinimized = true
    }

    /// Restore from minimized state
    func restore() {
        isMinimized = false
    }

    /// Register background task handler - call from app delegate
    static func registerBackgroundTask() {
        #if !targetEnvironment(macCatalyst)
        // The handler must not be a closure written here: this type is
        // @MainActor, so it would inherit main-actor isolation and trap when
        // the system calls it off the main queue (Dec 5 2026 background
        // crash, see BackgroundTaskLaunch).
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundTaskIdentifier,
            using: BackgroundTaskLaunch.launchQueue,
            launchHandler: BackgroundTaskLaunch.onMainActor { task in
                guard let processingTask = task as? BGProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                Task { await PhotoImportManager.handleBackgroundTask(processingTask) }
            }
        )
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    /// Handle background processing task
    private static func handleBackgroundTask(_ task: BGProcessingTask) async {
        let manager = PhotoImportManager()

        task.expirationHandler = BackgroundTaskLaunch.onMainActor {
            manager.currentScanTask?.cancel()
        }

        // Resume scan if there's pending progress
        if manager.hasPendingScan {
            await manager.resumeScan(existingPlaces: [])
        }

        task.setTaskCompleted(success: !Task.isCancelled)
    }
    #endif

    /// Schedule background processing task
    private func scheduleBackgroundTask() {
        #if !targetEnvironment(macCatalyst)
        let request = BGProcessingTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.requiresNetworkConnectivity = true // Geocoding needs network
        request.requiresExternalPower = false

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Log.photoImport.error("Failed to schedule background task: \(error)")
        }
        #endif
    }

    /// Check if currently scanning
    var isScanning: Bool {
        switch state {
        case .collecting, .scanning, .backgrounded:
            return true
        default:
            return false
        }
    }

    /// Request notification permission for background updates
    func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        do {
            try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            // Notifications not critical, continue without them
        }
    }

    /// Called when app enters background during scan
    func handleBackgroundTransition() {
        guard isScanning else { return }

        isRunningInBackground = true

        // Update state to show backgrounded
        if case .scanning(let progress, let processed, let total, let locations) = state {
            state = .backgrounded(progress: progress, clustersProcessed: processed, totalClusters: total, locationsFound: locations)
        }

        // Start background task to get extended execution time
        beginBackgroundTask()

        // Schedule BGProcessingTask for longer background work
        scheduleBackgroundTask()

        // Show notification that import continues
        showBackgroundNotification()
    }

    /// Called when app returns to foreground
    func handleForegroundTransition() {
        isRunningInBackground = false

        // Update state back to scanning if we were backgrounded
        if case .backgrounded(let progress, let processed, let total, let locations) = state {
            state = .scanning(progress: progress, clustersProcessed: processed, totalClusters: total, locationsFound: locations)
        }

        // Remove any pending notifications
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["photo-import-background"])
    }

    private func beginBackgroundTask() {
        #if !targetEnvironment(macCatalyst)
        guard backgroundTaskID == .invalid else { return }

        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "PhotoImport") { [weak self] in
            // Time expired - save progress and end task
            self?.endBackgroundTask()
        }
        #endif
    }

    private func endBackgroundTask() {
        #if !targetEnvironment(macCatalyst)
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
        #endif
    }

    private func showBackgroundNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Photo Import in Progress"
        content.body = "Scanning continues in the background. You'll be notified when complete."
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: "photo-import-background",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request)
    }

    private func showCompletionNotification(locationsFound: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Photo Import Complete"
        content.body = locationsFound > 0
            ? "Found \(locationsFound) new location\(locationsFound == 1 ? "" : "s") from your photos!"
            : "No new locations found in your photos."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "photo-import-complete",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request)
    }

    /// Request permission to access the photo library
    func requestPermission() async -> Bool {
        state = .requestingPermission

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status

        switch status {
        case .authorized, .limited:
            state = .idle
            // Start observing for new photos
            startObservingPhotoLibrary()
            return true
        case .denied, .restricted:
            state = .error("Photo library access denied. Please enable access in Settings.")
            return false
        case .notDetermined:
            state = .idle
            return false
        @unknown default:
            state = .idle
            return false
        }
    }

    /// Convert coordinate to grid key for clustering
    private nonisolated func gridKey(for coordinate: CLLocationCoordinate2D) -> String {
        let latCell = Int(floor(coordinate.latitude / gridCellSize))
        let lonCell = Int(floor(coordinate.longitude / gridCellSize))
        return "\(latCell),\(lonCell)"
    }

    /// Scan the photo library for locations using clustering
    /// - Parameter scanAllPhotos: If true, ignores lastScannedPhotoDate and scans all photos. Default is false (incremental scan).
    func scanPhotoLibrary(existingPlaces: [VisitedPlace], scanAllPhotos: Bool = false) async {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else {
            let granted = await requestPermission()
            if !granted { return }
            // After requesting permission, continue with the scan
            return await scanPhotoLibrary(existingPlaces: existingPlaces, scanAllPhotos: scanAllPhotos)
        }

        // Request notification permission for background updates
        await requestNotificationPermission()

        // Clear any previous progress
        clearScanProgress()

        state = .collecting(photosProcessed: 0)

        let scanStartTime = Date()
        Log.photoImport.info("========== SCAN STARTED ==========")

        // Fetch ALL photos - we use localIdentifier tracking instead of date filtering
        // This ensures photos with old EXIF dates (e.g., imported from camera) are still detected
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let fetchStartTime = Date()
        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        let fetchDuration = Date().timeIntervalSince(fetchStartTime)
        Log.photoImport.debug("Photo library fetch took \(String(format: "%.2f", fetchDuration))s")

        // Get the set of already processed photo IDs for fast lookup
        let alreadyProcessedIDs = scanAllPhotos ? Set<String>() : processedPhotoIDs
        let trackedCount = processedPhotoCount
        Log.photoImport.info("SCAN MODE: \(scanAllPhotos ? "FULL SCAN" : "INCREMENTAL SCAN"), Total photos: \(assets.count), Previously tracked: \(trackedCount), IDs for skip: \(alreadyProcessedIDs.count)")
        if scanAllPhotos {
            Log.photoImport.debug("Full scan requested - will process all photos regardless of previous scans")
        } else {
            if alreadyProcessedIDs.isEmpty {
                Log.photoImport.info("No previously processed photos found (first run or cleared)")
                // Debug: Check if the UserDefaults key exists
                let photoIDsKey = processedPhotoIDsKey
                if let data = UserDefaults.standard.data(forKey: photoIDsKey) {
                    Log.photoImport.debug("UserDefaults has data for key (\(data.count) bytes) but loaded 0 IDs")
                } else {
                    Log.photoImport.debug("UserDefaults has no data for key '\(photoIDsKey)'")
                }
            } else {
                Log.photoImport.debug("Will skip \(alreadyProcessedIDs.count) previously processed photos")
            }
        }
        var totalPhotos = assets.count

        // Apply dev limit if set
        if Self.devPhotoLimit > 0 {
            totalPhotos = min(totalPhotos, Self.devPhotoLimit)
            Log.photoImport.info("DEV MODE: Limiting to \(totalPhotos) photos")
        }

        totalPhotosToProcess = totalPhotos

        if totalPhotos == 0 {
            state = .completed(locations: [], totalFound: 0, alreadyVisited: 0, statistics: ImportStatistics())
            return
        }

        // Phase 1: Enumerate photos on background thread to avoid blocking UI
        Log.photoImport.info("Phase 1: Starting photo enumeration...")
        let enumerationStartTime = Date()
        let cellSize = self.gridCellSize
        let enumerationResult = await collectPhotoClusters(
            assets: assets,
            totalPhotos: totalPhotos,
            cellSize: cellSize,
            alreadyProcessedIDs: alreadyProcessedIDs
        )
        let enumerationDuration = Date().timeIntervalSince(enumerationStartTime)
        Log.photoImport.info("Phase 1 complete: \(String(format: "%.2f", enumerationDuration))s - \(enumerationResult.clusters.count) clusters from \(enumerationResult.photosWithLocation) photos with location (skipped \(enumerationResult.skippedAlreadyProcessed) already processed)")

        // Log incremental scan effectiveness
        if !scanAllPhotos && enumerationResult.skippedAlreadyProcessed > 0 {
            let percentSkipped = Double(enumerationResult.skippedAlreadyProcessed) / Double(enumerationResult.totalPhotosEnumerated) * 100
            Log.photoImport.info("INCREMENTAL SCAN: Skipped \(enumerationResult.skippedAlreadyProcessed) of \(enumerationResult.totalPhotosEnumerated) photos (\(String(format: "%.1f", percentSkipped))%) - only \(enumerationResult.newPhotoIDs.count) new photos to process")
        } else if !scanAllPhotos && alreadyProcessedIDs.isEmpty {
            Log.photoImport.info("INCREMENTAL SCAN: No previously processed photos found - this appears to be the first scan")
        }

        // Mark newly processed photos as done
        if !enumerationResult.newPhotoIDs.isEmpty {
            markPhotosAsProcessed(enumerationResult.newPhotoIDs)
            saveProcessedPhotoIDs()
            let totalTracked = processedPhotoCount
            Log.photoImport.debug("Marked \(enumerationResult.newPhotoIDs.count) new photos as processed (total tracked: \(totalTracked))")
        } else {
            Log.photoImport.debug("No new photos to mark as processed")
        }

        // Initialize statistics from enumeration
        var statistics = ImportStatistics()
        statistics.totalPhotosScanned = enumerationResult.totalPhotos
        statistics.photosWithLocation = enumerationResult.photosWithLocation
        statistics.photosWithoutLocation = enumerationResult.photosWithoutLocation
        statistics.photosSkipped = enumerationResult.skippedAlreadyProcessed
        statistics.totalPhotosInLibrary = enumerationResult.totalPhotosEnumerated
        statistics.clustersCreated = enumerationResult.clusters.count

        // Phase 2: Geocode unique clusters (much fewer API calls)
        let concurrencyLimit = geocodingConcurrencyLimit
        Log.photoImport.info("Phase 2: Starting geocoding of \(enumerationResult.clusters.count) clusters (concurrency: \(concurrencyLimit))...")
        let geocodingStartTime = Date()
        await geocodeClusters(Array(enumerationResult.clusters.values), gridKeyToAssetIDs: enumerationResult.gridKeyToAssetIDs, existingPlaces: existingPlaces, statistics: statistics)
        let geocodingDuration = Date().timeIntervalSince(geocodingStartTime)
        let totalDuration = Date().timeIntervalSince(scanStartTime)
        Log.photoImport.info("Phase 2 complete: \(String(format: "%.2f", geocodingDuration))s")
        Log.photoImport.info("========== SCAN COMPLETE: \(String(format: "%.2f", totalDuration))s total ==========")
    }

    /// Collect photo clusters on a background thread with progress updates
    private func collectPhotoClusters(
        assets: PHFetchResult<PHAsset>,
        totalPhotos: Int,
        cellSize: Double,
        alreadyProcessedIDs: Set<String>
    ) async -> EnumerationResult {
        // Use AsyncStream to receive progress updates from background thread
        let (stream, continuation) = AsyncStream.makeStream(of: (result: EnumerationResult?, progress: Int).self)

        // Start background enumeration
        Task.detached {
            await Self.enumeratePhotosInBackgroundWithProgress(
                assets: assets,
                totalPhotos: totalPhotos,
                cellSize: cellSize,
                alreadyProcessedIDs: alreadyProcessedIDs,
                progressCallback: { processed in
                    continuation.yield((result: nil, progress: processed))
                },
                completion: { result in
                    continuation.yield((result: result, progress: totalPhotos))
                    continuation.finish()
                }
            )
        }

        // Process stream and update UI
        var finalResult = EnumerationResult(clusters: [:], totalPhotos: 0, photosWithLocation: 0, photosWithoutLocation: 0, newPhotoIDs: [], skippedAlreadyProcessed: 0, totalPhotosEnumerated: 0, gridKeyToAssetIDs: [:])
        for await update in stream {
            if let result = update.result {
                finalResult = result
            } else {
                // Update progress on main actor
                state = .collecting(photosProcessed: update.progress)
            }
        }
        return finalResult
    }

    /// Result from photo enumeration including statistics
    private struct EnumerationResult: Sendable {
        let clusters: [String: PhotoCluster]
        let totalPhotos: Int
        let photosWithLocation: Int
        let photosWithoutLocation: Int
        let newPhotoIDs: [String]  // IDs of newly processed photos (for tracking)
        let skippedAlreadyProcessed: Int  // Count of photos skipped because already processed
        let totalPhotosEnumerated: Int  // Total photos we iterated through (including skipped)
        let gridKeyToAssetIDs: [String: [String]]  // Separate map of grid key -> photo asset IDs (not persisted)
    }

    /// Nonisolated helper that runs photo enumeration on a background thread with progress updates
    /// Uses parallel processing for faster enumeration of large photo libraries
    private nonisolated static func enumeratePhotosInBackgroundWithProgress(
        assets: PHFetchResult<PHAsset>,
        totalPhotos: Int,
        cellSize: Double,
        alreadyProcessedIDs: Set<String>,
        progressCallback: @Sendable @escaping (Int) -> Void,
        completion: @Sendable @escaping (EnumerationResult) -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            // Use a concurrent queue for parallel batch processing
            let processingQueue = DispatchQueue(label: "photo.enumeration", qos: .userInitiated, attributes: .concurrent)
            let resultQueue = DispatchQueue(label: "photo.results", qos: .userInitiated)

            // Determine batch size and count
            let batchSize = 1000
            let batchCount = (totalPhotos + batchSize - 1) / batchSize

            Log.photoImport.debug("Parallel enumeration: \(totalPhotos) photos in \(batchCount) batches of \(batchSize)")

            // Thread-safe containers for results
            var clusters: [String: PhotoCluster] = [:]
            var gridKeyToAssetIDs: [String: [String]] = [:]  // Separate map, not in cluster struct
            var photosWithLocation = 0
            var newPhotoIDs: [String] = []
            var skippedCount = 0
            var completedBatches = 0

            let group = DispatchGroup()

            for batchIndex in 0..<batchCount {
                group.enter()
                processingQueue.async {
                    let batchStart = batchIndex * batchSize
                    let batchEnd = min(batchStart + batchSize, totalPhotos)

                    // Local results for this batch
                    var localClusters: [String: PhotoCluster] = [:]
                    var localAssetIDs: [String: [String]] = [:]
                    var localPhotosWithLocation = 0
                    var localNewPhotoIDs: [String] = []
                    var localSkippedCount = 0

                    autoreleasepool {
                        let range = NSRange(location: batchStart, length: batchEnd - batchStart)
                        let indices = IndexSet(integersIn: Range(range)!)

                        assets.enumerateObjects(at: indices, options: []) { asset, _, _ in
                            // Skip already processed photos (fast O(1) lookup)
                            if alreadyProcessedIDs.contains(asset.localIdentifier) {
                                localSkippedCount += 1
                                return
                            }

                            // Track this photo as newly processed
                            localNewPhotoIDs.append(asset.localIdentifier)

                            guard let location = asset.location else { return }
                            localPhotosWithLocation += 1
                            let latCell = Int(floor(location.coordinate.latitude / cellSize))
                            let lonCell = Int(floor(location.coordinate.longitude / cellSize))
                            let key = "\(latCell),\(lonCell)"

                            // Collect asset IDs in separate map (avoids struct copy overhead)
                            localAssetIDs[key, default: []].append(asset.localIdentifier)

                            if var existing = localClusters[key] {
                                existing.photoCount += 1
                                if let date = asset.creationDate {
                                    if existing.earliestDate == nil || date < existing.earliestDate! {
                                        existing.earliestDate = date
                                    }
                                }
                                localClusters[key] = existing
                            } else {
                                localClusters[key] = PhotoCluster(
                                    gridKey: key,
                                    representativeLocation: location,
                                    photoCount: 1,
                                    earliestDate: asset.creationDate
                                )
                            }
                        }
                    }

                    // Merge results on the result queue (serial for thread safety)
                    resultQueue.async {
                        for (key, localCluster) in localClusters {
                            if var existing = clusters[key] {
                                existing.photoCount += localCluster.photoCount
                                if let localDate = localCluster.earliestDate {
                                    if existing.earliestDate == nil || localDate < existing.earliestDate! {
                                        existing.earliestDate = localDate
                                    }
                                }
                                clusters[key] = existing
                            } else {
                                clusters[key] = localCluster
                            }
                        }
                        // Merge asset ID maps
                        for (key, ids) in localAssetIDs {
                            gridKeyToAssetIDs[key, default: []].append(contentsOf: ids)
                        }
                        photosWithLocation += localPhotosWithLocation
                        newPhotoIDs.append(contentsOf: localNewPhotoIDs)
                        skippedCount += localSkippedCount
                        completedBatches += 1

                        // Report progress
                        let processedPhotos = min(completedBatches * batchSize, totalPhotos)
                        progressCallback(processedPhotos)

                        group.leave()
                    }
                }
            }

            // Wait for all batches to complete
            group.notify(queue: resultQueue) {
                let photosWithoutLocation = newPhotoIDs.count - photosWithLocation
                Log.photoImport.info("Parallel enumeration complete: \(totalPhotos) total photos, \(skippedCount) skipped, \(newPhotoIDs.count) new, \(photosWithLocation) with location, \(clusters.count) clusters")

                let result = EnumerationResult(
                    clusters: clusters,
                    totalPhotos: newPhotoIDs.count,
                    photosWithLocation: photosWithLocation,
                    photosWithoutLocation: photosWithoutLocation,
                    newPhotoIDs: newPhotoIDs,
                    skippedAlreadyProcessed: skippedCount,
                    totalPhotosEnumerated: totalPhotos,
                    gridKeyToAssetIDs: gridKeyToAssetIDs
                )
                completion(result)
                continuation.resume()
            }
        }
    }

    /// Resume a previously interrupted scan
    func resumeScan(existingPlaces: [VisitedPlace]) async {
        guard let progress = loadScanProgress() else {
            state = .idle
            return
        }

        // Request notification permission
        await requestNotificationPermission()

        // If we have saved clusters, use them directly (skip Phase 1)
        if let savedClusters = progress.pendingClusters, !savedClusters.isEmpty {
            Log.photoImport.info("Resuming with \(savedClusters.count) saved clusters (skipping photo enumeration)")
            let clusters = savedClusters.map { $0.toPhotoCluster() }
            // Asset IDs not available on resume - will be empty in PhotoLocation objects
            await geocodeClusters(clusters, gridKeyToAssetIDs: [:], existingPlaces: existingPlaces, existingProgress: progress)
            return
        }

        // Fallback: Re-fetch photos and rebuild clusters (for older progress format)
        Log.photoImport.info("No saved clusters, re-enumerating photos...")
        let fetchOptions = PHFetchOptions()
        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        let totalPhotos = assets.count

        state = .collecting(photosProcessed: 0)

        // Process in batches on background thread
        let cellSize = self.gridCellSize
        let processedGridKeys = progress.processedGridKeys
        let (clusters, gridKeyToAssetIDs) = await collectPhotoClustersForResume(
            assets: assets,
            totalPhotos: totalPhotos,
            cellSize: cellSize,
            processedGridKeys: processedGridKeys
        )

        // Continue geocoding remaining clusters
        await geocodeClusters(
            Array(clusters.values),
            gridKeyToAssetIDs: gridKeyToAssetIDs,
            existingPlaces: existingPlaces,
            existingProgress: progress
        )
    }

    /// Collect photo clusters for resume on a background thread
    private func collectPhotoClustersForResume(
        assets: PHFetchResult<PHAsset>,
        totalPhotos: Int,
        cellSize: Double,
        processedGridKeys: Set<String>
    ) async -> ([String: PhotoCluster], [String: [String]]) {
        await Self.enumeratePhotosForResumeInBackground(
            assets: assets,
            totalPhotos: totalPhotos,
            cellSize: cellSize,
            processedGridKeys: processedGridKeys
        )
    }

    /// Nonisolated helper for resume enumeration
    private nonisolated static func enumeratePhotosForResumeInBackground(
        assets: PHFetchResult<PHAsset>,
        totalPhotos: Int,
        cellSize: Double,
        processedGridKeys: Set<String>
    ) async -> ([String: PhotoCluster], [String: [String]]) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var clusters: [String: PhotoCluster] = [:]
                var gridKeyToAssetIDs: [String: [String]] = [:]
                let batchSize = 500

                for batchStart in stride(from: 0, to: totalPhotos, by: batchSize) {
                    autoreleasepool {
                        let batchEnd = min(batchStart + batchSize, totalPhotos)
                        let range = NSRange(location: batchStart, length: batchEnd - batchStart)
                        let indices = IndexSet(integersIn: Range(range)!)

                        assets.enumerateObjects(at: indices, options: []) { asset, _, _ in
                            guard let location = asset.location else { return }
                            let latCell = Int(floor(location.coordinate.latitude / cellSize))
                            let lonCell = Int(floor(location.coordinate.longitude / cellSize))
                            let key = "\(latCell),\(lonCell)"

                            // Skip already processed clusters
                            if processedGridKeys.contains(key) { return }

                            gridKeyToAssetIDs[key, default: []].append(asset.localIdentifier)

                            if var existing = clusters[key] {
                                existing.photoCount += 1
                                if let date = asset.creationDate {
                                    if existing.earliestDate == nil || date < existing.earliestDate! {
                                        existing.earliestDate = date
                                    }
                                }
                                clusters[key] = existing
                            } else {
                                clusters[key] = PhotoCluster(
                                    gridKey: key,
                                    representativeLocation: location,
                                    photoCount: 1,
                                    earliestDate: asset.creationDate
                                )
                            }
                        }
                    }
                }

                continuation.resume(returning: (clusters, gridKeyToAssetIDs))
            }
        }
    }

    /// Geocode clusters and discover locations
    private func geocodeClusters(
        _ clusters: [PhotoCluster],
        gridKeyToAssetIDs: [String: [String]],
        existingPlaces: [VisitedPlace],
        existingProgress: PhotoScanProgress? = nil,
        statistics: ImportStatistics = ImportStatistics()
    ) async {
        var stats = statistics
        let totalClusters = clusters.count + (existingProgress?.processedGridKeys.count ?? 0)

        Log.photoImport.info("Starting geocoding: \(clusters.count) clusters to process")

        if clusters.isEmpty {
            Log.photoImport.debug("No clusters to geocode")
            let locations = existingProgress?.discoveredLocations ?? []
            state = .completed(locations: locations, totalFound: 0, alreadyVisited: 0, statistics: stats)
            clearScanProgress()
            if isRunningInBackground {
                showCompletionNotification(locationsFound: locations.count)
            }
            endBackgroundTask()
            return
        }

        // Save clusters immediately so resume can skip Phase 1 if interrupted
        if existingProgress == nil {
            saveScanProgress(PhotoScanProgress(
                processedGridKeys: [],
                discoveredLocations: [],
                totalClusters: totalClusters,
                startedAt: Date(),
                pendingClusters: clusters.map { PersistedCluster(from: $0) }
            ))
        }

        state = .scanning(
            progress: 0,
            clustersProcessed: existingProgress?.processedGridKeys.count ?? 0,
            totalClusters: totalClusters,
            locationsFound: 0
        )

        // Get existing place codes for filtering
        let existingCodes = Set(existingPlaces.filter { !$0.isDeleted }.map { "\($0.regionType):\($0.regionCode)" })
        Log.photoImport.debug("Existing places to filter: \(existingCodes.count)")

        // Track discovered locations (new ones only)
        var locationCounts: [String: (type: VisitedPlace.RegionType, code: String, name: String, count: Int, earliestDate: Date?)] = [:]

        // Track earliest photo dates for already-existing places (to backfill visitedDate)
        var existingPlacePhotoDates: [String: Date] = [:]

        // Track ALL found locations (including already visited) for stats
        var allFoundLocations: Set<String> = []
        var alreadyVisitedCount = 0

        // Collect all photo locations for map display
        var photoLocations: [PhotoLocation] = []

        // Restore previous discoveries
        if let progress = existingProgress {
            for location in progress.discoveredLocations {
                // Progress saved by older builds has boundary-file codes ("GB-WRL")
                let code = location.visitedPlaceRegionType == .country
                    ? location.regionCode : SubdivisionCode.short(location.regionCode)
                let key = "\(location.regionType):\(code)"
                let previous = locationCounts[key]
                locationCounts[key] = (
                    location.visitedPlaceRegionType,
                    code,
                    location.regionName,
                    location.photoCount + (previous?.3 ?? 0),
                    [location.earliestDate, previous?.4].compactMap { $0 }.min()
                )
            }
        }

        var processedGridKeys = existingProgress?.processedGridKeys ?? Set<String>()
        var processedCount = processedGridKeys.count

        // Parallel geocoding helper
        let concurrencyLimit = geocodingConcurrencyLimit
        Log.photoImport.debug("Using parallel geocoding with concurrency limit: \(concurrencyLimit)")

        // Pre-load GeoJSON boundaries to avoid cold-load bottleneck during parallel
        // geocoding. The cold parse builds every boundary polygon and renderer and
        // takes seconds, so it must not run on this (main) actor: load detached.
        await Task.detached(priority: .userInitiated) {
            GeoLocationMatcher.preloadBoundaries()
        }.value

        // Store task for cancellation support
        currentScanTask = Task {
            // Process clusters in parallel batches
            var clusterIndex = 0
            while clusterIndex < clusters.count {
                // Check for cancellation
                if Task.isCancelled {
                    let remainingClusters = clusters.filter { !processedGridKeys.contains($0.gridKey) }
                    saveScanProgress(PhotoScanProgress(
                        processedGridKeys: processedGridKeys,
                        discoveredLocations: buildDiscoveredLocations(from: locationCounts),
                        totalClusters: totalClusters,
                        startedAt: existingProgress?.startedAt ?? Date(),
                        pendingClusters: remainingClusters.map { PersistedCluster(from: $0) }
                    ))
                    return
                }

                // Get the next batch of clusters to process in parallel
                let batchEnd = min(clusterIndex + concurrencyLimit, clusters.count)
                let batch = Array(clusters[clusterIndex..<batchEnd])

                // Geocode batch in parallel using TaskGroup
                let results = await withTaskGroup(of: GeocodingResult.self, returning: [GeocodingResult].self) { group in
                    for cluster in batch {
                        group.addTask {
                            await self.geocodeSingleCluster(cluster)
                        }
                    }

                    var batchResults: [GeocodingResult] = []
                    for await result in group {
                        batchResults.append(result)
                    }
                    return batchResults
                }

                // Process results sequentially (for thread-safe state updates)
                for result in results {
                    let cluster = result.cluster
                    processedCount += 1
                    processedGridKeys.insert(cluster.gridKey)

                    // Update progress
                    let progress = Double(processedCount) / Double(totalClusters)
                    let uniqueLocations = allFoundLocations.count
                    if isRunningInBackground {
                        state = .backgrounded(progress: progress, clustersProcessed: processedCount, totalClusters: totalClusters, locationsFound: uniqueLocations)
                    } else {
                        state = .scanning(progress: progress, clustersProcessed: processedCount, totalClusters: totalClusters, locationsFound: uniqueLocations)
                    }

                    // Process geocoding result
                    if let countryCode = result.countryCode {
                        // Track as matched cluster
                        stats.clustersMatched += 1
                        stats.countriesFound[countryCode, default: 0] += cluster.photoCount

                        if processedCount <= 5 {
                            Log.photoImport.debug("Geocoded cluster \(processedCount): \(countryCode) - \(result.countryName ?? "?")")
                        }

                        // Check if country exists in our data
                        if let country = GeographicData.countries.first(where: { $0.id == countryCode }) {
                            let key = "country:\(countryCode)"

                            // Track this as a found location
                            if !allFoundLocations.contains(key) {
                                allFoundLocations.insert(key)
                                if existingCodes.contains(key) {
                                    alreadyVisitedCount += 1
                                }
                            }

                            if !existingCodes.contains(key) {
                                var entry = locationCounts[key] ?? (.country, countryCode, country.name, 0, nil)
                                entry.count += cluster.photoCount
                                if let clusterDate = cluster.earliestDate {
                                    if entry.earliestDate == nil || clusterDate < entry.earliestDate! {
                                        entry.earliestDate = clusterDate
                                    }
                                }
                                locationCounts[key] = entry
                            } else if let clusterDate = cluster.earliestDate {
                                // Track earliest photo date for existing places (to backfill visitedDate)
                                if existingPlacePhotoDates[key] == nil || clusterDate < existingPlacePhotoDates[key]! {
                                    existingPlacePhotoDates[key] = clusterDate
                                }
                            }
                        }

                        // Check for states/provinces - works for all countries with state data
                        // For US/CA: use adminArea from geocoding, convert to code
                        // For other countries: use stateCode from GeoJSON boundary matching
                        var stateCode: String?
                        if countryCode == "US" || countryCode == "CA" {
                            if let adminArea = result.adminArea {
                                stateCode = stateNameToCode(adminArea, country: countryCode)
                            }
                        } else if let boundaryStateCode = result.stateCode {
                            // Boundary files use "GB-WRL"; places are stored as "WRL"
                            stateCode = SubdivisionCode.short(boundaryStateCode)
                        }

                        if let stateCode = stateCode {
                            // Track state for statistics
                            stats.statesFound[countryCode, default: [:]][stateCode, default: 0] += cluster.photoCount

                            // Get region type for this country
                            let regionType = regionTypeForState(country: countryCode)
                            let key = "\(regionType.rawValue):\(stateCode)"

                            // Track this as a found location
                            if !allFoundLocations.contains(key) {
                                allFoundLocations.insert(key)
                                if existingCodes.contains(key) {
                                    alreadyVisitedCount += 1
                                }
                            }

                            if !existingCodes.contains(key) {
                                let stateName = GeographicData.states(for: countryCode)
                                    .first { $0.id == stateCode }?.name ?? result.adminArea ?? stateCode

                                var entry = locationCounts[key] ?? (regionType, stateCode, stateName, 0, nil)
                                entry.count += cluster.photoCount
                                if let clusterDate = cluster.earliestDate {
                                    if entry.earliestDate == nil || clusterDate < entry.earliestDate! {
                                        entry.earliestDate = clusterDate
                                    }
                                }
                                locationCounts[key] = entry
                            } else if let clusterDate = cluster.earliestDate {
                                // Track earliest photo date for existing places (to backfill visitedDate)
                                if existingPlacePhotoDates[key] == nil || clusterDate < existingPlacePhotoDates[key]! {
                                    existingPlacePhotoDates[key] = clusterDate
                                }
                            }

                            if AppSettings.isCountiesEnabled, countryCode == "US" || countryCode == "PR",
                               let county = Self.county(at: cluster.representativeLocation.coordinate,
                                                        state: countryCode == "PR" ? "PR" : stateCode) {
                                let countyKey = "\(VisitedPlace.RegionType.usCounty.rawValue):\(county.fips)"
                                if !existingCodes.contains(countyKey) {
                                    var entry = locationCounts[countyKey] ?? (.usCounty, county.fips, county.name, 0, nil)
                                    entry.count += cluster.photoCount
                                    if let clusterDate = cluster.earliestDate,
                                       entry.earliestDate.map({ clusterDate < $0 }) ?? true {
                                        entry.earliestDate = clusterDate
                                    }
                                    locationCounts[countyKey] = entry
                                } else if let clusterDate = cluster.earliestDate,
                                          existingPlacePhotoDates[countyKey].map({ clusterDate < $0 }) ?? true {
                                    existingPlacePhotoDates[countyKey] = clusterDate
                                }
                            }
                        }

                        // Save photo location for map display
                        let assetIDs = gridKeyToAssetIDs[cluster.gridKey] ?? []
                        photoLocations.append(PhotoLocation(
                            latitude: cluster.representativeLocation.coordinate.latitude,
                            longitude: cluster.representativeLocation.coordinate.longitude,
                            photoCount: cluster.photoCount,
                            earliestDate: cluster.earliestDate,
                            countryCode: countryCode,
                            regionName: result.countryName,
                            photoAssetIDs: assetIDs,
                            gridKey: cluster.gridKey
                        ))
                    } else {
                        // Track as unmatched cluster
                        stats.clustersUnmatched += 1
                        let assetIDs = gridKeyToAssetIDs[cluster.gridKey] ?? []
                        if stats.unmatchedCoordinates.count < 50 {
                            stats.unmatchedCoordinates.append(UnmatchedCoordinate(
                                latitude: cluster.representativeLocation.coordinate.latitude,
                                longitude: cluster.representativeLocation.coordinate.longitude,
                                photoCount: cluster.photoCount,
                                photoAssetIDs: Array(assetIDs.prefix(10))
                            ))
                        }
                        // Still save location for map (without country info)
                        photoLocations.append(PhotoLocation(
                            latitude: cluster.representativeLocation.coordinate.latitude,
                            longitude: cluster.representativeLocation.coordinate.longitude,
                            photoCount: cluster.photoCount,
                            earliestDate: cluster.earliestDate,
                            countryCode: nil,
                            regionName: nil,
                            photoAssetIDs: assetIDs,
                            gridKey: cluster.gridKey
                        ))
                    }
                }

                clusterIndex = batchEnd

                // Log progress every 50 clusters or at completion
                let progressPercent = Int((Double(processedCount) / Double(totalClusters)) * 100)
                if processedCount % 50 == 0 || processedCount == totalClusters {
                    Log.photoImport.debug("Geocoding progress: \(processedCount)/\(totalClusters) clusters (\(progressPercent)%) - \(allFoundLocations.count) locations found")
                }

                // Save progress periodically (every 50 clusters to avoid serialization overhead)
                if processedCount % 50 == 0 || clusterIndex >= clusters.count {
                    let remainingClusters = clusters.filter { !processedGridKeys.contains($0.gridKey) }
                    saveScanProgress(PhotoScanProgress(
                        processedGridKeys: processedGridKeys,
                        discoveredLocations: buildDiscoveredLocations(from: locationCounts),
                        totalClusters: totalClusters,
                        startedAt: existingProgress?.startedAt ?? Date(),
                        pendingClusters: remainingClusters.map { PersistedCluster(from: $0) }
                    ))
                }
            }

            // Complete
            let discoveredLocations = buildDiscoveredLocations(from: locationCounts)
            let totalFound = allFoundLocations.count
            Log.photoImport.info("Geocoding complete: \(totalFound) total locations found, \(alreadyVisitedCount) already visited, \(discoveredLocations.count) new")
            for loc in discoveredLocations.prefix(10) {
                Log.photoImport.debug("  - \(loc.regionName) (\(loc.regionCode)): \(loc.photoCount) photos")
            }

            // Save earliest photo dates for existing places (used during import to backfill visitedDate)
            self.existingPlacePhotoDates = existingPlacePhotoDates
            if !existingPlacePhotoDates.isEmpty {
                Log.photoImport.info("Found photo dates for \(existingPlacePhotoDates.count) already-visited places (will backfill visitedDate on import)")
            }

            // Mark scan complete (this enables delta scanning for future scans)
            markScanComplete()

            // Print statistics summary
            Log.photoImport.info("=== STATISTICS === Scanned: \(stats.totalPhotosScanned), With location: \(stats.photosWithLocation), Without: \(stats.photosWithoutLocation), Clusters: \(stats.clustersCreated) (matched: \(stats.clustersMatched), unmatched: \(stats.clustersUnmatched))")
            if !stats.unmatchedCoordinates.isEmpty {
                Log.photoImport.debug("Unmatched clusters: \(stats.unmatchedCoordinates.count) samples, \(stats.photosInUnmatchedClusters) photos")
            }
            Log.photoImport.info("Countries found: \(stats.countriesFound.sorted(by: { $0.value > $1.value }).prefix(10).map { "\($0.key): \($0.value)" }.joined(separator: ", "))")

            // Merge photo locations with existing ones for map display
            PhotoLocationStore.shared.merge(photoLocations)
            Log.photoImport.info("Merged \(photoLocations.count) photo locations for map display (total: \(PhotoLocationStore.shared.locationCount) locations, \(PhotoLocationStore.shared.totalPhotoCount) photos)")

            state = .completed(locations: discoveredLocations, totalFound: totalFound, alreadyVisited: alreadyVisitedCount, statistics: stats)
            clearScanProgress()

            // Track analytics
            AnalyticsService.shared.trackPhotoScanCompleted(
                photosScanned: stats.totalPhotosScanned,
                photosWithLocation: stats.photosWithLocation,
                countriesFound: stats.countriesFound.count,
                statesFound: stats.statesFound.values.reduce(0) { $0 + $1.count },
                locationsImported: discoveredLocations.count
            )

            // Notify if in background
            endBackgroundTask()
            if isRunningInBackground {
                showCompletionNotification(locationsFound: discoveredLocations.count)
            }
            isRunningInBackground = false
        }

        await currentScanTask?.value
    }

    /// Geocode a single cluster and return the result
    /// This is designed to be called in parallel from a TaskGroup
    /// IMPORTANT: This method is nonisolated to enable true parallel execution
    private nonisolated func geocodeSingleCluster(_ cluster: PhotoCluster) async -> GeocodingResult {
        var countryCode: String?
        var countryName: String?
        var adminArea: String?
        var stateCode: String?
        var matched = false

        // Create a new CLGeocoder instance for this request.
        // CLGeocoder can only process one request at a time per instance,
        // so sharing a single instance across parallel tasks would cause
        // requests to cancel each other.
        let geocoder = CLGeocoder()

        do {
            // Use a geocode call with a timeout to prevent indefinite hanging
            let placemarks = try await Self.reverseGeocodeWithTimeout(
                geocoder: geocoder,
                location: cluster.representativeLocation,
                timeoutSeconds: 10
            )

            if let placemark = placemarks.first, let code = placemark.isoCountryCode {
                countryCode = GeoLocationMatcher.appCountryCode(
                    forGeocoded: code,
                    at: cluster.representativeLocation.coordinate
                )
                countryName = placemark.country
                adminArea = placemark.administrativeArea
                matched = true
            } else {
                // Geocoding returned no country - try fallback boundary matching
                if let match = GeoLocationMatcher.matchCoordinateWithToleranceNonisolated(
                    cluster.representativeLocation.coordinate,
                    toleranceMeters: 500
                ) {
                    countryCode = match.countryCode
                    countryName = match.countryName
                    stateCode = match.stateCode
                    if match.stateCode != nil {
                        adminArea = match.stateName
                    }
                    matched = true
                }
            }
        } catch {
            // Geocoding failed or timed out - try fallback boundary matching
            if let match = GeoLocationMatcher.matchCoordinateWithToleranceNonisolated(
                cluster.representativeLocation.coordinate,
                toleranceMeters: 500
            ) {
                countryCode = match.countryCode
                countryName = match.countryName
                stateCode = match.stateCode
                if match.stateCode != nil {
                    adminArea = match.stateName
                }
                matched = true
            }
        }

        return GeocodingResult(
            cluster: cluster,
            countryCode: countryCode,
            countryName: countryName,
            adminArea: adminArea,
            stateCode: stateCode,
            matched: matched
        )
    }

    /// Reverse geocode with a timeout to prevent indefinite hanging from rate-limiting
    private nonisolated static func reverseGeocodeWithTimeout(
        geocoder: CLGeocoder,
        location: CLLocation,
        timeoutSeconds: UInt64
    ) async throws -> [CLPlacemark] {
        try await withCheckedThrowingContinuation { continuation in
            nonisolated(unsafe) let continuation = continuation
            let timedOut = OSAllocatedUnfairLock(initialState: false)

            // Start timeout timer on a background queue
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(Int(timeoutSeconds))) {
                let wasTimedOut = timedOut.withLock { alreadyDone -> Bool in
                    if alreadyDone { return true }
                    alreadyDone = true
                    return false
                }
                if !wasTimedOut {
                    geocoder.cancelGeocode()
                    continuation.resume(throwing: CancellationError())
                }
            }

            // Start geocoding
            geocoder.reverseGeocodeLocation(location) { placemarks, error in
                let wasTimedOut = timedOut.withLock { alreadyDone -> Bool in
                    if alreadyDone { return true }
                    alreadyDone = true
                    return false
                }
                guard !wasTimedOut else { return }

                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: placemarks ?? [])
                }
            }
        }
    }

    /// The US county containing a photo cluster, from the bundled county packs.
    nonisolated static func county(at coordinate: CLLocationCoordinate2D, state: String) -> CountyInfo? {
        CountyMatcher.shared.county(latitude: coordinate.latitude, longitude: coordinate.longitude, state: state)
            .flatMap { CountyIndex.shared?.counties[$0] }
    }

    private func buildDiscoveredLocations(
        from locationCounts: [String: (type: VisitedPlace.RegionType, code: String, name: String, count: Int, earliestDate: Date?)]
    ) -> [DiscoveredLocation] {
        locationCounts.values.map { entry in
            DiscoveredLocation(
                regionType: entry.type,
                regionCode: entry.code,
                regionName: entry.name,
                photoCount: entry.count,
                earliestDate: entry.earliestDate
            )
        }
        .sorted { $0.photoCount > $1.photoCount }
    }

    // MARK: - Progress Persistence

    private func saveScanProgress(_ progress: PhotoScanProgress) {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data, forKey: progressKey)
        }
    }

    private func loadScanProgress() -> PhotoScanProgress? {
        guard let data = UserDefaults.standard.data(forKey: progressKey),
              let progress = try? JSONDecoder().decode(PhotoScanProgress.self, from: data) else {
            return nil
        }
        return progress
    }

    private func clearScanProgress() {
        UserDefaults.standard.removeObject(forKey: progressKey)
    }

    /// Import selected locations as visited places and backfill visitedDate for existing places
    @discardableResult
    func importLocations(_ locations: [DiscoveredLocation], into modelContext: ModelContext) -> PhotoImportSummary {
        // Create new places
        for location in locations {
            let place = VisitedPlace(
                regionType: location.visitedPlaceRegionType,
                regionCode: location.regionCode,
                regionName: location.regionName,
                visitedDate: location.earliestDate
            )
            modelContext.insert(place)
        }

        // Backfill visitedDate for existing places that don't have one
        var datesBackfilled = 0
        if !existingPlacePhotoDates.isEmpty {
            let descriptor = FetchDescriptor<VisitedPlace>()
            if let allPlaces = try? modelContext.fetch(descriptor) {
                for place in allPlaces where !place.isDeleted && place.visitedDate == nil {
                    let key = "\(place.regionType):\(place.regionCode)"
                    if let photoDate = existingPlacePhotoDates[key] {
                        place.visitedDate = photoDate
                        place.lastModifiedAt = Date()
                        place.isSynced = false
                        datesBackfilled += 1
                    }
                }
                if datesBackfilled > 0 {
                    Log.photoImport.info("Backfilled visitedDate for \(datesBackfilled) existing places from photo metadata")
                }
            }
            existingPlacePhotoDates = [:]
        }

        // Save the last sync date and mark scan complete
        UserDefaults.standard.set(Date(), forKey: "lastPhotoSync")
        markScanComplete()

        // Schedule next periodic background scan
        schedulePeriodicBackgroundTask()

        return PhotoImportSummary(addedLocations: locations, datesBackfilled: datesBackfilled)
    }

    /// Reset the import state
    func reset() {
        currentScanTask?.cancel()
        currentScanTask = nil
        state = .idle
        isRunningInBackground = false
        clearScanProgress()
        endBackgroundTask()
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: ["photo-import-background", "photo-import-complete"]
        )
    }

    /// Clear ALL persistent state. Call this on account deletion or "Clear All Data".
    /// After calling this, photo import will behave as if the app was freshly installed.
    func clearAllPersistentState() {
        // Cancel any running scan
        reset()

        // Clear processed photo IDs (the main culprit - makes scanner think photos are "already processed")
        clearProcessedPhotoIDs()

        // Clear last scanned date (makes scanner think no scan has ever run)
        lastScannedPhotoDate = nil

        // Clear last photo sync date
        UserDefaults.standard.removeObject(forKey: "lastPhotoSync")

        // Clear photo locations from map
        PhotoLocationStore.shared.clear()

        // Clear backfill data
        existingPlacePhotoDates = [:]

        // Clear new photos counter
        newPhotosAvailable = 0

        Log.photoImport.info("Cleared all photo import persistent state")
    }

    /// Convert state/province name to code
    private func stateNameToCode(_ name: String, country: String) -> String {
        let usStates: [String: String] = [
            "Alabama": "AL", "Alaska": "AK", "Arizona": "AZ", "Arkansas": "AR",
            "California": "CA", "Colorado": "CO", "Connecticut": "CT", "Delaware": "DE",
            "Florida": "FL", "Georgia": "GA", "Hawaii": "HI", "Idaho": "ID",
            "Illinois": "IL", "Indiana": "IN", "Iowa": "IA", "Kansas": "KS",
            "Kentucky": "KY", "Louisiana": "LA", "Maine": "ME", "Maryland": "MD",
            "Massachusetts": "MA", "Michigan": "MI", "Minnesota": "MN", "Mississippi": "MS",
            "Missouri": "MO", "Montana": "MT", "Nebraska": "NE", "Nevada": "NV",
            "New Hampshire": "NH", "New Jersey": "NJ", "New Mexico": "NM", "New York": "NY",
            "North Carolina": "NC", "North Dakota": "ND", "Ohio": "OH", "Oklahoma": "OK",
            "Oregon": "OR", "Pennsylvania": "PA", "Rhode Island": "RI", "South Carolina": "SC",
            "South Dakota": "SD", "Tennessee": "TN", "Texas": "TX", "Utah": "UT",
            "Vermont": "VT", "Virginia": "VA", "Washington": "WA", "West Virginia": "WV",
            "Wisconsin": "WI", "Wyoming": "WY", "District of Columbia": "DC"
        ]

        let caProvinces: [String: String] = [
            "Alberta": "AB", "British Columbia": "BC", "Manitoba": "MB",
            "New Brunswick": "NB", "Newfoundland and Labrador": "NL",
            "Northwest Territories": "NT", "Nova Scotia": "NS", "Nunavut": "NU",
            "Ontario": "ON", "Prince Edward Island": "PE", "Quebec": "QC",
            "Saskatchewan": "SK", "Yukon": "YT"
        ]

        if country == "US" {
            return usStates[name] ?? name
        } else if country == "CA" {
            return caProvinces[name] ?? name
        }
        return name
    }

    /// Get the region type for a state/province based on country
    private func regionTypeForState(country: String) -> VisitedPlace.RegionType {
        switch country {
        case "US": return .usState
        case "CA": return .canadianProvince
        case "AU": return .australianState
        case "MX": return .mexicanState
        case "BR": return .brazilianState
        case "DE": return .germanState
        case "FR": return .frenchRegion
        case "ES": return .spanishCommunity
        case "IT": return .italianRegion
        case "NL": return .dutchProvince
        case "BE": return .belgianProvince
        case "GB": return .ukCountry
        case "RU": return .russianFederalSubject
        case "AR": return .argentineProvince
        case "JP": return .japanesePrefecture
        case "KR": return .southKoreanProvince
        case "NO": return .norwegianCounty
        case "TR": return .turkishProvince
        case "SE": return .swedishCounty
        case "CN": return .chineseProvince
        case "IN": return .indianState
        case "ID": return .indonesianProvince
        case "PL": return .polishVoivodeship
        case "CZ": return .czechRegion
        default: return .country  // Fallback, shouldn't happen
        }
    }

    /// Mark scan as complete and save the date
    func markScanComplete() {
        lastScannedPhotoDate = Date()
        newPhotosAvailable = 0
    }

    /// Schedule periodic background task for automatic photo monitoring
    func schedulePeriodicBackgroundTask() {
        #if canImport(UIKit) && !targetEnvironment(macCatalyst)
        let request = BGProcessingTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.requiresNetworkConnectivity = true // Geocoding needs network
        request.requiresExternalPower = false
        // Schedule for early morning when user is likely asleep
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 60 * 60) // 6 hours from now

        do {
            try BGTaskScheduler.shared.submit(request)
            Log.photoImport.debug("Scheduled periodic background task")
        } catch {
            Log.photoImport.error("Failed to schedule periodic task: \(error)")
        }
        #endif
    }
}

// MARK: - PHPhotoLibraryChangeObserver

extension PhotoImportManager: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        // Check if new photos were added
        Task { @MainActor in
            await self.checkForNewPhotos()

            // If significant number of new photos, schedule background scan
            if self.newPhotosAvailable >= 5 {
                self.schedulePeriodicBackgroundTask()
            }
        }
    }
}
