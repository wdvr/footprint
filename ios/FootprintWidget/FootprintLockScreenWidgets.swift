import SwiftUI
import WidgetKit

// Lock Screen widgets (issue #113). Each also offers the small Home Screen size, in the same
// style as the Travel Stats widget. Place names and dates are `privacySensitive`, so iOS
// redacts them on a locked device when the user hides widget data on the Lock Screen.

// MARK: - Travel Streak

struct FootprintStreakWidget: Widget {
    let kind = "FootprintStreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FootprintProvider()) { entry in
            StreakWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Travel Streak")
        .description("Months in a row with a new place.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct StreakWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: FootprintEntry

    private var streakText: String {
        entry.monthStreak == 1 ? "1 month" : "\(entry.monthStreak) months"
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "flame.fill")
                        .font(.caption)
                        .widgetAccentable()
                    Text("\(entry.monthStreak)")
                        .font(.system(.title2, design: .rounded))
                        .fontWeight(.bold)
                    Text("mo")
                        .font(.caption2)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Travel streak: \(streakText)")
        case .accessoryRectangular:
            HStack {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .widgetAccentable()
                VStack(alignment: .leading) {
                    Text(entry.monthStreak > 0 ? "\(streakText) streak" : "No active streak")
                        .font(.headline)
                    Text("Best: \(entry.longestMonthStreak) · this week: \(entry.weekStreak)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .accessoryInline:
            Label(entry.monthStreak > 0 ? "\(streakText) streak" : "No active streak", systemImage: "flame.fill")
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                Spacer()
                Text("\(entry.monthStreak)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                Text(entry.monthStreak == 1 ? "month in a row" : "months in a row")
                    .font(.headline)
                Text("Best: \(entry.longestMonthStreak)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}

// MARK: - Latest Place

struct FootprintRecentPlaceWidget: Widget {
    let kind = "FootprintRecentPlaceWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FootprintProvider()) { entry in
            PlaceWidgetView(
                place: entry.recentPlace,
                title: "Latest place",
                emptyText: "No visits yet",
                systemImage: "mappin.and.ellipse",
                tint: .green
            )
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Latest Place")
        .description("The most recent place you visited.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Bucket List

struct FootprintBucketListWidget: Widget {
    let kind = "FootprintBucketListWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FootprintProvider()) { entry in
            PlaceWidgetView(
                place: entry.nextBucketListPlace,
                title: "Next on bucket list",
                emptyText: "Bucket list is empty",
                systemImage: "star.circle.fill",
                tint: .orange,
                footnote: entry.bucketListCount > 1 ? "+\(entry.bucketListCount - 1) more" : nil
            )
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Bucket List")
        .description("The next destination on your bucket list.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Shared place view

struct PlaceWidgetView: View {
    @Environment(\.widgetFamily) var family
    let place: FootprintWidgetSnapshot.Place?
    let title: LocalizedStringKey
    let emptyText: LocalizedStringKey
    let systemImage: String
    let tint: Color
    var footnote: String?

    private var flag: String { FootprintTimeline.flag(for: place?.countryCode) }

    private var detail: String? {
        if let date = place?.date { return date.formatted(.dateTime.month(.abbreviated).year()) }
        return footnote
    }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Label(title, systemImage: systemImage)
                    .font(.caption)
                    .widgetAccentable()
                if let place {
                    Group {
                        Text(verbatim: flag.isEmpty ? place.name : "\(flag) \(place.name)")
                            .font(.headline)
                            .lineLimit(1)
                        if let detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .privacySensitive()
                } else {
                    Text(emptyText)
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            if let place {
                Label {
                    Text(verbatim: flag.isEmpty ? place.name : "\(flag) \(place.name)")
                        .privacySensitive()
                } icon: {
                    Image(systemName: systemImage)
                }
            } else {
                Label(emptyText, systemImage: systemImage)
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.title2)
                        .foregroundStyle(tint)
                    Spacer()
                    if !flag.isEmpty {
                        Text(flag)
                            .font(.title)
                            .privacySensitive()
                    }
                }
                Spacer()
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Group {
                    if let place { Text(verbatim: place.name).privacySensitive() } else { Text(emptyText) }
                }
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                if place != nil, let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}

// MARK: - Preview

#Preview(as: .accessoryRectangular) {
    FootprintStreakWidget()
} timeline: {
    FootprintEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .accessoryRectangular) {
    FootprintRecentPlaceWidget()
} timeline: {
    FootprintEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .systemSmall) {
    FootprintBucketListWidget()
} timeline: {
    FootprintEntry(date: .now, snapshot: .placeholder)
}
