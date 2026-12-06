import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Google Maps Timeline import (#107): pick an export, review the places it adds, then commit.
/// The file is parsed and matched on device; nothing but the resulting places leaves it.
struct TimelineImportView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case intro
        case reading
        case review(TimelineImportPreview)
        case importing
        case done(TimelineImportSummary, newMedals: Int)
        case failed(String)
    }

    @State private var phase: Phase = .intro
    @State private var showingPicker = false
    @State private var excluded: Set<String> = []

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(L10n.Import.Timeline.title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if case .done = phase {
                            EmptyView()
                        } else {
                            Button(L10n.Action.cancel) { dismiss() }
                        }
                    }
                }
                .fileImporter(
                    isPresented: $showingPicker,
                    allowedContentTypes: [.json],
                    allowsMultipleSelection: true,
                    onCompletion: handlePicked
                )
        }
        .interactiveDismissDisabled(isBusy)
    }

    private var isBusy: Bool {
        switch phase {
        case .reading, .importing: true
        default: false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .intro:
            TimelineIntroView { showingPicker = true }
        case .reading:
            ProgressStateView(title: L10n.Import.Timeline.reading)
        case .review(let preview):
            TimelineReviewView(
                preview: preview,
                excluded: $excluded,
                onImport: { commit(preview) }
            )
        case .importing:
            ProgressStateView(title: L10n.Import.Timeline.importing)
        case .done(let summary, let newMedals):
            TimelineDoneView(summary: summary, newMedals: newMedals) { dismiss() }
        case .failed(let message):
            TimelineErrorView(message: message) { showingPicker = true }
        }
    }

    // MARK: - Actions

    private func handlePicked(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, !urls.isEmpty else {
            if case .failure = result { phase = .failed(L10n.Import.Timeline.errorRead) }
            return
        }
        phase = .reading
        excluded = []
        let citiesEnabled = CityLayer.isEnabled(.standard)
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.read(urls, citiesEnabled: citiesEnabled)
            }.value
            switch outcome {
            case .failure(let message):
                phase = .failed(message)
            case .success(let parsed, let analysis, let failedFiles):
                let gazetteer = citiesEnabled ? CityGazetteer.bundled : nil
                let review = TimelineImporter.candidates(for: analysis, gazetteer: gazetteer, in: modelContext)
                phase = .review(TimelineImportPreview(
                    format: parsed.format, firstDate: parsed.firstDate, lastDate: parsed.lastDate,
                    analysis: analysis, candidates: review.candidates, alreadyVisitedCount: review.alreadyVisited,
                    skippedEntries: parsed.skippedEntries, failedFiles: failedFiles
                ))
            }
        }
    }

    private enum ReadOutcome: Sendable {
        case success(GoogleTimelineParseResult, TimelineImportAnalysis, failedFiles: Int)
        case failure(String)
    }

    /// Reads, parses and matches off the main actor; the samples never outlive this call.
    nonisolated private static func read(_ urls: [URL], citiesEnabled: Bool) -> ReadOutcome {
        var files: [Data] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe) { files.append(data) }
        }
        guard !files.isEmpty else { return .failure(L10n.Import.Timeline.errorRead) }
        let (parsed, failures) = GoogleTimelineParser.parse(files: files)
        guard let parsed else {
            return .failure(message(for: failures.sorted { $0.key < $1.key }.first?.value ?? .unrecognizedFormat))
        }
        let analysis = TimelineImporter.analyze(
            parsed.samples,
            resolve: VisitPipeline.boundaryResolver,
            cityMatcher: citiesEnabled ? CityGazetteer.bundled.map { CityMatcher(gazetteer: $0) } : nil
        )
        var stats = parsed
        stats.samples = []
        return .success(stats, analysis, failedFiles: failures.count + urls.count - files.count)
    }

    nonisolated private static func message(for error: GoogleTimelineParseError) -> String {
        switch error {
        case .notJSON: L10n.Import.Timeline.errorNotJSON
        case .unrecognizedFormat: L10n.Import.Timeline.errorFormat
        case .noLocationData: L10n.Import.Timeline.errorNoData
        }
    }

    private func commit(_ preview: TimelineImportPreview) {
        phase = .importing
        let gazetteer = CityLayer.isEnabled(.standard) ? CityGazetteer.bundled : nil
        let selected = TimelineImporter.filter(preview.analysis, excluding: excluded, gazetteer: gazetteer)
        let excludedCities = preview.candidates.filter {
            $0.category == .city && excluded.contains($0.id) && !$0.parentIds.contains(where: excluded.contains)
        }
        Task {
            // Let the progress state render before the synchronous SwiftData writes.
            await Task.yield()
            let earnedBefore = Set(((try? modelContext.fetch(FetchDescriptor<EarnedMedal>())) ?? []).map(\.medalId))
            let summary = TimelineImporter.commit(selected, excludedCities: excludedCities)
            let changed = MedalService.shared.evaluate(in: modelContext)
            let newMedals = changed.filter { !earnedBefore.contains($0.medalId) }.count
            phase = .done(summary, newMedals: newMedals)
        }
    }
}

// MARK: - Intro

private struct TimelineIntroView: View {
    let onChoose: () -> Void

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 44))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    Text(L10n.Import.Timeline.introBody)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section(L10n.Import.Timeline.howToTitle) {
                Label(L10n.Import.Timeline.howToAndroid, systemImage: "candybarphone")
                Label(L10n.Import.Timeline.howToIOS, systemImage: "iphone")
                Label(L10n.Import.Timeline.howToTakeout, systemImage: "doc.zipper")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)

            Section {
                Button(action: onChoose) {
                    Label(L10n.Import.Timeline.chooseFile, systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Label(L10n.Import.Timeline.privacy, systemImage: "lock.shield")
                    .padding(.top, 8)
            }
        }
    }
}

// MARK: - Review

private struct TimelineReviewView: View {
    let preview: TimelineImportPreview
    @Binding var excluded: Set<String>
    let onImport: () -> Void

    private var selectedCount: Int { preview.candidates.filter { $0.isIncluded(excluding: excluded) }.count }

    var body: some View {
        List {
            Section {
                if let first = preview.firstDate, let last = preview.lastDate {
                    Label(
                        "\(first.formatted(date: .abbreviated, time: .omitted)) – \(last.formatted(date: .abbreviated, time: .omitted))",
                        systemImage: "calendar"
                    )
                }
                if preview.alreadyVisitedCount > 0 {
                    Label(L10n.Import.Timeline.alreadyVisited(preview.alreadyVisitedCount), systemImage: "checkmark.circle")
                }
                if preview.skippedEntries > 0 {
                    Label(L10n.Import.Timeline.skippedEntries(preview.skippedEntries), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if preview.failedFiles > 0 {
                    Label(L10n.Import.Timeline.failedFiles(preview.failedFiles), systemImage: "doc.badge.ellipsis")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)

            if preview.candidates.isEmpty {
                Section {
                    Text(L10n.Import.Timeline.nothingNew)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(TimelineImportCandidate.Category.allCases, id: \.self) { category in
                let rows = preview.candidates.filter { $0.category == category }
                if !rows.isEmpty {
                    Section(Self.title(category)) {
                        ForEach(rows) { candidate in
                            CandidateRow(
                                candidate: candidate,
                                isSelected: candidate.isIncluded(excluding: excluded),
                                isParentExcluded: candidate.parentIds.contains(where: excluded.contains)
                            ) {
                                if excluded.contains(candidate.id) {
                                    excluded.remove(candidate.id)
                                } else {
                                    excluded.insert(candidate.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        .toolbar {
            if !preview.candidates.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(excluded.isEmpty ? L10n.Import.Timeline.deselectAll : L10n.Import.Timeline.selectAll) {
                        excluded = excluded.isEmpty ? Set(preview.candidates.map(\.id)) : []
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onImport) {
                Text(preview.candidates.isEmpty ? L10n.Import.Timeline.importAction : L10n.Import.Timeline.importButton(selectedCount))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            // Already-visited places still gain their history when nothing new is selected.
            .disabled(selectedCount == 0 && preview.alreadyVisitedCount == 0)
            .padding()
            .background(.bar)
        }
    }

    private static func title(_ category: TimelineImportCandidate.Category) -> String {
        switch category {
        case .country: L10n.Import.Timeline.sectionCountries
        case .region: L10n.Import.Timeline.sectionRegions
        case .county: L10n.Import.Timeline.sectionCounties
        case .city: L10n.Import.Timeline.sectionCities
        }
    }
}

private struct CandidateRow: View {
    let candidate: TimelineImportCandidate
    let isSelected: Bool
    /// Its country or region is unticked, which drops it regardless of its own tick.
    let isParentExcluded: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
                if candidate.category == .country {
                    Text(Self.flag(candidate.countryCode))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.name)
                        .foregroundStyle(.primary)
                    Text(L10n.Import.Timeline.firstVisit(candidate.firstVisit.formatted(date: .abbreviated, time: .omitted)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if candidate.isTransitOnly {
                    Text(L10n.Import.Timeline.layover)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }
        }
        .disabled(isParentExcluded)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static func flag(_ countryCode: String) -> String {
        guard countryCode.count == 2 else { return "" }
        return countryCode.uppercased().unicodeScalars
            .compactMap { UnicodeScalar(127_397 + $0.value) }
            .map(String.init).joined()
    }
}

// MARK: - States

private struct ProgressStateView: View {
    let title: String

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text(title)
                .font(.headline)
            Label(L10n.Import.Timeline.privacy, systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TimelineDoneView: View {
    let summary: TimelineImportSummary
    let newMedals: Int
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(L10n.Import.Timeline.doneTitle)
                .font(.title2.bold())
            VStack(spacing: 4) {
                Text(L10n.Import.Timeline.donePlaces(summary.placesAdded))
                if summary.citiesAdded > 0 {
                    Text(L10n.Import.Timeline.doneCities(summary.citiesAdded))
                }
                if newMedals > 0 {
                    Text(L10n.Import.Timeline.doneMedals(newMedals))
                }
            }
            .foregroundStyle(.secondary)
            Button(L10n.Action.done, action: onDone)
                .buttonStyle(.borderedProminent)
                .padding(.top)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TimelineErrorView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(L10n.Import.Timeline.errorTitle)
                .font(.title3.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(L10n.Import.Timeline.tryAgain, action: onRetry)
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
