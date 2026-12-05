import Foundation
import SwiftData
import WidgetKit

extension WidgetPlaceRecord {
    init(_ place: VisitedPlace) {
        self.init(
            regionType: place.regionType, regionCode: place.regionCode, regionName: place.regionName,
            status: place.status, visitType: place.visitType, visitedDate: place.visitedDate, markedAt: place.markedAt
        )
    }
}

/// Writes the widget snapshot to the app group and reloads the widgets when it changed.
@MainActor
enum FootprintWidgetPublisher {
    static func publish(_ places: [VisitedPlace], now: Date = Date()) {
        let pipeline = VisitPipeline.shared
        // Bring the log up to date with places added by hand since launch before reading streaks.
        if let context = pipeline.container?.mainContext {
            VisitLogBackfill.run(in: context)
        }
        let snapshot = FootprintWidgetSnapshotBuilder.snapshot(
            places: places.map(WidgetPlaceRecord.init),
            log: pipeline.logEntries(),
            subdivisionCountry: VisitLogBackfill.subdivisionCountry,
            totalCountries: GeographicData.countries.count,
            totalStates: GeographicData.usStates.count + GeographicData.canadianProvinces.count,
            calendar: pipeline.calendar,
            now: now
        )
        if FootprintWidgetStore.save(snapshot, to: FootprintWidgetStore.sharedDefaults) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func clear() {
        FootprintWidgetStore.clear(FootprintWidgetStore.sharedDefaults)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
