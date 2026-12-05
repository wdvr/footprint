import SwiftUI
import WidgetKit

/// Supplies every Footprint widget from the snapshot the app writes to the app group
/// (`FootprintWidgetData.swift`).
struct FootprintProvider: TimelineProvider {
    func placeholder(in context: Context) -> FootprintEntry {
        FootprintEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (FootprintEntry) -> Void) {
        let snapshot: FootprintWidgetSnapshot = context.isPreview
            ? .placeholder : FootprintWidgetStore.load(from: FootprintWidgetStore.sharedDefaults)
        completion(FootprintEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FootprintEntry>) -> Void) {
        let now = Date()
        let snapshot = FootprintWidgetStore.load(from: FootprintWidgetStore.sharedDefaults)
        completion(Timeline(
            entries: FootprintTimeline.entries(for: snapshot, now: now),
            policy: .after(FootprintTimeline.refreshDate(after: now))
        ))
    }
}

/// The main widget
struct FootprintWidget: Widget {
    let kind: String = "FootprintWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FootprintProvider()) { entry in
            FootprintWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Travel Stats")
        .description("See your travel progress at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Widget entry view
struct FootprintWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: FootprintProvider.Entry

    var body: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .accessoryCircular:
            CircularWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetView(entry: entry)
        case .accessoryInline:
            Label("\(entry.countriesVisited) countries · \(entry.percentage)%", systemImage: "globe.americas.fill")
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - Small Widget

struct SmallWidgetView: View {
    let entry: FootprintEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "globe.americas.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                Spacer()
                Text("\(entry.percentage)%")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(.green)
            }

            Text("\(entry.countriesVisited) countries")
                .font(.headline)

            Text("of \(entry.totalCountries)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.quaternary)
                        .frame(height: 8)

                    RoundedRectangle(cornerRadius: 4)
                        .fill(.green)
                        .frame(width: geo.size.width * CGFloat(entry.percentage) / 100, height: 8)
                }
            }
            .frame(height: 8)
        }
        .padding()
    }
}

// MARK: - Medium Widget

struct MediumWidgetView: View {
    let entry: FootprintEntry

    var body: some View {
        HStack(spacing: 20) {
            // Countries
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "globe.americas.fill")
                        .foregroundStyle(.green)
                    Text("Countries")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text("\(entry.countriesVisited)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))

                Text("of \(entry.totalCountries)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ProgressView(value: Double(entry.countriesVisited), total: Double(entry.totalCountries))
                    .tint(.green)
            }

            Divider()

            // States
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "map.fill")
                        .foregroundStyle(.blue)
                    Text("States")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text("\(entry.statesVisited)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))

                Text("of \(entry.totalStates)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ProgressView(value: Double(entry.statesVisited), total: Double(entry.totalStates))
                    .tint(.blue)
            }
        }
        .padding()
    }
}

// MARK: - Circular Widget (Watch/Lock Screen)

struct CircularWidgetView: View {
    let entry: FootprintEntry

    var body: some View {
        Gauge(value: Double(entry.countriesVisited), in: 0...Double(entry.totalCountries)) {
            Image(systemName: "globe.americas.fill")
        } currentValueLabel: {
            Text("\(entry.countriesVisited)")
                .font(.system(.body, design: .rounded))
                .fontWeight(.bold)
        }
        .gaugeStyle(.accessoryCircular)
    }
}

// MARK: - Rectangular Widget (Watch/Lock Screen)

struct RectangularWidgetView: View {
    let entry: FootprintEntry

    var body: some View {
        HStack {
            Image(systemName: "globe.americas.fill")
                .font(.title2)

            VStack(alignment: .leading) {
                Text("\(entry.countriesVisited) countries")
                    .font(.headline)
                Text("\(entry.percentage)% of the world")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Preview

#Preview(as: .systemSmall) {
    FootprintWidget()
} timeline: {
    FootprintEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .systemMedium) {
    FootprintWidget()
} timeline: {
    FootprintEntry(date: .now, snapshot: .placeholder)
}
