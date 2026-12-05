//
//  OnThisDayView.swift
//  Footprint
//
//  Places visited on today's calendar date in previous years, with their dates.
//

import SwiftData
import SwiftUI

struct OnThisDayView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var memories: [OnThisDayMemory] = []
    @State private var isLoading = true

    private let today = Date()

    private var todayText: String {
        today.formatted(.dateTime.month(.wide).day())
    }

    private var memoriesByYear: [(year: Int, memories: [OnThisDayMemory])] {
        Dictionary(grouping: memories, by: \.year)
            .sorted { $0.key > $1.key }
            .map { (year: $0.key, memories: $0.value) }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if memories.isEmpty {
                ContentUnavailableView {
                    Label(L10n.OnThisDay.emptyTitle, systemImage: "calendar.badge.clock")
                } description: {
                    Text(L10n.OnThisDay.emptyMessage(todayText))
                }
            } else {
                List {
                    Section {
                        Text(L10n.OnThisDay.header(todayText))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(memoriesByYear, id: \.year) { group in
                        Section {
                            ForEach(group.memories) { memory in
                                OnThisDayMemoryRow(memory: memory)
                            }
                        } header: {
                            Text(verbatim: "\(group.year) · \(L10n.OnThisDay.yearsAgo(group.memories[0].yearsAgo))")
                        }
                    }
                }
            }
        }
        .navigationTitle(L10n.OnThisDay.title)
        .task {
            load()
        }
    }

    private func load() {
        let places = (try? modelContext.fetch(FetchDescriptor<VisitedPlace>(
            predicate: #Predicate { !$0.isDeleted }
        ))) ?? []
        let visits = (try? modelContext.fetch(FetchDescriptor<Visit>())) ?? []
        memories = OnThisDayService.memories(visitedPlaces: places, visits: visits, today: today)
        isLoading = false
    }
}

private struct OnThisDayMemoryRow: View {
    let memory: OnThisDayMemory

    private var dateText: String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        if let departedAt = memory.departedAt,
           departedAt > memory.arrivedAt,
           !Calendar.current.isDate(departedAt, inSameDayAs: memory.arrivedAt) {
            return (memory.arrivedAt..<departedAt).formatted(.interval.day().month(.abbreviated).year())
        }
        return memory.arrivedAt.formatted(style)
    }

    var body: some View {
        HStack(spacing: 12) {
            if !memory.flagEmoji.isEmpty {
                Text(memory.flagEmoji)
                    .font(.system(size: 32))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(memory.place.regionName)
                    .font(.headline)
                Text(memory.place.regionTypeEnum.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(dateText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
