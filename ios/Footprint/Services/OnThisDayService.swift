//
//  OnThisDayService.swift
//  Footprint
//
//  Surfaces travel memories from past years: "3 years ago today, you were in Tokyo."
//

import Foundation
import SwiftData
@preconcurrency import UserNotifications

/// A memory match for "On This Day": a place visited on this calendar date in an earlier year.
struct OnThisDayMemory: Identifiable, Equatable {
    let place: VisitedPlace
    /// The year of the visit.
    let year: Int
    let yearsAgo: Int
    let arrivedAt: Date
    let departedAt: Date?

    var id: String { "\(place.id.uuidString)-\(year)" }

    /// Flag emoji for country-type places (the shared, canonicalizing
    /// builder; see CountryFlag, Dec 1 2026).
    var flagEmoji: String {
        guard place.regionTypeEnum == .country else { return "" }
        return CountryFlag.emoji(for: place.regionCode)
    }

    /// Human-readable description
    var description: String {
        L10n.OnThisDay.memoryDescription(yearsAgo: yearsAgo, place: place.regionName)
    }

    static func == (lhs: OnThisDayMemory, rhs: OnThisDayMemory) -> Bool {
        lhs.id == rhs.id
    }
}

/// Service that checks for travel memories matching today's date from previous years
@MainActor
@Observable
final class OnThisDayService {
    static let shared = OnThisDayService()

    /// Current memories for today
    var todayMemories: [OnThisDayMemory] = []

    /// Whether the user has dismissed the card for today
    var isDismissedForToday: Bool {
        get {
            guard let dismissedDate = UserDefaults.standard.object(forKey: Keys.lastDismissedDate) as? Date else {
                return false
            }
            return Calendar.current.isDateInToday(dismissedDate)
        }
        set {
            if newValue {
                UserDefaults.standard.set(Date(), forKey: Keys.lastDismissedDate)
            }
        }
    }

    /// Whether On This Day notifications are enabled
    var notificationsEnabled: Bool {
        get {
            // Default to true
            if UserDefaults.standard.object(forKey: Keys.notificationsEnabled) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Keys.notificationsEnabled)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.notificationsEnabled)
            if newValue {
                // Re-check and schedule if enabled
                Task {
                    scheduleNotificationIfNeeded()
                }
            } else {
                // Remove any pending On This Day notifications
                UNUserNotificationCenter.current().removePendingNotificationRequests(
                    withIdentifiers: ["on-this-day"]
                )
            }
        }
    }

    private enum Keys {
        static let lastDismissedDate = "onThisDay_lastDismissedDate"
        static let notificationsEnabled = "onThisDay_notificationsEnabled"
        static let lastNotificationDate = "onThisDay_lastNotificationDate"
    }

    private init() {}

    // MARK: - Public API

    /// Check visited places for "on this day" matches. Call on app launch.
    func checkForMemories(visitedPlaces: [VisitedPlace], visits: [Visit]) {
        todayMemories = Self.memories(visitedPlaces: visitedPlaces, visits: visits)

        // Schedule notification if we have memories
        if !todayMemories.isEmpty {
            scheduleNotificationIfNeeded()
        }
    }

    /// Places visited on `today`'s calendar date in earlier years, most recent year first.
    /// Built only from on-device data: each place's own visit range plus the dated, detected
    /// full-visit rows of the `Visit` log. Bucket-list, transit and deleted places never match; one memory
    /// per place and year. Empty when there is nothing to show yet.
    static func memories(
        visitedPlaces: [VisitedPlace],
        visits: [Visit],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [OnThisDayMemory] {
        let places = visitedPlaces.filter { !$0.isDeleted && $0.isVisited && $0.isFullVisit }
        guard !places.isEmpty else { return [] }

        // A layover can date a place that a later full visit upgraded (§2.5): that date is not a visit.
        let layovers = visits.filter { $0.isDateKnown && $0.kind == .transit }
        let layoverArrivals = Set(layovers.map(\.arrivedAt))
        func isLayoverDated(_ place: VisitedPlace, _ date: Date) -> Bool {
            layoverArrivals.contains(date)
                && layovers.contains { $0.arrivedAt == date && VisitedDateBackfill.matches(place, visit: $0) }
        }

        var stays: [(key: Int, stay: OnThisDay.Stay)] = []
        for (index, place) in places.enumerated() {
            if let visitedDate = place.visitedDate, !isLayoverDated(place, visitedDate) {
                stays.append((key: index, stay: OnThisDay.Stay(arrivedAt: visitedDate, departedAt: place.departureDate)))
            }
        }
        // Grandfathered rows only mirror a place's own date, which may since have changed.
        for visit in visits where visit.evidence == .detected && visit.isDateKnown && visit.kind == .visited {
            let stay = OnThisDay.Stay(arrivedAt: visit.arrivedAt, departedAt: visit.departedAt)
            guard !OnThisDay.matchingYears(of: stay, today: today, calendar: calendar).isEmpty else { continue }
            for (index, place) in places.enumerated() where VisitedDateBackfill.matches(place, visit: visit) {
                stays.append((key: index, stay: stay))
            }
        }

        return OnThisDay.matches(stays, today: today, calendar: calendar).map { match in
            OnThisDayMemory(
                place: places[match.key],
                year: match.year,
                yearsAgo: match.yearsAgo,
                arrivedAt: match.stay.arrivedAt,
                departedAt: match.stay.departedAt
            )
        }
    }

    /// Dismiss the card for today
    func dismissForToday() {
        isDismissedForToday = true
    }

    // MARK: - Notifications

    /// Schedule a local notification for today's memory (if not already sent today)
    private func scheduleNotificationIfNeeded() {
        guard notificationsEnabled else { return }
        guard !todayMemories.isEmpty else { return }

        // Check if we already sent a notification today
        if let lastDate = UserDefaults.standard.object(forKey: Keys.lastNotificationDate) as? Date,
           Calendar.current.isDateInToday(lastDate) {
            return
        }

        let memory = todayMemories[0] // Use the most recent memory

        let content = UNMutableNotificationContent()
        content.title = L10n.OnThisDay.notificationTitle
        content.body = memory.description
        if !memory.flagEmoji.isEmpty {
            content.body = "\(memory.flagEmoji) " + content.body
        }
        content.sound = .default
        content.userInfo = [
            "action": "on_this_day",
            "place_id": memory.place.id.uuidString,
            "region_name": memory.place.regionName
        ]

        let request = UNNotificationRequest(
            identifier: "on-this-day",
            content: content,
            trigger: nil // Deliver immediately
        )

        UNUserNotificationCenter.current().add(request)
        UserDefaults.standard.set(Date(), forKey: Keys.lastNotificationDate)

        Log.push.info("Scheduled On This Day notification for \(memory.place.regionName)")
    }
}
