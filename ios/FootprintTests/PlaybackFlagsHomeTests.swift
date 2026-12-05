import XCTest

@testable import Footprint

/// Flags + home country (owner feedback on build 2026112815, 2026-11-28
/// 16:54-16:55 PT): one flag per country at its first entry only, no white
/// banner around the flag, and the home country gets no flag. (The flag
/// used to settle into a persistent dot once playback moved on; the owner
/// reversed that on Nov 29 2026: flags stay flags, only the date label may
/// drop when zoomed far out.) Home is asked in
/// onboarding ("Where is home?", skippable, editable in Settings); when the
/// user never answers, it is inferred from their photos: the all-time mode,
/// unless the most recent 3+ months of photos cluster in one country, which
/// is then the (new) home.
@MainActor
final class PlaybackFlagsHomeTests: XCTestCase {

    // MARK: - Fixtures

    private func entryDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func entryStop(_ index: Int, country: String, date: Date, at: GeoPoint?) -> TimelineStop {
        TimelineStop(
            id: "entry-\(index)",
            date: date,
            regionType: VisitedPlace.RegionType.country.rawValue,
            regionCode: country, regionName: "Entry \(index)",
            countryCode: country,
            coordinate: at
        )
    }

    private let paris = GeoPoint(latitude: 48.85, longitude: 2.35)
    private let nyc = GeoPoint(latitude: 40.71, longitude: -74.0)
    private let tokyo = GeoPoint(latitude: 35.68, longitude: 139.69)
    private let sydney = GeoPoint(latitude: -33.86, longitude: 151.21)
    private let rio = GeoPoint(latitude: -22.91, longitude: -43.17)

    private func fiveCountryPlayback() -> TimelinePlayback {
        TimelinePlayback(stops: [
            entryStop(0, country: "FR", date: entryDate(2013, 3, 15), at: paris),
            entryStop(1, country: "US", date: entryDate(2013, 6, 15), at: nyc),
            entryStop(2, country: "JP", date: entryDate(2014, 4, 15), at: tokyo),
            entryStop(3, country: "AU", date: entryDate(2015, 8, 15), at: sydney),
            entryStop(4, country: "BR", date: entryDate(2016, 1, 15), at: rio),
        ])
    }

    // MARK: - Home country suppression

    func testHomeCountryGetsNoFlag() {
        var playback = fiveCountryPlayback()
        playback.homeCountryCode = "FR"
        // France is home: no flag for it, the other countries are unaffected.
        XCTAssertEqual(playback.entryFlags.map(\.countryCode), ["US", "JP", "AU", "BR"])
        playback.skipToEnd()
        XCTAssertEqual(playback.visibleEntryFlags.map(\.countryCode), ["US", "JP", "AU", "BR"])
    }

    func testNoHomeKnownFlagsEveryCountry() {
        let playback = fiveCountryPlayback()
        XCTAssertNil(playback.homeCountryCode)
        XCTAssertEqual(playback.entryFlags.map(\.countryCode), ["FR", "US", "JP", "AU", "BR"])
    }

    func testHomeCountryThatIsNeverEnteredChangesNothing() {
        var playback = fiveCountryPlayback()
        playback.homeCountryCode = "IS"
        XCTAssertEqual(playback.entryFlags.map(\.countryCode), ["FR", "US", "JP", "AU", "BR"])
    }

    func testUnlocatedFirstEntryDoesNotClaimTheCountry() {
        let lyon = GeoPoint(latitude: 45.76, longitude: 4.83)
        let playback = TimelinePlayback(stops: [
            entryStop(0, country: "FR", date: entryDate(2013, 3, 15), at: nil),
            entryStop(1, country: "FR", date: entryDate(2015, 11, 15), at: lyon),
        ])
        // The unlocated first entry plants nothing and does not use up
        // France's one flag: the flag lands on the first LOCATED entry.
        XCTAssertEqual(playback.entryFlags.count, 1)
        XCTAssertEqual(playback.entryFlags[0].stopIndex, 1)
        XCTAssertEqual(playback.entryFlags[0].coordinate, lyon)
        XCTAssertEqual(playback.entryFlags[0].dateLabel, "11/2015")
    }

    // MARK: - Flags persist (owner ruling, Nov 29 2026)

    // The settle-into-a-dot behaviour these tests used to pin is gone: on
    // build 2824 the owner reported "flags go away. Those should stay for
    // sure (unless zoomed out far, then only labels disappear)". A dropped
    // flag now stays a flag for the rest of the playback; the only thing
    // zoom may take is the date label, and the map view owns that (see
    // EntryFlagPresentation and PlaybackFixRound2Tests).

    func testFlagsNeverLeaveOnceDropped() {
        var playback = fiveCountryPlayback()
        playback.seek(toProgress: 0.4)
        XCTAssertEqual(playback.visibleEntryFlags.map(\.stopIndex), [0, 1])
        playback.seek(toProgress: 0.8)
        XCTAssertEqual(playback.visibleEntryFlags.map(\.stopIndex), [0, 1, 2, 3])
        playback.skipToEnd()
        XCTAssertEqual(playback.visibleEntryFlags.map(\.stopIndex), [0, 1, 2, 3, 4])
        // Every flag that ever dropped is still there at the end, in full:
        // the visible set is exactly the entry flags, nothing transformed.
        XCTAssertEqual(playback.visibleEntryFlags, playback.entryFlags)
    }

    func testScrubbingBackUnrevealsLaterFlagsButKeepsEarlierOnes() {
        var playback = fiveCountryPlayback()
        playback.skipToEnd()
        XCTAssertEqual(playback.visibleEntryFlags.count, 5)
        playback.seek(toProgress: 0.4)
        XCTAssertEqual(playback.visibleEntryFlags.map(\.stopIndex), [0, 1])
        playback.skipToEnd()
        XCTAssertEqual(playback.visibleEntryFlags.map(\.stopIndex), [0, 1, 2, 3, 4])
    }

    // MARK: - Home country inference

    private typealias Sample = HomeCountryInference.Sample

    private func sample(_ country: String, _ count: Int, _ date: Date) -> Sample {
        Sample(countryCode: country, photoCount: count, date: date)
    }

    /// "Now" for the inference fixtures: 2026-11-28, so the recent window
    /// starts 2026-08-28.
    private var now: Date { entryDate(2026, 11, 28) }

    func testInferencePicksTheAllTimeMode() {
        // Belgium dominates the library; the recent window is quiet (a trip
        // to France), so home is the all-time mode.
        let samples = [
            sample("BE", 800, entryDate(2019, 5, 1)),
            sample("BE", 400, entryDate(2023, 5, 1)),
            sample("FR", 150, entryDate(2021, 7, 1)),
            sample("FR", 10, entryDate(2026, 10, 15)),
            sample("US", 90, entryDate(2022, 3, 1)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "BE")
    }

    func testInferenceMoveRuleRecentClusterIsTheNewHome() {
        // The user lived in Belgium (the all-time mode) but the last 3+
        // months of photos cluster in the US: they moved, the US is home.
        let samples = [
            sample("BE", 900, entryDate(2018, 5, 1)),
            sample("BE", 600, entryDate(2024, 5, 1)),
            sample("US", 40, entryDate(2026, 9, 10)),
            sample("US", 35, entryDate(2026, 10, 10)),
            sample("US", 25, entryDate(2026, 11, 10)),
            sample("FR", 12, entryDate(2026, 10, 20)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "US")
    }

    func testInferenceMoveRuleNeedsDominanceNotJustPresence() {
        // Recent photos are split between two countries (a long trip, not a
        // move): no country reaches the dominance share, so the all-time
        // mode stands.
        let samples = [
            sample("BE", 900, entryDate(2020, 5, 1)),
            sample("US", 30, entryDate(2026, 10, 1)),
            sample("FR", 28, entryDate(2026, 10, 15)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "BE")
    }

    func testInferenceMoveRuleNeedsASustainedCluster() {
        // A handful of recent photos in one country (a weekend trip) is not
        // a move: below the volume threshold the all-time mode stands.
        let samples = [
            sample("BE", 900, entryDate(2020, 5, 1)),
            sample("JP", 8, entryDate(2026, 11, 1)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "BE")
    }

    func testInferenceOldPhotosAloneDoNotTriggerTheMoveRule() {
        // A dominant country whose photos are all older than the window is
        // just the all-time mode; the answer is the same either way, but a
        // smaller all-time leader with an old cluster must not be displaced
        // by window math on stale samples.
        let samples = [
            sample("FR", 500, entryDate(2015, 5, 1)),
            sample("BE", 700, entryDate(2016, 5, 1)),
            sample("BE", 5, entryDate(2026, 11, 1)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "BE")
    }

    func testInferenceNoPhotosReturnsNil() {
        XCTAssertNil(HomeCountryInference.infer(samples: [], now: now))
        XCTAssertNil(HomeCountryInference.infer(samples: [sample("FR", 0, entryDate(2020, 1, 1))], now: now))
    }

    func testInferenceTieBreakPrefersTheMostRecentCountry() {
        // Equal all-time counts: the country with the most recent photo wins.
        let samples = [
            sample("FR", 100, entryDate(2020, 5, 1)),
            sample("DE", 100, entryDate(2022, 5, 1)),
        ]
        XCTAssertEqual(HomeCountryInference.infer(samples: samples, now: now), "DE")
    }
}
