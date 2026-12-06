import Foundation
import SwiftData

/// Derives city visits for stays that were recorded before the city layer could
/// record them itself. The layer's enable switch was never wired (nothing wrote
/// its defaults key), so `VisitPipeline.recordCities` never ran on a real device
/// and no `.city` places exist for anyone's history; the map's Cities layer, the
/// Cities collection and the city medals all read those rows and showed nothing.
///
/// The durable record of every stay is the `Visit` log (raw samples are kept
/// only 13 months), so this matches each detected stay's centroid against the
/// gazetteer and feeds the result through `CityVisitRecorder.upsert`, the exact
/// code path live recording uses. The rows written are therefore the same rows
/// the counting code reads, and the pins, the collection and the medals cannot
/// drift apart. Idempotent: upserts merge into overlapping rows, and a city the
/// user removed stays removed unless a stay arrived after the removal. Runs at
/// launch and when the Cities setting is switched on.
@MainActor
enum CityVisitBackfill {
    @discardableResult
    static func run(
        in context: ModelContext,
        gazetteer: CityGazetteer? = nil,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> [String] {
        guard let gazetteer = gazetteer ?? CityLayer().resolvedGazetteer else { return [] }
        let detected = VisitEvidenceKind.detected.rawValue
        let rows = (try? context.fetch(FetchDescriptor<Visit>(
            predicate: #Predicate { $0.evidenceRaw == detected },
            sortBy: [SortDescriptor(\.arrivedAt)]
        ))) ?? []

        let matcher = CityMatcher(gazetteer: gazetteer)
        let excludedFromImport = TimelineImporter.excludedCityIds(defaults)
        var visits: [DetectedCityVisit] = []
        for row in rows {
            // City evidence rows are this derivation's own output; grandfathered
            // rows carry no centroid (filtered by the detected predicate above).
            guard row.cityId == nil,
                  row.centroidLat != 0 || row.centroidLon != 0,
                  let countryCode = row.countryCode
            else { continue }
            let place = CityPlaceContext(
                countryCode: countryCode,
                subdivisionCode: row.subdivisionCode,
                countyFips: row.countyFips
            )
            guard let city = matcher.match(latitude: row.centroidLat, longitude: row.centroidLon, context: place),
                  !(row.source == .timeline && excludedFromImport.contains(city.id))
            else { continue }
            visits.append(DetectedCityVisit(
                cityId: city.id,
                countryCode: city.countryCode,
                subdivisionCode: city.subdivisionCode.map { String($0.split(separator: "-").last ?? Substring($0)) },
                kind: row.kind,
                arrivedAt: row.arrivedAt,
                departedAt: row.departedAt ?? row.arrivedAt,
                centroidLatitude: row.centroidLat,
                centroidLongitude: row.centroidLon,
                sampleCount: row.sampleCount,
                source: row.source
            ))
        }
        guard !visits.isEmpty else { return [] }
        return CityVisitRecorder.upsert(
            visits, gazetteer: gazetteer, windowStart: .distantPast, in: context, now: now
        )
    }
}
