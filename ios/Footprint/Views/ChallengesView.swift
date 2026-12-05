import SwiftData
import SwiftUI

// MARK: - Evidence

extension ChallengeEngine {
    /// Challenges and streaks from SwiftData: boundary-level `Visit` log rows, plus dated city visits from
    /// detected `Visit` rows and from cities marked by hand (which only exist as `VisitedPlace` rows).
    static func summary(
        visits: [Visit], places: [VisitedPlace], calendar: Calendar = .current, asOf now: Date = Date()
    ) -> Summary {
        let entries = visits.filter(\.isLogRow).map(\.logEntry)
        let detected = visits.compactMap { visit -> CityVisitFact? in
            guard visit.isCityVisit, visit.kind == .visited, visit.isDateKnown, let id = visit.cityId else { return nil }
            return CityVisitFact(cityId: id, date: visit.arrivedAt)
        }
        let cityType = VisitedPlace.RegionType.city.rawValue
        let manual = places.compactMap { place -> CityVisitFact? in
            guard place.regionType == cityType, !place.isDeleted, place.isVisited, place.isFullVisit,
                  let date = place.visitedDate,
                  // "This year" / "Pick a year" store midnight on January 1: a year, not a day.
                  date != calendar.dateInterval(of: .year, for: date)?.start
            else { return nil }
            return CityVisitFact(cityId: place.regionCode, date: date)
        }
        return evaluate(entries: entries, cities: detected + manual, calendar: calendar, asOf: now)
    }
}

// MARK: - Presentation helpers

extension ChallengeEngine.Definition {
    var title: String {
        switch id {
        case "new_places_month": return L10n.Challenges.newPlacesMonthTitle
        case "new_country_quarter": return L10n.Challenges.newCountryQuarterTitle
        case "city_hopper_year": return L10n.Challenges.cityHopperTitle
        case "new_places_year": return L10n.Challenges.newPlacesYearTitle
        default: return id
        }
    }

    var detail: String {
        switch id {
        case "new_places_month": return L10n.Challenges.newPlacesMonthDescription(target)
        case "new_country_quarter": return L10n.Challenges.newCountryQuarterDescription
        case "city_hopper_year": return L10n.Challenges.cityHopperDescription(target, tripWindowDays)
        case "new_places_year": return L10n.Challenges.newPlacesYearDescription(target)
        default: return ""
        }
    }
}

private extension Date {
    /// Last day of a period whose exclusive end is `self`.
    var lastDayText: String {
        addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
    }
}

private extension ChallengeEngine.StreakStatus {
    var title: String { cadence == .week ? L10n.Challenges.weeklyStreak : L10n.Challenges.monthlyStreak }
    var unit: String { cadence == .week ? L10n.Challenges.weeks : L10n.Challenges.months }
    var icon: String { cadence == .week ? "flame.fill" : "calendar" }

    var hint: String {
        if isSecured { return cadence == .week ? L10n.Challenges.securedWeek : L10n.Challenges.securedMonth }
        if let deadline, streak.current > 0 { return L10n.Challenges.keepAlive(deadline.lastDayText) }
        return L10n.Challenges.startStreak
    }
}

// MARK: - Stats summary

/// Challenges & streaks summary for the Stats screen; the full list is one tap away.
struct ChallengesProgressView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Visit.arrivedAt) private var visits: [Visit]
    @Query(filter: #Predicate<VisitedPlace> { !$0.isDeleted }) private var places: [VisitedPlace]

    var body: some View {
        let summary = ChallengeEngine.summary(visits: visits, places: places)
        let next = summary.challenges.filter { !$0.isComplete }.max { $0.fraction < $1.fraction }

        NavigationLink {
            ChallengesView()
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "flag.checkered")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(L10n.Challenges.title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(summary.completedCount)/\(summary.challenges.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.Challenges.completedCount(summary.completedCount, summary.challenges.count))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 12) {
                    StreakCounter(status: summary.weeks)
                    StreakCounter(status: summary.months)
                }

                if let next {
                    Divider()
                    ChallengeProgressRow(progress: next)
                }
            }
            .padding()
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("challengesSummary")
        // Mirror places added by hand since launch into the log, as the travel stats do.
        .task { _ = VisitLogBackfill.run(in: modelContext) }
    }
}

private struct StreakCounter: View {
    let status: ChallengeEngine.StreakStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: status.icon)
                    .foregroundStyle(status.streak.current > 0 ? Color.orange : Color.gray)
                    .accessibilityHidden(true)
                Text("\(status.streak.current)")
                    .font(.title2.bold())
                Text(status.unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(L10n.Challenges.best(status.streak.longest))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Challenge row

struct ChallengeProgressRow: View {
    let progress: ChallengeEngine.Progress

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: progress.isComplete ? "checkmark.seal.fill" : progress.definition.icon)
                .font(.title3)
                .foregroundStyle(progress.isComplete ? Color.green : Color.orange)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(progress.definition.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(min(progress.value, progress.definition.target))/\(progress.definition.target)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.Challenges.progress(min(progress.value, progress.definition.target), progress.definition.target))
                }
                Text(progress.definition.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: progress.fraction)
                    .tint(progress.isComplete ? .green : .orange)
                    .accessibilityHidden(true)
                Text(progress.completedAt.map { L10n.Challenges.completedOn($0.formatted(date: .abbreviated, time: .omitted)) }
                     ?? L10n.Challenges.endsOn(progress.period.end.lastDayText))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("challenge_\(progress.id)")
    }
}

// MARK: - Full list

struct ChallengesView: View {
    @Query(sort: \Visit.arrivedAt) private var visits: [Visit]
    @Query(filter: #Predicate<VisitedPlace> { !$0.isDeleted }) private var places: [VisitedPlace]

    var body: some View {
        let summary = ChallengeEngine.summary(visits: visits, places: places)
        List {
            Section(L10n.Challenges.streaks) {
                ForEach([summary.weeks, summary.months], id: \.title) { status in
                    VStack(alignment: .leading, spacing: 6) {
                        StreakCounter(status: status)
                        Text(status.hint)
                            .font(.caption)
                            .foregroundStyle(status.isSecured ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary))
                    }
                    .accessibilityElement(children: .combine)
                    .padding(.vertical, 4)
                }
            }

            Section {
                ForEach(summary.challenges) { progress in
                    ChallengeProgressRow(progress: progress)
                        .padding(.vertical, 4)
                }
            } header: {
                Text(L10n.Challenges.challenges)
            } footer: {
                Text(L10n.Challenges.footnote)
            }
        }
        .navigationTitle(L10n.Challenges.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
