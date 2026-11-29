import SwiftUI

/// Searchable single-country picker for the "Where is home?" question,
/// shared by onboarding and Settings. The selection is an ISO alpha-2 code;
/// nil means no home chosen, in which case the app infers home from the
/// user's photos (`HomeCountryInference`) and can be wrong, which is why
/// this picker exists.
struct HomeCountryPickerView: View {
    @Binding var selection: String?
    @State private var searchText = ""
    /// The photo-inferred home, shown while nothing is picked so the user
    /// can see (and correct) the guess they are living with.
    @State private var inferredCountry: String? = nil

    private func countryName(_ code: String) -> String {
        GeographicData.countries.first { $0.id == code }?.name ?? code
    }

    private var countries: [Country] {
        let all = GeographicData.countries.sorted { $0.name < $1.name }
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search countries", text: $searchText)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            List {
                Section {
                    Button {
                        selection = nil
                    } label: {
                        HStack {
                            Text("Not sure yet")
                                .foregroundStyle(.primary)
                            Spacer()
                            if selection == nil {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                } footer: {
                    if selection == nil, let inferredCountry {
                        Text("Skip and Footprint guesses your home country from your photos. Current guess: \(countryName(inferredCountry)). You can set it here anytime.")
                    } else {
                        Text("Skip and Footprint guesses your home country from your photos. You can set it here anytime.")
                    }
                }

                Section {
                    ForEach(countries) { country in
                        Button {
                            selection = country.id
                        } label: {
                            HStack {
                                Text(CountryFlag.emoji(for: country.id))
                                Text(country.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selection == country.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .accessibilityLabel(country.name)
                        .accessibilityAddTraits(selection == country.id ? [.isSelected] : [])
                    }
                }
            }
            .listStyle(.plain)
        }
        .task {
            inferredCountry = await AppSettings.shared.resolvedHomeCountryCode()
        }
    }
}
