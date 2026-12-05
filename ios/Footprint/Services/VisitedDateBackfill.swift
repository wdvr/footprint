import Foundation
import SwiftData

/// Dates `VisitedPlace` rows that carry no first-visit date, from evidence already on device:
/// the earliest detected `Visit` arrival for the place and the earliest photo date for it.
///
/// Rows created by the Google import or by sync arrive undated, so every consumer reading
/// `visitedDate ?? markedAt` (medal facts, playback stops) saw the day the rows were created
/// instead of when the visit happened. The photo import backfilled this only once, at import,
/// for the rows that existed then; this pass runs wherever dates are consumed (medal
/// evaluation, playback) and only ever touches rows whose `visitedDate` is still nil.
enum VisitedDateBackfill {

    /// Runs the backfill in `context`; returns how many places were dated. Idempotent:
    /// a place that already has a date is never touched, and nothing is dated without evidence.
    @MainActor
    @discardableResult
    static func run(in context: ModelContext,
                    photoLocations: [PhotoLocation] = PhotoLocationStore.shared.load(),
                    now: Date = Date()) -> Int {
        let places = (try? context.fetch(FetchDescriptor<VisitedPlace>())) ?? []
        let undated = places.filter { !$0.isDeleted && $0.isVisited && $0.visitedDate == nil }
        guard !undated.isEmpty else { return 0 }
        let visits = (try? context.fetch(FetchDescriptor<Visit>())) ?? []
        var changed = 0
        for place in undated {
            guard let date = evidenceDate(for: place, visits: visits, photoLocations: photoLocations) else { continue }
            place.visitedDate = date
            place.lastModifiedAt = now
            place.isSynced = false
            changed += 1
        }
        if changed > 0 {
            try? context.save()
            Log.app.info("Backfilled visitedDate for \(changed) places from on-device evidence")
        }
        return changed
    }

    /// The earliest evidence date for one place, or nil when no evidence reaches it.
    static func evidenceDate(for place: VisitedPlace, visits: [Visit], photoLocations: [PhotoLocation]) -> Date? {
        var candidates: [Date] = []
        // Detected visits: only rows whose date is real (grandfathered rows carry a synthetic
        // arrival), and, per the pipeline's dating rule (§2.5), a layover never dates a place
        // the user counts as a full visit; a transit place is dated by its own transit stays.
        for visit in visits where visit.isDateKnown && (visit.kind == .visited || place.isTransit) {
            if matches(place, visit: visit) { candidates.append(visit.arrivedAt) }
        }
        if let photoDate = earliestPhotoDate(for: place, in: photoLocations) {
            candidates.append(photoDate)
        }
        return candidates.min()
    }

    /// Whether `visit` is evidence for `place`.
    static func matches(_ place: VisitedPlace, visit: Visit) -> Bool {
        switch place.regionTypeEnum {
        case .country:
            return visit.countryCode == place.regionCode
        case .usCounty:
            return visit.countyFips == place.regionCode
        case .city:
            return visit.cityId == place.regionCode
        case .region:
            // Named-region rows are derived from member visits, not dated by a single arrival.
            return false
        default:
            // Subdivision types: the visit must be in the place's country and name the same code.
            guard let country = countryCode(forSubdivisionType: place.regionType) else { return false }
            return visit.countryCode == country && visit.subdivisionCode == place.regionCode
        }
    }

    private static func earliestPhotoDate(for place: VisitedPlace, in photoLocations: [PhotoLocation]) -> Date? {
        var earliest: Date?
        func consider(_ date: Date?) {
            guard let date else { return }
            if earliest.map({ date < $0 }) ?? true { earliest = date }
        }
        switch place.regionTypeEnum {
        case .country:
            for photo in photoLocations where photo.countryCode == place.regionCode {
                consider(photo.earliestDate)
            }
        case .usCounty, .city, .region:
            // The persisted photo store carries no county or city attribution.
            break
        default:
            guard let country = countryCode(forSubdivisionType: place.regionType) else { return nil }
            for photo in photoLocations where photo.countryCode == country {
                guard let state = photo.stateCode else { continue }
                // Stored codes may be boundary-style ("GB-WRL") where places use the short form.
                if state == place.regionCode || SubdivisionCode.short(state) == place.regionCode {
                    consider(photo.earliestDate)
                }
            }
        }
        return earliest
    }

    private static func countryCode(forSubdivisionType type: String) -> String? {
        GeographicData.countries.first { GeographicData.regionType(for: $0.id)?.rawValue == type }?.id
    }
}
